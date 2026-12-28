//! Dictation pipeline coordinator (SPEC FR-1/FR-3): a single thread owning the
//! Idle -> Recording -> Processing state machine, so every lifecycle event is
//! serialized (pattern adapted from Handy, MIT).

use crate::history::HistoryEntry;
use crate::settings::{ActivationMode, OutputMethod};
use crate::state::AppState;
use crate::{audio, overlay, tray};
use std::sync::mpsc;
use std::time::{Duration, Instant};
use tauri::{AppHandle, Emitter, Manager};

const PRESS_DEBOUNCE: Duration = Duration::from_millis(30);
/// Longest the paste waits for the dictation hotkey to be let go.
const HOTKEY_RELEASE_WAIT: Duration = Duration::from_secs(2);
/// Gap between the paste keystroke and re-registering the dictation hotkey.
const PASTE_KEYS_SETTLE: Duration = Duration::from_millis(40);
/// Unanswered focus-guard prompts fall back to the clipboard (SPEC7 FR-G4).
const FOCUS_PROMPT_TIMEOUT_SECS: u64 = 10;
/// How often the chunker looks for a pause to cut at (chunking.rs).
const CHUNK_POLL: Duration = Duration::from_millis(250);
/// How often a recording is checked for its length cap and a long silence.
const WATCH_POLL: Duration = Duration::from_secs(1);

#[derive(Debug)]
enum Msg {
    Hotkey { pressed: bool },
    Toggle,
    Cancel,
    Retry,
    ClearHistory(mpsc::Sender<Result<(), String>>),
    /// The dictation ended by itself: the length cap (`trim_to` None), or a
    /// long silence — then `trim_to` is where the recording's sound ends.
    AutoStop { generation: u64, trim_to: Option<usize> },
    FocusResolve { action: FocusAction },
    FocusTimeout { generation: u64 },
}

/// How a pending focus-guard prompt resolves (SPEC7 FR-G3/FR-G4).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FocusAction {
    /// Deliver to the now-frontmost app (button, or the hotkey pressed again).
    Paste,
    /// Clipboard only (the "Copy only" button).
    Copy,
    /// Clipboard + notification (timeout, or a new dictation preempting).
    CopyAndNotify,
    /// Esc: no delivery — the text stays in history and last-transcription.
    Dismiss,
}

#[derive(Debug, PartialEq)]
enum Stage {
    Idle,
    Recording,
    /// Focus moved mid-dictation; the transcript waits in
    /// `AppState::pending_paste` while the overlay asks (SPEC7 FR-G5 — the
    /// pipeline thread keeps consuming messages, it never blocks on the human).
    AwaitFocusConfirm,
}

#[derive(Clone)]
pub struct Pipeline {
    tx: mpsc::Sender<Msg>,
}

impl Pipeline {
    pub fn start(app: AppHandle) -> Self {
        let (tx, rx) = mpsc::channel();
        let tx_clone = tx.clone();
        std::thread::Builder::new()
            .name("pipeline".into())
            .spawn(move || run(app, rx, tx_clone))
            .expect("spawn pipeline thread");
        Self { tx }
    }

    pub fn hotkey(&self, pressed: bool) {
        let _ = self.tx.send(Msg::Hotkey { pressed });
    }

    pub fn toggle(&self) {
        let _ = self.tx.send(Msg::Toggle);
    }

    pub fn cancel(&self) {
        let _ = self.tx.send(Msg::Cancel);
    }

    pub fn clear_history(&self) -> Result<(), String> {
        let (reply, result) = mpsc::channel();
        self.tx.send(Msg::ClearHistory(reply)).map_err(|e| e.to_string())?;
        result.recv().map_err(|e| e.to_string())?
    }

    pub fn retry(&self) {
        let _ = self.tx.send(Msg::Retry);
    }

    /// Resolve a pending focus-guard prompt (overlay buttons via IPC).
    pub fn focus_resolve(&self, action: FocusAction) {
        let _ = self.tx.send(Msg::FocusResolve { action });
    }
}

fn run(app: AppHandle, rx: mpsc::Receiver<Msg>, tx: mpsc::Sender<Msg>) {
    let mut stage = Stage::Idle;
    let mut last_press: Option<Instant> = None;
    let mut generation: u64 = 0;

    while let Ok(msg) = rx.recv() {
        match msg {
            Msg::Hotkey { pressed } => {
                if pressed {
                    let now = Instant::now();
                    if last_press.is_some_and(|t| now.duration_since(t) < PRESS_DEBOUNCE) {
                        continue;
                    }
                    last_press = Some(now);
                }
                // SPEC7 FR-G3: while the prompt is up, the dictation hotkey
                // means "yes, paste here". Key releases are ignored.
                if stage == Stage::AwaitFocusConfirm {
                    if pressed {
                        resolve_focus(&app, FocusAction::Paste);
                        stage = Stage::Idle;
                    }
                    continue;
                }
                let hold_mode = {
                    let state = app.state::<AppState>();
                    let settings = state.settings.read().unwrap();
                    settings.activation_mode == ActivationMode::Hold
                };
                if hold_mode {
                    match (&stage, pressed) {
                        (Stage::Idle, true) => {
                            if start_recording(&app, &mut generation, &tx) {
                                stage = Stage::Recording;
                            }
                        }
                        (Stage::Recording, false) => {
                            stage = finish_recording(&app, generation, &tx, None);
                        }
                        _ => {}
                    }
                } else if pressed {
                    match stage {
                        Stage::Idle => {
                            if start_recording(&app, &mut generation, &tx) {
                                stage = Stage::Recording;
                            }
                        }
                        Stage::Recording => {
                            stage = finish_recording(&app, generation, &tx, None);
                        }
                        Stage::AwaitFocusConfirm => unreachable!("handled above"),
                    }
                }
            }
            Msg::Toggle => match stage {
                Stage::Idle => {
                    if start_recording(&app, &mut generation, &tx) {
                        stage = Stage::Recording;
                    }
                }
                Stage::Recording => {
                    stage = finish_recording(&app, generation, &tx, None);
                }
                Stage::AwaitFocusConfirm => {
                    // A new dictation preempts the prompt like the timeout
                    // does (SPEC7 FR-G4): copy + notify, then record.
                    resolve_focus(&app, FocusAction::CopyAndNotify);
                    stage = Stage::Idle;
                    if start_recording(&app, &mut generation, &tx) {
                        stage = Stage::Recording;
                    }
                }
            },
            Msg::AutoStop { generation: g, trim_to } => {
                if stage == Stage::Recording && g == generation {
                    match trim_to {
                        Some(_) => log::info!(
                            "nothing said for {}s; stopping dictation",
                            crate::chunking::AUTO_STOP_SILENCE_SECS
                        ),
                        None => log::warn!("length cap reached; stopping dictation"),
                    }
                    stage = finish_recording(&app, generation, &tx, trim_to);
                }
            }
            Msg::Cancel => match stage {
                Stage::Recording => {
                    let state = app.state::<AppState>();
                    if let Some(session) = state.chunks.lock().unwrap().take() {
                        session.abandon();
                    }
                    state.recorder.cancel();
                    state.hotkeys_set_cancel(false);
                    overlay::hide(&app);
                    tray::set_state(&app, tray::TrayState::Idle);
                    stage = Stage::Idle;
                }
                Stage::AwaitFocusConfirm => {
                    // Esc dismisses the prompt; the transcript stays in
                    // history and last-transcription (SPEC7 FR-G4).
                    resolve_focus(&app, FocusAction::Dismiss);
                    stage = Stage::Idle;
                }
                Stage::Idle => {}
            },
            Msg::ClearHistory(reply) => {
                let _ = reply.send(crate::commands::erase_history(&app));
            }
            Msg::Retry => {
                if stage == Stage::Idle {
                    retry_last(&app);
                    stage = Stage::Idle;
                }
            }
            Msg::FocusResolve { action } => {
                // Ignore stale clicks arriving after a timeout already resolved.
                if stage == Stage::AwaitFocusConfirm {
                    resolve_focus(&app, action);
                    stage = Stage::Idle;
                }
            }
            Msg::FocusTimeout { generation: g } => {
                if stage == Stage::AwaitFocusConfirm && g == generation {
                    resolve_focus(&app, FocusAction::CopyAndNotify);
                    stage = Stage::Idle;
                }
            }
        }
    }
}

/// Returns true if recording actually started.
fn start_recording(app: &AppHandle, generation: &mut u64, tx: &mpsc::Sender<Msg>) -> bool {
    let t0 = Instant::now();
    let state = app.state::<AppState>();

    // No-model flow (SPEC FR-1.6).
    if !state.active_model_ready() {
        overlay::show_state(app, overlay::state::NO_MODEL);
        return false;
    }

    let (device, enhancement, live_mode, focus_guard) = {
        let settings = state.settings.read().unwrap();
        (
            settings.input_device.clone(),
            settings.enhancement.clone(),
            settings.live_transcription,
            settings.focus_guard,
        )
    };

    // The overlay goes up BEFORE the microphone opens: opening the input
    // device is the slow step of a start, and the pill is the user's
    // confirmation that the hotkey landed. If the device then fails, the
    // pill comes straight back down.
    overlay::show_state_with_mode(app, overlay::state::RECORDING, live_mode);
    log::info!("hotkey -> overlay shown in {:?}", t0.elapsed());

    if let Err(e) = state.recorder.start(device) {
        log::error!("failed to start recording: {e}");
        overlay::hide(app);
        let _ = app.emit("pipeline-error", format!("Could not start recording: {e}"));
        return false;
    }
    state
        .stop_pending
        .store(false, std::sync::atomic::Ordering::SeqCst);

    // Belt-and-braces pre-warm (SPEC14 FR-W2c): if startup/model-switch
    // warming didn't happen (or the engine was unloaded), start the load NOW
    // on a background thread so it overlaps the recording instead of landing
    // on the stop path. try_lock probe — never blocks this thread.
    if state.engine_needs_warm() {
        let app_warm = app.clone();
        std::thread::Builder::new()
            .name("engine-prewarm".into())
            .spawn(move || {
                let state = app_warm.state::<AppState>();
                if let Err(e) = state.ensure_loaded(&app_warm) {
                    log::warn!("engine pre-warm failed (stop path will retry): {e}");
                }
            })
            .ok();
    }

    crate::sounds::play(app, crate::sounds::Cue::Start);

    tray::set_state(app, tray::TrayState::Recording);
    state.hotkeys_set_cancel(true);

    // SPEC7 FR-G1: the app frontmost right now IS the paste target — the
    // overlay panel never activates, so capturing after the show is
    // equivalent and keeps the main-thread roundtrip off the <150 ms
    // hotkey→overlay path. None simply disables the guard for this
    // dictation — fail open.
    *state.dictation_start_app.lock().unwrap() = if focus_guard {
        crate::focus::frontmost_app(app)
    } else {
        None
    };

    let parakeet =
        state.active_engine_family() == Some(crate::registry::EngineFamily::Parakeet);

    // Live transcription loop (SPEC3 FR-L2): periodic passes over the audio
    // so far, emitted to the overlay. Ends by itself when recording stops;
    // never touches the authoritative stop path. Whisper only — on Parakeet
    // the chunker below does the live text too, without re-reading the
    // whole recording on every pass.
    if live_mode && !parakeet {
        let app_live = app.clone();
        std::thread::Builder::new()
            .name("live-transcribe".into())
            .spawn(move || live_loop(app_live))
            .expect("spawn live loop");
    }

    // Chunked transcription (chunking.rs): transcribe finished stretches of
    // speech while the user is still talking, so the stop path only owes
    // the tail. Parakeet only — its cost grows with the audio it is handed,
    // while Whisper pays a fixed ~30 s window per pass, which would make
    // extra passes a net loss. In live mode the same thread also previews
    // the audio after the last cut, so one loop owns the engine.
    if let Some(stale) = state.chunks.lock().unwrap().take() {
        stale.abandon();
    }
    if parakeet {
        let progress = std::sync::Arc::new(std::sync::Mutex::new(
            crate::state::ChunkProgress::default(),
        ));
        let stop = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
        let (wake, wake_rx) = mpsc::channel();
        let (app_chunk, progress_chunk, stop_chunk) =
            (app.clone(), progress.clone(), stop.clone());
        if let Ok(thread) = std::thread::Builder::new()
            .name("chunk-transcribe".into())
            .spawn(move || chunk_loop(app_chunk, progress_chunk, stop_chunk, wake_rx, live_mode))
        {
            *state.chunks.lock().unwrap() = Some(crate::state::ChunkSession {
                progress,
                stop,
                wake,
                thread,
            });
        }
    }

    // Pre-warm the enhancement model so a cold Ollama never delays the paste.
    if enhancement.enabled {
        tauri::async_runtime::spawn(async move {
            crate::enhance::warmup(&enhancement).await;
        });
    }

    // Watchdog: ends the dictation at its length cap (SPEC FR-1.4), or
    // once nothing has been said for a long while.
    *generation += 1;
    let g = *generation;
    state
        .recording_generation
        .store(g, std::sync::atomic::Ordering::SeqCst);
    let (tx, app_watch) = (tx.clone(), app.clone());
    let cap = Duration::from_secs(audio::max_record_secs(parakeet));
    std::thread::Builder::new()
        .name("recording-watch".into())
        .spawn(move || watch_recording(app_watch, g, cap, tx))
        .expect("spawn recording watch");

    log::info!("hotkey -> recording started in {:?}", t0.elapsed());
    true
}

/// Watch one dictation until it ends: send `AutoStop` at the length cap, or
/// when it has gone silent (chunking::SilenceWatch). Exits by itself once
/// the dictation is over, however it ended.
fn watch_recording(app: AppHandle, generation: u64, cap: Duration, tx: mpsc::Sender<Msg>) {
    let started = Instant::now();
    let mut watch = crate::chunking::SilenceWatch::default();
    loop {
        std::thread::sleep(WATCH_POLL);
        let state = app.state::<AppState>();
        if state
            .recording_generation
            .load(std::sync::atomic::Ordering::SeqCst)
            != generation
        {
            return; // a later dictation is recording
        }
        // Only the audio since the last look is copied.
        let Some(fresh) = state.recorder.snapshot_from_16k(watch.len()) else {
            return; // stopped or cancelled
        };
        watch.push(&fresh);
        let trim_to = watch.silent_tail();
        if trim_to.is_some() || started.elapsed() >= cap {
            let _ = tx.send(Msg::AutoStop { generation, trim_to });
            return;
        }
    }
}

/// Periodic live passes while recording (SPEC3 FR-L2). Degrades gracefully:
/// engine failure ends the loop (waveform-only recording continues), slow
/// passes stretch the interval via the perf guard.
fn live_loop(app: AppHandle) {
    let mut interval = crate::live::LiveInterval::default();
    loop {
        std::thread::sleep(interval.current());
        let state = app.state::<AppState>();
        if !state.recorder.is_recording() {
            return;
        }
        let Some(samples) = state.recorder.snapshot_16k() else {
            return; // stopped between the check and the snapshot
        };
        // Sub-second audio produces engine noise; wait for the next tick.
        if samples.len() < crate::audio::TARGET_RATE as usize {
            continue;
        }
        // SPEC14 FR-A2: the user already released the hotkey — starting a
        // whole-buffer pass now would make the authoritative stop transcription
        // queue behind it on the engine mutex.
        if state.stop_pending.load(std::sync::atomic::Ordering::SeqCst) {
            return;
        }
        let t0 = Instant::now();
        match state.transcribe(&app, &samples) {
            Ok(text) => {
                // The user may have stopped while the pass ran; a late emit
                // would flash stale text over the transcribing state.
                if state.recorder.is_recording() {
                    overlay::emit_stream_text(&app, &text);
                }
            }
            Err(e) => {
                log::warn!("live pass failed; continuing waveform-only: {e}");
                return;
            }
        }
        interval.on_pass(t0.elapsed());
    }
}

/// Transcribe finished stretches of speech during recording (chunking.rs).
/// Degrades gracefully: any failure just ends the loop, and the stop path
/// transcribes whatever was not committed — at worst the whole recording,
/// exactly as before chunking existed.
fn chunk_loop(
    app: AppHandle,
    progress: std::sync::Arc<std::sync::Mutex<crate::state::ChunkProgress>>,
    stop: std::sync::Arc<std::sync::atomic::AtomicBool>,
    wake: mpsc::Receiver<()>,
    mut live: bool,
) {
    use std::sync::atomic::Ordering;
    // Live mode: when the next preview of the uncommitted audio is due, and
    // how much audio the last one covered (no new audio, no new preview).
    let mut preview_due = Instant::now();
    let mut level_start = 0;
    let mut levels = Vec::new();
    let mut previewed_to = 0usize;
    let mut filter = crate::chunking::PreviewFilter::default();
    let poll = if live { crate::live::PREVIEW_POLL } else { CHUNK_POLL };
    loop {
        // Wait out the poll interval — but a stop wakes us at once, so the
        // stop path never waits on this sleep.
        match wake.recv_timeout(poll) {
            Err(mpsc::RecvTimeoutError::Timeout) => {}
            _ => return, // stopped, or the session is gone
        }
        if stop.load(Ordering::SeqCst) {
            return;
        }
        let state = app.state::<AppState>();
        // The engine also gets the chunk before the last cut, so chunk edges
        // are punctuated in context.
        let (committed, start) = {
            let progress = progress.lock().unwrap();
            (progress.committed, progress.pass_start)
        };
        if level_start != start {
            levels.clear();
            level_start = start;
        }
        let measured = levels.len() * crate::chunking::FRAME;
        let Some(fresh) = state.recorder.snapshot_from_16k(start + measured) else {
            return; // recording ended
        };
        let window_len = measured + fresh.len();
        levels.extend(crate::chunking::frame_rms(&fresh));
        let Some(chunk) = crate::chunking::next_chunk_levels(&levels, window_len, committed - start) else {
            // Nothing to commit yet. In live mode, show a tentative reading
            // of the audio since the last cut: a pass over that window only,
            // so its cost follows the length of the current phrase, not of
            // the whole recording.
            let end = start + window_len;
            // With live previews off, read the uncommitted audio once per
            // pause instead: if the user stops without saying more, the
            // stop path already has its tail (chunking::reading_covers).
            let due = if live {
                Instant::now() >= preview_due && end > previewed_to
            } else {
                window_len > crate::chunking::PAUSE_SAMPLES
                    && crate::chunking::quiet_levels(&levels, window_len - crate::chunking::PAUSE_SAMPLES)
                    && !progress.lock().unwrap().reading.as_ref().is_some_and(|r| {
                        r.committed == committed
                            && crate::chunking::quiet_levels(&levels, r.end.saturating_sub(start))
                    })
            };
            if due
                && window_len >= crate::chunking::PREVIEW_MIN_SAMPLES
                && !stop.load(Ordering::SeqCst)
            {
                let t0 = Instant::now();
                let Some(buf) = state.recorder.snapshot_from_16k(start) else { return };
                let Some(window) = buf.get(..window_len) else { return };
                match state.transcribe_words(&app, window) {
                    Ok(words) => {
                        let words = crate::chunking::to_absolute(words, start);
                        // Kept even if a stop arrived during the pass: the
                        // stop path waited for it and may be able to use it.
                        progress.lock().unwrap().reading =
                            Some(crate::chunking::TailReading {
                                committed,
                                end,
                                words: words.clone(),
                            });
                        if !live {
                            continue;
                        }
                        let (preview, final_words) = {
                            let progress = progress.lock().unwrap();
                            (
                                crate::chunking::preview_text(
                                    &progress.words,
                                    words,
                                    committed as f32 / 16_000.0,
                                ),
                                crate::chunking::final_word_count(&progress.words, committed),
                            )
                        };
                        // Only what two previews agree on reaches the screen.
                        let text = filter.confirmed(&preview, final_words);
                        // A stop during the pass owns the overlay now.
                        if !stop.load(Ordering::SeqCst) && state.recorder.is_recording() {
                            overlay::emit_stream_text(&app, &text);
                        }
                    }
                    Err(e) => {
                        log::warn!("live preview failed; continuing waveform-only: {e}");
                        live = false;
                    }
                }
                previewed_to = end;
                preview_due = Instant::now() + crate::live::preview_gap(t0.elapsed());
            }
            continue;
        };
        // The user may have stopped while we were looking: the stop path
        // owns the engine now, don't queue a pass ahead of it.
        if stop.load(Ordering::SeqCst) {
            return;
        }
        let Some(buf) = state.recorder.snapshot_from_16k(start) else { return };
        let Some(window) = buf.get(..chunk.keep_to) else { return };
        match state.transcribe_words(&app, window) {
            Ok(words) => {
                let mut progress = progress.lock().unwrap();
                crate::chunking::stitch(
                    &mut progress.words,
                    crate::chunking::to_absolute(words, start),
                    committed as f32 / 16_000.0,
                );
                progress.committed = start + chunk.keep_to;
                progress.pass_start = crate::chunking::pass_start(committed, progress.committed);
                progress.chunks += 1;
                progress.reading = None; // it was read before this cut
                // Preview again on the next tick: the text on screen was
                // read before this cut existed.
                preview_due = Instant::now();
                previewed_to = 0;
            }
            Err(e) => {
                log::warn!("chunk pass failed; the stop path will transcribe the rest: {e}");
                return;
            }
        }
    }
}

/// Stop, transcribe, and deliver — or hand off to the focus-guard prompt.
/// Returns the pipeline's next stage (Idle, or AwaitFocusConfirm when the
/// prompt is showing).
///
/// `trim_to`: the dictation stopped by itself on a long silence, and the
/// recording's sound ends at this sample — the silence after it is dropped
/// rather than transcribed or kept for Retry.
fn finish_recording(
    app: &AppHandle,
    generation: u64,
    tx: &mpsc::Sender<Msg>,
    trim_to: Option<usize>,
) -> Stage {
    let t0 = Instant::now();
    let state = app.state::<AppState>();
    // FIRST: tell any in-flight live loop the stop path owns the engine now
    // (SPEC14 FR-A2) — before the recorder stops, so a pass that was about to
    // start skips instead of queueing a whole-buffer transcription ahead of us.
    state
        .stop_pending
        .store(true, std::sync::atomic::Ordering::SeqCst);
    // Same for the chunker: no new pass from here on. Taken now so every
    // early return below drops it (the thread exits by itself).
    let chunk_session = state.chunks.lock().unwrap().take();
    if let Some(session) = &chunk_session {
        session.signal_stop();
    }
    state.hotkeys_set_cancel(false);
    overlay::show_state(app, overlay::state::TRANSCRIBING);
    tray::set_state(app, tray::TrayState::Processing);

    let done = |app: &AppHandle| {
        tray::set_state(app, tray::TrayState::Idle);
        // Return-to-idle: persist any RTF observations from this dictation
        // (SPEC14 FR-D5 — one write per dictation, not one per live pass).
        app.state::<AppState>().flush_rtf();
    };

    let t_stop = Instant::now();
    let samples = match state.recorder.stop() {
        Ok(mut s) => {
            if let Some(trim_to) = trim_to {
                // Never below the recorder's own floor for a short recording.
                s.truncate(trim_to.max(audio::MIN_SAMPLES));
            }
            s
        }
        Err(e) => {
            log::error!("stopping recorder: {e}");
            overlay::hide(app);
            done(app);
            return Stage::Idle;
        }
    };
    if samples.is_empty() {
        overlay::show_state(app, overlay::state::NOTHING_HEARD);
        done(app);
        return Stage::Idle;
    }

    // Retain audio for Retry (FR-5) unless history is disabled. The write
    // happens on a background thread (SPEC14 FR-D3) so STT starts
    // immediately; Retry joins the handle before reading — never a partial
    // file. 16-bit PCM halves the file; read_wav_16k_mono handles Int.
    let keep_history = state.settings.read().unwrap().keep_history;
    let samples = std::sync::Arc::new(samples);
    if keep_history {
        state.await_wav_write();
        let path = crate::history::last_audio_path(&state.data_dir);
        let wav_samples = std::sync::Arc::clone(&samples);
        if let Ok(handle) = std::thread::Builder::new()
            .name("retain-wav".into())
            .spawn(move || {
                if let Err(e) = audio::write_wav_16k_mono_pcm16(&path, &wav_samples) {
                    log::warn!("could not retain last recording: {e}");
                }
            })
        {
            state.spawn_wav_write(handle);
        }
    }

    // SPEC13 FR-P3/FR-P4: estimated progress ticks while the blocking STT
    // call runs. The ticker thread only reads the stop flag — the pipeline
    // thread never blocks on it — and the flag is cleared on EVERY exit
    // below before the overlay changes state or hides.
    // What the chunker already transcribed while the user was talking; this
    // waits out a chunk pass still in flight (that audio has to be
    // transcribed either way). Only the tail after it is left to do.
    let recorder_time = t_stop.elapsed();
    let t_wait = Instant::now();
    let chunked = chunk_session
        .map(crate::state::ChunkSession::finish)
        .unwrap_or_default();
    let wait_time = t_wait.elapsed();
    let committed = chunked.committed.min(samples.len());
    let audio_secs = (samples.len() - committed) as f32 / 16_000.0;
    log::info!(
        "stop: {} chunk(s) covering {:.1}s already transcribed, {:.1}s left",
        chunked.chunks,
        committed as f32 / 16_000.0,
        audio_secs
    );
    let expected = state.expected_stt_secs(audio_secs);
    let ticking = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(true));
    {
        let ticking = std::sync::Arc::clone(&ticking);
        let app = app.clone();
        std::thread::spawn(move || {
            let started = Instant::now();
            while ticking.load(std::sync::atomic::Ordering::Relaxed) {
                overlay::emit_progress(
                    &app,
                    crate::progress::fraction(started.elapsed().as_secs_f32(), expected),
                );
                std::thread::sleep(Duration::from_millis(100));
            }
        });
    }
    let t_tail = Instant::now();
    let raw = transcribe_tail(app, &samples, chunked);
    let tail_time = t_tail.elapsed();
    let t_clean = Instant::now();
    let result = raw.and_then(|raw| clean_and_enhance(app, &raw));
    // Where the wait between the stop hotkey and the paste goes.
    log::info!(
        "stop: recorder {recorder_time:?}, pass in flight {wait_time:?}, tail {tail_time:?}, \
         cleanup {:?}",
        t_clean.elapsed()
    );
    ticking.store(false, std::sync::atomic::Ordering::Relaxed);

    match result {
        Ok(text) if text.is_empty() => {
            overlay::show_state(app, overlay::state::NOTHING_HEARD);
        }
        Ok(text) => {
            // Completion alone shows full (SPEC13 FR-P4) — before any
            // delivery/focus-guard decision.
            overlay::emit_progress(app, 1.0);
            // SPEC7 FR-G4: the transcript reaches history and
            // last-transcription BEFORE any delivery decision — no guard
            // outcome can lose text.
            record_transcription(app, &text);

            // The focus-guard check (SPEC7 FR-G2) runs here — after STT,
            // cleanup AND enhancement, immediately before delivery: exactly
            // the window in which the user wanders off to another app.
            let started = state.dictation_start_app.lock().unwrap().take();
            let (guard_enabled, method) = {
                let settings = state.settings.read().unwrap();
                (settings.focus_guard, settings.output_method)
            };
            // Without Accessibility the delivery degrades to clipboard-only
            // anyway — nothing to guard.
            let effective_method = if method == OutputMethod::Paste
                && !state.paster.lock().unwrap().can_paste()
            {
                OutputMethod::ClipboardOnly
            } else {
                method
            };
            let current = crate::focus::frontmost_app(app);
            match crate::focus::decide(
                guard_enabled,
                effective_method,
                started.as_ref(),
                current.as_ref(),
            ) {
                crate::focus::GuardDecision::Deliver => {
                    let t_deliver = Instant::now();
                    deliver_text(app, &text, false);
                    overlay::hide(app);
                    log::info!(
                        "stop -> delivered in {:?} (delivery {:?})",
                        t0.elapsed(),
                        t_deliver.elapsed()
                    );
                }
                crate::focus::GuardDecision::Ask => {
                    // decide() only Asks when both reads were Some.
                    let from = started.map(|a| a.display_name().to_string()).unwrap_or_default();
                    let to = current.map(|a| a.display_name().to_string()).unwrap_or_default();
                    *state.pending_paste.lock().unwrap() = Some(text);
                    state.hotkeys_set_cancel(true); // Esc dismisses the prompt
                    overlay::show_focus_prompt(app, &from, &to);
                    // Unanswered prompts fall back to the clipboard (FR-G4).
                    let tx = tx.clone();
                    std::thread::spawn(move || {
                        std::thread::sleep(Duration::from_secs(FOCUS_PROMPT_TIMEOUT_SECS));
                        let _ = tx.send(Msg::FocusTimeout { generation });
                    });
                    log::info!("stop -> focus prompt in {:?} ({from} -> {to})", t0.elapsed());
                    done(app);
                    return Stage::AwaitFocusConfirm;
                }
            }
        }
        Err(e) => {
            log::error!("transcription failed: {e}");
            let _ = app.emit("pipeline-error", format!("Transcription failed: {e}"));
            overlay::hide(app);
        }
    }
    done(app);
    Stage::Idle
}

/// Resolve a pending focus-guard prompt (SPEC7 FR-G3/FR-G4). The pending
/// paste re-checks nothing — the user just confirmed the target (FR-G5).
fn resolve_focus(app: &AppHandle, action: FocusAction) {
    let state = app.state::<AppState>();
    state.hotkeys_set_cancel(false);
    let text = state.pending_paste.lock().unwrap().take();
    if let Some(text) = text {
        match action {
            FocusAction::Paste => deliver_text(app, &text, false),
            FocusAction::Copy => {
                let _ = crate::paste::copy_to_clipboard(&text);
                crate::sounds::play(app, crate::sounds::Cue::Delivered);
            }
            FocusAction::CopyAndNotify => {
                let _ = crate::paste::copy_to_clipboard(&text);
                crate::sounds::play(app, crate::sounds::Cue::Delivered);
                notify(
                    app,
                    "Focus changed",
                    "The transcription was copied to the clipboard instead.",
                );
            }
            FocusAction::Dismiss => {}
        }
    }
    overlay::hide(app);
    tray::set_state(app, tray::TrayState::Idle);
}

/// Raw transcript of a finished recording, given what the chunker already
/// transcribed: only the audio after its last cut goes through the engine.
/// With no chunks this is the plain whole-recording pass.
fn transcribe_tail(
    app: &AppHandle,
    samples: &[f32],
    chunked: crate::state::ChunkProgress,
) -> anyhow::Result<String> {
    let state = app.state::<AppState>();
    let committed = chunked.committed.min(samples.len());
    // A reading taken while recording already is the tail if nothing was
    // said after it: no pass at all is left to run.
    let reading = chunked
        .reading
        .filter(|r| crate::chunking::reading_covers(samples, committed, r));
    if let Some(reading) = &reading {
        log::info!(
            "stop: reusing the reading taken {:.2}s before the end; no pass needed",
            (samples.len() - reading.end) as f32 / 16_000.0
        );
    }
    if committed == 0 {
        return match reading {
            Some(reading) => Ok(crate::chunking::words_text(&reading.words)),
            None => state.transcribe(app, samples),
        };
    }
    let mut transcript = chunked.words;
    if let Some(reading) = reading {
        crate::chunking::stitch(&mut transcript, reading.words, committed as f32 / 16_000.0);
    } else if committed < samples.len() {
        // Like every chunk, the tail goes to the engine with the chunk before
        // it as context, and is stitched onto what came before.
        let start = chunked.pass_start.min(committed);
        // Tiny buffers make STT engines misbehave — same floor the recorder
        // applies to a whole short recording.
        let mut padded;
        let window = &samples[start..];
        let window = if window.len() < audio::MIN_SAMPLES {
            padded = window.to_vec();
            padded.resize(audio::MIN_SAMPLES, 0.0);
            &padded[..]
        } else {
            window
        };
        match state.transcribe_words(app, window) {
            Ok(words) => crate::chunking::stitch(
                &mut transcript,
                crate::chunking::to_absolute(words, start),
                committed as f32 / 16_000.0,
            ),
            // e.g. the active model was switched mid-recording to an engine
            // without word timing: never lose the dictation over it — fall
            // back to the whole-recording pass.
            Err(e) => {
                log::warn!("chunked tail failed ({e}); transcribing the whole recording");
                return state.transcribe(app, samples);
            }
        }
    }
    Ok(crate::chunking::words_text(&transcript))
}

/// STT + deterministic cleanup + optional enhancement (SPEC §4).
fn transcribe_and_clean(app: &AppHandle, samples: &[f32]) -> anyhow::Result<String> {
    let state = app.state::<AppState>();
    // RTF observation happens inside state.transcribe (raw engine time
    // only) — cleanup and enhancement below never pollute the estimate.
    let raw = state.transcribe(app, samples)?;
    clean_and_enhance(app, &raw)
}

/// Deterministic cleanup + optional enhancement over a raw transcript.
fn clean_and_enhance(app: &AppHandle, raw: &str) -> anyhow::Result<String> {
    let state = app.state::<AppState>();
    let (clean_opts, enhancement) = {
        let settings = state.settings.read().unwrap();
        (settings.clean_options(), settings.enhancement.clone())
    };
    let filtered = crate::cleanup::clean(raw, &clean_opts);
    if filtered.is_empty() || !enhancement.enabled {
        return Ok(filtered);
    }
    match tauri::async_runtime::block_on(crate::enhance::enhance(&filtered, &enhancement)) {
        Ok(enhanced) => Ok(enhanced),
        Err(e) => {
            log::warn!("enhancement skipped: {e}");
            let _ = app.emit("enhancement-skipped", e.to_string());
            Ok(filtered)
        }
    }
}

/// History + last transcription (FR-5) — the in-memory record runs before any
/// delivery decision so every focus-guard outcome keeps the text (SPEC7
/// FR-G4). Persistence and UI refreshes (history.json write, history-changed
/// emit, tray menu rebuild) are deferred to a background thread (SPEC14
/// FR-D4) — they were pure overhead between STT completing and the paste.
fn record_transcription(app: &AppHandle, text: &str) {
    let state = app.state::<AppState>();
    *state.last_transcription.lock().unwrap() = Some(text.to_string());
    let (keep_history, model_id) = {
        let settings = state.settings.read().unwrap();
        (settings.keep_history, settings.active_model.clone())
    };
    if keep_history {
        let mut history = state.history.lock().unwrap();
        history.push(HistoryEntry {
            text: text.to_string(),
            timestamp: chrono::Utc::now(),
            model_id: model_id.unwrap_or_default(),
        });
    }
    let app_bg = app.clone();
    std::thread::Builder::new()
        .name("record-persist".into())
        .spawn(move || {
            let state = app_bg.state::<AppState>();
            if keep_history {
                // The push above happened under this same lock before the
                // spawn — the save always sees it.
                let history = state.history.lock().unwrap();
                let _ = history.save(&state.history_path());
            }
            let _ = app_bg.emit("history-changed", ());
            tray::refresh_menu(&app_bg, tray::TrayState::Idle);
        })
        .ok();
}

/// Paste (or copy) the final text on the main thread.
fn deliver_text(app: &AppHandle, text: &str, copy_only: bool) {
    let state = app.state::<AppState>();
    let output_method = if copy_only {
        OutputMethod::ClipboardOnly
    } else {
        state.settings.read().unwrap().output_method
    };

    // Never send the paste keystroke while the dictation hotkey is still
    // down (toggle mode: the stop press outlives a fast transcription) — see
    // `hotkey::wait_for_main_release`. Waited here, off the main thread.
    if output_method == OutputMethod::Paste
        && !crate::hotkey::wait_for_main_release(HOTKEY_RELEASE_WAIT)
    {
        log::warn!("dictation hotkey still held; pasting anyway");
    }

    // Take the dictation binding out of the keyboard hook while the paste
    // keystroke is sent, so it can neither swallow the synthesized modifier
    // nor fire on it (see `HotkeyService::set_main_suspended`).
    let suspend_hotkey = output_method == OutputMethod::Paste;
    if suspend_hotkey {
        if let Some(service) = state.hotkeys.lock().unwrap().as_ref() {
            service.set_main_suspended(true);
        }
    }

    // Paste must happen on the main thread on macOS.
    let (done_tx, done_rx) = mpsc::channel::<bool>();
    {
        let app2 = app.clone();
        let text2 = text.to_string();
        let _ = app.run_on_main_thread(move || {
            let state = app2.state::<AppState>();
            let mut paster = state.paster.lock().unwrap();
            if output_method == OutputMethod::Paste && !paster.can_paste() {
                paster.reinit();
            }
            let pasted = match paster.deliver(&text2, output_method) {
                Ok(pasted) => pasted,
                Err(e) => {
                    log::error!("delivering text: {e}");
                    false
                }
            };
            if output_method == OutputMethod::Paste && !pasted {
                // Degraded to clipboard-only (FR-3.3): tell the user why.
                let _ = app2.emit(
                    "paste-degraded",
                    "Pasting needs the Accessibility permission — the text was copied to the clipboard instead.",
                );
                notify(
                    &app2,
                    "Copied to clipboard",
                    "Grant Accessibility in System Settings to let Yat Yat paste directly.",
                );
            }
            let _ = done_tx.send(pasted);
        });
    }
    let _ = done_rx.recv_timeout(Duration::from_secs(10));
    // Delivered cue (SPEC7 FR-C2): after deliver returns, both output methods.
    crate::sounds::play(app, crate::sounds::Cue::Delivered);
    if suspend_hotkey {
        // Let the hook finish reporting the synthesized keys before the
        // binding can match again.
        std::thread::sleep(PASTE_KEYS_SETTLE);
        if let Some(service) = state.hotkeys.lock().unwrap().as_ref() {
            service.set_main_suspended(false);
        }
    }
}

/// Retry Last Transcription (FR-4.3): re-run STT + cleanup on the retained
/// audio, replace the stored last transcription, copy to clipboard, notify.
fn retry_last(app: &AppHandle) {
    let state = app.state::<AppState>();
    if !state.active_model_ready() {
        overlay::show_state(app, overlay::state::NO_MODEL);
        return;
    }
    // Never read a partially written file: the retained WAV is written on a
    // background thread since SPEC14 FR-D3 — join it first.
    state.await_wav_write();
    let path = crate::history::last_audio_path(&state.data_dir);
    if !state.settings.read().unwrap().keep_history || !path.exists() {
        notify(app, "Nothing to retry", "No previous recording is available.");
        return;
    }
    tray::set_state(app, tray::TrayState::Processing);
    let result = (|| -> anyhow::Result<String> {
        let samples = crate::stt::read_wav_16k_mono(&path)?;
        transcribe_and_clean(app, &samples)
    })();
    match result {
        Ok(text) if !text.is_empty() => {
            let settings = state.settings.read().unwrap();
            if settings.keep_history {
                let mut history = state.history.lock().unwrap();
                let model_id = settings.active_model.clone().unwrap_or_default();
                history.replace_latest(HistoryEntry {
                    text: text.clone(),
                    timestamp: chrono::Utc::now(),
                    model_id,
                });
                let _ = history.save(&state.history_path());
            }
            drop(settings);
            *state.last_transcription.lock().unwrap() = Some(text.clone());
            let _ = crate::paste::copy_to_clipboard(&text);
            let _ = app.emit("history-changed", ());
            notify(app, "Retry complete", "The new transcription was copied to the clipboard.");
        }
        Ok(_) => notify(app, "Retry produced nothing", "The recording contained no speech."),
        Err(e) => {
            log::error!("retry failed: {e}");
            notify(app, "Retry failed", &e.to_string());
        }
    }
    tray::set_state(app, tray::TrayState::Idle);
}

fn notify(app: &AppHandle, title: &str, body: &str) {
    use tauri_plugin_notification::NotificationExt;
    let _ = app.notification().builder().title(title).body(body).show();
}

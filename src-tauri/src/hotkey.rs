//! Global hotkey service (SPEC FR-1): bare-modifier bindings via handy-keys.
//! The HotkeyManager is !Sync, so it lives on a dedicated thread; commands
//! arrive over a channel (pattern adapted from Handy, MIT).
//!
//! Two logical bindings exist: "main" (the dictation hotkey, always registered
//! once capture is initialized) and "cancel" (Escape, registered only while
//! recording so it isn't globally swallowed when idle).

use anyhow::{anyhow, Result};
use handy_keys::{Hotkey, HotkeyId, HotkeyManager, HotkeyState};
#[cfg(not(target_os = "windows"))]
use handy_keys::KeyboardListener;
use serde::Serialize;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc};
#[cfg(not(target_os = "windows"))]
use std::sync::Mutex;
#[cfg(not(target_os = "windows"))]
use std::thread::JoinHandle;
use tauri::AppHandle;
#[cfg(not(target_os = "windows"))]
use tauri::Emitter;

pub enum Command {
    SetMainBinding {
        binding: String,
        reply: mpsc::Sender<Result<()>>,
    },
    SetCancelRegistered(bool),
    SetMainSuspended {
        suspended: bool,
        reply: mpsc::Sender<()>,
    },
    #[cfg(target_os = "windows")]
    SetCaptureMode {
        capturing: bool,
        reply: mpsc::Sender<Result<()>>,
    },
    Shutdown,
}

pub struct HotkeyService {
    tx: mpsc::Sender<Command>,
    #[cfg(not(target_os = "windows"))]
    capture_active: Arc<AtomicBool>,
    #[cfg(not(target_os = "windows"))]
    capture_thread: Mutex<Option<JoinHandle<()>>>,
}

#[derive(Clone, Serialize)]
pub struct CaptureEvent {
    pub hotkey_string: String,
    pub is_key_down: bool,
}

/// True while the main dictation hotkey is physically held, as reported by
/// the hotkey manager. Written only by the manager thread.
static MAIN_HELD: AtomicBool = AtomicBool::new(false);

/// Block until the main hotkey is released, or `timeout` passes. Returns
/// true if it was released.
///
/// The paste keystroke must not be sent while the hotkey is down: the
/// keyboard hook swallows every modifier change that still matches a
/// registered binding, and it cannot tell synthesized keys from real ones.
/// With the default "ctrl_right" in toggle mode, a fast model finishes while
/// the stop press is still held, the synthesized Ctrl is swallowed, and the
/// V arrives alone — the target gets a literal "v" instead of the paste.
pub fn wait_for_main_release(timeout: std::time::Duration) -> bool {
    let deadline = std::time::Instant::now() + timeout;
    while MAIN_HELD.load(Ordering::SeqCst) {
        if std::time::Instant::now() >= deadline {
            return false;
        }
        std::thread::sleep(std::time::Duration::from_millis(5));
    }
    true
}

/// Validate a binding string without registering it.
pub fn validate_binding(binding: &str) -> Result<()> {
    binding
        .parse::<Hotkey>()
        .map(|_| ())
        .map_err(|e| anyhow!("invalid hotkey '{binding}': {e}"))
}

impl HotkeyService {
    /// Start the manager thread and register the main binding. Fails if the
    /// event tap can't start (macOS: Accessibility not granted).
    pub fn start(app: AppHandle, main_binding: String) -> Result<Self> {
        let (tx, rx) = mpsc::channel::<Command>();
        let (init_tx, init_rx) = mpsc::channel::<Result<()>>();
        let capture_active = Arc::new(AtomicBool::new(false));
        let manager_capture_active = Arc::clone(&capture_active);
        std::thread::Builder::new()
            .name("hotkey-manager".into())
            .spawn(move || manager_thread(app, main_binding, rx, init_tx, manager_capture_active))
            .expect("spawn hotkey thread");
        init_rx
            .recv()
            .map_err(|_| anyhow!("hotkey thread died during init"))??;
        Ok(Self {
            tx,
            #[cfg(not(target_os = "windows"))]
            capture_active,
            #[cfg(not(target_os = "windows"))]
            capture_thread: Mutex::new(None),
        })
    }

    pub fn set_main_binding(&self, binding: String) -> Result<()> {
        validate_binding(&binding)?;
        let (reply, rx) = mpsc::channel();
        self.tx
            .send(Command::SetMainBinding { binding, reply })
            .map_err(|_| anyhow!("hotkey thread gone"))?;
        rx.recv().map_err(|_| anyhow!("hotkey thread gone"))?
    }

    pub fn set_cancel_registered(&self, registered: bool) {
        let _ = self.tx.send(Command::SetCancelRegistered(registered));
    }

    /// Unregister (`true`) or restore (`false`) the main binding around the
    /// synthesized paste keystroke. While registered, a modifier-only binding
    /// that the paste modifier satisfies ("ctrl", "ctrl_left" on Windows)
    /// would swallow the synthesized Ctrl — the target gets a bare "v" — and
    /// fire as if the user had pressed the hotkey. Returns once the manager
    /// thread has applied the change.
    pub fn set_main_suspended(&self, suspended: bool) {
        let (reply, rx) = mpsc::channel();
        if self
            .tx
            .send(Command::SetMainSuspended { suspended, reply })
            .is_ok()
        {
            let _ = rx.recv_timeout(std::time::Duration::from_millis(500));
        }
    }

    /// Capture the next key combo for the settings recorder UI. Events are
    /// emitted to the frontend as "hotkey-capture-event"; capture stops when
    /// `stop_capture` is called or the window closes.
    pub fn start_capture(&self, app: AppHandle) -> Result<()> {
        #[cfg(target_os = "windows")]
        {
            let _ = app;
            self.set_capture_mode(true)
        }
        #[cfg(not(target_os = "windows"))]
        self.start_native_capture(app)
    }

    #[cfg(not(target_os = "windows"))]
    fn start_native_capture(&self, app: AppHandle) -> Result<()> {
        let mut thread = self.capture_thread.lock().unwrap();
        if thread.is_some() {
            return Ok(());
        }
        let listener = KeyboardListener::new()
            .map_err(|error| anyhow!("Could not start the hotkey recorder: {error}"))?;
        let active = self.capture_active.clone();
        active.store(true, Ordering::SeqCst);
        let spawned = std::thread::Builder::new()
            .name("hotkey-capture".into())
            .spawn(move || {
                while active.load(Ordering::SeqCst) {
                    if let Some(event) = listener.try_recv() {
                        let hotkey_string = event
                            .as_hotkey()
                            .map(|h| h.to_handy_string())
                            .unwrap_or_default();
                        let _ = app.emit(
                            "hotkey-capture-event",
                            CaptureEvent {
                                hotkey_string,
                                is_key_down: event.is_key_down,
                            },
                        );
                    } else {
                        std::thread::sleep(std::time::Duration::from_millis(10));
                    }
                }
            });
        match spawned {
            Ok(handle) => {
                *thread = Some(handle);
                Ok(())
            }
            Err(error) => {
                self.capture_active.store(false, Ordering::SeqCst);
                Err(error.into())
            }
        }
    }

    pub fn stop_capture(&self) -> Result<()> {
        #[cfg(target_os = "windows")]
        {
            self.set_capture_mode(false)
        }
        #[cfg(not(target_os = "windows"))]
        {
            self.capture_active.store(false, Ordering::SeqCst);
            let mut thread = self.capture_thread.lock().unwrap();
            if let Some(handle) = thread.take() {
                let _ = handle.join();
            }
            Ok(())
        }
    }

    #[cfg(target_os = "windows")]
    fn set_capture_mode(&self, capturing: bool) -> Result<()> {
        let (reply, rx) = mpsc::channel();
        self.tx
            .send(Command::SetCaptureMode { capturing, reply })
            .map_err(|_| anyhow!("hotkey thread gone"))?;
        rx.recv().map_err(|_| anyhow!("hotkey thread gone"))?
    }
}

impl Drop for HotkeyService {
    fn drop(&mut self) {
        #[cfg(not(target_os = "windows"))]
        let _ = self.stop_capture();
        let _ = self.tx.send(Command::Shutdown);
    }
}

fn manager_thread(
    app: AppHandle,
    main_binding: String,
    rx: mpsc::Receiver<Command>,
    init_tx: mpsc::Sender<Result<()>>,
    capture_active: Arc<AtomicBool>,
) {
    let mut main_binding = main_binding;
    // The main binding is unregistered for the duration of a paste keystroke.
    let mut suspended = false;
    let mut manager = match HotkeyManager::new_with_blocking() {
        Ok(m) => m,
        Err(e) => {
            let _ = init_tx.send(Err(anyhow!("starting keyboard listener: {e}")));
            return;
        }
    };

    let mut main_id: Option<HotkeyId> = match register(&mut manager, &main_binding) {
        Ok(id) => {
            let _ = init_tx.send(Ok(()));
            Some(id)
        }
        Err(e) => {
            let _ = init_tx.send(Err(e));
            return;
        }
    };
    let mut cancel_id: Option<HotkeyId> = None;

    loop {
        while let Some(event) = manager.try_recv() {
            let pressed = event.state == HotkeyState::Pressed;
            if Some(event.id) == main_id {
                MAIN_HELD.store(pressed, Ordering::SeqCst);
            }
            if capture_active.load(Ordering::SeqCst) {
                continue;
            }
            if Some(event.id) == main_id {
                let state = app.state::<crate::state::AppState>();
                state.pipeline.hotkey(pressed);
            } else if Some(event.id) == cancel_id && pressed {
                let state = app.state::<crate::state::AppState>();
                state.pipeline.cancel();
            }
        }
        match rx.recv_timeout(std::time::Duration::from_millis(10)) {
            Ok(Command::SetMainBinding { binding, reply }) => {
                if let Some(id) = main_id.take() {
                    let _ = manager.unregister(id);
                    // No release event will come for an unregistered binding.
                    MAIN_HELD.store(false, Ordering::SeqCst);
                }
                let result = register(&mut manager, &binding);
                match result {
                    Ok(id) => {
                        main_binding = binding;
                        suspended = false;
                        main_id = Some(id);
                        let _ = reply.send(Ok(()));
                    }
                    Err(e) => {
                        let _ = reply.send(Err(e));
                    }
                }
            }
            #[cfg(target_os = "windows")]
            Ok(Command::SetCaptureMode { capturing, reply }) => {
                let result = if capturing {
                    // The recorder owns the binding now; a pending paste
                    // resume must not re-register it underneath.
                    suspended = false;
                    if let Some(id) = main_id {
                        manager.unregister(id).map_err(anyhow::Error::from).map(|()| {
                            MAIN_HELD.store(false, Ordering::SeqCst);
                            main_id = None;
                        })
                    } else {
                        Ok(())
                    }
                } else if main_id.is_none() {
                    register(&mut manager, &main_binding).map(|id| {
                        main_id = Some(id);
                    })
                } else {
                    Ok(())
                };
                let _ = reply.send(result);
            }
            Ok(Command::SetMainSuspended {
                suspended: suspend,
                reply,
            }) => {
                if suspend {
                    if let Some(id) = main_id.take() {
                        let _ = manager.unregister(id);
                        MAIN_HELD.store(false, Ordering::SeqCst);
                        suspended = true;
                    }
                } else if suspended {
                    suspended = false;
                    if main_id.is_none() {
                        match register(&mut manager, &main_binding) {
                            Ok(id) => main_id = Some(id),
                            Err(e) => log::error!("restoring hotkey after paste: {e}"),
                        }
                    }
                }
                let _ = reply.send(());
            }
            Ok(Command::SetCancelRegistered(true)) => {
                if cancel_id.is_none() {
                    cancel_id = register(&mut manager, "escape").ok();
                }
            }
            Ok(Command::SetCancelRegistered(false)) => {
                if let Some(id) = cancel_id.take() {
                    let _ = manager.unregister(id);
                }
            }
            Ok(Command::Shutdown) | Err(mpsc::RecvTimeoutError::Disconnected) => return,
            Err(mpsc::RecvTimeoutError::Timeout) => {}
        }
    }
}

fn register(manager: &mut HotkeyManager, binding: &str) -> Result<HotkeyId> {
    let hotkey: Hotkey = binding
        .parse()
        .map_err(|e| anyhow!("invalid hotkey '{binding}': {e}"))?;
    manager
        .register(hotkey)
        .map_err(|e| anyhow!("registering '{binding}': {e}"))
}

use tauri::Manager;

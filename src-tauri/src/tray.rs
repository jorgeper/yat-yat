//! Menu-bar tray (SPEC FR-4): three icon states and the app menu. The menu is
//! rebuilt on every state/history change (menus are cheap; live mutation isn't).

use crate::state::AppState;
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::{Mutex, OnceLock};
use tauri::menu::{Menu, MenuBuilder, MenuItemBuilder, PredefinedMenuItem, SubmenuBuilder};
use tauri::tray::{TrayIcon, TrayIconBuilder};
use tauri::{AppHandle, Manager};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrayState {
    Idle,
    Recording,
    Processing,
}

// The wiggle (SPEC12 §2) restores whatever state the pipeline last set —
// tracked here because a wiggle can straddle a state change.
static LAST_STATE: AtomicU8 = AtomicU8::new(0);
static WIGGLING: AtomicBool = AtomicBool::new(false);
/// The state the current tray menu was built for (SPEC14 FR-S5): set_state
/// skips the rebuild when the menu's contents wouldn't change. 255 = none.
static MENU_STATE: AtomicU8 = AtomicU8::new(255);

/// State icons decoded once (SPEC14 FR-S5) — set_state ran a disk read + PNG
/// decode on every transition, three times per dictation, on the pipeline
/// thread.
fn state_icon(app: &AppHandle, state: TrayState) -> Option<tauri::image::Image<'static>> {
    static CACHE: OnceLock<Mutex<std::collections::HashMap<u8, tauri::image::Image<'static>>>> =
        OnceLock::new();
    let cache = CACHE.get_or_init(Default::default);
    if let Some(icon) = cache.lock().unwrap().get(&state.to_u8()) {
        return Some(icon.clone());
    }
    let icon = tauri::image::Image::from_path(icon_path(app, state).ok()?).ok()?;
    cache.lock().unwrap().insert(state.to_u8(), icon.clone());
    Some(icon)
}

impl TrayState {
    fn to_u8(self) -> u8 {
        match self {
            TrayState::Idle => 0,
            TrayState::Recording => 1,
            TrayState::Processing => 2,
        }
    }

    fn from_u8(v: u8) -> Self {
        match v {
            1 => TrayState::Recording,
            2 => TrayState::Processing,
            _ => TrayState::Idle,
        }
    }
}

fn icon_path(app: &AppHandle, state: TrayState) -> anyhow::Result<std::path::PathBuf> {
    let name = match state {
        TrayState::Idle => "tray-idle.png",
        TrayState::Recording => "tray-recording.png",
        TrayState::Processing => "tray-processing.png",
    };
    tray_resource(app, name)
}

fn tray_resource(app: &AppHandle, name: &str) -> anyhow::Result<std::path::PathBuf> {
    let prefix = if cfg!(target_os = "windows") { "windows-" } else { "" };
    Ok(app.path().resolve(
        format!("resources/{prefix}{name}"),
        tauri::path::BaseDirectory::Resource,
    )?)
}

/// Human label for the hotkey shown in the menu ("Right ⌘", "⌃ Space", ...).
pub fn hotkey_label(binding: &str) -> String {
    format_hotkey_label(binding, cfg!(target_os = "windows"))
}

fn format_hotkey_label(binding: &str, windows: bool) -> String {
    binding
        .split('+')
        .map(|part| {
            let (side, base) = match part {
                p if p.ends_with("_right") => ("Right ", p.trim_end_matches("_right")),
                p if p.ends_with("_left") => ("Left ", p.trim_end_matches("_left")),
                p => ("", p),
            };
            let symbol = match (base, windows) {
                ("command" | "super" | "meta", true) => "Win",
                ("option" | "alt", true) => "Alt",
                ("ctrl" | "control", true) => "Ctrl",
                ("shift", true) => "Shift",
                ("command" | "super" | "meta", false) => "⌘",
                ("option" | "alt", false) => "⌥",
                ("ctrl" | "control", false) => "⌃",
                ("shift", false) => "⇧",
                ("escape" | "esc", _) => "Esc",
                ("space", _) => "Space",
                (other, _) => return format!("{side}{}", capitalize(other)),
            };
            format!("{side}{symbol}")
        })
        .collect::<Vec<_>>()
        .join(if windows { " + " } else { " " })
}

fn capitalize(s: &str) -> String {
    let mut chars = s.chars();
    match chars.next() {
        Some(c) => c.to_uppercase().collect::<String>() + chars.as_str(),
        None => String::new(),
    }
}

fn build_menu(app: &AppHandle, state: TrayState) -> anyhow::Result<Menu<tauri::Wry>> {
    let app_state = app.state::<AppState>();
    let (hotkey, history_texts, last_text) = {
        let settings = app_state.settings.read().unwrap();
        let history = app_state.history.lock().unwrap();
        (
            settings.hotkey.clone(),
            history
                .list()
                .take(5)
                .map(|e| e.text.clone())
                .collect::<Vec<_>>(),
            app_state.last_transcription.lock().unwrap().clone(),
        )
    };

    let dictate_label = match state {
        TrayState::Idle => format!("Start Dictation ({})", hotkey_label(&hotkey)),
        TrayState::Recording => format!("Stop Dictation ({})", hotkey_label(&hotkey)),
        TrayState::Processing => "Transcribing…".to_string(),
    };
    let dictate = MenuItemBuilder::with_id("dictate", dictate_label)
        .enabled(state != TrayState::Processing)
        .build(app)?;

    let copy_last = MenuItemBuilder::with_id("copy_last", "Copy Last Transcription")
        .enabled(last_text.is_some())
        .build(app)?;
    let retry_last = MenuItemBuilder::with_id("retry_last", "Retry Last Transcription")
        .enabled(state == TrayState::Idle)
        .build(app)?;

    let mut history_menu = SubmenuBuilder::with_id(app, "history", "History");
    if history_texts.is_empty() {
        history_menu = history_menu
            .item(&MenuItemBuilder::with_id("hist_empty", "No transcriptions yet")
                .enabled(false)
                .build(app)?);
    } else {
        for (i, text) in history_texts.iter().enumerate() {
            let label: String = if text.chars().count() > 40 {
                format!("{}…", text.chars().take(40).collect::<String>())
            } else {
                text.clone()
            };
            history_menu = history_menu
                .item(&MenuItemBuilder::with_id(format!("hist:{i}"), label).build(app)?);
        }
    }
    let history_menu = history_menu.build()?;

    let settings_item =
        MenuItemBuilder::with_id("settings", "Settings…").accelerator("CmdOrCtrl+,").build(app)?;
    // SPEC9 FR-U1: the tray is Yat Yat's everyday surface — updates live
    // here too, right after Settings….
    let check_updates =
        MenuItemBuilder::with_id("check_updates", "Check for Updates…").build(app)?;
    let quit = MenuItemBuilder::with_id("quit", "Quit Yat Yat")
        .accelerator("CmdOrCtrl+Q")
        .build(app)?;

    Ok(MenuBuilder::new(app)
        .item(&dictate)
        .separator()
        .item(&copy_last)
        .item(&retry_last)
        .item(&history_menu)
        .separator()
        .item(&settings_item)
        .item(&check_updates)
        .item(&PredefinedMenuItem::separator(app)?)
        .item(&quit)
        .build()?)
}

pub fn create(app: &AppHandle) -> anyhow::Result<()> {
    let icon = state_icon(app, TrayState::Idle)
        .ok_or_else(|| anyhow::anyhow!("loading idle tray icon"))?;
    MENU_STATE.store(TrayState::Idle.to_u8(), Ordering::SeqCst);
    let mut builder = TrayIconBuilder::with_id("yat-yat-tray")
        .icon(icon)
        .icon_as_template(cfg!(target_os = "macos"))
        .tooltip("Yat Yat")
        .show_menu_on_left_click(true)
        .menu(&build_menu(app, TrayState::Idle)?)
        .on_menu_event(|app, event| on_menu_event(app, event.id.as_ref()));
    // Diagnostic probe: a text title makes the status item visible even if the
    // icon fails to render, separating OS-level suppression from icon bugs.
    if std::env::var("YATYAT_TRAY_TITLE").is_ok() {
        builder = builder.title("Yat Yat");
    }
    let tray = builder.build(app)?;
    app.manage(tray);
    Ok(())
}

fn set_template_icon(app: &AppHandle, path: std::path::PathBuf) {
    if let Some(tray) = app.try_state::<TrayIcon>() {
        if let Ok(icon) = tauri::image::Image::from_path(path) {
            let _ = tray.set_icon(Some(icon));
            let _ = tray.set_icon_as_template(cfg!(target_os = "macos"));
        }
    }
}

/// Dance-egg tray wiggle (SPEC12 §2): step through the pre-rotated frames,
/// then restore the icon for whatever state the pipeline last set. Cosmetic
/// only — nothing else about the tray (menu, state) is touched. Re-entrant
/// calls during a wiggle are ignored.
pub fn wiggle(app: &AppHandle) {
    if WIGGLING.swap(true, Ordering::SeqCst) {
        return;
    }
    let app = app.clone();
    let _ = std::thread::Builder::new()
        .name("tray-wiggle".into())
        .spawn(move || {
            for n in 1..=4u8 {
                if let Ok(path) = tray_resource(&app, &format!("tray-wiggle-{n}.png")) {
                    set_template_icon(&app, path);
                }
                std::thread::sleep(std::time::Duration::from_millis(70));
            }
            let current = TrayState::from_u8(LAST_STATE.load(Ordering::SeqCst));
            if let Ok(path) = icon_path(&app, current) {
                set_template_icon(&app, path);
            }
            WIGGLING.store(false, Ordering::SeqCst);
        });
}

pub fn set_state(app: &AppHandle, state: TrayState) {
    LAST_STATE.store(state.to_u8(), Ordering::SeqCst);
    if let Some(tray) = app.try_state::<TrayIcon>() {
        if let Some(icon) = state_icon(app, state) {
            let _ = tray.set_icon(Some(icon));
            // macOS uses template icons. SPEC7 FR-T1 wanted the
            // recording dot in color, but macOS 26 wraps the recording
            // app's status item in the system's orange privacy capsule
            // and substitutes a generic glyph for non-template icons —
            // template alpha keeps OUR mic-with-dot rendering inside it
            // (divergence noted in docs/ARCHITECTURE.md).
            let _ = tray.set_icon_as_template(cfg!(target_os = "macos"));
        }
        // The menu's contents only depend on the state (dictate label /
        // enabled flags) — same state, same menu: skip the AppKit rebuild
        // (SPEC14 FR-S5). History changes go through refresh_menu, which
        // always rebuilds.
        if MENU_STATE.swap(state.to_u8(), Ordering::SeqCst) != state.to_u8() {
            if let Ok(menu) = build_menu(app, state) {
                let _ = tray.set_menu(Some(menu));
            }
        }
    }
}

/// Rebuild the menu without changing the icon (history/settings changed).
pub fn refresh_menu(app: &AppHandle, state: TrayState) {
    if let Some(tray) = app.try_state::<TrayIcon>() {
        if let Ok(menu) = build_menu(app, state) {
            MENU_STATE.store(state.to_u8(), Ordering::SeqCst);
            let _ = tray.set_menu(Some(menu));
        }
    }
}

fn on_menu_event(app: &AppHandle, id: &str) {
    let state = app.state::<AppState>();
    match id {
        "dictate" => state.pipeline.toggle(),
        "copy_last" => {
            let text = state.last_transcription.lock().unwrap().clone();
            if let Some(text) = text {
                let _ = crate::paste::copy_to_clipboard(&text);
            }
        }
        "retry_last" => state.pipeline.retry(),
        "settings" => crate::show_settings_window(app, None),
        "check_updates" => crate::open_update_check(app),
        "quit" => app.exit(0),
        id if id.starts_with("hist:") => {
            if let Ok(index) = id.trim_start_matches("hist:").parse::<usize>() {
                let text = state
                    .history
                    .lock()
                    .unwrap()
                    .list()
                    .nth(index)
                    .map(|e| e.text.clone());
                if let Some(text) = text {
                    let _ = crate::paste::copy_to_clipboard(&text);
                }
            }
        }
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hotkey_labels_render_human_readable() {
        assert_eq!(format_hotkey_label("command_right", false), "Right ⌘");
        assert_eq!(format_hotkey_label("ctrl+space", false), "⌃ Space");
        assert_eq!(format_hotkey_label("option_left+shift+a", false), "Left ⌥ ⇧ A");
        assert_eq!(format_hotkey_label("ctrl_right", true), "Right Ctrl");
        assert_eq!(format_hotkey_label("command+shift+a", true), "Win + Shift + A");
    }
}

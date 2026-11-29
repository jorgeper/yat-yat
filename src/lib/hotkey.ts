// Human-readable labels for handy-keys binding strings (U2).
// Mirrors src-tauri/src/tray.rs::hotkey_label.

const SYMBOLS: Record<string, string> = {
  command: "⌘",
  super: "⌘",
  meta: "⌘",
  option: "⌥",
  alt: "⌥",
  ctrl: "⌃",
  control: "⌃",
  shift: "⇧",
  escape: "Esc",
  esc: "Esc",
  space: "Space",
};

function capitalize(s: string): string {
  return s.length ? s[0].toUpperCase() + s.slice(1) : s;
}

const WINDOWS_KEYS: Record<string, string> = {
  command: "Win", super: "Win", meta: "Win",
  option: "Alt", alt: "Alt", ctrl: "Ctrl", control: "Ctrl", shift: "Shift",
};

const WINDOWS_CAPTURE_CODES: Record<string, string> = {
  ControlLeft: "ctrl_left", ControlRight: "ctrl_right",
  AltLeft: "alt_left", AltRight: "alt_right",
  ShiftLeft: "shift_left", ShiftRight: "shift_right",
  MetaLeft: "super_left", MetaRight: "super_right",
  Space: "space", Enter: "return", Tab: "tab",
  Backspace: "backspace", Delete: "forwarddelete", Insert: "insert",
  Home: "home", End: "end", PageUp: "pageup", PageDown: "pagedown",
  ArrowLeft: "leftarrow", ArrowRight: "rightarrow",
  ArrowUp: "uparrow", ArrowDown: "downarrow",
  Minus: "minus", Equal: "equal", BracketLeft: "leftbracket", BracketRight: "rightbracket",
  Backslash: "backslash", Semicolon: "semicolon", Quote: "quote", Backquote: "grave",
  Comma: "comma", Period: "period", Slash: "slash",
  NumpadEnter: "keypadenter", NumpadDecimal: "keypaddecimal", NumpadMultiply: "keypadmultiply",
  NumpadAdd: "keypadplus", NumpadSubtract: "keypadminus", NumpadDivide: "keypaddivide",
  CapsLock: "capslock", ScrollLock: "scrolllock", NumLock: "numlock",
};

export function windowsCaptureKey({ code, key }: KeyboardEvent): string | undefined {
  if (WINDOWS_CAPTURE_CODES[code]) return WINDOWS_CAPTURE_CODES[code];
  if (/^Numpad[0-9]$/.test(code)) return `keypad${code.slice(-1)}`;
  if (/^[a-z0-9]$/i.test(key)) return key.toLowerCase();
  if (/^Digit[0-9]$/.test(code)) return code.slice(-1);
  if (/^F([1-9]|1[0-9]|2[0-4])$/.test(code)) return code.toLowerCase();
  return undefined;
}

export function formatHotkey(binding: string, platform = "macos"): string {
  if (!binding) return "";
  return binding
    .split("+")
    .map((part) => {
      let side = "";
      let base = part;
      if (part.endsWith("_right")) {
        side = "Right ";
        base = part.slice(0, -"_right".length);
      } else if (part.endsWith("_left")) {
        side = "Left ";
        base = part.slice(0, -"_left".length);
      }
      const symbol =
        (platform === "windows" ? WINDOWS_KEYS[base] : undefined) ?? SYMBOLS[base] ?? capitalize(base);
      return `${side}${symbol}`;
    })
    .join(platform === "windows" ? " + " : " ");
}

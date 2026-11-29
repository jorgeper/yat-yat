// Capture a shortcut, including bare modifiers. Windows uses the focused
// WebView while the global binding is temporarily unregistered.

import { useEffect, useRef, useState } from "react";
import { api, listen } from "../ipc/api";
import type { CaptureEvent, Settings } from "../ipc/types";
import { formatHotkey, windowsCaptureKey } from "../lib/hotkey";
import type { StepId } from "../lib/onboarding";

export default function HotkeySection({
  settings,
  platform,
  save,
  startSetup,
  onContinue,
}: {
  settings: Settings;
  platform: string;
  save: (s: Settings) => Promise<void>;
  startSetup?: (clearDeferrals?: StepId[]) => Promise<void>;
  onContinue?: () => Promise<void>;
}) {
  const [capturing, setCapturing] = useState(false);
  const [preview, setPreview] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const pendingRef = useRef<string>("");
  const capturingRef = useRef(false);
  const latest = useRef({ settings, save });
  latest.current = { settings, save };
  const mounted = useRef(false);

  useEffect(() => {
    mounted.current = true;
    const subscription = platform === "windows" ? null : listen<CaptureEvent>("hotkey-capture-event", (event) => {
      if (!capturingRef.current) return;
      if (event.hotkey_string === "escape") {
        cancel();
      } else if (event.is_key_down && event.hotkey_string) {
        pendingRef.current = event.hotkey_string;
        setPreview(event.hotkey_string);
      } else if (!event.is_key_down && pendingRef.current) {
        // Commit on first release: the combo is the maximum held set.
        void commit(pendingRef.current);
      }
    });
    return () => {
      mounted.current = false;
      if (capturingRef.current) {
        capturingRef.current = false;
        void api.stopHotkeyCapture().catch(console.error);
      }
      void subscription?.then((unlisten) => unlisten());
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [platform]);

  useEffect(() => {
    if (!capturing) return;
    const held = new Map<string, string>();
    const onKeyDown = (event: KeyboardEvent) => {
      if (!capturingRef.current) return;
      if (event.key === "Escape") {
        event.preventDefault();
        void cancel();
      } else if (platform === "windows") {
        event.preventDefault();
        if (event.repeat) return;
        const key = windowsCaptureKey(event);
        if (!key) return;
        held.set(event.code, key);
        const modifiers = [...held.values()].filter((part) => part.endsWith("_left") || part.endsWith("_right"));
        const base = [...held.values()].reverse().find((part) => !modifiers.includes(part));
        pendingRef.current = [...modifiers, ...(base ? [base] : [])].join("+");
        setPreview(pendingRef.current);
      }
    };
    const onKeyUp = (event: KeyboardEvent) => {
      if (platform !== "windows" || !capturingRef.current || !held.has(event.code)) return;
      event.preventDefault();
      void commit(pendingRef.current);
    };
    const onBlur = () => { if (capturingRef.current) void cancel(); };
    window.addEventListener("keydown", onKeyDown, true);
    window.addEventListener("keyup", onKeyUp, true);
    window.addEventListener("blur", onBlur);
    return () => {
      window.removeEventListener("keydown", onKeyDown, true);
      window.removeEventListener("keyup", onKeyUp, true);
      window.removeEventListener("blur", onBlur);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [capturing, platform]);

  const start = async () => {
    setError(null);
    setPreview(null);
    pendingRef.current = "";
    setBusy(true);
    try {
      await api.startHotkeyCapture();
      if (!mounted.current) {
        await api.stopHotkeyCapture();
        return;
      }
      capturingRef.current = true;
      setCapturing(true);
    } catch (e) {
      setError(String(e));
    } finally {
      setBusy(false);
    }
  };

  const finishCapture = () => {
    capturingRef.current = false;
    setCapturing(false);
    setPreview(null);
    pendingRef.current = "";
    return api.stopHotkeyCapture();
  };

  const cancel = async () => {
    setBusy(true);
    try {
      await finishCapture();
    } catch (e) {
      setError(String(e));
    } finally {
      setBusy(false);
    }
  };

  const commit = async (binding: string) => {
    setBusy(true);
    try {
      await finishCapture();
      const current = latest.current;
      await current.save({ ...current.settings, hotkey: binding });
    } catch (e) {
      setError(String(e));
    } finally {
      setBusy(false);
    }
  };

  const continueSetup = async () => {
    setBusy(true);
    setError(null);
    try {
      await onContinue?.();
    } catch (e) {
      setError(String(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      {!onContinue && <div className="section-title">Dictation hotkey</div>}
      <div className="card">
        <div className="row">
          <div>
            <div className="row-label">Hotkey</div>
            <div className="row-sub">
              Click the shortcut, then press the key or combination you want. Esc cancels.
            </div>
          </div>
          <button
            className={`hotkey-chip ${capturing ? "recording-keys" : ""}`}
            data-testid="hotkey-chip"
            disabled={busy}
            onClick={() => (capturing ? cancel() : start())}
          >
            {capturing
              ? preview
                ? formatHotkey(preview, platform)
                : "Press keys…"
              : formatHotkey(settings.hotkey, platform)}
          </button>
        </div>
        {error && (
          <div className="row">
            <div className="download-error" data-testid="hotkey-error">
              {error}
            </div>
            {startSetup && <button
              className="btn primary"
              data-testid="hotkey-fix-setup"
              onClick={() => startSetup(["accessibility"])}
            >
              Fix in setup
            </button>}
          </div>
        )}
      </div>
      {onContinue && (
        <button
          className="btn primary"
          data-testid="onboarding-next"
          disabled={capturing || busy}
          onClick={continueSetup}
        >
          Continue
        </button>
      )}
    </>
  );
}

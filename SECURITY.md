# Yat Yat security posture

Audio capture and Parakeet and Whisper inference run on the device. History is
off on new installs. Enabling history retains the last 20 transcripts and
the latest recording in the app data directory.

## Runtime network access

| Action | Destination and data |
| --- | --- |
| Download a model | The catalog model host receives a file request and the client IP. Each artifact is SHA-256 verified before installation. Parakeet files have individual streaming size limits. |
| Enable local enhancement | The configured loopback service receives the text and prompt. The app checks the endpoint and disables redirects. Enhancement defaults off. |
| Check for updates | The updater requests the release manifest from GitHub. Choosing to install downloads the platform artifact and verifies its signature with the embedded public key. No dictation content is included in these requests. |

The webview is bundled-assets-only, ships no `fetch`/XHR/WebSocket callers,
and is now locked down with a strict CSP (`default-src 'self'`; connect-src
limited to Tauri's IPC; no frames, objects, or form posts) as defense in
depth — if a bug or compromised dependency ever tried to phone home from the
UI, the platform would block it.

## Dependency review

Release CI runs npm and Cargo advisory checks. The desktop app includes
the Tauri updater and process plugins. Settings can use them to install an
update and restart. The recording overlay has a separate capability set.

### Build-time (not runtime) network

Two things download during `cargo build`, never in the shipped app:
`ort-sys` fetches a prebuilt ONNX Runtime (SHA-256 pinned in the crate and
verified; build fails on mismatch), and Cargo/npm fetch dependencies.
whisper.cpp is vendored and compiled locally — no fetch. To eliminate even
the ONNX fetch, build against a local runtime via `ORT_LIB_LOCATION`.

## User-content injection: themes

Theme CSS is the only user-provided content the app renders. Rejected with a
visible reason: remote `url(…)` in any spelling, **any `@import`** (its
string syntax bypasses url() checks — found and fixed in this audit), and
**any CSS escape sequence** (`url(\68ttp…)` smuggling — same). Files are
size-capped (64 KB) and count-capped. CSS cannot invoke IPC; combined with
the CSP, a hostile theme file's worst case is looking ugly.

## 2026-11 review addendum

Two holes in the localhost-only guarantee for enhancement were found and
closed: an endpoint such as `http://localhost:x@evil.com` passed the check
(the part before `@` is a username; the real host follows it), and the
HTTP client followed redirects, so a local process could forward the
request elsewhere. Both needed the user to enter a hostile endpoint or to
run a hostile local server, and enhancement is off by default. Tests R37
and R38 pin the fixes. `npm run audit` now gates releases on published
advisories for the app's dependencies.

## Trust notes (judgment calls, documented)

- **Model hosts**: Whisper models come from the official `ggerganov/
  whisper.cpp` Hugging Face repo. Parakeet comes from
  `istupakov/parakeet-tdt-0.6b-v3-onnx` on Hugging Face — the widely used
  ONNX conversion of NVIDIA's `parakeet-tdt-0.6b-v3` (CC BY 4.0) — fetched
  file by file from a **pinned commit**, not a branch. (Until
  0.1.0-alpha.12 it came from `blob.handy.computer`, the Handy project's
  repackaging of those same files: all five were verified byte-identical
  before the switch, so existing installs are unaffected.) Everything is
  integrity-pinned by SHA-256 in `models.json`, per file for Parakeet, so a
  tampered file cannot install — the residual trust is availability, and
  that the conversion is an individual's work rather than NVIDIA's.
- **Permissions**: microphone (to hear you) and Accessibility (hotkey +
  paste). No screen recording, no network entitlements needed. The app is
  not sandboxed (Accessibility-based paste is incompatible with the Mac App
  Store sandbox) — standard for this app category.
- **Dev builds are ad-hoc signed**; for distribution beyond this machine,
  sign with a Developer ID and notarize.

## Verifying it yourself

```bash
# The app should hold zero sockets, while idle (exercise downloads, updates, and local enhancement separately):
lsof -i -P -a -p "$(pgrep -x yat-yat)"

# Watch live while dictating:
sudo tcpdump -i any -n "host not 127.0.0.1" & # then dictate; expect silence

# Re-run the audits:
cd src-tauri && cargo audit
npm audit
```

# Creating Yat Yat overlay themes

A theme is **one `.css` file**. Drop it in the themes folder, hit *Reload
themes* in Settings → Appearance, and it shows up in the picker. That's the
whole workflow.

**Where the themes folder is**

- macOS: `~/Library/Application Support/com.yatyat.app/themes/`
- Windows: `%APPDATA%\com.yatyat.app\themes\`

Yat Yat creates this folder (and a copy of this guide) on first run.

## The built-in catalog

Midnight (default), Apricot, One-Bit, Clay, Graphite, Sorbet, Lagoon, Peony,
Wisteria, Fog, Windows Acrylic, and macOS Glass. Both platform-inspired
themes are available on either OS and pair with every effect.

## Anatomy of a theme

```css
/* @name: Midnight Ocean
   @author: you
   @variant: dark */

.nh-theme {
  /* Pill chrome */
  --nh-pill-bg: rgba(11, 22, 34, 0.92);
  --nh-pill-border: rgba(74, 168, 255, 0.25);

  /* Live transcription text (font included — themes own typography) */
  --nh-text: #d8e2ec;
  --nh-tentative-opacity: 0.55;
  --nh-placeholder: rgba(216, 226, 236, 0.45);
  --nh-font: -apple-system, BlinkMacSystemFont, system-ui, sans-serif;

  /* Timer and recording dot */
  --nh-timer: rgba(216, 226, 236, 0.7);
  --nh-rec-dot: #ff5c77;

  /* Effect colors — every visualizer draws with exactly these three */
  --nh-fx-primary: #4aa8ff;
  --nh-fx-accent: #9fd0ff;
  --nh-fx-glow: rgba(74, 168, 255, 0.8);
}
```

- The **first comment block** carries metadata. `@name` is what the picker
  shows; `@variant` is `light` or `dark`; `@author` is for humans. All three
  are optional — missing metadata falls back to the filename.
- All eleven variables above are the **contract** — define every one. The
  picker marks incomplete themes and Yat Yat falls back to defaults for
  missing values.
- Three more variables are **optional**:
  - `--nh-fx-ramp` — a comma-separated list of two or more colors (hex or
    `rgb()`/`rgba()`), e.g. `#ffadc6, #fff0a8, #a8dcff`. Effects draw with a
    smooth gradient through them. Without it, the ramp runs from
    `--nh-fx-primary` to `--nh-fx-accent`.
  - `--nh-fx-blend` — how overlapping layers combine: `lighter` (suits dark
    pills), `multiply` (suits light pills), `screen`, or `source-over`
    (the default: no blending).
  - `--nh-pill-shadow` — replaces the pill's drop shadow.
- You may add extra CSS below the variables, scoped under `.nh-theme`, for
  flourishes the variables can't express (e.g. a different pill shadow).
- **No remote resources.** Yat Yat never touches the network, and themes
  don't get to change that: any remote `url(…)` reference, any `@import`,
  and any CSS escape sequence (backslashes) makes the theme show up disabled
  with the reason. Themes are plain variable files — if you hit one of these
  rules, whatever you were doing has a simpler spelling. System font stacks
  only; `data:` URIs are fine.
- Files are capped at 64 KB.

## Tips

- Effects express loudness through opacity and glow, so pick an
  `--nh-fx-glow` with alpha (e.g. `rgba(...)`) — solid glows look harsh.
- Test with the settings preview: it runs the real effect engine on fake
  voice levels, so what you see is exactly what recording looks like.

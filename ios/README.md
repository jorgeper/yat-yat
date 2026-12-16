# Yat Yat for the iPhone

A dictation keyboard for one person's iPhone. Tap a key, speak, and your words go into the text field of the app you are
in. The speech recognition runs on the phone itself, so nothing you say leaves it. Only fetching the speech model needs
the internet, once.

The keyboard looks and works like [Yat Yat](https://github.com/jorgeper/yat-yat) on the Mac, and the app has the same
settings. Both projects are meant to become one. The colors of the keys are those of iOS, because a keyboard cannot color
the panel behind them.

**State:** in use on an iPhone Duo with iOS 27.2.1 since December 13, 2026. On the first afternoon, it turned 22 minutes of
speech into 4,198 words. The whole text is usually there a tenth of a second after the last sound.

## What it is like to use

1. In any app, touch and hold the globe key and choose Yat Yat. The keyboard is one low row of keys: emoji, a wide
   **Dictate** key, delete and return. On the iPhone Duo it has a globe key, too. Other iPhones show one below it.
2. Tap **Dictate** and speak. Where the keys were, one of Yat Yat's effects moves with your voice. Your words go
   straight into the text field while you speak.
3. Tap the red square, the time or the effect. The keys come back at once, and a moment later the final text corrects
   the words.

The keys are as large as Apple's and stand where its last row stands. The app offers two other layouts: a wider
**Dictate** key with the other keys on a second page, and a row without emoji.

With **Live preview** on, the keyboard grows taller and shows the words above the effect. Stop hides the preview
immediately. Only the final text goes into the field. If the keyboard detects a different field or a new selection
while it finishes, tap **Insert** to place the text where you want it. Some apps give a draft a new identity
when you return. If the words already typed still match, **Insert** offers just the missing ending.

A recording ends automatically after ten minutes, or after a minute without a voice. The keyboard saves audio on
the phone as you speak and reads it in short pieces. If the model falls behind, live words can pause while the
recording continues. If the keyboard cannot save audio for a minute, it stops recording and retries the save.
If you see **Couldn’t save audio**, the unsaved part is lost. Check the phone’s free storage before recording again.

Opening a microphone takes iOS about a second. So the keyboard opens it when it appears, for up to 10 seconds, and iOS
shows its orange dot. What it hears before you tap is not recorded. While other sound plays, and with wireless
headphones, it waits for the tap. The switch **Instant start** in the app turns this off.

Filler words such as "uh" and "äh" are left out, and so is a word like "and" when you say it twice in a row. "um" stays
in German sentences, because it is a real word there.

The ✕ at the left throws a dictation away for good. If you began right beside it, it asks first, because a second tap in
the same place is usually meant to stop. If you leave in the middle of a dictation, the words are kept, and the keyboard
offers them with **Insert** the next time. Words that stand in the text field already complete themselves when you are
back in the same place.

After each installation and each update of iOS, iOS takes about a minute to get the speech model ready, and only while the
keyboard is open. Until then, the keyboard shows one line that says so, with a thin bar, and no keys. If you open the app
after an update, it does this by itself. As long as anything else is missing, such as the speech model, the line says what
to do about it.

The first start of the app is its setup: one screen with the three things that the keyboard needs, and one button for the
next of them. The app sees by itself when a thing works. At the end, you try the keyboard in a text field.

After that, the app opens with your last 20 texts. They stay on the iPhone, and a tap copies one. The icon with three
sliders leads to the preferences. On the iPhone Duo, both are icons beside the page.

| Preferences | What is there |
|---|---|
| Appearance | Seven animations, three layouts for the keys, three sizes, the switch for the live preview, and the keyboard as it will look |
| Models | Parakeet V3 as on the Mac, and Parakeet Ultra if you want to add it |
| Cleanup | Filler words, repeated words, and a dictionary of your own words |
| General | The live preview once more, the instant start, the history, and the setup again |

Yat Yat for the iPhone is made for the iPhone Duo, Air, 17 Pro, 18 Pro and 18 Pro Max with the newest iOS, today 27.2. The
Duo and the Air have been tried so far.

iOS does not let a keyboard open the microphone. So this one records through a tiny hidden web page. Why that works, what
else iOS allows, and what was measured is in
[the design of the keyboard](docs/design/2026-12-13-offline-dictation-keyboard.md). What comes from Yat Yat, what differs
and why is in [Yat Yat on the iPhone](docs/design/2026-12-13-yat-yat-on-the-iphone.md).

## Run the tests

You need a Mac with Xcode 27.2, its iOS 27.2 simulator (an iPhone in a window), and `brew install xcodegen`. Fetch the
speech model and the recordings that measure it once. They are about 1 GB, and the tests need no network after that:

```
script/fetch
```

Then:

```
script/test
```

This builds everything, measures the speech model, makes new simulators, switches the keyboard on in them, dictates a
recorded sentence into Apple's Messages, and deletes the simulators. It takes about 12 minutes. With `--keep`, the
simulators stay, so that you can look at the keyboard.

## Measure the speech model

```
script/speech --all
```

This reads 5.4 hours of recorded sentences on this Mac and counts the wrong words. It fails when they are more than the
design allows. `script/test` does the same with every tenth recording. To see the text of a recording of your own:

```
build/core/release/yat read Models/v3 recording.m4a
```

## Put it on the iPhone

The iPhone needs iOS 27.2 or later. Connect it with a cable, then:

```
script/device
```

The script says what is missing, such as Developer Mode. It signs and installs the app, copies the speech model to the
phone and prints the steps there. The first time, it registers the app, the keyboard, their shared folder and the iPhone
with Apple, under your account. After every installation, open the app once, so that iOS gets the speech model ready. If
more than one iPhone is connected, say which one you mean: `IPHONE=Air script/device`.

The keyboard notes what happens, such as times and memory, but never what you say. This fetches its notes and answers the
open questions of the design:

```
script/events
```

## Where things are

| Folder or file | What is in it |
|---|---|
| `App` | The app: `Setup` is the first start, `Pages` is what comes after it, `Parts` is what both are made of |
| `Keyboard` | The keyboard: what the keys do, how the words get into the text field, and `Microphone.html`, the web page that records |
| `Look` | The keys, and what takes their place while somebody speaks, for both the keyboard and the app |
| `Core` | Swift package for app, keyboard and Mac: speech model, live words, clean-up, the journal that keeps what was said, the memory guard, the download, the effects, and the Mac tool `yat`. Its tests run on the Mac |
| `Vendor` | The emoji picker, which others have made. `CHANGES.md` says what is different here |
| `KeyboardTests` | Tests of the keyboard's parts in a simulator, such as the web page in Apple's real web engine |
| `UITests` | Tests that use the keyboard as a person does |
| `script` | The commands above and their helpers |
| `docs/design` | The two design documents |
| `models.json` | Where the speech model comes from, and the checksum of every file |
| `Models`, `Recordings` | Made by `script/fetch`, not in git |
| `project.yml` | The settings from which `xcodegen` makes the Xcode project |

## Credits

The effects, icons and the rules of the clean-up come from [Yat Yat](https://github.com/jorgeper/yat-yat) by Jorge
Pereira, under the MIT license. The emoji picker is [ISEmojiView](https://github.com/isaced/ISEmojiView) by
isaced, also under the MIT license. Both texts are in `Licenses`.

The speech models are NVIDIA's Parakeet V3, and Parakeet Ultra, which Moondream has trained further. Both are in
FluidInference's version for Core ML, Apple's machine learning library. The recordings are LibriSpeech. All of them are
licensed CC BY 4.0.

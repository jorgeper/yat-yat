# YatYat

A dictation keyboard for one person's iPhone. Tap a key, speak, and the words appear in the text field of the app you
are in. The speech recognition runs on the phone itself, so nothing you say leaves it. Only fetching the speech model
needs the internet, once.

**State:** an earlier version ran on an iPhone Duo with iOS 27.2.1. In one afternoon of real use, it turned 22 minutes of
speech into 4,198 words. The whole text was usually there a tenth of a second after the last sound. The single row of
keys, the words that appear while you speak, and the download of the model have only run in the simulator so far.

## What it is like to use

1. In any app, touch and hold the globe key and choose YatYat. The keyboard is one low row of keys: hide, a wide
   **Dictate** key, delete and return. On the iPhone Duo it has a globe key, too. Other iPhones show one below it.
2. Tap **Dictate** and speak. Bars on the key move with your voice. A word appears in the text field about a second
   after you said it.
3. Tap again. The final text corrects what was understood wrong at first.

While you speak, a cancel key takes the place of delete. It throws the words away.
The hide key lets the text finish before the keyboard goes away. If you leave in the middle of a dictation, the words are
kept. Back in the same place, the text completes itself. Anywhere else, the keyboard offers the missing words.

Filler words such as "uh" and "äh" are left out, and so is a word like "and" when you say it twice in a row.

The app is small. A welcome leads through what iOS wants you to allow, and fetches the speech model. After that, the app
is there to choose the speech model and one of six themes for the keys, such as Matrix.

YatYat is made for the iPhone Duo, 17 Pro, 18 Pro and 18 Pro Max with the newest iOS, today 27.2. Only the Duo has been
tried so far.

iOS does not let a keyboard open the microphone. So YatYat records through a tiny hidden web page inside the keyboard.
Why this works, what else iOS allows, and what was measured is in
[the design of the keyboard](docs/design/2026-12-13-offline-dictation-keyboard.md). Next, app and keyboard get the look of
Yat Yat, a dictation app for the Mac. That is in [Yat Yat on the iPhone](docs/design/2026-12-13-yat-yat-on-the-iphone.md).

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
build/core/release/yat read Models/ultra recording.m4a
```

## Put it on the iPhone

The iPhone needs iOS 27.2 or later. Connect it with a cable, then:

```
script/device
```

The script says what is missing, such as Developer Mode. It signs and installs the app, copies the speech model to the
phone and prints the steps there. The first time, it registers the app, the keyboard, their shared folder and the iPhone
with Apple, under your account. After every installation, iOS needs about a minute to prepare the speech model. You can
dictate meanwhile, and the text follows.

The keyboard notes what happens, such as times and memory, but never what you say. This fetches its notes and answers the
open questions of the design:

```
script/events
```

## Where things are

| Folder or file | What is in it |
|---|---|
| `App` | The app: welcome and setup, speech model, themes |
| `Keyboard` | The keyboard: what the keys do, how the words get into the text field, and `Microphone.html`, the web page that records |
| `Look` | The row of keys and its themes, for both the keyboard and the app |
| `Core` | Swift package for app, keyboard and Mac: speech model, live words, clean-up, the journal that keeps what was said, the memory guard, the download, the effects of Yat Yat, and the Mac tool `yat`. Its tests run on the Mac |
| `KeyboardTests` | Tests of the keyboard's parts in a simulator, such as the web page in Apple's real web engine |
| `UITests` | Tests that use the keyboard as a person does |
| `script` | The commands above and their helpers |
| `docs/design` | The two design documents |
| `models.json` | Where the speech model comes from, and the checksum of every file |
| `Models`, `Recordings` | Made by `script/fetch`, not in git |
| `project.yml` | The settings from which `xcodegen` makes the Xcode project |

## Credits

The effects and the rules of the clean-up come from [Yat Yat](https://github.com/jorgeper/yat-yat) by Jorge Pereira, under
the MIT license. Its text is in `Licenses`.

The speech model is Parakeet Ultra: NVIDIA's Parakeet v3, trained further by Moondream, in FluidInference's version for
Core ML, Apple's machine learning library. The recordings are LibriSpeech. All of them are licensed CC BY 4.0.

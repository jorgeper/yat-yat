# YatYat

A dictation keyboard for one person's iPhone. It has no letters, only one huge microphone button: tap, speak, tap
again, and the text is in the field. Speech recognition is NVIDIA's Parakeet model, running on the phone. Apart from
downloading the model once, nothing uses the network.

**State:** it works in the iOS simulator: a recorded sentence that is played to the keyboard in Apple's Messages ends up
in the message. If iOS ends the keyboard in the middle of it, the next keyboard offers the words. It has not run on a
real iPhone yet.

The plan, what iOS allows, and the reasons are in
[the design document](docs/design/2026-12-13-offline-dictation-keyboard.md).

## Run the tests

You need Xcode 27.2 with the iOS 27.2 simulator, and `brew install xcodegen`. Fetch the speech models and the
recordings that measure them once. They are 1.6 GB, and nothing else here needs a network:

```
script/fetch
```

Then:

```
script/test
```

This builds everything, measures the speech model, makes a new simulator, switches the keyboard on in it, dictates a
recorded sentence into Apple's Messages, and deletes the simulator. A second, small one has a home button. All of it
takes 12 to 15 minutes. With `--keep`, the simulators stay, so that you can look at the keyboard.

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

The script says what is missing, such as Developer Mode, copies the speech model to the phone and prints the steps
there. The first time, it registers the app, the keyboard, their shared folder and the iPhone with Apple, under your
account.

After some dictations, this fetches what the keyboard noted and answers the open questions of the design:

```
script/events
```

## Where things are

| Folder | What is in it |
|---|---|
| `Core` | Swift package for app, keyboard and Mac: speech model, the state of a dictation, the journal that keeps what was said, events, settings, memory. Its tests run on the Mac |
| `Keyboard` | The keyboard, and `Microphone.html`, the web page that records for it |
| `App` | The app: setup steps and a field to try the keyboard |
| `KeyboardTests` | Tests of the keyboard's parts in a simulator, such as the web page in the real WebKit |
| `UITests` | Tests that use the keyboard as a person does |
| `docs/design` | The design document |
| `models.json` | Where the speech models come from, and the checksum of every file |
| `Models`, `Recordings` | Made by `script/fetch`, not in git |
| `project.yml` | The Xcode project, made by `xcodegen` |

## Credits

The speech models are NVIDIA's Parakeet v3 and Parakeet Ultra by Moondream, both in the Core ML version of
FluidInference. The recordings are LibriSpeech. All of them are licensed CC BY 4.0.

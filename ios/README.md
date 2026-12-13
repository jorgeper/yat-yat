# YatYat

A dictation keyboard for one person's iPhone. It has no letters, only one huge microphone button: tap, speak, tap
again, and the text is in the field. Speech recognition is NVIDIA's Parakeet model, running on the phone. Apart from
downloading the model once, nothing uses the network.

**State:** the part that records for the keyboard works in the iOS simulator. There is no keyboard yet, and the app
can only ask for the microphone. The plan, what iOS allows, and the reasons are in
[the design document](docs/design/2026-12-13-offline-dictation-keyboard.md).

## Run the tests

You need Xcode 27.2 with the iOS 27.2 simulator, and `brew install xcodegen`.

```
script/test
```

This builds everything, makes a new simulator, runs the tests in it and deletes it. It takes about two minutes.

## Where things are

| Folder | What is in it |
|---|---|
| `Core` | Swift package for app, keyboard and Mac: the state of a dictation, events, settings, memory. Its tests run on the Mac |
| `Keyboard` | `Microphone.html`, the web page that records for the keyboard, and the class that drives it |
| `App` | The app |
| `KeyboardTests` | Tests of the web page in the real WebKit |
| `project.yml` | The Xcode project, made by `xcodegen` |
| `docs/design` | The design document |

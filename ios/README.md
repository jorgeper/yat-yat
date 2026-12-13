# YatYat

A dictation keyboard for one person's iPhone. It has no letters, only one huge microphone button: tap, speak, tap
again, and the text is in the field. Speech recognition is NVIDIA's Parakeet model, running on the phone. Apart from
downloading the model once, nothing uses the network.

**State:** the keyboard records and shows how loud it is, how long the first sound took and how much memory iOS gives
it. It does not write text yet. All of this ran in the iOS simulator only, not on a real iPhone.

The plan, what iOS allows, and the reasons are in
[the design document](docs/design/2026-12-13-offline-dictation-keyboard.md).

## Run the tests

You need Xcode 27.2 with the iOS 27.2 simulator, and `brew install xcodegen`.

```
script/test
```

This builds everything, makes a new simulator, switches the keyboard on in it, uses the keyboard in our app and in
Apple's Messages, and deletes the simulator. A second, small one has a home button. All of it takes between five and
six minutes. With `--keep`, the simulators stay, so that you can look at the keyboard.

## Put it on the iPhone

The iPhone needs iOS 27.2 or later. Connect it with a cable, then:

```
script/device
```

The script says what is missing, such as Developer Mode, and prints the steps on the phone. The first time, it
registers the app, the keyboard, their shared folder and the iPhone with Apple, under your account.

After some dictations, this fetches what the keyboard noted and answers the open questions of the design:

```
script/events
```

## Where things are

| Folder | What is in it |
|---|---|
| `Core` | Swift package for app, keyboard and Mac: the state of a dictation, events, settings, memory. Its tests run on the Mac |
| `Keyboard` | The keyboard, and `Microphone.html`, the web page that records for it |
| `App` | The app: setup steps and a field to try the keyboard |
| `KeyboardTests` | Tests of the web page in the real WebKit |
| `UITests` | Tests that use the keyboard as a person does |
| `docs/design` | The design document |
| `project.yml` | The Xcode project, made by `xcodegen` |

# YatYat

A dictation keyboard for one person's iPhone. It has no letters, only one huge microphone button: tap, speak, tap
again, and the text is in the field. Speech recognition is NVIDIA's Parakeet model, running on the phone. Apart from
downloading the model once, nothing uses the network.

**State:** there is no app yet, only the library that app and keyboard will share. The plan, what iOS allows, and the
reasons are in [the design document](docs/design/2026-12-13-offline-dictation-keyboard.md).

## Run the tests

You need Xcode 27.2.

```
script/test
```

## Where things are

| Folder | What is in it |
|---|---|
| `Core` | Swift package for app, keyboard and Mac: the state of a dictation, events, settings, memory. Its tests run on the Mac |
| `docs/design` | The design document |

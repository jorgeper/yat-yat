# Working on Yat Yat for iPhone

Use this guide for `ios/` alongside the [repository instructions](../AGENTS.md).
The [quick start](README.md) covers first use. The iOS build is independent of the desktop toolchain.

| Task | Apple account |
| --- | --- |
| Test Swift code, run Simulator or check an unsigned iPhone build | None |
| Install on your own phone | Free Apple Account in Xcode. Personal Team profiles expire after seven days. |
| Distribute through TestFlight or the App Store | Paid Apple Developer Program membership |

Apple lists [App Groups](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) for free developers.
See [account limits](https://developer.apple.com/help/account/basics/about-your-developer-account/) for device and app quotas.
This is a personal build. It needs Full Access to work. Review [keyboard rule 4.4.1](https://developer.apple.com/app-store/review/guidelines/#extensions)
and the [design risks](docs/design/2026-12-13-yat-yat-on-the-iphone.md) before planning distribution.

## Build on a Mac

Use a Mac with Apple silicon, macOS 27 or later, Xcode 27.2 and the iOS 27.2 simulator runtime.
Open Xcode once to finish installing components. Run the following from the repository root.
Stay in `ios/` for the remaining commands.

```sh
cd ios
brew install xcodegen
xcodegen
open YatYat.xcodeproj
```

Select **YatYat** and an iPhone simulator, then press **⌘R**. Expect the setup screen.
Keep the simulator’s local signature so the app and keyboard can share files.
Edit [project.yml](project.yml) or [project.xcconfig](project.xcconfig) for project changes and rerun `xcodegen`.
It overwrites the generated Xcode project.

## Run tests on a Mac

For the Swift package alone, skip project generation and model downloads.

```sh
swift test --package-path Core \
  --build-path build/core
```

To check the Release app and its embedded keyboard without signing or installing, run the following after `xcodegen`.

```sh
script/check-iphone-build
```

For end-to-end tests, install both iPhone 18 Pro and iPhone Duo simulator support.
The first command uses Python 3 to fetch both models and LibriSpeech (about 1.6 GB).
It also uses the Mac’s German **Anna** voice for test clips.

```sh
script/fetch
script/test
```

Expect **All tests passed**. The runner creates fresh simulators, serves models locally and dictates
recorded speech into Messages. It supplies data that Xcode’s Test action alone would miss.
Check `build/test*.log` for failures. Use `script/test --keep` to inspect the simulators afterward.
Run `script/speech --all` for the full accuracy check.

## Configure signing

1. In **Xcode → Settings → Apple Accounts**, add your Apple Account. Choose your Personal Team or a paid team.
2. Connect and unlock an iPhone with iOS 27.2 or later. Tap **Trust**. Enable
   [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)
   in **Settings → Privacy & Security**. Restart and confirm.
3. In **Signing & Capabilities**, use automatic signing and the same team for **YatYat** and **Keyboard**.
   To keep this choice across project generation, set your team ID in `local.xcconfig`.
   Choose a unique `APP_ID` if the default is taken. Replace both examples below.

```xcconfig
DEVELOPMENT_TEAM = YOURTEAMID
APP_ID = com.yourname.yatyat
```

Git ignores `local.xcconfig`. The keyboard ID is `$(APP_ID).keyboard`. Both targets use the App Group
`group.$(APP_ID)` for the model, preferences and dictations. If signing fails, check both targets
and their group before retrying. Keep the group entitlement intact.

## Test on an iPhone

Select the connected phone and press **⌘R**. Xcode registers the device and app identifiers as needed.
Follow [first dictation](README.md#dictate-your-first-sentence) to download V3 on the phone.
If iOS asks you to trust the developer, open **Settings → General → VPN & Device Management**.
Rebuild and reinstall when the profile expires.

For a Release install that copies V3 from the Mac, run `script/fetch` once if needed.
Without `local.xcconfig`, the installer looks for an Apple Development certificate to identify the team.
Create one under **Apple Accounts → Manage Certificates** if needed.

```sh
script/device
```

The script can register identifiers and the phone with Apple. It installs the app, copies V3 and prints
the profile expiry. To select one of several phones, use a model name such as `IPHONE=Air script/device`.
See `build/device.log` for signing errors.

1. Open Yat Yat. Grant microphone access, enable the keyboard and allow Full Access.
   Dictate on the **Try it** screen and tap **Done**.
2. Close the app. Dictate into Notes with **Live preview** off. Check that words appear while you speak.
3. Turn **Live preview** on. Repeat in a blank note. The preview should stay in the keyboard until you stop.
   Check that the final sentence appears once.
4. After a script install, run `script/events` to inspect timings and memory. Use a real phone for microphone
   and memory checks. The simulator tests use recordings.

## Find the code

- [App](App) handles setup, models, history and preferences. [Keyboard](Keyboard) captures speech and inserts text.
- [Core](Core) contains recognition, cleanup, recovery, the Mac command-line tool and tests. [Look](Look) draws the shared controls.
- [KeyboardTests](KeyboardTests) and [UITests](UITests) exercise the extension and app in Simulator.
- [models.json](models.json) lists downloads and checksums. Keep `Models/`, `Recordings/`, generated files and signing details out of Git.
- Run [script/test](script/test) directly. The [iOS Offline Katana settings](.offline-katana.json) are relative to `ios/` and do not configure checks at the repository root.

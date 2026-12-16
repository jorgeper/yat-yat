# Yat Yat for iPhone

<img src="Core/Tests/YatEffectsTests/Original/midnight-ribbon.png" width="182" alt="Yat Yat’s Ribbon effect while you speak">

Dictate offline in any app that accepts custom keyboards. After setup, you can close Yat Yat.

[Simulator](#try-it-on-a-mac) · [iPhone](#run-on-your-iphone) · [Tests](AGENTS.md#run-tests-on-a-mac) · [Desktop](../README.md)

Start with an Apple silicon Mac, Xcode 27.2 and Homebrew.

| Run on | What you need |
| --- | --- |
| Simulator | iOS 27.2 runtime. No Apple sign-in. |
| Your iPhone | iOS 27.2 or later, 4 GB free and a free Apple Account. Reinstall every 7 days. |

## Try it on a Mac

Open Xcode once, then run these commands from the repository root.

```sh
cd ios
brew install xcodegen
xcodegen
open YatYat.xcodeproj
```

Choose the **YatYat** scheme and an **iPhone 18 Pro** simulator. Press **⌘R** and follow
[setup](#dictate-your-first-sentence). If the keyboard stays hidden, choose **Device → Keyboard → Toggle Software Keyboard**.

## Run on your iPhone

1. Open the project as above. In **Xcode → Settings → Apple Accounts**, add your Apple Account.
2. Connect and unlock your iPhone. Tap **Trust** if asked. Turn on **Settings → Privacy & Security → Developer Mode**,
   restart and confirm.
3. In **Signing & Capabilities**, select the same team for **YatYat** and **Keyboard**.
   Use **Personal Team** for a free account. If Xcode reports a taken ID, [set a unique app ID](AGENTS.md#configure-signing).
4. Select your iPhone and press **⌘R**. With a [free team](https://developer.apple.com/help/account/basics/about-your-developer-account/),
   repeat this step when the seven-day profile expires.

## Dictate your first sentence

1. Open Yat Yat. Tap **Allow microphone**, then **Download model** for Parakeet V3 (632 MB).
2. Tap **Open Settings → Keyboards**. Enable **Yat Yat** and **Allow Full Access** so the keyboard can save dictations and report setup progress.
3. Return to Yat Yat. Keep the keyboard open until **Try it** appears. Hold the globe key to select **Yat Yat** if needed.
4. Tap **Dictate**, speak and tap the red square. Check your sentence in **Your words** and tap **Done**.
   On iPhone, try the same keyboard in Notes.

This build is for personal testing. Distributing through TestFlight or the App Store requires
[paid membership](https://developer.apple.com/help/account/basics/about-your-developer-account/) and further work on the keyboard.

[Keyboard controls and recovery](docs/keyboard.md) · [Signing and tests](AGENTS.md) · [Credits](docs/keyboard.md#credits)

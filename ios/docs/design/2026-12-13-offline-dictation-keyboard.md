# YatYat: an offline dictation keyboard for iPhone

**Goes on in** [Yat Yat on the iPhone](2026-12-13-yat-yat-on-the-iphone.md), called the second document here. It came after this one and describes the look of the keyboard, the app with its setup and its pages, the standard speech model and the clean-up of the text. Where the two differ, that one counts. Requirements and decisions that it replaces say so below. YatYat is the name of this project. On the iPhone, the app and the keyboard are called Yat Yat (R29).

## Summary

**Problem.** The operator wants to dictate into any app on their iPhone (iOS 27.2) with NVIDIA's Parakeet speech model, fully offline. Apple refuses keyboards direct use of the microphone, so most dictation keyboards send people to their own app.

**Recommendation.** The keyboard does everything itself. It records through a hidden web page, which works although Apple does not document it. Parakeet runs on the phone's chip for machine learning. Words go into the text field while the operator speaks, and the final text corrects them. The app holds setup, history and preferences.

**Status.** Built. It runs on the operator's iPhone Duo and iPhone Air. On the Duo, 22 minutes of speech became text in one afternoon. Texts were complete 0.1 s after the last sound. In long dictations, one in sixteen cuts leaves a full stop too many. More models, a benchmark and TestFlight come later.

## Problem

The operator types on Apple's keyboard and wants a second keyboard only for speaking. It should be one low row with a wide key, so that the app above keeps its space. The words should appear in the text field while they are spoken. It should use Parakeet, because the operator finds it better than Apple's dictation, and no sound or text may leave the phone.

Nothing they can install does exactly this today. Apple's dictation cannot use another speech model. Keyboards in the App Store need an account, a cloud service or a jump to their own app. Two open-source projects come close: one has a single dictation button but shows no live words, the other carries a full letter keyboard.

Two limits of iOS make it hard to build:

- **A keyboard may not open the microphone.** The usual way around it is to jump to the app, record there, and swipe back. The operator named this jump as the thing to avoid.
- **A keyboard gets little memory.** iOS ends it without warning above 77 or 177 MB, depending on the phone. The speech model is 632 MB on disk.

The way around these limits decides everything else. This document therefore begins with what iOS allows.

## Current architecture

The repository holds an app and a keyboard for iOS 27.2, a Swift package that both use, and scripts that test, install and measure them (see "Design"). This section records what they stand on, read or measured by 2026-12-14.

### Words used below

| Term | Meaning |
|---|---|
| Operator | The person YatYat is made for, who uses it and decides about it |
| The operator's iPhone | Their iPhone Duo. Where their iPhone Air is meant, it is named |
| Agent | The AI that writes the code and this document |
| Keyboard | The custom keyboard extension, a separate process that iOS starts inside other apps |
| App | The app of this project, which contains the keyboard |
| Host app | The app whose text field the operator is typing in |
| Full Access | The iOS switch "Allow Full Access" for a keyboard. Without it the keyboard can neither record nor write into the shared folder |
| Shared folder | The App Group container, a folder that the app and the keyboard can both use |
| Neural Engine | Apple's chip area for machine learning |
| Point | The unit of length on a screen. The folded iPhone Duo is 466 points wide |
| Read | One pass of the speech model over a piece of sound |
| Guess | What a dictation says so far, read while the operator still speaks |
| Window | The piece of sound that one read covers, at most 14.5 s |
| Word errors | Wrong, missing and extra words, in percent of the words that were said |
| v3, Ultra, Nano | Three speech models, see "Speech model" |
| Yat Yat | A dictation program for the Mac. This project has taken over its name, its effects and its text clean-up, see the second document |
| hex | An open-source dictation keyboard. Many numbers below were measured by its authors |

### What iOS allows

"Documented" is Apple's own text or code. "Reported" is another project's test on an iPhone.

| # | Fact | Kind | Source |
|---|---|---|---|
| F1 | iOS refuses direct recording in a keyboard: it "is an extension and doesn't have entitlements to record audio" | Documented, reported | [Apple](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard), [hex #1999](https://github.com/anomalyco/hex/pull/1999) |
| F2 | A web view inside the keyboard can record with the app closed, because Apple's web process opens the microphone. Apple does not document this | Reported on iPhone 13 Pro to 18 Pro Max, iOS 27 to 27.2.1, with good signs on 27.3 | [hex #1999](https://github.com/anomalyco/hex/pull/1999), [KeyVox #311](https://github.com/macmixing/keyvox/pull/311), [parakeet-keyboard](https://github.com/tgrozier25/parakeet-keyboard) |
| F3 | F2 needs Full Access, a microphone permission given once in the app, a microphone text in the settings file of both app and keyboard, and the web view in the visible keyboard. It fails in Lockdown Mode | Reported | same |
| F4 | The memory limit is 177 MB on iPhone Duo, Air, 15 Pro Max, 16, 16 Pro and 17 Pro, and 77 MB on 13 Pro and 14 Pro Max. No reading from an iPhone 18 is known | Duo and Air: measured on the operator's iPhones. The others: reported | [hex #2390](https://github.com/anomalyco/hex/pull/2390), [#2710](https://github.com/anomalyco/hex/issues/2710), [#2924](https://github.com/anomalyco/hex/issues/2924) |
| F5 | Model memory on the Neural Engine is not counted against a keyboard. Apple's notes say the opposite for apps, so an update could end this | Reported, disputed | [hex #2390](https://github.com/anomalyco/hex/pull/2390), [iOS 27 notes](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes) |
| F6 | One iPhone 15 Pro Max ended a keyboard with a similar model 17 times in 16 minutes. The cause is unknown. Another project runs the same NVIDIA model on this phone "reliably for hours" | Reported | [hex #2924](https://github.com/anomalyco/hex/issues/2924), [iDiktat](https://github.com/cafe-megabyte/iDiktat) |
| F7 | After every install and every iOS update, iOS prepares the model again: 11 to 18 s on iPhone 17 Pro, 51 to 181 s on iPhone 18 Pro Max. After that, a new process loads it in 0.3 to 1 s. App and keyboard each need their own prepared copy | Reported | [FluidAudio #1022](https://github.com/FluidInference/FluidAudio/issues/1022), [#1179](https://github.com/FluidInference/FluidAudio/issues/1179), [hex #2390](https://github.com/anomalyco/hex/pull/2390) |
| F8 | An app in the background may no longer use the Neural Engine without a special permission. Xcode's own list offers it only to paid developer teams | Documented | [iOS 27 notes](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes) |
| F9 | A background app cannot start recording on a signal from its keyboard. It can continue with a microphone that it opened in the foreground and muted, shown for ten minutes | Reported | [dictus #799](https://github.com/getdictus/dictus-ios/pull/799) |
| F10 | A keyboard with Full Access can open its own app | Stated by an Apple engineer | [Apple forum](https://developer.apple.com/forums/thread/812091) |
| F11 | iOS passes a keyboard only touches that land on something drawn | Reported | [hex keyboard notes](https://github.com/anomalyco/hex/blob/main/ios/docs/keyboard.md) |
| F12 | Text inserted while the keyboard is off screen is lost, without an error | Reported | [hex keyboard notes](https://github.com/anomalyco/hex/blob/main/ios/docs/keyboard.md) |
| F13 | While the web page records, music and video of other apps pause, and they may stay paused afterwards | Reported | [hex #3610](https://github.com/anomalyco/hex/issues/3610), [OpenWhispr](https://github.com/OpenWhispr/openwhispr) |
| F14 | Recording stops when the phone locks or the keyboard hides, and iOS freezes the keyboard seconds later. Unlike an app, a keyboard cannot itself keep the screen on | Reported | [hex dictation notes](https://github.com/anomalyco/hex/blob/main/ios/docs/dictation.md) |
| F15 | A keyboard can start dictating when it appears and switch to the next keyboard afterwards. With only Apple's and this keyboard enabled, the next one is Apple's | Reported on iPhone 17 Pro | [Loqui](https://github.com/playground-gg/loqui) |
| F16 | iOS goes back to the previous keyboard when one is slow to draw, and Full Access can read as "off" for the first moments. **The second half is not true in iOS 27.2, see F29** | Reported | [hex keyboard notes](https://github.com/anomalyco/hex/blob/main/ios/docs/keyboard.md), [iDiktat](https://github.com/cafe-megabyte/iDiktat) |
| F17 | iOS ends a suspended process that holds a file lock in a shared folder | Documented | [Apple](https://developer.apple.com/documentation/xcode/sigkill) |
| F18 | A keyboard sees only part of the text around the cursor, about 500 to 800 characters | Reported | [dictus](https://github.com/getdictus/dictus-ios) |
| F19 | On an iPhone Duo, other keyboards get a narrower area. iOS 27.1 drew no globe key there and did not tell the keyboard. Unfolded and upright, a switch to Apple's keyboard can crash the host app | Reported | Apple feedback FB25073949, [hex #2417](https://github.com/anomalyco/hex/pull/2417) |
| F20 | iOS puts the keys of another keyboard on a panel of glass and adds empty space to it: on the folded iPhone Duo 5 or 12 points above and at least 32 below. A keyboard cannot color the panel | Measured in the simulator, reported | [hex #2302](https://github.com/anomalyco/hex/pull/2302), [#2359](https://github.com/anomalyco/hex/issues/2359) |
| F21 | On the iPhone Duo, iOS turns the tabs and buttons of an app into a column of icons beside the content. Unfolded and upright, they stay at the top and bottom, as on other iPhones. An app needs no code of its own for that. Ours has tabs only on the Duo, see "The app" in the second document | Documented, seen in the simulator | [Apple on the iPhone Duo](https://developer.apple.com/iphone-duo/prepare/) |
| F22 | iOS does not tell an app whether its keyboard has Full Access. Only the keyboard can ask. Without Full Access, it cannot write into the shared folder | Documented | [Apple](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard) |
| F23 | An app can read which keyboards are switched on, from its user defaults (the small values that iOS keeps for an app), under the name `AppleKeyboards`. Apple does not document this | Reported, and true on the operator's iPhone (Q13) | [hex](https://github.com/anomalyco/hex/blob/main/ios/HEXMobile/KeyboardSetup.swift), [KeyVox](https://github.com/macmixing/keyvox) |
| F24 | While a keyboard appears, iOS swaps all that it knows of the text field several times, on another thread. A keyboard that reads the field at that moment ends | Two crash reports from the operator's iPhone Duo | |
| F25 | Between two apps with open keyboards, iOS shows the next keyboard view first and tells the old one 0.7 s later, or not at all. Inside one app, it always hides the old view first | Seen in the simulator of iOS 27.2 | |
| F26 | `UIUpdateLink`, iOS's clock for pictures, only watches by itself. It stops when nothing on the screen changes | Documented, seen on the operator's iPhone Duo | [Apple](https://developer.apple.com/documentation/uikit/uiupdatelink) |
| F27 | When another app starts, iOS often does not tell the keyboard view that it goes. Later it shows that view again and drops everything that it types. If the keyboard closes the view as soon as iOS reports that the app is out of sight, iOS makes a new one | Seen in the simulator of iOS 27.2, in 3 of 6 tries | |
| F28 | On every iPhone but the Duo, iOS draws a globe of its own below the keyboard as soon as two keyboards are switched on. While the iPhone is on its side, the globe stands beside the keys. A keyboard can neither hide nor move it, nor put a key of its own beside it, and what it draws outside its own area is cut off. The only thing that it can decide there is whether Apple's own microphone key stands at the right end | Tried in the simulator of iOS 27.2, and read in its code: a keyboard can tell iOS nothing else about the area below it | |
| F29 | iOS answers the question about Full Access from its own list of permissions, each time anew. When somebody changes the switch, iOS ends the keyboard | Read in the code of iOS 27.2 in the simulator. Right from the first moment in all 191 openings that the operator's iPhone Duo has recorded | |
| F30 | iOS tells a keyboard how high Apple's own keys are. The call `defaultSizeForInterfaceOrientation:` of its class `UIKeyboardImpl` gives the height of four rows, each with the space to the next one: 216 points on 17 Pro and 18 Pro, and 224 on Air, 18 Pro Max and a folded Duo. With the iPhone on its side, it is 160 on 18 Pro, Air and 18 Pro Max, and 169 on a folded Duo. On an unfolded Duo, it is 207 when one holds it like an open book, and 239 upright. The answer follows the larger display that somebody can choose in iOS. Text size and bold text change neither the answer nor Apple's keys. Apple does not document this | Measured in the simulators of these iPhones with iOS 27.2 | |
| F31 | Apple's documentation does not say how a keyboard opens its own app (F10). This works: `UIApplication`, the object that stands for the running program, opens addresses for a keyboard, too. The keyboard finds this object in its responder chain: the objects that iOS asks, one after the other, what to do with a touch. The address `yatyat://preferences` belongs to our app | Shown by the engineer of F10. Seen in the simulators of the Air and the Duo, from Messages. Not yet tried on the operator's iPhones | [Apple forum](https://developer.apple.com/forums/thread/812091) |

### What the prototypes showed

| Tried on this Mac | Result |
|---|---|
| Hidden web view in our keyboard, simulator | First sound 63 to 246 ms after the page had loaded, which took 1.3 to 2.4 s. This proves our code, not the permission: WebKit, Apple's web engine, uses an artificial microphone there and skips the check |
| A recorded sentence through the same page, Parakeet in the keyboard, inside Apple's Messages with our app closed | The right sentence in the message field, 35 MB in the keyboard |
| Direct recording in our keyboard, simulator | Works, which is a false pass, because iPhones refuse it (F1) |
| New simulator set up by script, with Full Access on and off | The keyboard sees both states, but the simulator lets it record in both |
| Our own decoder on 2,620 recordings of people who read from books (LibriSpeech) | v3: 2.11 % word errors. Ultra: 2.10 %. None empty, 40 ms per read |
| Three speech models on recordings in two languages (FLEURS) | 862 in German: v3 4.99 % word errors, Ultra 4.40 %, Nano 3.66 %. 588 in English: v3 6.92 %, Ultra 6.41 %, Nano 5.42 % |
| 44 recordings of 1 to 5 minutes, cut into windows at the longest pause | 1.8 % word errors. Windows that overlap lose whole passages: 2.8 to 21 % |
| Live text, read again after every second, 3,178 guesses | Shown words were never lost, with v3 or Ultra. Without the repairs described under "Speech model", v3 returned nothing in 6 % of reads |
| Live typing with a guess every 0.3 s | If every guess went into the field, something there would change 60 times a minute. With only the words that two guesses in a row agree on, it is 8 times. A word then appears 0.8 to 1.0 s after it was said |
| 2,829 recordings cut off inside a sentence | Ultra added 124 words that begin after the end of the sound, and 110 of them were made up. The half second of silence behind every sound causes them |
| Recordings made 30 dB quieter | The same word errors |
| 208 cuts inside sentences, in 291 German recordings of 99 minutes | A full stop too many at 138 of them when each window stands alone, at 13 when a read goes on behind the cut. Word errors 4.50 and 4.39 % |
| 30 such cuts in 64 English recordings | 21 and 3. Word errors 10.64 and 10.54 % |
| 300 reads without releasing temporary objects | 235 MB more memory. With a release after each read, no growth |
| Eight ways to leave the keyboard while it records, on a simulator with a home button, and four of them on a large one | iOS reports them differently. After a swipe or our own globe key, `viewDidDisappear` can be missing. When the host app ends, only the scene is reported as disconnected |

### What the iPhone showed

An iPhone Duo with iOS 27.2.1, on 2026-12-13 and in the night after it. The numbers come from the events that the keyboard writes, and the questions are under "Questions only the iPhone can answer". Most numbers are from one afternoon of real use with Ultra: one keyboard process for 5.5 hours, 74 dictations, 22 minutes of sound and 4,198 words. 70 of the dictations became text, and 4 were cancelled. The keyboard has changed since then, so these numbers describe an earlier version. The first numbers with v3, the default since ADR-063, and those of the iPhone Air are below the table.

| # | Question | Answer |
|---|---|---|
| Q1 | Can the team sign it? | Yes. The signature is valid for a year, so the team is a paid one |
| Q2 | Does the keyboard hear? | Yes. The first sound came 966 ms after the tap (median) and within 1,200 ms in 68 of 73 dictations, each time at the first attempt. The slowest took 1,410 ms. About 650 ms of this is iOS opening the microphone |
| Q3 | Is there enough memory? | Yes. The limit is 177 MB |
| Q4 | Does the model stay outside the keyboard's memory? | Yes. 1,080 MB are on the Neural Engine, and the keyboard uses 29 MB after loading |
| Q5 | Is the prepared copy used? | Yes. Five later loads took 170 to 715 ms |
| Q6 | Is it quick? | Yes. The text was there 110 ms after the last sound (median), and within 193 ms in nine of ten dictations. This also holds for dictations of more than a minute. One read took at most 456 ms |
| Q7 | Is it stable? | Mostly. In these 5.5 hours, iOS did not end the keyboard once. But its memory grew from 29 to 63 MB, see below. That evening, iOS ended the keyboard twice, because of another fault that is repaired now (F24) |
| Q13 | Does the app see the setup? | Yes. It sees the microphone permission, the switched-on keyboard and Full Access |

- **With v3,** there are three dictations on the Duo from 2026-12-14. After two installations, iOS prepared the model in 47.5 and 48.2 s. Two later loads took 547 and 565 ms. The text was there 79, 90 and 131 ms after the last sound, and the keyboard used 28 to 30 MB. So Q4 to Q6 have the same answers as with Ultra, as far as three short dictations can tell.
- **Echo cancellation decides.** Without it, this iPhone delivers silence: at most 0.0002, where speech reaches 0.9 with it (ADR-014).
- **Loading** the model took 44 to 76 s after each of eleven installations. A dictation during that time became text right afterwards. Now there are no keys before the model is ready (ADR-050). Later loads are quick, because iOS keeps what it has prepared (Q5).
- **The web page's process** was ended by iOS five times while the keyboard was hidden, and no dictation was affected.
- **The memory** grew by about 1.5 MB each time the keyboard came back after more than three minutes, whether somebody had dictated or not. iOS makes a new keyboard view almost every time, and keeps old ones for hours: one memory warning reached 41 of them. Two repairs followed: old views give up their keys when a new one appears, and the keyboard helps iOS to release them (ADR-054). In the simulator, the memory has stopped growing since then. It was 41 MB after 50 openings and 40 MB after 300, and 33 MB before ten pauses of 3.5 minutes and 34 MB after them. The iPhone still has to confirm that (Q7, ticket #26).
- **The cable** brings the model to the iPhone in 17 s.
- **The iPhone Air** got the app on 2026-12-14. It has iOS 27.2.1, too, and uses v3. The app downloaded the model in 31 s, and iOS prepared it in 28.4 s. The whole setup took 81 s, from the first start of the app until the model worked. The limit is 177 MB, too. The keyboard used 27 MB after loading and 54 MB at most, and 607 MB were on the Neural Engine. In the first dictation, the first sound came 792 ms after the tap, and the text was there 122 ms after the last sound. In the next two, the microphone was open before the tap (ADR-044), and the first sound came after 17 and 14 ms. Both were cancelled. So the answers to Q1, Q3, Q4 and Q13 are yes, as on the Duo. The other questions are still open there.

The simulator cannot show the microphone permission, Full Access rules, the memory limit, the Neural Engine, automatic locking or background suspension.

## Requirements

| # | Requirement |
|---|---|
| R1 | The keyboard is one low row of keys: a globe only where iOS draws none, hide, a wide Dictate key, delete and return. While it records, cancel takes the place of delete. There are no letter keys and no preview of the text, and the height never changes between states **Replaced by R20 and R21** |
| R2 | A tap records without leaving the host app, also when the app is not running. From touch to the first moving bars takes at most 1.2 s in 9 of 10 taps on the iPhone, once the keyboard has been open for 3 s **R35 is stricter** |
| R3 | Parakeet runs on the phone. The keyboard opens no network connection at all. The app uses the network only to download the model. Nothing goes into a backup |
| R4 | While the operator speaks, the words appear in the text field itself, about a second after they were said. The final text corrects what was understood wrong **Replaced by R22** |
| R5 | After stopping, the final text stands in the field exactly once, with sensible spaces and capitals next to existing text |
| R6 | Spoken words are never lost without a message. If the keyboard hides, the phone locks or the process ends, the sound is kept until its text exists. Back in the same place, the text completes itself. Anywhere else, the missing words are offered |
| R7 | The app installs the model with visible progress, checks every file against its checksum (SHA-256), and resumes after an interruption. The Mac can also copy it over the cable |
| R8 | The keyboard checks its memory before it loads or reads. After two endings in a row in the same phase it stops trying and says so |
| R9 | Not built, and only needed if iOS closes the web route: the app records in the background, and the keyboard controls it |
| R10 | One command builds everything and runs every test on this Mac, with no person involved |
| R11 | After the one-time steps on the phone, one command signs and installs, and one fetches the events and answers the open questions |
| R12 | English works, and German without a language switch |
| R13 | A dictation can last 5 minutes, if the phone's Auto-Lock setting is 5 minutes or longer (F14) |
| R14 | Not built: two settings, off at first. The keyboard starts to record when it appears, and goes back to Apple's keyboard after inserting. The second one not on an unfolded iPhone Duo (F19) |
| R15 | A key hides the keyboard. If somebody still speaks, it first lets the text finish, for at most 2 s **Gone with that key (ADR-049)** |
| R16 | The app shows a welcome only while something has to be allowed, and gets the speech model there, too. After that, a small gear leads back to the setup, and the main view chooses model and theme. Details appear only where they are needed **Replaced by R25 and R28** |
| R17 | The operator chooses among themes for the keys. One of them is Matrix **Replaced by R24** |
| R18 | While the keyboard records, bars move with the voice. They need not show the exact loudness **Replaced by R24** |
| R19 | It works on the iPhone Duo, Air, 17 Pro, 18 Pro and 18 Pro Max with the newest iOS, today 27.2 |

The operator decided R1, R4 and R15 to R19 on 2026-12-13, and added the iPhone Air to R19 on 2026-12-14.

**Later, in this order.** More speech models in the app, first Nano (N4). A benchmark in the app: the operator reads known texts aloud, and the app compares the models (N3). Then test versions for up to five people through TestFlight, Apple's service for that (N5). TestFlight starts only after the operator has approved it explicitly.

Nice to have, without a date: a list of own words and replacements (N1, built as a part of R27), and "new line" as a spoken command (N2).

**Constraints.** iOS 27.2 is the minimum. Apple's notes say that it repairs a fault after which web recording stayed refused. No telemetry: the notes about times and memory stay on the phone and the operator's Mac. Nothing is published.

**Non-goals.** Letter keys, other iPhones, older iOS versions, App Store rules, iPad layouts, accounts, cloud recognition, translation, and rewriting by a language model.

## Options

### A. The keyboard does everything

The keyboard records through the web view, runs the model in its own process and types the text.

### B. The app records, the keyboard is a remote control

The operator opens the app once. It keeps a muted microphone session alive in the background. The keyboard sends start and stop, and the app transcribes. Most dictation keyboards worked like this until November 2026.

### C. The keyboard records, a helper process holds the model

Like A, but the model runs in a second extension of our app, of the kind `com.apple.AudioUnit-UI`. One project reports that this kind has no hard memory limit ([KeyVox](https://github.com/macmixing/keyvox)).

### D. No keyboard: the Action button and the clipboard

The Action button starts recording in the app, and the operator pastes the text.

### E. Start from parakeet-keyboard

The project in F2 is MIT licensed, has one dictation button and runs an English Parakeet model in the keyboard.

| Requirement | A | B | C | D | E |
|---|---|---|---|---|---|
| R1, R4 one row, live words in the field | Yes | Only with the permission in F8 | Yes | **No** | To be added |
| R2 no app switch | Yes | Only after opening the app | Yes | Yes, but the text must be pasted | Yes |
| R3 offline | Yes | Yes | Yes | Yes | Needs care, its package contains a downloader |
| R8 fits in memory | Phones with 177 MB | Every phone | Probably every phone | Every phone | As A |
| Depends on undocumented behavior | F2, F5 | F9 | F2 and the helper | None | F2, F5 |
| Work | Medium | Medium | Large | Small | Medium |

**Recommendation: A.** It is built, and the operator's iPhone has confirmed it (Q2 to Q6). B is built only if iOS closes this route.

- **B alone loses** because it needs the jump that the operator wants to avoid and keeps a microphone session open all day.
- **C loses for now** because it adds a third process. It becomes interesting if one of the target iPhones has the 77 MB limit or if F5 ends.
- **D loses** because it does not put text into the field.
- **E loses** because most of the work would be new anyway, and its speech package brings 138,700 lines that we would have to trust.

## Design

### Parts

| Part | Folder | Runs in | Job |
|---|---|---|---|
| Core library | `Core/Sources/YatCore` | App, keyboard, Mac | Speech model, windows, live typing, text rules, clean-up, journal, history, memory guard, settings, rules of the setup, events. No interface and no networking code |
| Download library | `Core/Sources/YatDownload` | App | Fetches and checks the model. The keyboard does not link it |
| Effects | `Core/Sources/YatEffects` | App, keyboard | The seven moving effects that stand in the place of the keys while somebody speaks, their colors, and how loud the voice is (ADR-028) |
| Look | `Look` | App, keyboard | The row of keys, and what takes its place while somebody speaks. The app shows both as a preview |
| Keyboard | `Keyboard` | Keyboard | Web microphone, what the keys do, the way into the text field |
| Emoji picker | `Vendor/ISEmojiView` | Keyboard | Shows the emoji. Others have made it, and it is part of this repository (ADR-049) |
| App | `App` | App | Setup, history and preferences, see the second document |
| Command-line tool | `Core/Sources/yat` | Mac | Reads recordings, measures word errors, replays live text |

### One dictation, step by step

1. **The keyboard appears.** It draws first, because iOS replaces a keyboard that is slow to draw. Then it loads the web page and the model. The page wakes Apple's sound process and opens the microphone for at most 10 s (ADR-044). A tap that comes before the page is ready is remembered.
2. **The operator touches Dictate.** Recording starts on touch-down, and the recording view takes the place of the keys (ADR-030). At the first sample that is not zero, its clock starts and the phone vibrates, because the operator may look elsewhere.
3. **Sound arrives.** The page sends 16-bit samples about 23 times a second. The keyboard converts them to 16,000 samples a second and appends them to a file in the shared folder, in pieces of 0.3 s (ADR-056).
4. **The model guesses.** After the first 0.6 s of sound, and after every further 0.3 s, the model reads the open window again. One read runs at a time, and sound that arrives meanwhile belongs to the next one.
5. **Words go into the field.** The keyboard types a word as soon as two guesses in a row agree on it, and corrects it when two later ones agree on another (see "Text"). With the live preview, the words stand in the keyboard instead (ADR-031).
6. **A window closes.** When the open window holds more than one read can take, it is cut at its longest pause, read a last time, and its text stays. The cost of a read therefore stays the same in a long dictation.
7. **The operator taps again.** The page records for up to 200 ms more, so that the last syllable is not cut. Then it closes the microphone, or keeps it open for up to 10 s for the next tap (ADR-044). Leaving the keyboard ends the dictation, too, and so does a minute without a voice. Sending the message also ends it, but not with the live preview.
8. **The final read.** At any stop, including automatic stops, guesses can no longer reach the field. The keyboard remembers the field and checks for a changed selection before insertion. The microphone can still send the last syllable. After it closes, the model finishes any outstanding windows and reads the open window once more. The first process to store a text owns delivery. The sound file is deleted after the write.
9. **The final text corrects the field,** from the first letter that differs. If the operator has left meanwhile, the text waits (see "Journal").

Letting go of the Dictate key does nothing. Each dictation has its own number, sound and text, so a new one can start while the last one is still being read. Texts are finished in the order in which the dictations were started.

### Interface

The keyboard is one row of keys (`Look/KeyRow.swift`). The keys are as high as those of Apple's keyboard on the same iPhone (F30), or a little lower or higher, as chosen in the app (ADR-067). iOS adds its own space below the keyboard, and usually above it, too (F20). So the keyboard itself adds only a little: 8 points above the row and at most 7 below it, see "Sizes" in the second document. In the first moment iOS makes the view much higher. The keys keep their height and sit at its bottom, so nothing jumps. The background is nearly invisible, but it is there, because iOS drops touches that land on nothing (F11).

The app offers three layouts (ADR-068). "All keys" is the standard: emoji, Dictate, delete and return. "Two pages" has the wide Dictate key on the first page. Emoji, delete, return and a key for the preferences of the app are on a second one. "No emoji" leaves out the emoji key. The second document says under "The keyboard before a dictation" where each key stands and how wide it is.

| Key | When it is there | What it does |
|---|---|---|
| Globe | Only where iOS draws none, among the target iPhones on the Duo (F19) | Goes to the next keyboard. Holding it shows the list. It is not there while somebody speaks (ADR-030) |
| Hide | Always | Hides the keyboard. If somebody still speaks, the text is finished first (R15, ADR-017). **Gone since ADR-049:** the emoji key is there now |
| Dictate | While nothing records, over the width that the others leave. Beside words on offer it is small | Starts a dictation, and says what there is to know. A stop key ends it (ADR-033) |
| Delete | While nothing records and no words are offered | Deletes a character. Held down, it goes on, and takes whole words after 20 characters |
| Cancel | While it records, at the left (ADR-033) | Ends the recording and takes the typed words back. If the dictation began at the place of this key or right beside it, the first tap only asks (ADR-069) |
| Undo | Beside delete after a cancel, until the next dictation begins or the operator leaves the keyboard | Makes a text of the cancelled dictation after all. **Gone since ADR-051** |
| Emoji | While nothing records. Not in the layout "No emoji", and in "Two pages" not while words are offered | Opens a picker above the row, and closes it (ADR-049) |
| Insert, discard | While nothing records and words wait that stand in no field (see "Journal"). Both keys take the place of delete and return, or of > in the layout "Two pages". Not while the emoji or the second page is open | Types these words here, or drops them |
| Return | While nothing records and no words are offered | Types a line break. Many apps send, search or go on instead, and the key shows the sign for that |
| More (>), back (<), settings | Only in the layout "Two pages", while nothing records and no words are offered | Go to the second page and back, and open the preferences of the app (F31, ADR-070) |

The [second document](2026-12-13-yat-yat-on-the-iphone.md) says what the keyboard shows while somebody speaks, and what the Dictate key says after that. While Full Access, the model or the permission for the microphone is missing, one line stands in the place of the keys. The same goes while iOS prepares the model (ADR-061). Only the globe on the Duo stays.

- **Bars and themes** are gone. Yat Yat's effects took the place of the bars (ADR-028), and all keys have iOS's color (ADR-042).
- **Quick fingers.** For 0.35 s after a recording has begun or ended, no key takes a touch, and for 0.5 s return and delete take none. Keys that appear at another moment wait, too, for 0.35 to 1 s, see "What reacts when" in the second document. Otherwise the second tap of a quick finger would end what the first one has begun, or hit a key that has only just appeared.
- **Apple's own microphone key** below the keyboard goes away when the keyboard sets `hasDictationKey` after it has appeared. Another project confirmed this on an iPhone ([LocalFlow #34](https://github.com/ajbarryiii/LocalFlow/pull/34)).

### Web microphone

- The web view is 2 by 2 points, almost transparent and inside the visible keyboard (F3). There is one per process, and it moves to the newest keyboard view. It loads its page only while somebody sees the keyboard. A page that was loaded earlier and does not answer within 1 s is replaced.
- The page is a file inside the keyboard, `Keyboard/Microphone.html`. Its address ends in `.invalid`, a name reserved so that it never resolves. Its content policy forbids every load, and the keyboard refuses every navigation after the first.
- **Every recording has a number.** It is part of every message in both directions. The page checks it after every wait and closes a microphone that is no longer wanted. The keyboard drops messages with another number.
- **Start limit.** The clock starts when the loaded page is asked for the microphone. If no real sound arrives within 3 s, or 8 s with a Bluetooth headset, the keyboard takes a new web view and tries once more. If a call or another app has the microphone, the page sees that when it opens it, and there is no second try. The keyboard never opens the app to record there.
- **Release.** The page confirms that the recording is over. If it does not within 2 s, the keyboard throws the page away, which closes the microphone in any case.
- **Interruptions.** A call, Siri, an alarm or a headset that is switched off can stop the sound. After 1 s without sound the keyboard says "Paused. Microphone in use", and the page tries to resume. After 6 s, or when WebKit ends the microphone for good, the dictation ends with the sound so far.
- **Nobody speaks.** After 60 s without a voice the dictation ends, because then somebody has forgotten the microphone. Anything louder than 0.02 counts as a voice. The softest of 78 dictations on the operator's iPhone reached 0.24.
- **Sign of life.** The keyboard sends one every second. After 3 s without it the page closes the microphone by itself.
- **Leaving.** The keyboard stops the recording 0.5 s after its newest view has gone, or at once when another app shows its keyboard (F25). It notices that by `viewWillDisappear`, by the end of the view's scene, or when iOS says that the app is out of sight (ADR-055). The first of them counts, because no single report comes in every case.
- **Other sound.** Music pauses while the keyboard records (F13), and nothing in the keyboard brings it back yet. One order worked once for others: the keyboard opens its own sound session before the recording, and tells other apps after it that they may go on. W5 tries it.

**How the keyboard learns which case holds.** It never tries to record directly (F1). Full Access, the model and the permission for the microphone come first: without them there is no key to tap (ADR-061). The app writes into the shared folder whether it may use the microphone, because a running keyboard keeps its old answer. After a tap, the first "no" to these questions decides:

1. Does the page know how to record? Not in Lockdown Mode.
2. Does iOS still allow the microphone? Not if somebody has taken the permission away since the app was open last. The keyboard asks once more with a new page before it believes a no.
3. Is the microphone free? Not during a call.
4. Does real sound arrive within the start limit?

In the simulator, debug builds can put a recording from the shared folder in place of the microphone, inside the same page. Release builds do not contain this code.

### Speech model

The model is Parakeet TDT 0.6B in the format of Core ML, Apple's machine learning library. It has four parts: sound features, encoder, decoder, and the step that joins them. The loop that runs the decoder is our own (`Core/Sources/YatCore/Speech/Parakeet.swift`).

- **Model choice.** The default is [Parakeet v3](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml), NVIDIA's original. [Parakeet Ultra](https://huggingface.co/FluidInference/parakeet-ultra-coreml) is the same model, trained further by Moondream, and can be added in the app (ADR-063). Both cover 25 European languages, detect the language themselves, and are licensed CC BY 4.0. `models.json` names their files and their checksums. Nano, in full Cohere Transcribe 2 Nano, comes later (ADR-021).
- **Placement.** The sound features run on the processor, the rest on processor and Neural Engine. The graphics chip is never used, because its memory is charged to the keyboard. The simulator uses the processor.
- **One place for the model.** It belongs to one actor, a Swift object that does one thing at a time. This actor has its own thread, because a first load can block for minutes. The model stays loaded as long as the process lives. If another one was chosen in the app, it takes over between two dictations. Every read releases its temporary objects.
- **Windows.** The model takes exactly 15 s at a time, so a window holds at most 14.5 s. It closes at the longest pause of at least 240 ms after 8 s, or else at the quietest 100 ms. The next window starts there, with fresh decoder memory. Windows never overlap. For the model, every window is a text of its own, with a full stop at its end and a capital letter at its start. So the sign and the capital letter at a cut come from a read that goes on behind the cut (ADR-027).
- **Silence at the end.** Every read ends with half a second of silence. With v3, that lowers the word errors in 5.4 hours of recordings from 2.16 to 2.11 %. But the model can make up words for it when the sound stops inside a sentence. So words that begin 80 ms or more after the end of the sound are dropped (ADR-026).
- **Empty reads.** Parakeet's usual failure is not an error but an empty or far too short text. If the text is empty, or has fewer than 60 % of the words that the last read heard in this window, the sound is read again. First it gets half a second of silence in front, then it loses its last 0.2 s. Words that were shown are never replaced by nothing.
- **Silence.** Parakeet can turn silence into words such as "Okay". Sound that stays below a low level (0.0013) or is shorter than 0.3 s is not read. The level comes from another project's iPhone and is checked with Q9.

### Long recordings and retries

The ten-minute limit bounds the journal at about 19.2 MB of mono 16-bit audio. `Writer` reads at most 14.5 seconds from it per batch. The recognizer can have up to one previous open window plus that batch (29 seconds, about 1.86 MB of Float samples). This bound describes the audio payload. Decoder buffers, temporary copies, text, the keyboard and WebKit need additional memory.

- A thrown preview error releases the transcript. Further audio stays in the journal until the microphone closes. Finalization starts again at the beginning in this case.
- A stopped or recovered recording advances through complete windows without publishing guesses. A failed batch gets one retry with the same buffered sound. Two failures release the transcript and model, leaving the journal for recovery.
- After a long pause, the prior room estimate can exceed the new voice level. Two audible stretches separated by a quiet gap allow a new read at the lower level. This is a heuristic and can miss an isolated soft word.

`WriterTests` exercises ten minutes with a deterministic reader and separately checks recovery after persistent recognition failures. A recorded-speech replay on a Mac checks the model. Neither measures peak memory of an iPhone keyboard under pressure.

### Memory guard

iOS itself reports the memory it counts against the keyboard, what is left, and what lies on the Neural Engine outside the count. The limits follow hex and the known reasons for F6 (`Core/Sources/YatCore/Speech/ModelGuard.swift`).

- **Before loading:** a limit of at least 131 MB, 60 MB free, 3 GB of free storage, and a test that iOS's folder for prepared models can be written. If it cannot, the whole model would be charged to the keyboard. The simulator reports no memory limit, which counts as unknown and allows loading. With less free storage, the keyboard loads the model in two cases. In the first one, iOS has prepared it already and needs no room for that. In the second one, somebody taps the Dictate key, which then says "Tap to try again".
- **After the first read,** which is one second of silence: at least 100 MB on the Neural Engine outside the count, and less than 60 MB more inside it. Otherwise the model is released. This process loads it again only after a tap on the Dictate key or when another model was chosen. Before that read, the first value can still be low.
- **Before each guess:** 26 MB free. Below that, live words stop, but the final text is still read. A memory warning is only noted: the model lies outside the count (F5), so releasing it would free little.
- **Endings.** The keyboard notes its phase in a small file: loading, or dictating. Hiding changes the note, so leaving the keyboard never counts. Each phase has its own counter. A finished load clears the first, a finished dictation clears both. Two endings in a row in one phase pause the model, and the app says why. It returns after a day, after an update of iOS or the app, after a tap on the Dictate key, or when another model is chosen.

### Text

A keyboard sees only part of the text (F18), and the host app or the operator can change it at any time. So the keyboard remembers what it has typed itself, and keeps to these rules (`Core/Sources/YatCore/Dictation/Typing.swift`):

- **Only what two guesses agree on.** A word is typed when two guesses in a row have it at the same place (ADR-024). A full stop or comma at the end of a guess is left out, because for the model every sentence ends where the sound ends. But after three equal guesses somebody has paused, and the last word gets its sign.
- **Only its own words are corrected,** and only while the cursor is right behind them and nothing is selected. The keyboard deletes back to the first letter that differs and types the rest. If two guesses agree on a correction but not yet on the words behind it, it waits. Otherwise those would be gone for a moment.
- **After any other change,** what is there stays as it is, and the next words go to the cursor. This also holds when the operator moves on to another field.
- **A sent message ends the dictation.** When the field that held the typed words is suddenly empty, the app has sent them. The keyboard also looks 100 ms after every guess, because iOS does not report the keyboard's own words. Another field that is empty does not count. Sent words are not typed or offered again.
- **No live words** in a field that does not show the keyboard its text, in an app that never shows what was typed, or while text is selected. There the whole text comes at the end.

The text also fits into what is there already (`Core/Sources/YatCore/Dictation/Insertion.swift`):

- A space is added when the text before needs one, and one after when a word follows.
- In the middle of a sentence, the first word gets a small letter only if it is on a short list, such as "and", "the", "und" or "aber". This is safe for names and for German nouns.
- A single full stop at the end is dropped when text follows on the same line, and in fields of one line, such as a name, a search or an address. The keyboard recognizes these by their return key or the keyboard they ask for.
- Line breaks in the dictated text become spaces.

### Journal

Every dictation has its own files in the shared folder, named by its ID (`Core/Sources/YatCore/Journal/Journal.swift`). All folders of app and keyboard are excluded from backups, and the web view keeps nothing on disk.

| File | Written by | Meaning |
|---|---|---|
| `<id>.pcm` | The keyboard that records | The sound, 32 KB per second. Appended while the operator speaks |
| `<id>.cancelled` | The keyboard that records | The same sound under another name, after a cancel. Nobody reads it. Undo gives it the old name back. If iOS ends the keyboard before it has deleted this, the next cleaning up does, after an hour. **Gone since ADR-051:** a cancel deletes the sound at once |
| `<id>.typing` | The keyboard that types | What it has typed into the field so far, and up to 40 characters that stand before it. With it, another keyboard can complete the text. Gone with the text |
| `<id>.draft` | The keyboard that reads the sound | A text that is still being written. It has an ID of its own and becomes the next file in one step |
| `<id>.json` | The keyboard that reads the sound | The final text, as a new file that must not exist yet |
| `<id>.claimed` | A keyboard, as a new file | A claim: this text is about to be inserted |
| `<id>.done` | A keyboard | Inserted or discarded. Sound and words are deleted at once. This mark stays, because a frozen process can still come back with a text |

- **The first text wins.** A frozen process can wake up after another one has read its sound. Creating the text file then fails, and the late text is dropped. File locks would be simpler, but iOS ends the process for them (F17).
- **Left-over sound** is a sound file without a text that nobody has written to for 10 s. While a process waits for the model or reads, it renews the file's date every second. The next keyboard reads left-over sound. A sound file beside a text is deleted unread. A file the original writer knows is truncated carries the extended attribute `com.yatyat.incomplete` and stays out of recovery until cleanup.
- **The text completes itself** when the document identifier still matches and the typed words stand right before the cursor. If the same draft returns with a new identifier, matching words can shorten an Insert offer but cannot authorize an edit. This needs no tap, and it also works when iOS has ended the first keyboard or dropped the last typed words. It never happens while somebody speaks or while iOS swaps the field (F24). If little text stood before the words, nothing else may stand there now, because another message can end with the same word.
- **Anywhere else, the words are offered.** Only the operator knows whether they belong there. The keyboard shows Insert and discard, with the words that stand in no field yet. Nothing goes in without a tap, and a tap need not wait for a claim.
- **Before inserting by itself,** the keyboard checks that it was never hidden since the dictation began, and that this is the field where the newest words went. iOS numbers the fields with a `documentIdentifier`, and a number that is missing both times counts as the same. Then the keyboard creates the claim. This fails if the claim exists, so two processes cannot insert the same text.
- **After inserting,** it waits 100 ms. If it is still on screen then, the text has arrived, and it marks the dictation as done. A claim without this mark may not have arrived (F12), so its text is offered again.
- **Cleaning up.** When the app or a keyboard process starts, it deletes everything older than seven days, and all waiting texts but the newest 50.

### The app

The app shows the last texts. Besides that, it is for what iOS lets only an app do, and for what the operator chooses once: speech model, look and text clean-up. It does not record and shows no diagnostics (ADR-019). Its pages and its setup are in the [second document](2026-12-13-yat-yat-on-the-iphone.md), under "The app" and "The setup".

Before a download, the app checks that the missing part and 3 GB more fit on the iPhone, because iOS needs room to prepare the model. One download runs at a time, and it goes on with what is there already.

If iOS closes the web route, wave W6 adds the remote control of option B. Its details are designed then.

### Who owns what

| State | Belongs to | Others |
|---|---|---|
| Model files | App, or the Mac over cable | The keyboard reads them. Each model has a folder with its ID, such as `models/v3`. After a download it appears in one step, when every file was checked. It never moves, because iOS prepares a moved model again |
| Loaded model | One actor per keyboard process | None |
| Current dictation and web view | One object per keyboard process | The newest keyboard view shows them |
| Journal | The keyboard processes, see above | The app deletes what is old |
| Settings | App writes `settings/settings.json` | The keyboard reads them when it appears, every 2 s while nobody speaks, and at each tap. The second document lists them |
| History | The keyboard processes, in `history` | The app shows it, and deletes it when the operator wants that. See the second document |
| What only the keyboard knows | The keyboard processes, in `settings/keyboard.json` | The app reads it for the setup (ADR-038) |
| Notes about endings | The keyboard processes, in `endings/keyboard.json` | The app clears them when another model is chosen |
| Events | Each process appends to its own file | `script/events` fetches both |

### When something fails

| Failure | What happens |
|---|---|
| Full Access is off | One line in the place of the keys says so (ADR-061, ADR-062) |
| Microphone not allowed | The same, and the line leads to the app. If somebody switches it off later, the Dictate key says so until the app has been open again |
| A call or another app has the microphone | "The microphone is taken", "By a call or another app" |
| The microphone does not start for another reason | One more try with a new page. Then "The microphone did not start", "Tap to try again". The events have WebKit's own name for the reason |
| Lockdown Mode | "No microphone", "Lockdown Mode is on" |
| Model missing | One line in the place of the keys leads to the app (ADR-061) |
| Model not loadable | The Dictate key says so, and a tap on it tries again. The app names the reason, such as too little free storage |
| A download breaks off, brings a wrong file or does not fit | The app asks only for the missing part next time. A file with a wrong checksum is deleted, and the app says which one. Without enough free storage it does not begin, and says how much it needs |
| The phone locks, or the keyboard hides while recording | The recording stops. What was said until then is kept. Its text completes itself in the same place, or is offered |
| iOS ends the keyboard | iOS shows Apple's keyboard instead. In the simulator, one tap on the globe brings ours back, sometimes a second one. The next process reads the sound file, and completes or offers the text |
| iOS has deleted the prepared copy of the model | It is prepared again, and after 3 s the line with the bar takes the place of the keys |
| A read throws an error twice | The sound is kept, and the model is loaded again. Every keyboard process then tries to read it at most three times |
| The sound cannot be stored, for example on a full iPhone | The keyboard buffers up to a minute and stops capture when that buffer fills. It retries for another minute after stopping. If the save still fails, the key says “Couldn’t save audio”. An earlier saved portion may be recoverable. If the original writer detects a truncated file, it sets it aside until the usual seven-day cleanup so another process cannot treat the fragment as complete |
| Nothing was heard | The Dictate key says "Nothing heard", and typed words are taken back |
| The web process ends | Before the first sound, the keyboard tries once more with a new page. Later, the dictation ends with the sound so far, and a new page is loaded |
| Nobody speaks for a minute, or a dictation reaches 10 minutes | It ends as if the operator had tapped |

## Migration

There is no data to move: only the operator has used the first versions, and they delete the app when its files change. Each wave leaves the default branch working, and rolling one back means reverting its pull requests.

| Wave | Delivers | State |
|---|---|---|
| W1 | Project, test command, web microphone, and the scripts that install the app on an iPhone and fetch its events | Built |
| W2 | Speech model in the core library, windows, command-line tool | Built |
| W3 | Dictation into the text field, and what keeps words safe when iOS ends the keyboard: journal, memory guard, cancel and undo | Built. The undo is gone since ADR-051 |
| W4 | The low row of keys and the app: welcome and setup, model download, themes | Built. W11 to W13 have replaced its look. The operator has tried the download on their iPhone Duo and iPhone Air |
| W5 | Daily use: music, long dictations, other host apps, the other target iPhones | Open. Done when the open questions below are answered |
| W6 | Remote control of the app (option B) | Only if iOS closes the web route |
| W7 | More speech models in the app, first Nano | v3 and Ultra are there (ADR-063). Nano comes later. Each has to stay within the limits of the test table, and Q4 and Q6 are asked again. For v3, both are answered |
| W8 | A benchmark in the app, with known texts that the operator reads aloud | Later |
| W9 | TestFlight for up to five people | Only after the operator has approved it explicitly |

### Setting up an iPhone

1. Connect the iPhone by cable, tap "Trust", and switch on Developer Mode, which restarts it.
2. Turn off automatic iOS updates as long as questions below are open.
3. Run `script/device`. It signs and installs the app, and copies the speech model over the cable. If more than one iPhone is connected, say which one you mean, here and in step 7: `IPHONE=Air script/device`.
4. Open the app and follow its setup: the microphone, and the keyboard with Full Access. The speech model is there already.
5. Wait on the screen "Getting ready". iOS prepares the model now (F7), and nobody can dictate before that. It takes about a minute on an iPhone Duo and half a minute on an Air. Then try the keyboard in the text field.
6. For long dictations, set Auto-Lock to 5 minutes. Low Power Mode sets it back to 30 s.
7. Dictate in Notes. Then run `script/events` (see "Observability").

## Test strategy

`script/test` runs everything on this Mac. Tests that need the model use files in an ignored folder. They fail, not skip, when the files are missing, so a green result always means that the model ran. "Simulator" means an iPhone 18 Pro with iOS 27.2 in a window of the Mac, and "Duo" the same for an iPhone Duo. Both are made new for every run. They and the tests on the Mac run side by side, in about 12 minutes.

| Requirement | Test | Where |
|---|---|---|
| R1 | One row with only the keys that belong there. Delete and return change the field, and delete goes on while held | `UITests/KeyboardTests.swift`, simulator, the first part also on the Duo |
| R1 | Offers fit on the narrowest iPhone, the return key shows what it does, and the second tap of a quick finger hits nothing | `KeyboardTests/KeyRowTests.swift`, Duo |
| R2 | The artificial microphone is louder than zero, and the page confirms the release. A stop 100 ms after the start releases the microphone too, twenty times. Hanging and failing starts get a second try, a call does not | `KeyboardTests/WebMicrophoneTests.swift`, Duo |
| R2, R4, R5 | A recorded sentence in Apple's Messages, with our app not running before and after: the text grows while the sentence plays, and in the end it is there once | `UITests/DictationTests.swift`, simulator |
| R3 | The keyboard's program calls none of Apple's network classes itself. The shipped page text, changed to contact a listener on this Mac, does not reach it, and reaches it without the content policy. The shared folders are excluded from backups | `script/check-iphone-build`, `KeyboardTests/WebMicrophoneTests.swift`, `Core/Tests/YatCoreTests/SupportTests.swift` |
| R3, R4, R12 | At most 2.3 % word errors in all 2,620 short recordings, 2.0 % in the 44 long ones, and 3 of 58 words in German sentences spoken by the Mac. No empty text. Replayed second by second, at most 0.2 % of guesses lose more than a fifth of the shown words, at most 0.5 % of the words before the last two change, and the memory grows by at most 20 MB. `script/test` takes a tenth of the recordings and allows 2.5 %, because a sample is less exact. Measured with v3, the default since ADR-063: 2.11 % in the short ones, 1.79 % in the long ones, and 2 of the 58 German words. No text was empty, no guess lost that much, 0.02 % of the words changed, and the memory grew by 2 MB. In the sample, it is 2.26 and 1.50 %. Measured with Ultra before that: 2.10 and 1.80 %, and after ADR-027 2.35 and 1.50 % in the sample | `script/speech`, Mac |
| R4 | Windows close in pauses, reads that hear too little are repeated, and words that begin after the sound are dropped | `TranscriptTests.swift` and `WindowTests.swift` in `Core/Tests/YatCoreTests`, unit |
| R4, R5 | Live typing: corrections, pauses, a moved cursor, sent messages, fields that show nothing. 300 random runs never delete what was not typed here. A table of texts around the cursor and the expected results | `TypingTests.swift` and `InsertionTests.swift` in `Core/Tests/YatCoreTests`, unit |
| R6 | Leave for the Home Screen or another keyboard while speaking: the text completes itself. Open another app: it is offered once and not inserted by itself. End the keyboard while it records and while it reads: the text is there once | `UITests/DictationTests.swift`, simulator |
| R4, R6 | The words follow the cursor, a sent message is recognized and another empty field is not, a text waits while the operator is elsewhere, and two keyboards never insert the same text | `KeyboardTests/DeliveryTests.swift`, Duo |
| R6 | A keyboard that ends before its model is loaded leaves the sound to the next one. Two readers of one sound store one text. An insertion that was never confirmed is offered again. Of a finished text only a mark stays. Files older than seven days go away | `WriterTests.swift` and `JournalTests.swift` in `Core/Tests/YatCoreTests`, unit |
| R7 | A local server that breaks off, sends everything again, or sends wrong bytes. A resumed download asks only for the missing part | `Core/Tests/YatDownloadTests/ModelDownloadTests.swift`, unit |
| R8 | Two endings while dictating pause the model, leaving twice while loading does not, and a finished load does not clear endings while dictating. Each limit one step above and below | `Core/Tests/YatCoreTests/ModelGuardTests.swift`, unit |
| R8 | iOS ends the keyboard twice while it loads: it pauses, and a tap on the Dictate key brings it back. Ending it while another keyboard is in use does not count | `UITests/DictationTests.swift`, simulator |
| R10 | `script/test` is the required check of every pull request | `.offline-katana.json`, Mac |
| R11 | An unsigned iPhone build and a check of its settings. On the phone, the questions below | `script/check-iphone-build`, Mac, then iPhone |
| R8, R13 | After five changes to Apple's keyboard and back, at most two keyboard views still have keys. To be written: 20 dictations and one of 5 minutes in one process, with at most 20 MB growth and every text once | `UITests/KeyboardTests.swift`, simulator |
| R6 | Without Full Access, one line in the place of the keys says so | `UITests/KeyboardTests.swift`, simulator |
| R7 | The app gets the model from this Mac, and the keyboard uses it | `AppTests.swift` in `UITests`, simulator |
| R19 | On the Duo: the web microphone, the parts of the keyboard, the row of keys, and every way of leaving it while it records | `script/test`, Duo |

How the requirements from R20 on are tested is in the second document. In the simulator, a test deletes the prepared model, and iOS prepares it again in some seconds. How an iPhone does that for its Neural Engine, nothing on this Mac can test.

### Questions only the iPhone can answer

`script/events` answers Q2 to Q7 and Q9 from the events of the phone. The operator counts the rest. The answers are from the iPhone Duo with Ultra, and those to Q4, Q5 and Q6 also with v3. For the iPhone Air, see "What the iPhone showed".

| # | Question | Yes | No, and then | State |
|---|---|---|---|---|
| Q1 | Can the team sign it? | `script/device` ends without an error and prints the expiry date | Apple's error text decides | Yes |
| Q2 | Does the keyboard hear? Ten taps in Notes with the app closed, each after the keyboard has been open for 3 s | `mic.first_sound` within 1,200 ms of the touch, at the first attempt, in at least 9 | Slower but always there: usable. `mic.failed`: build W6 | Yes, 68 of 73 |
| Q3 | Is there enough memory? | `process.start` with `limit_mb` of 131 or more | Install once with Apple's entitlement for a higher memory limit, which nobody has reported on in a keyboard. Then W6, which fits every phone | Yes |
| Q4 | Does the model stay outside the keyboard's memory? | `text.ready` with `neural_engine_mb` of 100 or more, and `used_mb` less than 60 above that of `process.start`. `peak_mb` stays 40 below the limit | Try another model, then iDiktat on the same phone to see whose fault it is, then W6 | Yes |
| Q5 | Is the prepared copy used? End the keyboard, open it again | `model.loaded` with `ms` under 2,000 | Up to 10 s is usable, because the keyboard says so meanwhile | Yes, 170 to 715 ms in five later loads |
| Q6 | Is it quick? Dictations of 10 s and of 60 s | `text.ready` with `ms` under 700 and `slowest_read_ms` under 2,000 | Guess less often, or use Apple's recognizer for the live words | Yes |
| Q7 | Is it stable? Twenty dictations with ten app switches | One `process.start`. `used_mb` of the twentieth at most 10 above the tenth | Find the leak first | The memory grew. Two repairs stopped that in the simulator. To be asked again on the iPhone |
| Q8 | Do words survive? Hide the keyboard right after speaking, and lock the phone while speaking | The text completes itself or is offered. Within 5 s of hiding, the orange dot in the status bar is gone | Dot stays: close the page already when the keyboard hides | Open |
| Q9 | Is the silence level right? Three silent taps, three quiet words | `text.ready` with 0 `words` for all three silent ones, and with 1 or more for every word | Choose the level from the logged `loudest_level` | Open |
| Q10 | Does live typing work in the apps the operator uses? One dictation in each of five apps, one of them in Airplane Mode, one with AirPods if the operator uses them | The words appear while the operator speaks, and the text is there once, five times out of five | Note the app | Open |
| Q11 | Does a long dictation work? Speak for 5 minutes without touching the screen, with music playing before | `text.ready` with `sound_s` of 300. The music is back within 5 s | Ended by the lock: change Auto-Lock. No music: start it by hand | Open. The longest so far took 138 s |
| Q12 | Do the two settings of R14 work? | Ten dictations with both on start by themselves and end on Apple's keyboard | Leave the setting off | Not built |
| Q13 | Does the app see the setup? Open the app after the last step | `process.start` or `setup.changed` in the events of the app with `microphone`, `keyboard` and `full_access` true | Let the keyboard's own report count for both (ADR-038) | Yes |

## Observability

- **From the Mac:** `script/events` copies the event files from a connected phone and prints the questions with the answers found.
- **The files:** `events/keyboard.jsonl` and `events/app.jsonl` in the shared folder, one event per line. Above 500,000 bytes, a file starts again, and the old one stays beside it. The same lines go to the system log of iOS.
- **Events of the keyboard:**
  - Process: `process.start` with phone model, iOS build, memory and earlier endings, `keyboard.shown` with Full Access, the number of keyboard views that still exist and how many of them have keys, `keyboard.hidden`, `memory.warning`
  - Microphone: `mic.start`, `mic.opened` with whether it is wireless, `mic.first_sound`, `mic.stop` with the reason, `mic.closed` with length and loudness, `mic.retry`, `mic.failed`
  - Web page: `web.ready` with the time until the page answered, `web.prepared` with the time that opening the microphone before the tap took, `web.opened` with whether it was open before the tap, `web.screen` (whether iOS keeps the screen on), `web.closed` with the blocks of sound that came, were empty or never came, `web.replaced` with the reason
  - Effect: `effect.ended` with the pictures that it drew, see "Observability" in the second document
  - Model: `model.loaded` and `model.failed`
  - Text: `text.ready` with time, memory and the number of words, `text.failed`, `text.inserted`, `text.waits`, `text.completed`
- **Events of the app:** `process.start` and `setup.changed` with the state of the setup, `setup.microphone`, `model.downloaded`, `model.download.failed`.
- **Never in the events:** sound, dictated text, or text from the host app. Sound and waiting texts are only in the journal, until the text is inserted or discarded. The history keeps the last 20 texts (R26).

## Risks and open questions

| Risk | Weight | Answer |
|---|---|---|
| The keyboard's memory grows, because iOS keeps old keyboard views | Seen on the operator's iPhone: 63 of 177 MB after 5.5 hours | Old views give up their keys, and the keyboard helps iOS to release them, see "What the iPhone showed". The guard stops live words when less than 26 MB are left |
| Apple closes the web route in an update | Possible at any time, high impact | W6. Automatic updates stay off as long as questions are open, and after each update Q2 and Q7 are asked again |
| iOS counts Neural Engine memory against keyboards | Announced for apps, high impact | The guard compares the values after the first read. Then option C, or W6 |
| Repeated endings of the keyboard (F6) | Seen once by others, and not in 5.5 hours on the operator's iPhone. There, iOS ended the keyboard once while it prepared the model | The guards above. Sound on disk, so an ending costs time and not words |
| Live typing goes wrong in an app | Likely in some app | The keyboard deletes only what it typed itself. Q10 |
| The other target iPhones behave differently | Unknown for 17 Pro, 18 Pro and 18 Pro Max. This keyboard has run only in their simulators. On the Air, the first text came as quickly as on the Duo, and iOS prepared the model faster | Q2 to Q7 on each of them |
| iOS no longer shows the app `AppleKeyboards` | Not documented, so possible | The keyboard's own report is enough (ADR-038) |
| Preparing the model takes from 11 s to about 3 minutes after each install, depending on the iPhone (F7) | Certain | Few installs. The app gets it done during the setup and after each update (ADR-046) |
| The signature ends after a year | Certain, in December 2027. The certificate that it was made with ends on the 1st, the signature itself on the 13th or 14th | Run `script/device` again |

| Open question | Who answers |
|---|---|
| Q7 to Q11 | Operator with the phone |
| Are the two settings of R14 still wanted? | Operator |
| Is the vibration at the first sound felt? By default, iOS leaves vibrations out while a microphone records | Operator |
| Is Nano better than v3 and Ultra for the operator's own voice? | Operator, with the benchmark (W8) |
| When may TestFlight start? | Operator |

## Decision records

All decisions are by the agent unless stated otherwise. All are from 2026-12-13.

**ADR-001: The newest iOS only.** Decided by the operator. Today that is 27.2, which also repairs the web recording (see "Constraints"). ADR-022 names the iPhones.

**ADR-002: Record in the keyboard through a web view.** The direct way is refused (F1), and the jump to the app is what the operator wants to avoid. The operator's iPhone has confirmed this route (Q2).

**ADR-003: Run the model in the keyboard's process.** It fits, because iOS does not count what lies on the Neural Engine (F5, Q4). It needs no background permission (F8). Alternative: option C.

**ADR-004: Own decoder on Apple's Core ML.** About 200 lines, and its word errors are in line with the published ones. The usual package, FluidAudio, would bring networking code into the keyboard. Cost: we had to repair the empty reads ourselves.

**ADR-005: NVIDIA's v3 as default, Ultra selectable.** Replaced by ADR-021, and back since ADR-063.

**ADR-006: Live text by reading again, no second model.** The same model writes the live words and the final text, so little has to be corrected. Heat and battery use on an iPhone are unmeasured. Alternative if it is slow: Apple's own recognizer for the live words only.

**ADR-007: Show words in the keyboard, insert once.** Replaced by ADR-015.

**ADR-008: Stop by hand.** People pause while thinking, so a pause does not end a dictation. Sending the message and leaving the keyboard do, because then everything is said. A minute without a voice does, too. Holding the key to talk is left out, because letting go before the microphone is open would lose the dictation.

**ADR-009: The model is downloaded or copied, not part of the app.** Including it would copy 632 MB at every install.

**ADR-010: Sound on disk while recording.** The most important guard: it helps whatever ends the keyboard.

**ADR-011: The remote control (option B) comes last.** It is a second product, built only if iOS closes the web route.

**ADR-012: No "Undo" after inserting.** Only a cancelled dictation can be brought back. The keyboard sees only part of the text (F18), so taking back a finished text could delete too much. The delete key and the host app's own undo remain. Since ADR-051, a cancelled dictation cannot be brought back either.

**ADR-013: Ask iOS to keep the screen on, but do not count on it.** The web page can ask for that. iOS refused it in 6 of 86 recordings, when the page asked after opening the microphone. Now it asks before. Nobody has checked yet whether the screen then stays on, so R13 still names the Auto-Lock setting.

**ADR-014: Echo cancellation is on.** Without it, the operator's iPhone Duo delivers silence. Alternative: raw sound on the other target iPhones, where recording might start about 0.3 s earlier. That has not been tried yet.

**ADR-015: Live text goes straight into the text field.** Decided by the operator. Replaces ADR-007. There is no preview in the keyboard and no "Insert again". Cost: the keyboard has to correct text in a field that it sees only in part, with the rules under "Text". Changed by ADR-031: the preview is back, as a choice.

**ADR-016: One low row of keys.** Decided by the operator, with the keys of R1 and an undo key after a cancel. The agent added Insert and discard for one case, words that wait and stand in no field. Replaced by ADR-030, ADR-049 and ADR-068, and the undo key by ADR-051.

**ADR-017: A key that hides the keyboard.** Decided by the operator (R15). The agent made one exception: while the model is still loading, the key hides the keyboard at once, because loading can take a minute, and the text waits in the journal. The keyboard's own globe key follows the same rules, because it used to cut off the last words. Replaced by ADR-049. The globe needs no rule any more, because it is not there while somebody speaks (ADR-030).

**ADR-018: Bars that move with the voice.** Decided by the operator (R18). They are made to look calm, not exact. Replaced by ADR-028.

**ADR-019: A small app.** Decided by the operator (R16). It follows Apple's style and has nothing unnecessary. Therefore the agent left out a record button and a page with diagnostics. The agent put the download of the model into the welcome, because without a model the keyboard begins with an error. Replaced by ADR-028, and then by ADR-057 to ADR-060. There is still no record button and no page with diagnostics.

**ADR-020: Themes, among them Matrix.** Decided by the operator. The agent chose the other five. Replaced by ADR-042.

**ADR-021: Parakeet Ultra as default, Cohere Nano later.** Decided by the operator. Replaces ADR-005. Ultra makes fewer word errors than v3, and Nano even fewer (see "What the prototypes showed"). But Nano is another kind of model and needs code of its own, so it becomes an option later (W7). Replaced by ADR-063 for the default: v3 is the default again, and Ultra can be added.

**ADR-022: Five iPhones.** Decided by the operator: iPhone Duo, 17 Pro, 18 Pro and 18 Pro Max, and since 2026-12-14 the iPhone Air, always with the newest iOS. Nothing else is built for or tested.

**ADR-023: What comes later, and when others get it.** Decided by the operator, in the order under "Requirements". TestFlight starts only after the operator has approved it explicitly.

**ADR-024: Type only what two guesses agree on.** Otherwise something in the field would change 60 times a minute instead of 8. Cost: a word appears 0.4 s later. After three equal guesses the last word gets its sign, because 7 of 91 dictations on the operator's iPhone were sent while the microphone was open.

**ADR-025: How the app learns that the setup is complete.** It looks for the keyboard's event file (F22) and reads `AppleKeyboards` (F23). Both work on the operator's iPhone (Q13). Alternative: ask the operator to confirm each step, which costs a tap and can be wrong. Replaced by ADR-038.

**ADR-026: Drop words that begin after the sound.** The model sometimes makes them up for the silence that the code adds (see "What the prototypes showed"). Cost: 14 of 124 such words were real and are lost, too. None of 574 whole recordings had one.

**ADR-027: Signs at a cut come from a read that goes on behind it.** Before a window closes, all the open sound that one read can take is read once more. The words come from the read that ends at the cut, and only the sign and the capital letter there come from the longer one. Cost: one more read for each cut, and 3 of 637 real sentence ends at a cut are lost, before 2. Alternative: merging the words of overlapping windows, which loses whole passages.

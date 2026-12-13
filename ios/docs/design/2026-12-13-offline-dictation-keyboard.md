# YatYat: an offline dictation keyboard for iPhone

## Summary

**Problem.** The operator wants to dictate into any iPhone app with NVIDIA's Parakeet speech model, fully offline. Apple refuses keyboards direct use of the microphone, so most dictation keyboards send people to their own app and back.

**Recommendation.** The keyboard does everything itself. It records through a tiny hidden web page, which iOS 27 allows according to several projects, and runs Parakeet on the phone's chip for machine learning. This is the trick the operator had heard about. The app is only for setup, and records instead if the phone refuses this route.

**Status.** Approved by the agent on 2026-12-13, because the operator asked for a run without questions. The operator has not read it yet. In the simulator, a recorded sentence became text in Apple's Messages. Only the operator's iPhone can prove the real microphone, the memory limit and the speed, so a phone build comes first.

## Problem

The operator types on Apple's keyboard and wants a second keyboard only for speaking. It should have one huge microphone button and show the words as they are spoken. The finished text should land in the app they are using. It should use Parakeet, because they find it better than Apple's dictation, and no sound or text may leave the phone.

Nothing they can install does exactly this today. Apple's dictation cannot use another speech model. Keyboards in the App Store need an account, a cloud service or a jump to their own app. Two open-source projects come close: one has a single dictation button but shows no live words, the other carries a full letter keyboard.

Two limits of iOS make it hard to build:

- **A keyboard may not open the microphone.** The usual way around it is to jump to the app, record there, and swipe back. The operator named this jump as the thing to avoid.
- **A keyboard gets little memory.** iOS ends it without warning above 77 or 177 MB, depending on the phone. The speech model is 632 MB on disk.

Choosing the wrong way around these limits means building the product twice. This document therefore settles the route first.

## Current architecture

The repository holds a README and nothing else. This section records what the platform allows and what throwaway prototypes showed on 2026-12-13.

### Words used below

| Term | Meaning |
|---|---|
| Keyboard | The custom keyboard extension, a separate process that iOS starts inside other apps |
| App | The YatYat app that contains the keyboard |
| Host app | The app whose text field the operator is typing in |
| Full Access | The iOS switch "Allow Full Access" for a keyboard. Without it the keyboard cannot record or write shared files |
| Shared folder | The App Group container, a folder that the app and the keyboard can both use |
| Neural Engine | Apple's chip area for machine learning |
| Read | One pass of the speech model over a piece of sound |
| Window | The piece of sound that one read covers, at most 14.5 s |
| v3, Ultra | Two versions of Parakeet, see "Speech model" |
| hex | An open-source dictation keyboard. Many numbers below were measured by its authors |

### What iOS allows

"Documented" is Apple's own text or code. "Reported" is another project's test on an iPhone. Nothing here was tried on an iPhone by us.

| # | Fact | Kind | Source |
|---|---|---|---|
| F1 | iOS refuses direct recording in a keyboard: it "is an extension and doesn't have entitlements to record audio" | Documented, reported | [Apple](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard), [hex #1999](https://github.com/anomalyco/hex/pull/1999) |
| F2 | A web view inside the keyboard can record with the app closed, because Apple's web process opens the microphone. Apple does not document this | Reported on iPhone 13 Pro to 18 Pro Max, iOS 27 to 27.2.1, with good signs on 27.3 | [hex #1999](https://github.com/anomalyco/hex/pull/1999), [KeyVox #311](https://github.com/macmixing/keyvox/pull/311), [parakeet-keyboard](https://github.com/tgrozier25/parakeet-keyboard) |
| F3 | F2 needs Full Access, a microphone permission given once in the app, a microphone text in the settings file of both app and keyboard, and the web view in the visible keyboard. It fails in Lockdown Mode | Reported | same |
| F4 | The memory limit is 177 MB on iPhone 15 Pro Max, 16, 16 Pro and 17 Pro, and 77 MB on 13 Pro and 14 Pro Max. No reading from an iPhone 18 is known | Reported | [hex #2390](https://github.com/anomalyco/hex/pull/2390), [#2710](https://github.com/anomalyco/hex/issues/2710), [#2924](https://github.com/anomalyco/hex/issues/2924) |
| F5 | Model memory on the Neural Engine is not counted against a keyboard. With a model of this size, keyboards used 22 MB after loading and 56 to 96 MB while dictating. Apple's notes say the opposite for apps, so an update could end this | Reported, disputed | [hex #2390](https://github.com/anomalyco/hex/pull/2390), [iOS 27 notes](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes) |
| F6 | One iPhone 15 Pro Max ended a keyboard with a similar model 17 times in 16 minutes. The cause is unknown. That build had six known defects, and another project runs the same NVIDIA model on this phone "reliably for hours" | Reported | [hex #2924](https://github.com/anomalyco/hex/issues/2924), [iDiktat](https://github.com/cafe-megabyte/iDiktat) |
| F7 | After every install and every iOS update, iOS prepares the model again: 11 to 18 s on iPhone 17 Pro, 40 s on iPhone 16, 51 to 181 s on iPhone 18 Pro Max. After that, a new process loads it in 0.3 to 1 s. App and keyboard each need their own prepared copy | Reported | [FluidAudio #1022](https://github.com/FluidInference/FluidAudio/issues/1022), [#1179](https://github.com/FluidInference/FluidAudio/issues/1179), [hex #2390](https://github.com/anomalyco/hex/pull/2390) |
| F8 | An app in the background may no longer use the Neural Engine without a special permission. Xcode's own list offers it only to paid developer teams | Documented | [iOS 27 notes](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes) |
| F9 | A background app cannot start recording on a signal from its keyboard. It can continue with a microphone that it opened in the foreground and muted, shown for ten minutes | Reported | [dictus #799](https://github.com/getdictus/dictus-ios/pull/799) |
| F10 | A keyboard with Full Access can open its own app | Stated by an Apple engineer | [Apple forum](https://developer.apple.com/forums/thread/812091) |
| F11 | iOS passes a keyboard only touches that land on something drawn | Reported | [hex keyboard notes](https://github.com/anomalyco/hex/blob/main/ios/docs/keyboard.md) |
| F12 | Text inserted while the keyboard is off screen is lost, without an error | Reported | [hex keyboard notes](https://github.com/anomalyco/hex/blob/main/ios/docs/keyboard.md) |
| F13 | While the web page records, music and video of other apps pause, and they may stay paused afterwards. One remedy failed on an iPhone. Another worked once, with Spotify on an iPhone 16 Pro | Reported | [hex #3610](https://github.com/anomalyco/hex/issues/3610), [OpenWhispr](https://github.com/OpenWhispr/openwhispr) |
| F14 | Recording stops when the phone locks or the keyboard hides, and iOS freezes the keyboard seconds later. A keyboard has no public way to keep the screen on | Reported | [hex dictation notes](https://github.com/anomalyco/hex/blob/main/ios/docs/dictation.md) |
| F15 | A keyboard can start dictating when it appears and switch to the next keyboard afterwards. With only Apple's and this keyboard enabled, the next one is Apple's | Reported on iPhone 17 Pro | [Loqui](https://github.com/playground-gg/loqui) |
| F16 | iOS goes back to the previous keyboard when one is slow to draw, and Full Access can read as "off" for the first moments | Reported | [hex keyboard notes](https://github.com/anomalyco/hex/blob/main/ios/docs/keyboard.md), [iDiktat](https://github.com/cafe-megabyte/iDiktat) |
| F17 | iOS ends a suspended process that holds a file lock in a shared folder | Documented | [Apple](https://developer.apple.com/documentation/xcode/sigkill) |
| F18 | A keyboard sees only part of the text around the cursor, about 500 to 800 characters | Reported | [dictus](https://github.com/getdictus/dictus-ios) |

### What the prototypes showed

| Tried on this Mac | Result |
|---|---|
| Hidden web view in our keyboard, simulator | First sound 63 to 246 ms after the page had loaded, which took 1.3 to 2.4 s. This proves our code, not the permission: WebKit uses an artificial microphone there and skips the check |
| A recorded sentence through the same page, Parakeet in the keyboard, inside Apple's Messages with our app closed | The right sentence in the message field, 35 MB in the keyboard |
| Direct recording in our keyboard, simulator | Works, which is a false pass, because iPhones refuse it (F1) |
| New simulator set up by script, with Full Access on and off | The keyboard sees both states. Recording works in both, so the simulator does not enforce this rule either |
| Our own decoder on 2,620 recordings of human speech (LibriSpeech) | NVIDIA v3: 2.11 % word errors. Parakeet Ultra: 2.10 %. None empty, 40 ms per read |
| 44 recordings of 1 to 5 minutes, cut into windows at the longest pause | 1.8 % word errors. Windows that overlap lose whole passages: 2.8 to 21 % |
| Live text, read again after every second, 1,918 reads | Shown words were lost once with v3 and never with Ultra, after the repairs described under "Speech model". Without them, v3 returned nothing in 6 % of reads |
| The same recordings 30 dB quieter | The same word errors |
| 300 reads without releasing temporary objects | 235 MB more memory. With a release after each read, no growth |
| Eight ways to leave the keyboard while it records, on a simulator with a home button, and four of them on a large one | iOS reports them differently. After a swipe or our own globe key, `viewDidDisappear` can be missing. When the host app ends, only the scene is reported as disconnected |

The simulator cannot show the microphone permission, Full Access rules, the memory limit, the Neural Engine, automatic locking or background suspension.

## Requirements

| # | Requirement |
|---|---|
| R1 | The keyboard shows one dominant microphone button, a live text area, delete and return. It has no letter keys, and its height never changes between states |
| R2 | A tap records without leaving the host app, also when the app is not running. From touch to "Listening" takes at most 1.2 s in 9 of 10 taps on the iPhone, once the keyboard has been open for 3 s |
| R3 | Parakeet runs on the phone. The keyboard opens no network connection at all. The app uses the network only to download the model. Nothing goes into a backup |
| R4 | While the operator speaks, the keyboard shows the words, refreshed at least every 2 s on the iPhone. The last words, which may still change, are paler |
| R5 | After stopping, the final text appears in the field exactly once, with sensible spaces and capitals next to existing text |
| R6 | Spoken words are never lost without a message. If the keyboard hides, the phone locks, the field changes or the process ends, the sound is kept until its text exists, and the text is offered |
| R7 | The app installs the model with visible progress, checks the SHA-256 of every file, and resumes after an interruption. The Mac can also copy it over the cable |
| R8 | The keyboard checks its memory before it loads or reads. After two endings in a row in the same phase it stops trying and says so |
| R9 | The app can record by itself, and the keyboard offers that text for insertion. If the iPhone refuses the main route, the app records in the background and the keyboard controls it |
| R10 | One command builds everything and runs every test on this Mac, with no person involved |
| R11 | After the one-time steps on the phone, one command signs and installs, and one fetches the diagnostics |
| R12 | English works, and German without a language switch. German is the agent's assumption |
| R13 | A dictation can last 5 minutes, if the phone's Auto-Lock setting is 5 minutes or longer (F14) |
| R14 | Two settings, off at first: start when the keyboard appears, and go back to Apple's keyboard after inserting |

Nice to have: a list of own words and replacements (N1); "new line" as a spoken command (N2); test sentences that the operator records on purpose to compare both models (N3).

**Constraints.** iOS 27.2 is the minimum. Apple's notes say that it repairs a fault after which web recording stayed refused. No telemetry. Nothing is published. The signing team may be a free one.

**Non-goals.** Letter keys, App Store rules, iPad layouts, accounts, cloud recognition, translation, rewriting by a language model, and polish beyond clear and usable.

## Options

### A. The keyboard does everything

The keyboard records through the web view, runs the model in its own process and inserts the text.

### B. The app records, the keyboard is a remote control

The operator opens the app once. It keeps a muted microphone session alive in the background. The keyboard sends start and stop, and the app transcribes. Most dictation keyboards worked like this until November 2026.

### C. The keyboard records, a helper process holds the model

Like A, but the model runs in a second extension of our app, of the kind `com.apple.AudioUnit-UI`. One project reports that this kind has no hard memory limit ([KeyVox](https://github.com/macmixing/keyvox)).

### D. No keyboard: the Action button and the clipboard

The smallest version. The Action button starts recording in the app, and the operator pastes the text.

### E. Start from parakeet-keyboard

The project in F2 is MIT licensed, has one dictation button and runs an English Parakeet model in the keyboard. We would add live text and the multilingual model.

| Requirement | A | B | C | D | E |
|---|---|---|---|---|---|
| R1 button and live text | Yes | Yes | Yes | **No** | Live text to be added |
| R2 no app switch | Yes | Only after opening the app | Yes | Yes, but the text must be pasted | Yes |
| R3 offline | Yes | Yes | Yes | Yes | Needs care, its package contains a downloader |
| R4 fresh words every 2 s | Yes, unmeasured on an iPhone | Unlikely on a free team (F8) | Yes | No | As A |
| R5 text lands in the field | Yes | Yes | Yes | **No** | Yes |
| R8 fits in memory | Phones with 177 MB | Every phone | Probably every phone | Every phone | As A |
| Depends on undocumented behavior | F2, F5 | F9 | F2 and the helper | None | F2, F5 |
| Work | Medium | Medium | Large | Small | Medium |

**Recommendation: A**, with a record button in the app from the start, and B only if the iPhone refuses A.

- **B alone loses** because it needs the jump that the operator wants to avoid and keeps a microphone session open all day.
- **C loses for now** because it adds a third process. It becomes interesting if the phone has the 77 MB limit or F5 turns out wrong, and if W6 is not good enough.
- **D loses** because it does not put text into the field.
- **E loses** because most of the work would be new anyway, and its speech package brings 138,700 lines that we would have to trust. Its README was a good list of faults to test for.

## Design

### Parts

| Part | Runs in | Job |
|---|---|---|
| Core library | App, keyboard, Mac | Speech model, windows, text rules, journal, memory guard, events. No interface and no networking code |
| Download library | App, Mac | Fetches and checks the model. The keyboard does not link it |
| Keyboard | Keyboard | Button, live text, web microphone, insertion |
| App | App | Setup steps, model download, a field to try the keyboard, recording, diagnostics |
| Command-line tool | Mac | Reads recordings, measures word errors, installs the model for development |

### One dictation, step by step

1. **The keyboard appears.** It draws first, because iOS replaces a keyboard that is slow to draw. Then it loads the web page and the model. The page lists the microphones, which wakes Apple's sound process without opening one. In another project this step cut the first start from 1.9 to 0.5 s. A tap that comes earlier is remembered.
2. **The operator touches the button.** Recording starts on touch-down. The button says "Starting" until the first sample that is not zero, then "Listening", with a short vibration. The operator therefore never speaks to a closed microphone.
3. **Sound arrives.** The page sends 16-bit samples about 23 times a second. The keyboard converts them to 16,000 samples a second and appends them to a file in the shared folder.
4. **The preview runs.** After each further second of sound the model reads the open window again. One read runs at a time, and a preview that comes due meanwhile is skipped.
5. **A window closes.** When the open window holds more than one read can take, it is cut at its longest pause, read a last time, and its text stays. The cost of a read therefore stays the same in a long dictation.
6. **The operator taps again.** The page sends the sound it still holds, so the last syllable is not cut, and releases the microphone.
7. **The final read.** The model reads the open window once more. The text is tidied and stored, then the sound file is deleted.
8. **The text is inserted** if the keyboard is still on screen in the same field. Otherwise it is offered with an "Insert" button.

Letting go of the button does nothing. Each dictation has its own number, sound and text, so a new one can start while the last one is still being written. Texts are inserted in the order in which they were started.

### Interface

The keyboard is as high as Apple's: 253 points on most iPhones. Its content sits at the bottom, so nothing jumps while iOS lays it out. iOS draws the globe key below.

| Area | Content |
|---|---|
| Top, about 100 points | The last three lines of live text, large type. Only these lines are drawn, because a scrolling view cost 27 MB elsewhere |
| Bottom, about 104 points | Delete on the left, the microphone button over almost the whole width, return on the right |

| State | Button | A tap on it | Text area | Left key |
|---|---|---|---|---|
| Ready | Microphone, accent colour | Starts | The last text with "Insert again", until the next dictation | Delete, repeats while held |
| Starting | "Starting" | Cancels | Empty | Cancel |
| Listening | Red, moves with the sound level, shows the time | Stops | Live words, or "Preparing the model" with a clock while it loads | Cancel |
| Interrupted | "Interrupted" | Stops | Words so far | Cancel |
| Finishing | Microphone | Starts the next dictation | Words so far, pale | Delete |
| Text waiting | Microphone | Starts, and the text waits on | The text with "Insert" and "Discard" | Delete |
| Refused | Grey | Opens the app | The reason, and what to do | Delete |

Cancel ends the recording without inserting. "Undo" turns it into a text after all, until the next dictation begins or the operator leaves the keyboard. Then its sound is deleted.

An offer such as "Insert" ignores taps in its first 0.3 s. Otherwise the second tap of a quick finger would hit the offer that takes its place.

Apple's own small microphone below the keyboard should go away when the keyboard sets `hasDictationKey` after it has appeared. Nobody has reported this from an iPhone, and nothing depends on it.

### Web microphone

- The web view is 2 by 2 points, almost transparent and inside the visible keyboard (F3). There is one per process. It moves to the newest keyboard view. A page that was loaded earlier and does not answer within 1 s is replaced.
- The page is a string in the keyboard. Its address ends in `.invalid`, a name reserved so that it never resolves. Its content policy forbids every load, and the keyboard refuses every navigation after the first.
- **Every recording has a number.** It is part of every message in both directions. The page checks it after every wait and closes a microphone that is no longer wanted. The keyboard drops messages with another number.
- **Start limit.** The clock starts when the loaded page is asked for the microphone. If no real sound arrives within 3 s, or 8 s with a Bluetooth headset, the keyboard takes a new web view and tries once more. Then it shows the reason and a button "Record in the app". It never opens the app by itself.
- **Release.** The page confirms that the microphone is closed. If it does not within 2 s, the keyboard throws the page away, which closes it too.
- **Interruptions.** A call, Siri, an alarm or a notification tone can stop the sound. After 1 s without sound the button says "Interrupted" and the page tries to resume. After 6 s the dictation ends with the sound so far. A headset that is taken off counts as an interruption, too. If WebKit ends the microphone for good, the dictation ends at once with the sound so far.
- **Sign of life.** The keyboard sends one every second. After 3 s without it the page closes the microphone by itself.
- **Leaving.** The keyboard stops the recording 0.5 s after its last view has gone. It notices that by `viewWillDisappear` or by the end of the view's scene, whichever comes first, because no single report comes in every case.
- **Raw sound.** Echo cancellation, noise suppression and automatic gain are off, because a quieter recording did no harm in our test. A setting turns Apple's voice processing on, to compare on the phone.
- **Other sound.** Music pauses while the keyboard records (F13). W5 builds the order that worked once: the keyboard opens its own sound session before the recording, and tells other apps after it that they may go on.

**How the keyboard learns which case holds.** It never tries to record directly (F1). It asks in this order, and the first "no" decides:

1. Is Full Access on? Checked again for 5 s (F16).
2. Has the operator allowed the microphone in the app? The app writes its answer to the shared folder, because a running keyboard keeps its old one.
3. Does the page know how to record? Not in Lockdown Mode.
4. Does real sound arrive within the start limit?

A lasting reason is remembered for this phone and iOS version until the operator taps "Try again". A failed start is forgotten at the next tap.

In the simulator, debug builds can put a recording from the shared folder in place of the microphone, inside the same page. Release builds do not contain this code.

### Speech model

The model is Parakeet TDT 0.6B in Apple's Core ML format: four files for sound features, encoder, decoder and the step that joins them. The decoder loop is our own.

- **Model choice.** The default is [NVIDIA's Parakeet v3](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml), with the 8-bit encoder `Encoder_v2`. The older 6-bit file in the same place drops words. [Parakeet Ultra](https://huggingface.co/FluidInference/parakeet-ultra-coreml) can be selected instead. It is the same model with extra training by Moondream. Both cover 25 European languages, detect the language themselves, and are licensed CC BY 4.0.
- **Placement.** The sound features run on the processor, the rest on processor and Neural Engine. The graphics chip is never used, because its memory is charged to the keyboard. The simulator uses the processor.
- **One owner.** The model belongs to one actor with its own thread, because a first load can block for minutes. It lives as long as the process. Every read releases its temporary objects.
- **Windows.** The model takes exactly 15 s at a time, so a window holds at most 14.5 s. It closes at the longest pause of at least 240 ms after 8 s, or else at the quietest 100 ms. The next window starts there, with fresh decoder memory. Windows never overlap.
- **Empty reads.** Parakeet's usual failure is not an error but an empty or far too short text. If the text is empty, or much shorter than the last read of this window, the sound is read again with silence in front, then without its last 0.2 s. Words that were shown are never replaced by nothing. Every read ends with half a second of silence, which makes the text a little better but does not prevent empty reads.
- **Silence.** Parakeet can turn silence into words such as "Okay". A window below a low loudness is not read. The level comes from another project's iPhone and is checked with Q9.

### Memory guard

iOS itself reports the memory it counts against the keyboard, what is left, and what lies on the Neural Engine outside the count. The limits follow hex and the known reasons for F6.

- **Before loading:** a limit of at least 131 MB, 60 MB free, 3 GB of free storage, and a test that iOS's folder for prepared models can be written. If it cannot, the whole model would be charged to the keyboard. The simulator reports no memory limit, which counts as unknown and allows loading.
- **After the first read:** at least 100 MB on the Neural Engine outside the count, and less than 60 MB more inside it. Otherwise the model is released, and this process loads it again only after a tap on "Try again". Right after loading, the first value can still be low.
- **Before each read:** 26 MB free. Below that, previews stop. A memory warning is only noted: the model lies outside the count (F5), so releasing it would free little.
- **Endings.** The keyboard notes its phase in a small file: loading, or dictating. Hiding changes the note, so leaving the keyboard never counts. Each phase has its own counter. A finished load clears the first, a finished dictation clears both. Two endings in a row in one phase pause the main route and say why. It returns after a day, after an update of iOS or the app, or when the operator taps "Try again".

### Text

The final text goes in with one call. Nothing is typed into the field while the operator speaks.

- A space is added when the text before needs one, and one after when a word follows.
- In the middle of a sentence, the first word gets a small letter only if it is on a short list, such as "and", "the", "und" or "aber". This is safe for names and for German nouns.
- A single full stop at the end is dropped when text follows on the same line, and in search and address fields.
- In a one-line field, line breaks become spaces.

### Journal

Every dictation has its own files in the shared folder, named by its ID. All folders of app and keyboard are excluded from backups, and the web view keeps nothing on disk.

| File | Written by | Meaning |
|---|---|---|
| `<id>.pcm` | The process that records | The sound, 32 KB per second. Appended while the operator speaks |
| `<id>.cancelled` | The process that records | The same sound under another name, after a cancel. Nobody reads it. "Undo" gives it the old name back. If iOS ends the keyboard before it has deleted this, a later one does after an hour |
| `<id>.json` | The process that reads the sound | The final text. Written once, as a new file that must not exist yet |
| `<id>.claimed` | The keyboard, as a new file | This text is about to be inserted |
| `<id>.done` | The keyboard | Inserted or discarded |

- **The first text wins.** A frozen process can wake up after another one has read its sound. Creating the text file then fails, and the late text is dropped. File locks would be simpler, but iOS ends the process for them (F17).
- **Left-over sound** is a sound file without a text that nobody has written to for 10 s. While a process waits for the model, it renews the file's date every second. The next keyboard or the app reads left-over sound and offers the text. It is never inserted by itself. A sound file beside a text is deleted unread.
- **Before inserting,** the keyboard checks that its view is on screen and was never hidden since the start, and that the text field has the same `documentIdentifier`. That value can be missing; missing both times counts as the same. Then it creates the claim. Creating fails if the claim exists, so two processes cannot insert the same text.
- **After inserting,** in a later turn and still on screen, it marks the dictation as done. If R14 sends the operator back to Apple's keyboard, it does so right after the insertion. A claim without this mark is offered as "Insert again?".
- **A tap on "Insert" or "Insert again"** is the operator's decision. It needs no claim.
- **Waiting texts** are offered in every app, because the operator may have left the first one for good. Nothing goes in without a tap.
- **Cleaning up.** App and keyboard delete everything older than seven days when they start, and the journal keeps at most 50 texts. Finished texts go first, then those that wait longest.

### Recording in the app

The app has the same big button. Its text goes into the same journal, so the keyboard offers it with "Insert". This is the way out on every phone, and it shows whether a fault lies in the model or in the keyboard's microphone.

If the iPhone refuses the main route, wave W6 adds the remote control of option B. Its details are designed then. Three rules are fixed now. The app closes the microphone when the keyboard shows no sign of life for 10 s. It ignores commands that are old or were already handled. On a free team it must use the processor (F8), so live words may be missing.

### Who owns what

| State | Owner | Others |
|---|---|---|
| Model files | App, or the Mac over cable | Keyboard reads. Each version gets its final folder before the first load and never moves, because iOS prepares a moved model again. One small file names the active version and is replaced last |
| Loaded model | One actor per process | none |
| Current dictation and web view | One object per keyboard process | The newest keyboard view shows them |
| Journal | See above | |
| Settings | App writes | Keyboard reads when it appears |
| Events | Each process appends to its own file | App shows both |

### When something fails

| Failure | What happens |
|---|---|
| Full Access is off | Checked again for a few seconds, because iOS reports it late. Then the keyboard says how to turn it on |
| Microphone permission missing | The keyboard opens the app at that step |
| iOS refuses the web page although the permission is there | The keyboard tries once more, then shows WebKit's own name for the reason |
| Model missing or damaged | The keyboard says so and opens the app |
| The phone locks, or the keyboard hides while recording | The recording stops. What was said until then is kept, and its text is offered next time |
| iOS ends the keyboard | iOS shows Apple's keyboard instead. In the simulator, one tap on the globe brings ours back, sometimes a second one. The next process reads the sound file and offers the text |
| iOS has deleted the prepared copy of the model | It is prepared again, with the same message as after an install |
| A read throws an error twice | The sound is kept. Every keyboard reads it again by itself, at most three times, and offers the text |
| Nothing was heard | The keyboard says "Nothing heard" |
| The web process ends | Before the first sound, the keyboard tries once more with a new page. Later, the dictation ends with the sound so far, and a new page is loaded |
| A dictation reaches 10 minutes | It ends as if the operator had tapped |
| Lockdown Mode | The page reports that recording does not exist. The keyboard offers the app |

## Migration

There is nothing to migrate. The work ships in waves of one component each, about 600 lines written by hand. A wave that grows larger is split. Each wave leaves the default branch working, and rolling one back means reverting its pull request.

| Wave | Delivers | Gate before the next wave |
|---|---|---|
| W1 | In three pull requests (core library, web microphone, keyboard): project, test command, and a keyboard with the big button and the web microphone that shows sound level, time to first sound and memory. Scripts that install it on an iPhone and fetch its events | Tests pass three times in a row, each on a newly created simulator, and the keyboard reports Full Access there. The iPhone build compiles unsigned, and a script finds every needed setting in it |
| W2 | Speech model in the core library, windows, command-line tool | Word errors, live text and memory within the limits in the test table |
| W3 | In two pull requests. First dictation in the keyboard with live text and insertion, which is the proof of concept. Then what keeps words safe when iOS ends the keyboard: journal, memory guard, cancel and undo | The end-to-end test passes in Apple's Messages. If the iPhone is connected by then, Q1 to Q3 are answered first |
| W4 | App: setup steps, model download, model choice, recording, diagnostics | Download, damage and resume tests pass |
| W5 | Daily use: R14, music, long and repeated dictations, other host apps | The R13 and R14 tests pass |
| W6 | Remote control of the app (option B). Built when the iPhone refuses the main route, or when time remains | End-to-end test of this route passes |

Until the iPhone has answered, results are reported as "green in the simulator", not as done. If Q2 or Q3 is "no", W6 comes next, and the speech model and the app stay useful.

### The first morning with the iPhone

1. Connect the iPhone by cable, tap "Trust", and switch on Developer Mode, which restarts it.
2. Turn off automatic iOS updates until the questions below are answered.
3. Run the install script. With a free team, trust the developer in Settings once.
4. Open the app and allow the microphone.
5. Add the keyboard, then allow Full Access.
6. Set Auto-Lock to 5 minutes. Low Power Mode sets it back to 30 s.
7. Open the try field in the app with the new keyboard and wait for "Ready". iOS prepares the model now (F7).
8. Dictate in Notes. Then run the script that fetches the events.

## Test strategy

Tests that need the model use files in an ignored folder on this Mac. They fail, not skip, when the files are missing, so a green result always means the model ran.

| Requirement | Test | Level |
|---|---|---|
| R1 | The button covers at least a third of the keyboard, no letter keys, the same height in every state, delete and return change the field | Simulator |
| R2 | Tap without an injected recording: "Listening" appears, the artificial sound is louder than zero, and the page confirms the release. A stop 100 ms after the start releases the microphone too, twenty times | Simulator |
| R2, R5 | A recorded sentence in Apple's Messages, with our app not running before and after: the text is there once | Simulator, end to end |
| R3 | The keyboard's program calls none of Apple's network classes itself. The shipped page text, changed to contact a listener on this Mac, does not reach it, and reaches it without the content policy. Journal, events, models and settings are excluded from backups | Script, simulator |
| R3, R12 | All 2,620 LibriSpeech clips: at most 2.3 % word errors. The 44 long recordings: at most 2.0 %. No empty text. Generated German sentences: at most 3 of 58 words wrong, measured 2. The required check takes every tenth recording and allows 2.5 %, because a sample is less exact | Mac |
| R4 | Replay second by second: at most 0.2 % of reads lose more than a fifth of the shown words, measured 0 of 3,178. At most 0.5 % of settled words change, measured 0.03 %. In the simulator, a 10 s recording shows at least three different texts, and the last equals the inserted one | Mac, simulator |
| R5 | Table of texts around the cursor and expected results | Unit |
| R6 | End the keyboard while it records and while it reads. Hide it between stop and text. Change the field before the text is ready. Each time the text is offered once and not inserted by itself | Simulator |
| R6 | A keyboard that ends before its model is loaded leaves the sound to the next one. Two readers of one sound store one text. A claim without "done" is offered again. Files older than seven days go away | Unit |
| R7 | A local server that breaks off, sends wrong bytes or a wrong size. A resumed download asks only for the missing part. A model copied in by script loads | Unit, simulator |
| R8 | Two endings while dictating pause the route; leaving twice while loading does not; a finished load does not clear endings while dictating. Each limit one step above and below | Unit |
| R8 | iOS ends the keyboard twice while it loads: it pauses, and "Try again" brings it back. Ending it while another keyboard is in use does not count | Simulator |
| R9 | Text recorded in the app is offered and inserted by the keyboard. With W6: the same test as for R5, started by the keyboard | Simulator |
| R10 | One script on a newly created simulator, as a required check on every pull request | Mac |
| R11 | Unsigned iPhone build and a check of its settings. On the phone, the questions below | Mac, then iPhone |
| R13 | 20 dictations and one of 5 minutes: one process, at most 20 MB growth, every text once, read time at the end at most 20 % above the start. Showing and hiding the keyboard 50 times leaves one web view | Mac, simulator |
| R14 | Off: nothing starts by itself. On: the keyboard starts by itself, and Apple's keyboard is back after the text | Simulator |

Every other row of the failure table gets a unit or simulator test in the wave that builds it.

### Questions only the iPhone can answer

The order is the order of the morning. Every answer is in the events, or is counted by the operator.

| # | Question | Yes | No, and then |
|---|---|---|---|
| Q1 | Can the team sign it? | The install script ends without an error and prints the expiry date | Apple's error text decides |
| Q2 | Does the keyboard hear? Ten taps in Notes with the app closed, each after the keyboard has been open for 3 s | `mic.first_sound` within 1,200 ms of the touch, at the first attempt, in at least 9 | Slower but always there: usable. `mic.failed`: record in the app, then build W6 |
| Q3 | Is there enough memory? | `process.start` with `limit_mb` of 131 or more | Install once with Apple's entitlement for a higher memory limit, which nobody has reported on in a keyboard. Then record in the app and build W6, which fits every phone |
| Q4 | Does the model stay outside the keyboard's memory? | `text.ready` with `neural_engine_mb` of 100 or more, and `used_mb` less than 60 above that of `process.start`. In ten dictations, `peak_mb` stays 40 below the limit | Try Ultra, then iDiktat on the same phone to see whose fault it is, then W6 |
| Q5 | Is the prepared copy used? End the keyboard, open it again | `model.loaded` with `ms` under 2,000 | Up to 10 s is usable, because recording works meanwhile |
| Q6 | Is it quick? One dictation of 10 s and one of 60 s | `text.ready` with `ms` under 700 and `slowest_read_ms` under 2,000 | Preview only every 2 s, or Apple's recognizer for the preview |
| Q7 | Is it stable? Twenty dictations with ten app switches | One `process.start`. `used_mb` of the twentieth at most 10 above the tenth | Find the leak first |
| Q8 | Do words survive? Hide the keyboard right after speaking, and lock the phone while speaking | The text is offered afterwards. Within 5 s of hiding, the orange dot in the status bar is gone | Read the sound in the app. Dot stays: close the page already when the keyboard hides |
| Q9 | Is the silence level right? Three silent taps, three quiet words | `text.ready` with 0 `words` for all three silent ones, and with 1 or more for every word | Choose the level from the logged `loudest_level` |
| Q10 | Does the text arrive in the apps the operator uses? One dictation in each of five apps, one of them in Airplane Mode, one with AirPods if the operator uses them | The text is there once, five times out of five | Note the app |
| Q11 | Does a long dictation work? Speak for 5 minutes without touching the screen, with music playing before | `text.ready` with `sound_s` of 300. The music is back within 5 s | Ended by the lock: change Auto-Lock. No music: start it by hand |
| Q12 | Do the two settings of R14 work? Ten dictations with both on | Ten times started by itself, ten times back on Apple's keyboard | Remove the Emoji keyboard from the list, else leave the setting off |

## Observability

- **In the keyboard:** one line with the state and the reason when something is refused.
- **In the app:** a diagnostics screen with the last value for each question above and recent errors.
- **From the Mac:** a script copies the event files from a connected phone and prints the questions with the answers found.
- **The events:** `process.start` with phone model, iOS build and memory; `mic.start`, `mic.first_sound`, `mic.closed`, `mic.failed`; `model.loaded`, `model.failed`; `text.ready` with time, memory and the number of words, `text.failed`, `text.inserted`, `text.waits`; `web.replaced`.
- **Never in the events:** sound, dictated text, or text from the host app. Sound and texts are only in the journal, for at most seven days. Apple's own crash reports hold neither.

## Risks and open questions

| Risk | Weight | Answer |
|---|---|---|
| Apple closes the web route in an update | Possible at any time, high impact | Recording in the app, then W6. Automatic updates stay off until Q1 to Q7 have passed, and after each update Q2 and Q7 are asked again |
| iOS counts Neural Engine memory against keyboards | Announced for apps, high impact | The guard compares the values after the first read. Then W6, or option C if opening the app is too much |
| Repeated endings of the keyboard (F6) | Seen once by others | The guards above. Sound on disk, so an ending costs time and not words |
| Preparing the model takes minutes on the newest iPhones, after each install | Likely | Few installs, a clear message, recording works meanwhile |
| A free team's app stops opening after 7 days | Depends on Q1 | Run the install script again, or use a paid team |
| Not building it | Certain | The operator keeps switching apps or uses Apple's dictation |

| Open question | Owner |
|---|---|
| Which iPhone, and is the team paid? Q1 to Q12 | Operator with the phone, morning of 2026-12-13 |
| Is v3 or Ultra better for the operator's own voice? | Operator, with the model choice in the app |

## Decision records

All decisions are by the agent unless stated otherwise.

**ADR-001: The newest iOS only.** Decided by the requester. The agent chose 27.2 as the minimum, because of the repaired web recording.

**ADR-002: Record in the keyboard through a web view.** The direct way is refused (F1), and the jump to the app is what the operator wants to avoid.

**ADR-003: Run the model in the keyboard's process.** Reported to fit on recent iPhones (F5). It needs no background permission (F8). Alternative: option C.

**ADR-004: Own decoder on Apple's Core ML.** About 100 lines, and its word errors are in line with the published ones. The usual package, FluidAudio, would bring networking code into the keyboard. Cost: we had to find and repair the empty reads ourselves, which that package already handles.

**ADR-005: NVIDIA's v3 as default, Ultra selectable.** The operator asked for NVIDIA's model. With our repairs both make the same number of errors in our English tests. Independent tests favor Ultra: 4.58 against 5.24 % word errors in German and 4.26 against 4.83 % in English. v3 is the one reported to run for hours in a keyboard, while F6 happened with the multilingual choice, which can mean Ultra. A 4-bit version makes more errors and needs 350 MB on the processor.

**ADR-006: Live text by reading again, no second model.** It shows the same words that will be inserted. Heat and battery use on an iPhone are unmeasured. Alternative if it is slow: Apple's own recognizer for the preview only.

**ADR-007: Show words in the keyboard, insert once.** Typing into the field while speaking goes wrong in some apps.

**ADR-008: Stop by hand.** People pause while thinking. Holding the button to talk is left out, because letting go before the microphone is open would lose the dictation.

**ADR-009: The model is downloaded or copied, not part of the app.** Including it would copy 632 MB at every install. For the first morning, the install script can still put it inside the app, because neither the download nor the cable copy was tried on a phone.

**ADR-010: Sound on disk while recording.** The most important guard: it helps whatever ends the keyboard.

**ADR-011: The remote control (option B) comes last.** It is a second product, and the iPhone shows within minutes whether it is needed. This narrows success criterion 5 of the program.

**ADR-012: No "Undo" after inserting.** The keyboard sees only part of the text (F18), so it could delete too much. "Insert again" takes its place, and the host app's own undo should remove the text in one step.

**ADR-013: No wake lock.** A page can ask iOS to keep the screen on. The only report of success is from a simulator, which never locks. W1 tries it once on the phone and logs the result, but nothing depends on it.

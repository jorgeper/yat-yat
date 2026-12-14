# Yat Yat on the iPhone

**Status:** approved by the agent on 2026-12-13, after a review by a second agent and a check by a third. Changed on 2026-12-14, after the operator had tried the first version on their iPhone Duo in the night, and reviewed again by six agents. The operator decided on the colors, the frame around the recording view, the strip below the keyboard, the emoji key, the end of "undo", and what the keyboard shows while iOS gets the model ready. They judge the result.
**Goes on from:** [the design document of the iPhone keyboard](2026-12-13-offline-dictation-keyboard.md), called the first one here. Requirements (R), wishes (N), steps (W), decisions (ADR) and facts about iOS (F) are numbered on from there, so each number means one thing in this project.
**The original:** Yat Yat for the Mac, commit `e5f1909`, MIT License, © 2026 Jorge Pereira. Paths that begin with `yat-yat/` are in that repository.

## Summary

Two programs write down what somebody says: Yat Yat on the Mac, and this keyboard on the iPhone. The projects will become one, but before this work they looked and behaved like strangers. This document makes the iPhone version look and work like the Mac version. While somebody speaks, one of Yat Yat's moving effects takes the place of the keys. The app gets Yat Yat's settings, text clean-up, setup wizard, icons and name.

Two things stay Apple's. In the keyboard, the colors are those of iOS, because a keyboard cannot color the panel behind its keys. And the sizes are made for a thumb.

Everything still happens in the keyboard. We recommend drawing Yat Yat's look anew with Apple's own tools, in five steps.

Status: approved by the agent. Four steps are written and run on the operator's iPhone, the last changes only in the simulator.

## Problem

The operator dictates on two devices. On the Mac they use Yat Yat, on the iPhone this keyboard. The operator and the maintainer of Yat Yat want to merge the two projects, and everything shall look the same. Before this work it did not:

- **While somebody speaks,** the Mac shows a colorful wave, a timer and, if one wants, the words. The iPhone showed a wide key with bars.
- **Size.** The operator says about the keyboard: "First let's make sure that we adjust the padding. Currently it's still fairly big." They want to choose between compact, normal and big, as on the Mac.
- **The words.** On the iPhone they always went straight into the text field. The operator wants to choose between that and a preview in the keyboard.
- **The text.** The Mac removes sounds like "uhm", removes words said twice, and knows the user's own words. The iPhone did nothing of that.
- **Earlier texts.** The Mac can keep the last twenty. On the iPhone they were gone.
- **The first start.** The Mac leads through the setup one thing at a time, and goes on only when that thing works. The iPhone had one page with four steps.
- **Waiting.** After each installation, iOS needs about a minute to prepare the speech model. That happened in the keyboard, at the first dictation. And after each tap, opening the microphone took about a second, in which words were lost.
- **Name and icon** were different.

As long as that stays, every new feature has to be thought out and built twice, and the merge gets harder with each of them.

## Current architecture

The first design document describes all of it. Only these places matter here. A *guess* is what the speech model reads while somebody still speaks. The model is Parakeet by NVIDIA, in the version Ultra. The *panel* is the gray area that iOS draws behind every keyboard.

| Place | Before this work |
|---|---|
| `Keyboard/KeyboardViewController.swift` | Puts the keyboard on the screen. iOS makes a new one almost every time, and keeps old ones for hours. Its height is the height of the row, in every state |
| `Keyboard/KeyboardView.swift`, `Look/KeyRow.swift` | One row: globe (only where iOS draws none), hide, Dictate, delete, return. While recording, cancel takes the place of delete |
| `Look/DictateKey.swift`, `Look/SoundBars.swift` | The wide key. While recording it shows a stop sign and bars |
| `Look/Theme.swift` | Six themes. A theme holds both the colors and the kind of bars |
| `Keyboard/Status.swift` | A pure function: what the wide key says, and what is offered beside it |
| `Keyboard/KeyboardProcess.swift` | The one object per process. It connects everything, and looks at the settings every 2 s |
| `Keyboard/Delivery.swift` | Brings words into the text field: live, at the end, taken back, or offered later |
| `Keyboard/WebMicrophone.swift`, `Microphone.html` | iOS does not let a keyboard open the microphone, so a tiny hidden web page records for it |
| `DictationCenter` in the core library | The course of a recording, and how loud it is, about 23 times a second |
| `Writer` in the core library | Sound becomes text: a guess of the whole text so far about three times a second, then the final text |
| `Typing` in the core library | What to type and what to take back, so that the live words in the field follow the guesses |
| `Journal` in the core library | Every dictation as files, so that nothing is lost when iOS ends the keyboard. A text that stands in the field is deleted |
| `Settings` in the core library | One file in the folder that app and keyboard share. Only the app writes it |
| `App/` | A welcome page until everything is allowed, then two tabs: Model and Themes |

**What must survive.** Each of these rules was paid for with a fault. The new code keeps them:

| Rule | Why |
|---|---|
| Nothing that matters belongs to a view, and old views lose their keys | iOS replaces the keyboard's view all the time and keeps the old ones. Memory grew from 29 to 63 MB |
| Only the newest view counts | iOS does not always say that an old view is gone, and that view can keep its window. The microphone stayed open then |
| A view that comes while the last one is still there belongs to another app | The recording stops at once. Between two apps with open keyboards, iOS shows the new view first, and the old one hears of it 0.7 s later. Until 2026-12-14, a dictation went on there, and its text went into the other app |
| A view whose app goes out of sight is closed by the keyboard itself, if iOS has not done it | iOS often forgets that when another app starts. Later the app shows the old view again, and iOS drops everything that it types. Until 2026-12-14, whole texts got lost that way, and the microphone could stay open for a minute |
| While iOS swaps what it knows of the text field, nobody reads the field. Who needs it waits, for at most 1 s | iOS does that on another thread, just as the keyboard appears. Reading it then ended the keyboard twice on the operator's iPhone |
| The keys stand at the bottom with their own height | In the first moment iOS makes the view much higher |
| An almost invisible background over the whole area | iOS drops touches where nothing is drawn (F11) |
| Draw first, then load the page and the model | iOS replaces keyboards that start slowly (F16) |
| Dictate acts when the finger comes down | The time until it is lifted would be lost |
| No touch counts for 0.35 s after a change | Two taps within 0.2 s ended a dictation at once |
| "Starting" is not "listening" | Words spoken too early are lost |
| The page that records stays in the visible view, with a sign of life every second | WebKit records only for a page in a window, and the microphone must not stay open |
| Delete only what was typed here, and only right behind it | The field belongs to others |
| Sound goes to the disk before anything else happens with it, in pieces of 0.3 s. Every decision is a new file, and there are no locks | iOS freezes and ends the keyboard at any line (F17) |
| Never words in the event file, and never the network in the keyboard | Privacy |

**Two weaknesses** matter for new settings (tried on this Mac):

- One value in the settings file that cannot be read makes the whole file count as empty. The next change then writes the file without the others.
- If only the final text were cleaned, words could get lost. `Typing` counts words to find where it has to go on. After a line break by hand it counted too far, and typed nothing.

## Requirements

| # | Requirement |
|---|---|
| R20 | **Before a dictation,** the keyboard is one row: globe (only where iOS draws none), emoji, Dictate, delete, return. The keys look like Apple's own keys, in light and dark. They are 44, 50 or 60 points high, as chosen in the app (Compact, Regular, Large; Regular at first). On a low screen (iPhone sideways) they are 44 |
| R21 | **While somebody speaks,** the keyboard shows only Yat Yat's recording view: cancel, the red dot, the moving effect, the time and stop. It has no frame and no background of its own. With the tap on stop, the keys come back |
| R22 | **Two versions,** one switch in the app. *Text field* (at first): the words go straight into the field, and the keyboard never changes its height. *Live preview:* the words appear above the effect, and the field gets them at the end |
| R23 | No word is lost without a message (R6), and the final text stands in the field exactly once (R5). If iOS ends the keyboard while somebody speaks, the last 0.3 s can be missing (ADR-056). With the live preview, a text whose operator has left before the end is offered with "Insert", even in the same field. Nothing of it stands there, so nobody can tell whether it still belongs there |
| R24 | All seven effects of Yat Yat, with its proportions and its movement. Ribbon at first, as there. Their colors are the colors of iOS, one set for the light look and one for the dark one |
| R25 | The app has Yat Yat's pages General, Appearance, Models and Cleanup, with its texts, icons, colors and order. History takes the place of Hotkey |
| R26 | History keeps the last 20 texts on the phone, off at first. The app shows them, a tap copies one, and everything can be deleted. While it is off, it gets no text. What could not be inserted yet waits in the journal as before, for at most 7 days |
| R27 | The text is cleaned as on the Mac: filler words, words said twice, and a personal dictionary. The live words and the final text are cleaned in the same way. No German or English word disappears that somebody meant to say |
| R28 | The first start is Yat Yat's setup wizard: Welcome, Microphone, Keyboard, Model, Try it. The setup goes on when the fact of a step is true. Every step can also be put off. The setup can be run again. If the microphone, the keyboard or the model is missing later, a banner leads to the right step |
| R29 | The app and the keyboard are called Yat Yat and have its icons |
| R30 | A changed setting counts from the next dictation on, or when the keyboard appears again. A value that cannot be read gets its standard, and the others stay |
| R31 | The app follows the text size, VoiceOver, "Reduce Motion" and "Increase Contrast" of iOS. In the keyboard, every key has a name for VoiceOver, and "Reduce Motion" keeps the dot still |
| R32 | The recording view costs at most 10 % of one processor core and 10 MB of memory on the iPhone |
| R33 | Every screen is compared with a picture of its original. Every difference has a reason in this document |
| R34 | **Smooth.** The effect draws 60 pictures a second, 30 with "Reduce Motion". Keys that are there before and after a change do not move. No key waits for a computation |
| R35 | **No waiting in the keyboard.** Usually the microphone hears within 0.1 s after the tap. The model is prepared during the setup, and after each update by the app itself |
| R36 | **While iOS prepares the model after an install or an update, the keyboard has no keys.** One line says that this happens once and asks to wait, and a thin bar shows how far it is. Only the way to another keyboard stays. If the model is missing or cannot be loaded, the keys stay, and the wide key says why |
| R37 | **Emoji.** A key opens a picker above the row, and a tap types the emoji. The picker is a ready-made component |
| R38 | **Memory does not grow with use.** After an hour or a hundred openings, the keyboard needs no more than after the first few. The same goes for what iOS keeps on the disk for it |

**Wishes,** after everything else: N6 sound cues. N7 the hidden extras of Yat Yat. N8 reading the last recording again. N9 our Matrix look as an eighth effect.

**What this replaces.** R20 to R22 replace R1 and R4, R25 and R28 replace R16, and R24 replaces R17 and R18. R27 fulfils the wish N1 (own words). R35 makes R2 (how fast a recording starts) stricter. R15 (hiding lets the text finish) goes, because there is no key for hiding any more.

**Constraints.** Everything stays in the keyboard, and the app never records. No new use of the network. The newest iOS on iPhone Duo, 17 Pro, 18 Pro and 18 Pro Max.

**What iOS keeps for itself.** It draws the panel behind the keys, and a keyboard can neither color it nor look through it. Everything that a keyboard draws outside its own area is cut off. Above our keys iOS adds nothing or 18 points on the iPhone 18 Pro, and 13 on the Duo. Below them it adds 75 and 32, for its own globe and the line at the bottom edge. Apple's keyboard leaves 39 free there on the Duo, so the operator decided to keep the strip.

**Not wanted.** Yat Yat's twelve colors, our six themes and every other choice of colors for the keyboard (ADR-042). What an iPhone cannot do or does itself: hotkey, menu bar, start at login, updates, uninstalling, choosing a microphone. The question whether to paste into another app, because our keyboard never writes into another field than the one in use. Rewriting texts with Ollama, a program that runs language models on a computer. Own themes as CSS files. Yat Yat's Whisper models, which need another decoder than ours. Its Parakeet V3 in full precision (2.5 GB): our keyboard cannot run that file, and the part of the chip that runs our models computes with half precision anyway. Anything that only Yat Yat for Windows has. Code that moves data from older versions (ADR-048). An emoji keyboard of our own (ADR-049).

## Options

| | A: only the recording view | B: draw it anew | C: use Yat Yat's web code | D: Apple's parts in its colors |
|---|---|---|---|---|
| **What** | Keep the app. The keyboard gets the recording view and the effects | Everything of Yat Yat's look as own views, on Apple's frameworks | Show its HTML, CSS and TypeScript in web views, in the app and in the keyboard | As B in the keyboard. In the app Apple's lists and controls, tinted |
| R20 to R24 keyboard | Yes | Yes | A second web page beside the one that records, loaded before the first tap | Yes |
| R25, R33 looks the same | No | Yes. The port of the effects differs by less than 2 of 255 steps of brightness on average, one of them by less than 5 | Yes, by itself | Recognizable, but cards, buttons, badges and spacing are Apple's |
| R31 text size, VoiceOver | As before | By hand, with Apple's text styles and labels | Poor in a web page | By itself |
| R32, R34 cost | 0.2 to 0.5 ms for a picture on the Mac | As A | A second web process and its memory | As A |
| One code for both projects | No | No, but the same names, numbers and rules | Yes | No |
| Work | About a third of B | All five steps | Little for the app, much for the bridge to the keyboard | A little less than B |

**Recommendation: B.** The operator wants everything to look the same, which rules out A and D. C is tempting, because the projects will merge. But iOS ends keyboards that need too much memory, and one web process is already there for the microphone. The app would feel like a web page: wrong text sizes, no swipes, and nothing that VoiceOver expects.

D was what our notes on the settings recommended. B takes the best of it: own cards, rows and buttons, but Apple's menus, text fields and dialogs inside them, and Apple's text styles everywhere.

## Design

### How it goes together

```
App                                         Shared folder                     Keyboard
 Pages ── write ──────────────────────────> settings/settings.json ────────> size, effect, version, clean-up
 History page <── reads ─────────────────── history/<id>.json <──────────── Writer, when a text is ready
 Setup, banner <── read ─────────────────── settings/keyboard.json <─────── report: it was on the screen, the model

Keyboard, one dictation
 appears ─> web page opens the microphone and waits, for at most 10 s
 tap ─> DictationCenter ─> microphone ─> sound ─┬─> Loudness ─> effect
                                                └─> Writer ─> guess ─> Cleanup ─┬─ text field:    Typing ───> field
                                                                                └─ live preview:  LiveWords ─> words above the effect
 stop ─> keys come back
      └─> Writer ─> final text ─> Cleanup ─┬─> History (if it is on)
                                           └─> Delivery ─> field
```

### What becomes of everything in Yat Yat

| On the Mac | On the iPhone |
|---|---|
| Recording box with effect, dot, timer, live text, "Writing" figure, "Nothing heard" | **Same parts and order,** in the keyboard, without the box and without the "Writing" figure. Stop is added, because the iPhone has no hotkey that stops |
| Sizes Compact, Regular, Large | **Same names,** for the keys and the recording view. Other numbers, see "Sizes" |
| 7 effects | **Same** |
| 12 colors | Left out, see ADR-042 |
| "Live transcription" | **Same place, another name:** "Live preview", off at first. On the Mac, off means that no words are shown. Here, off means that they go straight into the text field, so the old name would be wrong |
| Keep history, recent transcriptions, clear history, menu "History" | **Same,** on a page of its own. A tap on the newest text takes the place of "Copy Last Transcription" in the menu |
| Re-run setup, wizard, banner "Fix in setup" | **Same,** with the facts that an iPhone has |
| Filler words, collapse repeated words, personal dictionary | **Same.** The standard word lists are ours, because Yat Yat's would remove German words |
| Models: list, download with progress, delete, active, recommended, disk | **Same page,** with the two models that run in our keyboard: Parakeet Ultra and Parakeet V3 |
| About | **Same,** with the credits for Yat Yat and the models |
| App icon, section icons, menu bar icon | **Same.** The menu bar icon is on the Dictate key |
| Sound cues, easter eggs, retry | Later (N6 to N8) |
| Hotkey, activation, launch at login, output, microphone, updates, uninstall, paste question, Ollama, own CSS themes, Whisper | Not possible, or done by iOS. See "Not wanted" |

New, without a counterpart on the Mac: the switch "Instant start", see "Before the tap", and the emoji.

### The keyboard before a dictation

One row as before. Four things change: the height (R20), the color of the keys, an emoji key where the key for hiding was, and the Dictate key, which says "Dictate" beside Yat Yat's menu bar icon. In Compact, the gaps between the keys and at the sides shrink from 8 to 6 points, too.

All keys look like Apple's keys on the same panel. We measured these in pictures of both keyboards, in apps that follow the phone and in apps that are always light or always dark. In the simulator, ours has the same values in all 12 cases:

| | Panel | Key |
|---|---|---|
| Light | 226, 227, 232 | 255 |
| Dark | 32 | 68 |

**Emoji.** The key opens a picker above the row and then shows an arrow that closes it. The row stays where it is, so delete works for emoji, too. The picker is 204, 222 or 248 points high, and 130 on a low screen. With the gap above the row, the keyboard grows by 210, 230 or 256 points for it, or by 136, always in one jump. The picker goes when a dictation begins and when the keyboard appears again. Apple gives no way to its own emoji keyboard, so this is ISEmojiView, an open-source component (MIT, about 1,850 lines). It is part of our repository, so a build needs no network. Its file `CHANGES.md` says what we changed.

**While iOS prepares the model** (R36), there are no keys, only one line and a thin bar in iOS's text colors: "One-time setup, please wait a minute", and near the end "One-time setup, almost done". On the Duo, the globe stays, because without it nobody could get to another keyboard. iOS does not say how far it is. So the bar follows the time that the last preparation took, 55 s before the first one, and gets slower near the end. When the model is ready, the keys fade in.

A model that is prepared already loads in about a second, and the keys are there meanwhile. If that takes longer than 3 s, iOS is probably preparing it again, and the line takes their place, too. If the model is missing or fails, the keys stay, and the wide key carries the note. A tap on it tries again, and the bar begins anew.

### The recording view

```
Text field, Regular (the standard)
 [ ✕ ]  ●  ~~~~~~~~~~~~~~~~~ effect ~~~~~~~~~~~~~~~~~  0:07  [ ■ ]    50

Live preview, Regular
 the week after, because the train
 is late                                                             104
 [ ✕ ]  ●  ~~~~~~~~~~~~~~~~~ effect ~~~~~~~~~~~~~~~~~  0:07  [ ■ ]
```

**No frame.** The Mac's box floats over other windows, so it needs an edge and a ground of its own. In a keyboard it stood as a box within a box, and the operator found that ugly. So the dot, the effect, the time and the words stand on the panel itself. Only the two keys have a ground, because they are keys.

**Parts.** The red dot, the effect, the time and the button at the right are Yat Yat's, in its order. There, the button is ✕ and throws the dictation away, because a hotkey stops. Here, the key at the right is a red ■ and stops. ✕ is the key at the left, so nobody hits it by accident: the two are 300 to 400 points apart. A tap on the effect or the time stops, too, so a thumb that has tapped Dictate can stay where it is. Words above the line do nothing when tapped. Before the first sound, only the two keys work, and both end the dictation without a text.

**Sizes** in points. The Mac's numbers for the same size stand in brackets. The operator said: "We want to keep the UI the same, but we can (and have to) adjust the sizes of the different elements, to ensure the proportions on the phone look right." Without words, our parts are 0 to 17 % larger than the Mac's, because a phone is held by hand and tapped with a thumb. With words in Regular, they are 17 to 33 % larger.

| | Compact | Regular | Large |
|---|---|---|---|
| Keys, and the line with the effect | 44 (48) | 50 (62) | 60 (76) |
| With words above it | 91 (102) | 104 (102) | 121 (124) |
| Text, two lines | 14.5 (14.5) | 17 (14.5) | 20 (17) |
| Effect | 34 (30) | 40 (38, with words 30) | 48 (46) |
| Dot | 10 (9) | 11 (11, with words 9) | 13 (13) |
| Time | 14 (12) | 16 (15, with words 12) | 19 (18) |
| Signs on the keys | 17 | 18 | 22 |
| Corners of the keys | 9 | 10 | 12 |

- **The line is lower than on the Mac,** because every point is taken from the app behind it. 44 is the least that Apple recommends for a finger.
- **The signs ✕ and ■ are as large as those on Apple's keys.** In the first version, ✕ was as small as on the Mac, and the operator found it too small.
- **The text in Regular is 17,** like the text in most apps, because the words go from here into such a field.
- **The gaps** between dot, effect, time and keys are 12 everywhere.
- **The keyboard itself is 3 points higher** than the line or the words, for a little air at the top.

On a low screen, the line is always 44 high. With the live preview, effect and text stand side by side in it. On the unfolded Duo, the effect is at most 400 wide.

**The text.** Two filters of Yat Yat stand between a guess and the preview, and both are needed. The model ends every guess with a full stop, as if the sentence were over.

1. `PreviewFilter` (`yat-yat/src-tauri/src/chunking.rs`) lets a guess through only up to the last word that the guess before it also had. It takes away the sign at the end.
2. `stabilize` (`yat-yat/src/lib/liveText.ts`) settles a word as soon as two of these agree on it. Settled words have iOS's normal text color and never change. The rest has iOS's paler one and may change.

We tried this on 100 stored dictations with a guess every 0.25 s. The second filter alone leaves a wrong full stop in 315 of 1,879 settled words, both together in 1 of 2,146. But we also found a fault in the original. As soon as a settled word is read differently later ("sawtoothed", then "saw toothed"), no other word settles for the rest of the dictation. That happened in 26 of the 100. We changed the rule so that only the words after the settled ones count:

| | Yat Yat's rule | Ours |
|---|---|---|
| Recordings whose words stop settling, English and German | 8 and 18 of 50 | 0 and 0 |

The text sticks to the bottom, new lines push the old ones out, and the top edge fades only if there is more above. Before the first word it says "Listening…" in italics, as on the Mac.

### From tap to text

| Moment | What one sees |
|---|---|
| Tap on Dictate | At once: the first and the last key turn into ✕ and ■ and stay where they are. The keys between them fade out in 0.1 s, the effect and the time are there after 0.25 s. With the live preview, the keyboard grows first, in one jump. The dot is dim, the effect flat, the time 0:00 |
| First sound, usually within 0.1 s | The dot pulses, the time runs, and the phone taps lightly |
| No sound after 1.5 s | "Starting…". Both keys work, as before the first sound |
| While speaking | The effect follows the voice. The words go into the field, or stand above the effect |
| Tap on ■ | The keys come back at once, and so does the height |
| Text ready, usually 0.1 to 0.3 s after the tap | It goes into the field, or corrects the words that stand there |
| Text not ready after 2 s | The wide key says "Text follows, 3 s", as before. The next dictation can begin |
| Tap on ✕ | The keys come back at once. The words leave the text field, and the dictation is gone for good |

Yat Yat's box stays until the text is there, and its effect breaks into sparks that write. Here the keys come first. The operator asked for that: after the tap on stop, the preview disappears and the other keys are back. With the text there after 0.1 s, the figure would only flash, so it is left out (ADR-041).

**Notes while recording.** Three things are more important than the words, and take their place. Without a preview, they take the place of the effect:

| When | Note |
|---|---|
| The microphone does not hear yet, after 1.5 s | Starting… |
| iOS has taken the microphone away | Paused. Microphone in use |
| The model takes longer than 2 s to load, although it was prepared | Getting ready, 12 s |

**Notes on the wide key.** The sentences are Yat Yat's where it has one. They are short, because the key is only about 180 points wide. A test checks that each fits in all sizes, if need be with letters of three quarters. Beside "Insert" there is no room for them.

| When | First line | Second line |
|---|---|---|
| Nothing was understood, for 1.2 s | Nothing heard | |
| The text takes longer | Dictate | Text follows, 3 s |
| Reading failed | Dictate | No text yet, trying again |
| No model | Pick a model to start | Open Yat Yat |
| The model cannot be loaded | The model did not load | Tap to try again |
| No Full Access | Allow Full Access | Settings, Apps, Yat Yat |
| No permission for the microphone | Allow the microphone | Open Yat Yat |
| Lockdown Mode | No microphone | Lockdown Mode is on |
| Another app has the microphone | The microphone is taken | By a call or another app |
| Anything else | The microphone did not start | Tap to try again |

**Return must not be hit by accident.** It appears where ■ was, and in a chat it can send the message. After a change, all taps are ignored for 0.35 s as before, and on return and delete for 0.5 s. One time for all keys would be simpler, but then a quick second dictation would have to wait longer.

### Before the tap

Opening a microphone in the web page takes about a second on the iPhone. Words spoken in that second are lost. So the page opens the microphone as soon as the keyboard appears, and a tap only begins to use it. Who taps later than 10 s after that waits about a second, as before.

| On the operator's iPhone | First sound after the tap |
|---|---|
| Opened at the tap, 73 dictations in one afternoon | 966 ms (median), 1,410 ms at most |
| Opened before the tap, seven dictations | 40 ms (median), 84 ms at most |

**What the open microphone hears before the tap goes nowhere,** not even from the web page to the keyboard. iOS shows its orange dot meanwhile. These limits keep the time short:

- It stays open for at most 10 s after the keyboard appears, and for 10 s after each dictation, also after ✕.
- It closes when the keyboard goes, also in the middle of opening. Without a sign of life from the keyboard, the page closes it after 3 s by itself.
- It does not open while something else plays, during a call, or with wireless headphones, because iOS would pause the music or change the sound of the headphones. Then it opens at the tap, and closes after the dictation. The keyboard looks for these things when it appears, and again at each tap.
- It does not open before the model has worked once, because then the keyboard may only be open to get the model ready.
- The switch "Instant start" on the page General turns all of it off.

An open microphone can still be useless at the tap, because of a call, another app, or without a reason that iOS names. Then the page opens a new one, and the event of that dictation says why.

The page opens the microphone first and the part that receives its sound second. In the other order, iOS prepares to play sound and has to change everything a moment later.

**At the stop,** the page used to wait 0.2 s for the last syllable. Now it waits only while somebody still speaks: until four blocks of sound in a row (0.17 s) are quieter than 3 % of the voice, and for at most 0.2 s. On 160 recordings with a stop right after the last word, the last two words were right in 150 to 154, with the old rule and with every variant. Who stops 0.25 s after the last sound waits 89 ms in a quiet room and 131 ms in a louder one, instead of 200.

### Two versions of the live words

`Delivery` gets the version when a dictation begins, and it stays until its end.

- **Text field:** as before, with one repair. Some fields show typed words late. The live words wait for that, and then go on. Before, they stopped until the end of the dictation.
- **Live preview:** each guess goes into `LiveWords`, a small value in the core library, and into nothing else. At the tap on ■, `Delivery` types what the preview shows, also the words that may still change. The final text corrects them, as in the other version. Only a recording that ends without that tap is typed once.

Two things differ with the live preview. Sending a message does not stop the recording, because none of its words were in that message. And when the operator leaves while speaking, the text is offered with "Insert" afterwards (R23). The text goes where the cursor is when it is ready, as long as the operator has not left the keyboard.

### Effects, colors and level

The drawing is a port of `yat-yat/src/overlay/effects`, on Core Graphics.

**Colors.** Yat Yat's effects draw with the colors of its twelve themes. Here they draw with the colors of iOS 27, nearly in the order of the color wheel, so that no mixture of two neighbors turns gray:

| | Blue | Cyan | Indigo | Purple | Pink | Orange |
|---|---|---|---|---|---|---|
| Dark | 0091FF | 3CD3FE | 6D7CFF | DB34F2 | FF375F | FF9230 |
| Light | 0088FF | 00A9D6 | 6155F5 | CB30E0 | FF2D55 | FF7A14 |

In the light set, cyan and orange are a little darker than those of iOS, which are pale on the light panel. On the dark panel, layers add their light, as on the Mac. On the light one they cover each other, because adding light would turn white there. The Mac multiplies its colors on a light ground, but ours are strong and would turn black. The dot and ■ have iOS's red, all letters iOS's text colors.

**The level** is computed with Yat Yat's formula, 30 values a second, because the effects are made for it. iOS delivers sound only 23 times a second, so some pieces hold two values. They are shown 1/30 s apart, otherwise some effects would stutter. The level goes to the effect directly and not through the observed state, which would build the keyboard anew 30 times a second.

**Smooth.** The view that shows an effect asks iOS for 60 pictures a second. By itself, iOS's clock for pictures only watches: after one picture that looks like the last, the effect would stand still until something else on the screen changes. So the view asks for every picture. While somebody speaks, the keyboard does no other work that can wait, such as looking for changed settings. On the operator's iPhone, nine dictations had 2,924 pictures. Two were late, with 33 ms to the one before at most.

After a gap of more than 1/40 s, the waves go on from where they were. So a slow iPhone makes them slower, but they never jump. The Mac follows the clock there, and jumps.

**The keyboard grows in one jump,** whichever way it asks iOS for a new height (filmed picture by picture). The app behind it jumps, too. That is the main reason why the version without a preview is the standard: there, nothing outside the row ever moves.

**What it costs.** Drawing took 0.2 to 0.5 ms for each picture on the Mac. That is not a number from an iPhone. So R32 is measured once there, with Apple's tool for that.

### Text clean-up

A port of `yat-yat/src-tauri/src/cleanup.rs` into the core library. It runs in `Writer`, on every guess and on the final text, before anything else sees them. The options are fixed when a dictation begins.

Each rule of the Mac was tried on 1,450 sentences in German and English that people had read aloud. **Its standard word list must not be copied:** it takes "um" and "er" out of German sentences. "Wir treffen uns um halb acht, und er bringt die 35 mm Kamera mit" becomes "Wir treffen uns halb acht, und bringt die 35 Kamera mit". In 862 recordings of German sentences, the list spoiled 128, and the rule for repeated words 12 more. With our standards, it is none.

| Rule | On the iPhone | At first |
|---|---|---|
| Filler words | The same, with our own list. A filler in capital letters stays ("the ER"), and "Uh, iPhone" does not become "IPhone". hm, hmm, mm, mmm, mhm, ah and eh are not on our list, because they can be an answer or a German word | uh, uhh, uhm, umm, erm, äh, ähh, ähm, öh, öhm, ehm |
| Words said twice | Only for words that are never right twice. "Die die" and "had had" can be right, so can every digit of a phone number | the, these, and, or, but, if, then, let's, we, your, our, their, dass, weil, wenn |
| Personal dictionary | The same: whole words, any capital letters, at most 200 entries | empty |
| Sounds in brackets, like "[music]" | Left out. Parakeet cannot write a bracket | |

Yat Yat cleans only the final text, and its live words are raw. Here the live words are cleaned, too, otherwise words that already stand in the field would go again.

### Settings

All of them stay in the one file that the app writes. Each value is read on its own (R30). In the file, they have the names of Yat Yat's settings where it has the same one, so that a merged app can read both. The first three are ours. Yat Yat keeps its model under `active_model`, with other IDs, so the merge has to translate that one.

| Name in the file | Values | At first |
|---|---|---|
| `mayUseMicrophone`, `model` | yes or no, a model | no, `ultra` |
| `keepsMicrophoneReady` | yes, no ("Instant start") | yes |
| `live_transcription` | yes, no ("Live preview") | no |
| `overlay_size` | `compact`, `regular`, `large` | `regular` |
| `overlay_effect` | an ID of the seven effects | `ribbon` |
| `filler_words`, `collapse_repeats`, `dictionary` | words, yes or no, pairs of `from` and `to` | see clean-up |
| `keep_history` | yes, no | no |

The keyboard holds one copy of all values. It reads the file when it appears, every 0.25 s for at most 5 s until that works, then every 2 s while nobody speaks, and at each tap. While iOS does not let it read yet, it keeps what it has.

### History

When a text is ready, `Writer` stores it in the journal as before. Then it hands it to the history, which keeps it only if the settings file says so **at that moment**. The copy in memory does not count: iOS may have frozen the keyboard while the operator switched the history off.

Each text becomes one file, `history/<id>.json`, with the text, the time and the model. So two keyboard processes never overwrite each other. The keyboard keeps the newest 20. A problem while writing is ignored, because history must never hold up a dictation.

**The journal is something else.** A text that could not be inserted waits there, whether the history is on or not, or "Insert" could not offer it. It goes when it is inserted or discarded, and after 7 days at the latest. At most 50 wait.

`Journal::store` has to say whether this process was the first. Otherwise, a keyboard that iOS has frozen for minutes could bring back a text that the operator has deleted.

The app reads the folder every second while the page is open. A text that is copied there stays on this iPhone. Otherwise, iOS would also offer it to the operator's Mac. Switching history off also deletes what is there, after a question, and the app empties the folder at each start while it is off. The folder is not in any backup, like everything else in the shared folder.

### The app

**Pages.** General, Appearance, History, Models, Cleanup, with Yat Yat's section icons and a clock of the same kind for History. On a wide screen (the unfolded Duo), they stand in a sidebar at the left, as on the Mac. On a narrow one, there is no room for that, so they are in Apple's tab bar with the same icons and the same accent color. On the folded Duo, iOS makes a column at the right edge out of that bar.

**Parts.** A small set of own views after `yat-yat/src/styles.css`: page, section title in capitals, card with a hairline border, row with a label and an explanation, button (normal, main, red), badge, chip, tile, progress bar, switch, banner. Apple's menus, text fields, dialogs and switches are used inside them.

Yat Yat's letters are 13 high, made for a mouse. Apple's are 17, made for a finger. So letters and the inside of the parts are multiplied by about 1.3, and then follow the text size that the operator has chosen in iOS. The margin of a page is iOS's, 16 points, so that two tiles fit beside each other. The Mac has three. Everything that can be tapped is at least 44 high.

**Colors** of the app's pages are those of the stylesheet, light and dark. A few of them are hard to read, for example green letters on the green badge in light mode (1.96 to 1, where 4.5 is recommended). The original stays, and iOS's setting "Increase Contrast" switches to darker ones.

| Page | Content, in this order |
|---|---|
| General | Banner, if something is missing. *Behavior:* Live preview, Instant start, Re-run setup. *About:* version, credits |
| Appearance | The stage: the real recording view with an artificial voice, and the real keys with a globe at the left, each on a panel as iOS draws it. It stays at the top while the rest scrolls, except on a low screen and with very large letters. Compact, Regular, Large. *Effect:* 7 tiles |
| History | Keep history. *Recent transcriptions:* text and time, a tap copies and says "Copied" for 1.2 s. Clear history |
| Models | *Speech-to-text models:* name, badges Recommended and Active, one sentence, size and languages, Download, progress with Cancel, Delete. *Disk:* sum. A last sentence on downloads |
| Cleanup | *Filler words:* chips with ✕, a field to add one, Reset to defaults. Collapse repeated words. *Personal dictionary:* pairs "Heard" → "Replace with" |

Texts are Yat Yat's, word for word. They change where they speak of a Mac, a hotkey or a menu bar, and where the iPhone behaves differently: nothing is said about kept recordings, because there are none.

### The setup wizard

Yat Yat's principle stays: **one screen, one gate, one fact that has been checked.** "Continue" works only when the fact is true. Every gate also has a button "I'll do this later", as some have on the Mac. That leaves the gate closed, and the banner names it afterwards. No step number is stored. After an interruption, the wizard opens at the first gate that is neither open nor put off. Its rules for going on, going back, the dots and "Jump to where I left off" are ported with their tests.

| Screen | The fact | How the app knows |
|---|---|---|
| Welcome | - | |
| Microphone | Allowed | iOS says so |
| Keyboard | Switched on, and Full Access | iOS's list of keyboards, which is not documented but right on the operator's iPhone (F23). For Full Access, the keyboard's own report. A fresh report is enough for both |
| Pick a model, then Getting ready | All files are there and checked, and the keyboard has loaded them once | The app's own download, and the keyboard's report |
| Try it here | Shows all facts. "Finish setup" is always enabled | |

The Mac's screens "Accessibility" and "Menu bar" have no counterpart. The Keyboard screen takes the place of the first, and works like it: two facts, with "Checking…" in between, and "I allowed Full Access — continue" if only the operator can know. So there are five dots instead of six.

**Getting ready.** iOS prepares a speech model for the Neural Engine, the part of the chip that runs it. It does that only for the program that uses it, and again after each update of the app or of iOS. That program is the keyboard, so the keyboard has to be open. The screen "Getting ready" does this by itself: a text field that nobody sees brings up our keyboard, and the screen goes on as soon as the keyboard reports that the model works. The keyboard shows its line and its bar meanwhile (R36), so the screen has none of its own. The phone does not go dark, for at most 5 minutes.

- **After an update,** the app opens this one screen by itself and closes it when the model works. On the operator's iPhone, that took 46 s, and they did not have to tap anything.
- **To bring up our own keyboard,** and not the one that was used last, the app uses a call that Apple does not document. It also serves the screens Keyboard and Try it. Where the call does not work, a sentence on Getting ready and on Keyboard explains the globe key.
- **Who does not open the app** after an update finds the same line and bar the next time the keyboard opens. It works on only while the keyboard is open.
- **Another model** has to get ready, too, after somebody has chosen it. The banner leads there, and the next start of the app opens the screen.
- **What iOS has prepared** stays on the disk, also for versions that are gone, and iOS never deletes it. After some installs, the operator's iPhone had about 706 MB of that. 595 MB of them came from one preparation that was interrupted. So before its first load, the keyboard deletes what belongs to another version of Yat Yat or iOS, and what a process that is gone has left unfinished (ADR-053).

**The keyboard's report** is a small file that only the keyboard writes: when it was last on the screen, how far the model is, and why it could not be loaded. It is written each time the keyboard appears, every 2 s until the model is ready, and then only when something changes. Without Full Access iOS does not let it write there, so a fresh report proves the access. The app can never learn that Full Access was taken away. It only sees that no report comes. So the banner speaks only of the microphone, the keyboard and the model.

After the setup, the wizard comes back by itself only in two cases: somebody has opened it again and left in the middle, or the model has to get ready. If one of the three is missing, the banner stands on every page, and its button leads to the right screen.

### Name, icons and credits

The name under the icon, in the list of keyboards and in iOS's Settings becomes "Yat Yat". The identifiers of the app and the keyboard stay, so the permission, the models and the signing keep working.

**Every icon, one by one.** Pictures are copied from the original's files. Signs in a text are letters in the original, drawn by certain fonts of the Mac. iOS has the same fonts, but takes others by itself, so each font is named:

| Icon | Where on the Mac | On the iPhone |
|---|---|---|
| App icon, the smiling microphone | `icon-assets/source/yatyat_icon.svg` | `App/AppIcon.icon`, our conversion of that picture. 1 of 255 steps away on average. Same picture in light and dark; iOS makes the tinted one. `src-tauri/icons/ios` must not be used, it holds an older icon |
| Menu bar, at rest | `src-tauri/resources/tray-idle.png` | `tray-idle`, on the Dictate key |
| General ⚙︎ | `src/settings/SettingsApp.tsx` | Letter of AppleSymbols |
| Appearance ◐ | the same | Letter of Hiragino Sans W4, at 12/13 of the size |
| Models ▣ | the same | Letter of Apple SD Gothic Neo |
| Cleanup ✦ | the same | Letter of Menlo |
| History | has none on the Mac | A clock, letter of AppleSymbols |
| ✕ on chips and rows | `src/settings/CleanupSection.tsx` | Menlo |
| ✕ and ■ on keys | `src/overlay/OverlayApp.tsx`, has no ■ | Apple's symbols, like the signs on all other keys |
| Smiley and arrow on the emoji key | has none | Apple's symbols `face.smiling` and `chevron.down` |
| → in the dictionary, ‹ Back, › Jump, ✓ on badges | `CleanupSection.tsx`, `Onboarding.tsx` | The system font |
| Switch | `styles.css` | Apple's, in the accent color |
| Radio button, dots of the wizard, progress bar | `styles.css` | Drawn anew with its numbers |

The code, the texts and the icons are Yat Yat's. Its license asks for its notice, which stands in the repository and on the About page. The same goes for ISEmojiView.

### When something goes wrong

| Problem | What happens |
|---|---|
| The microphone does not start | The keys come back with the note |
| The microphone opens, but no sound comes | After 3 s, or 8 s with wireless headphones, the keyboard tries once more. Then the keys come back with the note |
| The sound stops in the middle | After 1 s, the note says so. After 6 s, the dictation ends with what was heard |
| The microphone that was open before the tap is dead | The page notices it at the tap and opens a new one, or says that it is taken |
| Another app with an open keyboard comes to the front while somebody speaks | The recording stops at once. The other keyboard offers the text with "Insert" |
| An app without an open keyboard comes to the front while somebody speaks | The recording stops when iOS says that the first app is out of sight, within about 3 s. The next keyboard offers the text |
| An app comes back, and its keyboard was still open | iOS makes a new view, because the keyboard has closed the old one. A text that waits is offered |
| iOS does not say that the swap of the text field is over | After 1 s, the keyboard goes on |
| iOS replaces the view while somebody speaks | The new one shows the recording view at once, with the words so far. Recording goes on, because it does not belong to the view |
| iOS ends the keyboard while somebody speaks | After 10 s, the next one finds the sound and reads it. At most the last 0.3 s are missing. With the live preview, its text is offered |
| iOS ends the keyboard while it prepares the model | The keyboard comes back and begins again. That happened once in 11 times |
| That happens twice in a row | It does not try again for a day. The app says why, and a tap on the wide key begins again |
| iOS ends the keyboard twice in a row while somebody speaks | The same. The spoken words wait in the journal until that tap, but the key does not say that |
| Less than 3 GB are free | The preparation does not begin by itself, and the app says why. A tap on the wide key tries it anyway |
| The settings cannot be read yet | The keyboard keeps its last values, or shows the standard ones, and tries again after 0.25 s |
| An unknown effect or size, for example after going back to an older version | The standard one |
| The effect is too slow on an iPhone | It drops pictures, and its waves become slower. The speech model does not wait for it |

## Migration

| Step | Content | Gate | Way back |
|---|---|---|---|
| W10 | **The core:** settings read one by one, clean-up, live words, history, effects and level, the keyboard's report, the rules of the setup. Visible: filler words are gone | Core tests, accuracy with the real model as before, `script/test` | Revert |
| W11 | **The keyboard:** sizes, the recording view, the effects, both versions, the microphone before the tap, the emoji, the one-time setup. The new name and the app icon. In the app, a plain page takes the place of Themes, with the switches, the sizes and the effects, so that everything can be chosen from the first day on | UI tests in Messages for both versions, pictures beside the original, a dictation on the operator's iPhone | Revert |
| W12 | **The app:** pages, parts, section icons, credits, Parakeet V3 | UI tests, pictures beside the original in light and dark. `script/speech` once with V3, to compare it with Ultra. The limits in it are made for Ultra, so they decide nothing here | Revert |
| W13 | **The setup wizard,** "Getting ready" and the banner | UI test from a fresh install to the first dictation, and one after an update | Revert. The old welcome returns |
| W14 | **Small things:** N6 to N9, each only if it works | Own test for each | Each on its own |

W12 and W13 come in one pull request. The state between them, the new pages with the old welcome, would have to be built and tested, and nobody would ever use it.

After each step, the app works and everything that the last step had is still there, except the six old themes. The texts that name the app change in the same step as its name.

**No data moves.** The operator is the only user and develops the app. They delete it whenever its files change, and the setup begins anew.

## Test strategy

| Requirement | How it is tested | Where |
|---|---|---|
| R20, R21 | Keys and recording view have the heights of the table, in all sizes and on a low screen. The recording view replaces the keys and goes with the tap on stop. The first and the last key never move. Every note fits on the wide key in all sizes | Unit tests of the views, UI test on 18 Pro and Duo |
| R20, the colors | A picture of our keyboard beside Apple's, in fields and apps that are light, dark, or follow the phone | By eye and by measuring the pictures |
| R22 | Text field: the test from before. Live preview: Messages stays empty while the sentence plays, then holds it once. The switches in the app change the file that the keyboard reads | UI tests |
| R23 | The tests for lost words from before: leaving, cancel, a change of the field, a second dictation, a keyboard that ends, another app that comes to the front. Leaving is tested in both versions, the rest with the text field | `DeliveryTests`, `ViewsOnScreenTests`, UI tests |
| R24 | Pictures of every effect in one size and with Yat Yat's colors against those of the original, drawn with its own code. With our own colors and sizes, only that they can be seen well | Unit test with stored pictures |
| R25, R29, R33 | Pictures of every page in light and dark beside those of the Mac | By eye |
| R26 | 20 at most, two processes, off writes nothing even with an old copy of the settings, deleted texts never come back | `HistoryTests`, `WriterTests`, `JournalTests` |
| R27 | Yat Yat's own cases. Sentences in German and English from which no word may go. Fillers, then a line break by hand, then the rest | `CleanupTests`, `CleanupAsInYatYatTests`, `CleanupWhileTypingTests` |
| R28 | The rules of the original with their tests. Fresh install to the first dictation. Keyboard switched off, banner, right screen | Unit tests, UI test |
| R30 | A file with one broken value keeps the others, also after the next change. A file with Yat Yat's names is understood | `SettingsTests` |
| R31 | Largest text size and VoiceOver names on every page | Accessibility check of Xcode in a UI test. "Reduce Motion" by hand |
| R32 | Processor time and memory for one minute of recording | Once on the operator's iPhone, with Apple's Instruments |
| R34 | The effect draws although nothing else on the screen changes. The keyboard's height stays the same without a preview. Each dictation notes its late pictures | Unit tests, films of the simulator, events of the iPhone |
| R35 | The microphone is open before the tap, closes after its time, when the keyboard goes, also while it is opening, and without a sign of life. It stays closed when the switch is off. Sound from before the tap is never sent. After an update, the app gets the model ready without a tap | `WebMicrophoneTests` with the real web page, UI tests, events of the iPhone. Music, calls and headphones by hand |
| R36 | No keys while the model is being prepared, then all of them. During one try, the bar never goes back and is never full too early | `ModelWaitTests`, tests of the views. A UI test in which the model gets ready only when the test wants it |
| R37 | The picker opens and closes with its key, types an emoji, and goes when somebody speaks | Tests of the views, UI test |
| R38 | A released keyboard view leaves nothing behind. Of 60 openings in a row, the last ten need less than 2 MB more than those in the middle. Once and by hand: 41 MB after 50 openings and 40 MB after 300, 33 MB at the start and 34 MB after ten pauses of 3.5 minutes | Unit tests, UI test on the Duo, events of the iPhone |

**Tests that change:** the tests of the first version count on words in the field while somebody speaks. They stay, because that is the standard. For the live preview, new ones tap "Insert" after the operator has left.

## Observability

The event file gets, for each dictation:

- the version, the size and the effect, and the number of words that the clean-up took out,
- how many pictures the effect drew, how many were late, and the longest time between two,
- how many blocks of sound arrived, how many were empty, and how much never came,
- whether the microphone was open before the tap, and what was wrong with it if it was useless,
- how often iOS swapped what it knows of the text field, and how long that took at most,
- how warm the phone was, and whether it saved power.

Each time the keyboard appears and goes, it notes its memory with one decimal. When it appears, it also notes how many keyboard views still exist. These are numbers and names of settings, never words, and not the name of a microphone, which often holds the name of its owner. `script/events` shows them after a day of use, beside the numbers from before for the first sound, the text and the memory.

## Risks and open questions

| Risk or question | What we do |
|---|---|
| The orange dot before the tap bothers, or looks as if somebody listens. In the first 18 minutes, it was on for 180 s without a dictation, and 4 of 24 openings were used | It goes after 10 s. The switch "Instant start" ends it. The operator tells us whether it is worth it |
| iOS does not tell us whether another app records. A keyboard that only appears could end a voice memo that runs in the background | We try it once with Voice Memos (#25) |
| iOS shows its volume display when the microphone opens, as the operator saw in the first version | Since then, the page opens the microphone before the part that plays sound. The operator tells us whether it still comes |
| iOS ended the keyboard once in 11 times while it prepared the model, with 145 MB where 59 are usual | It came back and began again. Whether it would have finished, we do not know. If it happens more often, the events show it, and #26 looks into it |
| The bar during the one-time setup is a guess | It follows the last time and gets slower near the end, so it never waits at 100 % for long |
| The jump of the height with a live preview bothers, or a form stays shifted after the dictation | The standard version does not grow at all |
| The effects on the iPhone: heat and stutter, while the model works | Each dictation notes both. 30 pictures a second cost half. The longest step of the waves has to be 1/20 s then, as with "Reduce Motion" |
| The level: our page records with echo cancellation, and speech is loud there. The effects may stand at the top | One constant shifts the level. Set on the operator's iPhone |
| Nobody feels the light tap at the first sound, because iOS leaves out vibrations while something records | One call allows them. It was lost for some versions and is back. Whether it counts when a web page records, only the iPhone can tell |
| The keyboard clears two private parts of iOS's keyboard view, or each old view would stay in memory for ever | It does so only if iOS still has them, and a test notices when that changes |
| Return where ■ was sends a message by accident | 0.5 s without taps. The operator tells us whether that is enough |
| Is Matrix missed? The operator had asked for it (R17), and Yat Yat has nothing like it | Out for now. N9 brings it back as an effect |
| iOS changes its undocumented list of keyboards, or the call that brings up our own | The setup has a way on without both |
| Apple does not allow undocumented calls in apps that others get | Only the operator has this app. They go before anything is handed to others (#21) |
| Who decides about differences between the two later? | The operator and Yat Yat's maintainer. Two faults go to the maintainer now: words that stop settling, and word lists that spoil German |
| Not doing it: the projects drift apart, and the merge costs more with each month | This program |

**Tried on the operator's iPhone Duo** in the night of 2026-12-14: the recording view with the live preview, which the operator has switched on themselves, the size Compact, the microphone before the tap, nine dictations with two late pictures, and the preparation of the model in the app. They like the look. The version with the text field has not been tried in this look.

**Never tried on an iPhone:** the 17 Pro, the 18 Pro and the 18 Pro Max, the unfolded Duo, an iPhone held sideways, heat and cost of drawing over a longer time. All numbers on fillers come from sentences read aloud, not from free speech.

## Decision records

**ADR-028: Yat Yat's look and behavior, exactly, wherever an iPhone allows it.** Decided by the operator. Replaces ADR-018 and ADR-019. The maintainer of Yat Yat agrees, and the projects will merge. What differs is in ADR-031, 033 to 036, 040 to 042, 045 and 049.

**ADR-029: The architecture stays.** Decided by the operator. The keyboard does everything. The app never records.

**ADR-030: Only the recording view while somebody speaks, and it may be higher than the keys.** Decided by the operator. Replaces the parts of R1 and ADR-016 on the height and on cancel. Our globe is not there while recording, so on the Duo one taps stop first. The operator would accept a globe at the left if something could get stuck without it. Nothing can: ✕ and ■ work 0.35 s after the tap. The agent decided that this is enough.

**ADR-031: Live preview or text field, as a switch, with the text field at first.** The two versions are decided by the operator. The agent first chose the preview as standard and changed that after the operator had tried it ("not smooth at all anymore"): iOS lets a keyboard grow only in a jump, and the app behind it jumps, too. The standard is the agent's choice. On the Mac, live words are off at first, too. The operator uses the preview and has not confirmed the standard. Changes ADR-015: the preview is back, as a choice. With the preview, a text whose operator has left before the tap on ■ is offered and does not complete itself. Alternative: the journal could also keep the field and the text before the cursor. But a chat has no name that iOS gives us, and a text in the wrong chat is worse than one tap.

**ADR-032: Draw it anew instead of showing Yat Yat's web code or Apple's lists.** Decided by the agent. See "Options".

**ADR-033: Stop at the right, cancel at the left, both as keys.** Decided by the agent. The operator named a stop button, which Yat Yat does not have. Its cancel button stays, because without it nobody could end a recording that has not started yet. Alternatives, drawn and compared: a wide stop key below, which takes 50 points more from the app, round buttons as on the Mac, which are harder to hit, and the words in the same line as the effect, which shows only a few of them. The last one is used on low screens.

**ADR-034: 50 points as the standard height, 60 as Large, and parts a little larger than on the Mac.** The operator decided that the sizes may differ: "We want to keep the UI the same, but we can (and have to) adjust the sizes". The agent chose the numbers. The operator had found 60 points too high. 44 is the least that Apple recommends for a finger.

**ADR-035: History on a page of its own, in the place of Hotkey, off at first.** The operator wanted a history only if the keyboard can hand its texts to the app without a new architecture. It can: it writes into the shared folder already, and the app only reads there. Place and standard are decided by the agent. On the Mac it is in the menu bar and at the end of General. An iPhone has no menu bar, and the end of a long page is far away. Off at first, as on the Mac, for privacy.

**ADR-036: Own standard lists for the clean-up.** Decided by the agent. Yat Yat's lists spoil 16 of 100 German sentences, and the operator speaks German and English. Alternatives: guess the language, which fails as soon as somebody mixes the two, or copy the lists and let the operator repair them. Who dictates only in English can add "um". The page says so.

**ADR-037: The stylesheet's colors in the app, darker ones with "Increase Contrast".** Decided by the agent. The operator wants the same look. Those who need more contrast have already told iOS. In the keyboard, the text colors are iOS's own and follow that setting by themselves.

**ADR-038: Full Access is known only from the keyboard's report.** Decided by the agent. Replaces ADR-025, which looked whether the keyboard's event file exists. That file stays for ever, so an old yes would count.

**ADR-039: Yat Yat's names in the settings file, our own identifiers for app and keyboard.** Decided by the agent. Nobody has a file with other names yet, so this costs nothing now and helps at the merge. New identifiers would cost the permission, the models and the signing on the operator's iPhone. They can change at the merge, with a plan for that.

**ADR-040: The original is corrected where it has faults.** Decided by the agent. The rule for settled words (see "The text"), the word lists (ADR-036), and seven slips in the layout, such as a gray error text. Two of them are told to the maintainer now, see "Risks", the rest at the merge.

**ADR-041: No "Writing" figure.** Decided by the agent. On the Mac, sparks write while one waits for the text. Here the keys come back with the tap on stop (ADR-045), and the text follows after a tenth of a second. The figure was ported and then taken out again: it could only show while the model was not ready, and now there are no keys then (ADR-050). A text that takes longer than 2 s is named on the wide key.

**ADR-042: No choice of colors, and no frame around the recording view.** Decided by the operator: "lets just remove the theming of colours. Only keep the themining of the animation". iOS does not let a keyboard color the panel, and colored keys on a gray panel would look wrong. "a rectangle inside a rectanlge. that looks bad." The keys have iOS's color. For the effects, the agent chose the colors of iOS 27, one set for light and one for dark, because the operator asked for "the best colours for the sytem default". Replaces ADR-020.

**ADR-043: The first and the last key stay, and the rest changes in a quarter of a second.** Decided by the agent. The first version let all keys fade and a box slide in, and the operator found it "not smooth at all anymore". What does not move cannot stutter. What comes also grows from 90 %, until 0.4 s. Alternative: no transition at all, which looks like a fault.

**ADR-044: The microphone is open before the tap, for at most 10 s.** Decided by the agent. The operator had asked that the wait after the tap goes away: "can we fix that by frontloading some stuff when opening the keyboard (instead of when hitting dictate)?" They have not said yet whether the orange dot is all right. It costs an orange dot that shows before anybody speaks. What is heard before the tap goes nowhere, and a switch ends all of it. Alternatives: only warming up Apple's sound process, which saved nothing that we could measure, or keeping the microphone open the whole time, which costs battery and trust.

**ADR-045: The keys come back with the tap on stop, not with the text.** Decided by the operator. The agent had first waited for the text, as the Mac does. The text usually follows within 0.3 s.

**ADR-046: The app gets the model ready, in the setup and after each update.** The operator asked for the setup: "this whole prearping the model, can we somehow offload this to the setup flow of the main app". The agent added the updates, because iOS forgets the prepared model then. Only the program that uses the model can do it, so the app opens the keyboard for it. Alternative: a push in the background, which iOS gives neither program for a whole minute.

**ADR-047: Only the newest view counts, and one that comes too early belongs to another app.** Decided by the agent. A keyboard view can keep its window although another app has taken over its place. Who asked each view whether it was still there got a wrong yes, and the microphone stayed open. And iOS tells the old view too late: tried in the simulator, a change between two apps with open keyboards showed the new view first in 9 of 9 cases, and a dictation went on and wrote into the other app. Inside one app, iOS hid the old view first in all of 14 kinds of changes: the next field, a field of another kind, a sheet, an alert, a web page, another window, a password field, and back. So a new view beside an old one ends the dictation. Alternative: iOS also reports that the app in front has changed, but it does that for a look at the Control Center, too. What it reports when an app is out of sight is used (ADR-055).

**ADR-048: Nothing is carried over from older versions.** Decided by the operator: "never worry abou any data migration or anything like that". The code that deleted older folders and models is gone, and unknown files stay unread.

**ADR-049: A ready-made emoji picker in the place of the key for hiding.** Decided by the operator: "the "hide keyboard" button is not super useful. evaluate what it would take to replace this with an emoji picker", and only "if we can reuse an emoji picker compoentn of some sort". The agent chose ISEmojiView: it is small, made of Apple's own views, under the MIT license, and it knows skin tones and the last ones used. Alternatives: EmojiKit, which needs more code around it, and a switch to Apple's emoji keyboard, which no public call can do. Who wants to hide the keyboard swipes it down or taps beside it, as everywhere on the iPhone.

**ADR-050: No keys while iOS prepares the model.** Decided by the operator: "ideally dont show any buttons or something", only a text that "shows that its a one time thing and asks the user to wwait", and if possible "a super small sleek inline progress bar". Replaces the rule that one can dictate during that minute and the text follows. iOS gives no progress, so the bar is a guess. The words, the limits and the globe on the Duo are the agent's.

**ADR-051: No "undo" after a cancel.** Decided by the operator: "I dont like that. lets kill that." So ✕ deletes the sound at the tap, also if iOS ends the keyboard a moment later. Nothing waits for a change of mind.

**ADR-052: The preview in the app always shows a globe.** Decided by the operator, "to keep it symmetric". The real keyboard has one only on the Duo. On the other iPhones, iOS draws it below.

**ADR-053: The keyboard deletes what iOS has prepared for other versions.** Decided by the agent. iOS keeps it for ever. A small note beside it names the version that it belongs to. Without that note nothing would tell a preparation that is in use from an old one. Alternative: ask the operator to delete the app now and then.

**ADR-054: The keyboard helps iOS to release its old views.** Decided by the agent. In iOS 27, a keyboard view owns two small views that own it, so neither is ever released, 3 to 10 KB for each opening. The keyboard cuts that tie when its view goes. It is private to iOS, so this goes before anything is handed to others (#21).

**ADR-055: The keyboard closes a view whose app has gone out of sight.** Decided by the agent. When another app starts, iOS forgot to take our view away in 3 of 6 tries in the simulator. After the way back, that view stood there again, and what it typed arrived nowhere: neither with "return", nor after a tap into the field. Five ways were tried. Closing the view at the moment when iOS says that the app is out of sight works: iOS makes a new one for the way back, and its text arrives. Alternatives: ending the whole keyboard at that moment works, too, but the speech model has to be loaded again. Hiding the keyboard at that moment changes nothing. Closing the view only after the way back brings Apple's keyboard instead of ours.

**ADR-056: The sound goes to the disk in pieces of 0.3 s.** Decided by the agent. Before, each of the 23 blocks per second was its own write. iOS itself complained in a report on the operator's iPhone: more than 1 GB of writes in 70 minutes, for 26 dictations. Now there are 3 a second. If iOS ends the keyboard in the middle, up to 0.3 s more can be lost.

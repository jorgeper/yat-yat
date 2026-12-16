# Yat Yat on the iPhone

**Status:** approved by the agent on 2026-12-13, after a review by a second agent and a check by a third. Changed three times on 2026-12-14. In the night, the operator tried the first version on their iPhone Duo, and six agents reviewed the changes that followed. In the morning, the operator used the app and decided some things anew: the pages, the setup, the standard speech model and the filler words (ADR-057 to ADR-066). In the afternoon, they asked for keys like those of Apple's keyboard and for a choice of layouts (ADR-067 to ADR-070). The changes since the morning are reviewed with their pull request. The operator judges the result.
**Goes on from:** [the design document of the iPhone keyboard](2026-12-13-offline-dictation-keyboard.md), called the first one here. Requirements (R), wishes (N), steps (W), decisions (ADR) and facts about iOS (F) are numbered on from there, so each number means one thing in this project.
**The original:** Yat Yat for the Mac, commit `e5f1909`, MIT License, © 2026 Jorge Pereira. Paths that begin with `yat-yat/` are in that repository.

## Summary

Two programs write down what somebody says: Yat Yat on the Mac, and this keyboard on the iPhone. The projects will become one, but before this work they looked and behaved like strangers. This document makes the iPhone version work like the Mac version. While somebody speaks, one of Yat Yat's moving effects takes the place of the keys. The app gets Yat Yat's name, icon, settings, text clean-up and history.

Two things look different, as the operator wishes. The keys have the colors and the sizes of Apple's keyboard, in one of three layouts. The app's pages follow ChatGPT's app for iPhone.

Everything still happens in the keyboard. We recommend drawing the recording view and its effects anew, and building the pages from Apple's parts.

Status: approved by the agent. Four of five steps are written. The operator tried them on iPhone Duo and Air, except the newest keys.

## Problem

The operator dictates on two devices. On the Mac they use Yat Yat, on the iPhone this keyboard. The operator and the maintainer of Yat Yat want to merge the two projects, so both have to feel like one product. Before this work they did not:

- **While somebody speaks,** the Mac shows a colorful wave, a timer and, if one wants, the words. The iPhone showed a wide key with bars.
- **Size.** The operator finds the keyboard too high, because of its padding. They want to choose between three sizes, as on the Mac.
- **The words.** On the iPhone they always went straight into the text field. The operator wants to choose between that and a preview in the keyboard.
- **The text.** The Mac removes sounds like "uhm", removes words said twice, and knows the user's own words. The iPhone did nothing of that.
- **Earlier texts.** The Mac can keep the last twenty. On the iPhone they were gone.
- **The first start.** On the Mac, a step of the setup is done only when the thing works. On the iPhone, nobody checked whether the keyboard could use the speech model, and a tick stayed after its permission was gone.
- **Waiting.** After each installation, iOS needs about a minute to prepare the speech model. That happened in the keyboard, at the first dictation. And after each tap, opening the microphone took about a second, in which words were lost.
- **Name and icon** were different.

As long as that stays, every new feature has to be thought out and built twice, and the merge gets harder with each of them.

## Current architecture

The first design document describes all of it. Only these places matter here. A *guess* is what the speech model reads while somebody still speaks. The model is Parakeet by NVIDIA. The *panel* is the gray area that iOS draws behind every keyboard. *The operator's iPhone* is their iPhone Duo. Where their iPhone Air is meant, it is named.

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

**Two weaknesses** stood in the way of new settings (tried on this Mac). Both are repaired:

- One value in the settings file that could not be read made the whole file count as empty. The next change then wrote the file without the others. Now each value is read on its own (R30).
- If only the final text were cleaned, words could get lost. `Typing` counts words to find where it has to go on. After a line break by hand it counted too far, and typed nothing. So the live words are cleaned in the same way as the final text (R27).

## Requirements

| # | Requirement |
|---|---|
| R20 | **Before a dictation,** the keyboard is one row: globe (only where iOS draws none), emoji, Dictate, delete, return. That is the standard, and the app offers two other layouts (R42). The keys look like Apple's own keys, in light and dark, and are as large (R41) |
| R21 | **While somebody speaks,** the keyboard shows only Yat Yat's recording view: cancel, the red dot, the moving effect, the time and stop. It has no frame and no background of its own, and is the same in every layout. With the tap on stop, the keys come back |
| R22 | **Two versions,** one setting in the app. Its switch stands on two pages (ADR-065). *Text field* (at first): the words go straight into the field, and the keyboard never changes its height. *Live preview:* the words appear above the effect, and the field gets them at the end |
| R23 | No word is lost without a message (R6), and the final text stands in the field exactly once (R5). If iOS ends the keyboard while somebody speaks, the last 0.3 s can be missing (ADR-056). With the live preview, a text whose operator has left before the end is offered with "Insert", even in the same field. Nothing of it stands there, so nobody can tell whether it still belongs there |
| R24 | All seven effects of Yat Yat, with its proportions and its movement. Ribbon at first, as there. Their colors are the colors of iOS, one set for the light look and one for the dark one |
| R25 | **The app opens with the history.** One icon leads to the preferences with four pages: Appearance, Models, Cleanup, General. On the iPhone Duo, history and preferences are two icons beside the page, or below it when the Duo is unfolded and upright (F21). The pages hold everything that Yat Yat's settings offer and an iPhone can do |
| R26 | **History** keeps the last 20 texts on the phone, on at first. The app shows them, a tap copies one, and everything can be deleted. While it is off, it gets no text, and its page says that it is off. What could not be inserted yet waits in the journal as before, for at most 7 days |
| R27 | The text is cleaned as on the Mac: filler words, words said twice, and a personal dictionary. The live words and the final text are cleaned in the same way. No German or English word disappears that somebody meant to say: "um" goes in English and stays in German. Sounds like "hm" go, also when they are an answer |
| R28 | **The setup is one screen with three parts:** microphone, speech model, keyboard. A part gets its check mark when a checked fact is true, never for a tap. One button does the next missing part. Then iOS prepares the model, and a text field is there to try it. The setup can be closed at any time and run again. If a part is missing later, a banner leads back to it |
| R29 | The app and the keyboard are called Yat Yat and have its app icon. The four rows of the preferences have the signs of its settings |
| R30 | A changed setting counts from the next dictation on, or when the keyboard appears again. A value that cannot be read gets its standard, and the others stay |
| R31 | The app follows the text size, VoiceOver, "Reduce Motion" and "Increase Contrast" of iOS. In the keyboard, every key has a name for VoiceOver, and "Reduce Motion" keeps the dot still |
| R32 | The recording view costs at most 10 % of one processor core and 10 MB of memory on the iPhone |
| R33 | The recording view and the effects are compared with pictures of the original. Every difference has a reason in this document |
| R34 | **Smooth.** The effect draws 60 pictures a second, 30 with "Reduce Motion". Keys that are there before and after a change do not move. No key waits for a computation |
| R35 | **No waiting in the keyboard.** Usually the microphone hears within 0.1 s after the tap. The model is prepared during the setup, and after each update by the app itself |
| R36 | **As long as nobody can dictate, the keyboard has no keys,** only the way to another keyboard. One line says what to do or what to wait for, and a thin bar shows how far iOS is with the model. In our app, no keyboard comes up during the download. If the model is there but cannot be loaded, the keys are there. Then the wide key says so, and the app says why |
| R37 | **Emoji.** A key opens a picker above the row, and a tap types the emoji. The picker is a ready-made component. The layout "No emoji" has no such key |
| R38 | **Memory does not grow with use.** After an hour or a hundred openings, the keyboard needs no more than after the first few. The same goes for what iOS keeps on the disk for it |
| R39 | **The standard row is symmetric, and delete and return have one place.** With all keys in one row, Dictate is exactly in the middle. Return stands at the same place in every layout, and delete at least covers its usual one |
| R40 | **The pages are easy to skim and save space.** They follow the design language of ChatGPT's app for iPhone, and are made of Apple's list, switches, menus and dialogs. One thing per row, small gray text only where the name does not say enough, all texts as short as possible. Red is only for deleting and for errors |
| R41 | **The keys are as large as Apple's** on the same iPhone: height, gaps, corners and signs, also with the larger display that one can choose in iOS. That is the size System, the standard. The app also offers Smaller, with 0.88 of that height, and Larger, with 1.2 times as much. On a low screen (iPhone sideways), all keys are lower, as Apple's are. The words of the live preview follow the text size of iOS |
| R42 | **Three layouts,** one setting in the app. *All keys* (at first): the row of R20. *Two pages:* a wide Dictate, and the other keys on a second page, with one more that opens the preferences of the app. *No emoji:* Dictate, delete and return. The preview in the app shows the chosen one |
| R43 | **A tap out of habit does no harm.** A second tap at the same place, or a slip to the next key, throws no words away, sends no message, and puts no old words into a new text. The rules are under "What reacts when" and "✕ asks first" |

**Wishes,** after everything else: N6 sound cues. N7 the hidden extras of Yat Yat. N8 reading the last recording again. N9 our Matrix look as an eighth effect.

**What this replaces.** R20 to R22 replace R1 and R4, R25 and R28 replace R16, and R24 replaces R17 and R18. R27 fulfils the wish N1 (own words). R35 makes R2 (how fast a recording starts) stricter. R15 (hiding lets the text finish) goes, because there is no key for hiding any more.

**Constraints.** Everything stays in the keyboard, and the app never records. No new use of the network. The newest iOS on iPhone Duo, Air, 17 Pro, 18 Pro and 18 Pro Max (ADR-022).

**What iOS keeps for itself.** It draws the panel behind the keys, and a keyboard can neither color it nor look through it. Everything that a keyboard draws outside its own area is cut off. Above our area, iOS leaves 5 to 12 points on the Duo, and 17 on the other iPhones. Sometimes it leaves nothing, as in Messages right after its start. A keyboard cannot tell which. At each side, it leaves 7 points on the folded Duo, and nothing on the other iPhones while they are upright. Below our area, iOS leaves 32 points on the folded Duo, for the line at the bottom edge. On the other iPhones, it leaves 75 while they are upright, also for its own globe. That globe is there on every iPhone but the Duo as soon as two keyboards are on. No keyboard can hide it, move it, or put a key of its own beside it. A keyboard decides only one thing there: whether Apple's microphone key shows (F28). Apple's keyboard leaves 39 free below its keys on the folded Duo, so the operator decided to keep the strip.

**Not wanted.** Yat Yat's twelve colors, our six themes and every other choice of colors for the keyboard (ADR-042). What an iPhone cannot do or does itself: hotkey, menu bar, start at login, updates, uninstalling, choosing a microphone. The question whether to paste into another app, because our keyboard never writes into another field than the one in use. Rewriting texts with Ollama, a program that runs language models on a computer. Own themes as CSS files. Yat Yat's Whisper models, which need another decoder than ours. Its Parakeet V3 in full precision (2.5 GB): our keyboard cannot run that file, and the part of the chip that runs our models computes with half precision anyway. Anything that only Yat Yat for Windows has. Code that moves data from older versions (ADR-048). An emoji keyboard of our own (ADR-049).

## Options

| | A: only the recording view | B: draw it anew | C: use Yat Yat's web code | D: Apple's parts for the app |
|---|---|---|---|---|
| **What** | Keep the app. The keyboard gets the recording view and the effects | Everything of Yat Yat's look as own views, on Apple's frameworks | Show its HTML, CSS and TypeScript in web views, in the app and in the keyboard | As B in the keyboard. The app is made of Apple's list, switches, menus and dialogs, in colors of our own |
| R20 to R24 keyboard | Yes | Yes | A second web page beside the one that records, loaded before the first tap | Yes |
| Looks like Yat Yat | No | Yes. The port of the effects differs by less than 2 of 255 steps of brightness on average, one of them by less than 5 | Yes, by itself | The keyboard as in B. The pages do not, only their names, signs and accent color |
| R31 text size, VoiceOver | As before | By hand, with Apple's text styles and labels | Poor in a web page | By itself |
| R32, R34 cost | 0.2 to 0.5 ms for a picture on the Mac | As A | A second web process and its memory | As A |
| One code for both projects | No | No, but the same names, numbers and rules | Yes | No |
| Work | About a third of B | All five steps | Little for the app, much for the bridge to the keyboard | Less than B |

**Recommendation: D.** The keyboard has to feel like Yat Yat while somebody speaks, which rules out A. C is tempting, because the projects will merge. But iOS ends keyboards that need too much memory, and one web process is already there for the microphone. The app would feel like a web page: wrong text sizes, no swipes, and nothing that VoiceOver expects.

B and D are the same for the keyboard. For the pages, the agent chose B at first. After the operator had used the app, they chose the design language of ChatGPT's app instead (ADR-057). Apple's own list has nearly the same measures, so B would only rebuild it by hand.

## Design

### How it goes together

```
App                                         Shared folder                     Keyboard
 Pages ── write ──────────────────────────> settings/settings.json ────────> size, layout, effect, version, clean-up
 History page <── reads ─────────────────── history/<id>.json <──────────── Writer, when a text is ready
 Setup, banner <── read ─────────────────── settings/keyboard.json <─────── report: it was on the screen, the model
 Preferences <── opened by ──────────────────────────────────────────────── settings key, on the second page of the keys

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
| Sizes Compact, Regular, Large | **Another idea:** Smaller, System and Larger follow Apple's keys (R41). They count for the keys and the recording view, see "Sizes" |
| 7 effects | **Same** |
| 12 colors | Left out, see ADR-042 |
| "Live transcription" | **Same switch, another name:** "Live preview", off at first. On the Mac, off means that no words are shown. Here, off means that they go straight into the text field, so the old name would be wrong |
| Keep history, recent transcriptions, clear history, menu "History" | **Same,** but on at first, and the first thing that the app shows. A tap on the newest text takes the place of "Copy Last Transcription" in the menu |
| Re-run setup, wizard, banner "Fix in setup" | **Same idea, another form:** one screen with three parts. "Re-run setup" and the banner stay |
| Filler words, collapse repeated words, personal dictionary | **Same.** The standard word lists are ours, because Yat Yat's would remove German words |
| Models: list, download with progress, delete, active, recommended, disk | **Same,** with the two models that run in our keyboard: Parakeet V3, the standard, and Parakeet Ultra. A switch shows which one is active. Each row has its size, so there is no sum |
| About | **Same,** at the end of General, with the licenses of Yat Yat, the models and the emoji picker |
| Pages General, Appearance, Models, Cleanup, with cards, buttons and badges | **Same names and signs, another look,** see "The app" |
| App icon, section icons, menu bar icon | **Same.** The menu bar icon is on the Dictate key, the section icons are in the four rows of the preferences |
| Sound cues, easter eggs, retry | Later (N6 to N8) |
| Hotkey, activation, launch at login, output, microphone, updates, uninstall, paste question, Ollama, own CSS themes, Whisper | Not possible, or done by iOS. See "Not wanted" |

New, without a counterpart on the Mac: the switch "Instant start" (see "Before the tap"), the emoji, the layouts of the keys, and a key that opens the app.

### The keyboard before a dictation

One row as before, with the colors and the sizes of Apple's keys, in one of three layouts. The Dictate key says "Dictate" beside Yat Yat's menu bar icon.

All keys look like Apple's keys on the same panel. We measured these in pictures of both keyboards, in apps that follow the phone and in apps that are always light or always dark. In the simulator, ours has the same values in all 12 cases:

| | Panel | Key |
|---|---|---|
| Light | 226, 227, 232 | 255 |
| Dark | 32 | 68 |

**As large as Apple's** (R41). iOS tells a keyboard how high the four rows of Apple's keyboard are, through a call that Apple does not document (F30). The answer fits the iPhone, the way it is held, and the larger display that one can choose in iOS. A key is as high as one row without the space to the next one. We measured the rest in pictures of Apple's keyboard, on simulated iPhones with iOS 27.2. On a real iPhone Air, Apple's keys have the same measures to a third of a point. The numbers are in `Look/AppleKeys.swift`.

| Apple's keys, in points | 17 Pro, 18 Pro | Air | 18 Pro Max | Duo, folded | 18 Pro, Air, 18 Pro Max on their side | Duo on its side | Duo, unfolded, like an open book | Duo, unfolded, upright |
|---|---|---|---|---|---|---|---|---|
| Height | 43 | 45 | 45 | 45 | 32 | 33.3 | 38.7 | 45.7 |
| Width of a small key | 43.3 | 45.3 | 48 | 39.7 | 61.7 to 66.3 | 45.7 | 63.7 | 51 |
| Gap between two keys | 6 | 6 | 6 | 6 | 6 | 7 | 10 | 9 |
| Signs | 19 | 19 | 19 | 20 | 18 | 20 | 20 | 20 |
| Corners | 7.75 | 7.75 | 7.75 | 9.5 | 7.75 | 9.5 | 11.9 | 11.9 |
| Free below the last row | 71 | 82 | 82 | 39 | 22 | 20 | 20 | 73 |

Our row stands where Apple's last row stands. Pictures of all five simulated iPhones show that, also those of the unfolded Duo. There is one difference: on the 17 Pro and the 18 Pro, our row is 4 points higher. iOS keeps 75 points below our keyboard there, and Apple's own keys need only 71.

A column is a tenth of the row, as for ten letters. A small key takes 1.25 columns, minus the gap. On an iPhone on its side, it takes one. On the Duo, the widths are those in the table. Our heights are rounded to whole points, so the keys of the unfolded Duo are 39 and 46 high. A finger between two keys means the nearer one, as on Apple's keyboard. Text size and bold text in iOS do not change Apple's keys, so they do not change ours.

**Three layouts** (R42). The numbers are the widths of the keys in points, from left to right. They are the same in Smaller, System and Larger. On the Duo, our own globe stands before these keys. It is as wide as a small key and stays there when the page turns.

| Layout | 17 Pro, 18 Pro | Air | 18 Pro Max | Duo, folded |
|---|---|---|---|---|
| **All keys:** emoji, Dictate, delete, return | 93, 192, 43, 43 | 97, 201, 45, 45 | 102, 211, 48, 48 | 40, 269, 40, 40 |
| **Two pages,** the first: Dictate, > | 340, 43 | 355, 45 | 373, 48 | 360, 40 |
| **Two pages,** the second: <, emoji, settings, delete, return | 43, 117, 43, 117, 43 | 45, 123, 45, 123, 45 | 48, 129, 48, 129, 48 | 40, 131, 40, 131, 40 |
| **No emoji:** Dictate, delete, return | 290, 43, 43 | 304, 45, 45 | 319, 48, 48 | 315, 40, 40 |

- **All keys** is the standard. After a dictation, people correct, send or speak again, and each of these is one tap away here. The emoji key is as wide as delete and return together. So Dictate is exactly in the middle, where Apple's keyboard has its space bar. On the Duo, the emoji key is small, because the globe at the left balances the row. So Dictate is wider than the space bar there.
- **Two pages** has the widest Dictate and shows the fewest keys. Every correction costs one more tap.
- **No emoji** is for those who often correct or send, and who take their emoji from Apple's keyboard.

Return stands at the same place in all of them, and delete covers at least its usual place (R39). A return can send a message, so nobody may find it where they expect delete.

When a text waits that stands in no field yet, the keyboard offers it in this row. Dictate shrinks to a small key, "Insert" takes the free room, and a ✕ that drops the text stands at the right edge. Delete, return and > come back afterwards.

**The second page** comes with a tap on >, and < leads back. Both react as soon as a finger touches them, like the key "123" on Apple's keyboard. A swipe to the right leads back, too. A finger that has moved 10 points to the side there does not tap any more. So a slow swipe that begins on return sends no message. Only < and delete still act, because they react to the first touch. The pages slide in 0.35 s. With "Reduce Motion", one fades into the other.

The key with three sliders on this page opens the preferences of the app (ADR-070). On the last screen of the setup, where one tries the keyboard, it ends the setup for that. It stands small in the middle. If it stood at the right edge, a finger that has just tapped > could open the app by accident. And return would stand where delete stands in the other layouts.

The first page comes back by itself when the keyboard appears, after a dictation, and after a return that does more than begin a new line, such as Send or Search.

**What reacts when** (R43). A quick second tap can hit a key that has just come to this place, and what that key does cannot always be taken back. So keys ignore taps for a moment:

| When | What ignores taps | Why |
|---|---|---|
| A dictation has begun or ended | All keys for 0.35 s, delete and return for 0.5 s | Return can stand where ■ was, and in a chat it can send the message. One time for all keys would be simpler, but then a quick second dictation would have to wait longer |
| A key has just come, for example with another page or with a text that the keyboard offers | "Insert", the ✕ beside it and the settings key for 1 s, delete and return for 0.5 s, all others for 0.35 s | Many tap Dictate as soon as they see the keyboard, and "Insert" stands at this place then. The small Dictate beside it reacts at once |
| A finger has just left delete | Return for 0.3 s. "Insert" and its ✕ for 1 s, if they came while the finger was there | A finger that deletes quickly can slip to the key beside it, or tap again where delete was |

While the second page or the emoji are open, the keyboard offers no text. "Insert" would take the place of keys that somebody is using.

**✕ asks first when the dictation began beside it** (ADR-069). In "Two pages" and "No emoji", Dictate begins at the left edge, right above iOS's globe, and ✕ comes up there. On the Duo, it begins right beside the place of ✕ in these two layouts. Whoever taps the same place again wants to stop, but ✕ would delete all words at once (ADR-051). So when a dictation began less than 36 points from ✕, the first tap on ✕ deletes nothing. For 2 s, the line asks "Tap ✕ again to discard", and the recording goes on. A second tap in this time cancels, but not within the first 0.5 s, because that is still the same quick finger. ✕ does not ask before the first sound, because there is nothing to lose yet. It does not ask with VoiceOver either, because VoiceOver has already said what the key does. In "All keys", Dictate begins farther away, so ✕ never asks there.

**Emoji.** The key has exactly the sign of Apple's own emoji key, as the operator wishes. Apple keeps that sign for itself, so the keyboard gets it with a call that is not documented. In the dark look, iOS fills the face, on Apple's key and on ours. The key opens a picker above the row and then shows an arrow that closes it. The row stays where it is, so delete works for emoji, too. The picker is 195, 222 or 266 points high, and 130 on a low screen. For it, the keyboard grows by this height and the gap above the row, always in one jump. The picker goes when a dictation begins, when the page turns, and when the keyboard appears again. Apple gives no way to its own emoji keyboard, so this is ISEmojiView, an open-source component (MIT, about 1,850 lines). It is part of our repository, so a build needs no network. Its file `CHANGES.md` says what we changed.

**While nobody can dictate yet** (R36), one line stands in the place of the keys, because keys that do nothing only ask for taps. The keyboard asks four questions in this order, and the first "no" decides what the line says:

| Question | The line |
|---|---|
| Does the keyboard have Full Access? | One-time setup, allow Full Access |
| Is the chosen model there? | One-time setup, open Yat Yat to finish it |
| Does the app have the permission for the microphone? | The same |
| Has iOS prepared the model? | One-time setup, please wait a minute. Near the end: One-time setup, almost done. A thin bar below it shows how far it is |

On the Duo, the globe stays, because without it nobody could get to another keyboard. The keyboard asks again twice a second, so the line goes by itself, and the keys fade in. Only the question about Full Access is asked once, when the keyboard appears. iOS ends the keyboard when somebody changes that switch, so the answer cannot get old (F29). For the microphone, iOS may go on giving a running keyboard the answer from its start. So the keyboard takes the app's answer from the settings when the app wrote it after the keyboard started, and iOS's answer otherwise. The app writes it, with the time, at each of its starts and whenever it changes.

**The bar** is a guess, because iOS does not say how far it is. It follows the time that the last preparation took, 55 s before the first one, and gets slower near the end. A model that is prepared already loads in less than a second, and the keys are there meanwhile. If that takes longer than 3 s, iOS is probably preparing it again, and the line takes their place.

If the model is there but cannot be loaded, the keys are there, and the wide key says "The model did not load". A tap on it tries again, and the bar begins anew. The reason stands in the app, on the screen "Getting ready".

### The recording view

```
Text field, size System (the standard), on the Air
 [ ✕ ]  ●  ~~~~~~~~~~~~~~~~~ effect ~~~~~~~~~~~~~~~~~  0:07  [ ■ ]    45

Live preview, size System, on the Air
 the week after, because the train
 is late                                                              99
 [ ✕ ]  ●  ~~~~~~~~~~~~~~~~~ effect ~~~~~~~~~~~~~~~~~  0:07  [ ■ ]
```

**No frame.** The Mac's box floats over other windows, so it needs an edge and a ground of its own. In a keyboard it stood as a box within a box, and the operator found that ugly. So the dot, the effect, the time and the words stand on the panel itself. Only the two keys have a ground, because they are keys.

**Parts.** The red dot, the effect, the time and the button at the right are Yat Yat's, in its order. There, the button is ✕ and throws the dictation away, because a hotkey stops. Here, the key at the right is a red ■ and stops. ✕ is the key at the left, so nobody hits it by accident: their middles are more than 300 points apart. A tap on the effect or the time stops, too, so a thumb that has tapped Dictate can stay where it is. If the dictation began right beside ✕, that key asks first (ADR-069). Words above the line do nothing when tapped. Before the first sound, only the two keys work, and both end the dictation without a text.

**Sizes** in points (R41). The line with the effect is as high as the keys, so without a preview the keyboard keeps its height. Where there are two numbers, the first is for the 17 Pro and the 18 Pro, and the second for the Air, the 18 Pro Max and the folded Duo. Numbers in brackets are for the folded Duo:

| | Smaller | System | Larger |
|---|---|---|---|
| Keys, and the line with the effect | 38, 40 | 43, 45 | 52, 54 |
| With words above it | 86, 88 | 97, 99 | 114, 116 |
| Text, two lines, at iOS's standard text size | 15 | 17 | 20 |
| Effect | 30, 32 | 34, 36 | 42, 43 |
| Dot | 10 | 11 | 13 |
| Time | 14 | 16 | 19 |
| Letters of "Dictate" | 15 | 17 | 20 |
| Signs on the keys | 17 (18) | 19 (20) | 23 (24) |
| Corners of the keys | 6.8 (8.4) | 7.75 (9.5) | 9.3 (11.4) |

- **The line is lower than on the Mac,** because every point is taken from the app behind it. On the Mac, it is 62 high in Regular, the middle one of its sizes. But its parts there are about as large as ours in System: an effect of 38, a dot of 11 and a time of 15.
- **The signs ✕ and ■ are as large as those on Apple's keys.** In the first version, ✕ was as small as on the Mac, and the operator found it too small.
- **The text follows the text size of iOS,** because the words go from here into a field with such letters. It is 17 at first, like the text in most apps, and 26 at most.
- **The gaps** between dot, effect, time and keys are 12 everywhere.
- **The keyboard itself is a little higher** than the line or the words. Above them, it has 8 points on every iPhone. With less, the round corners of iOS's panel would cut into the keys as soon as iOS leaves no room above them. Below them, it has 7 points on the Air, the 18 Pro Max and the folded Duo, because Apple's last row stands that much higher there. So in System, the keyboard is 51 points high on the 17 Pro and the 18 Pro, and 60 on these three.

On a low screen, the line is 32 high in System, and 33 on the Duo, like Apple's keys. The keyboard is 42 high then, and 45 on the Duo. With the live preview, effect and text stand side by side in the line, and two lines of text fit there with letters of 12. On the unfolded Duo, the keyboard is 51 points high, or 57 when one holds it upright. The effect is at most 400 wide there.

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
| Tap on Dictate | At once: the last key turns into ■ and stays where it is. On the Duo, the globe turns into ✕ in the same way. On the other iPhones, ✕ comes up at the left edge. The other keys fade out in 0.1 s, and all that takes their place is there after 0.25 s. With the live preview, the keyboard grows first, in one jump. The dot is dim, the effect flat, the time 0:00 |
| First sound, usually within 0.1 s | The dot pulses, the time runs, and the phone taps lightly |
| No sound after 1.5 s | "Starting…". Both keys work, as before the first sound |
| While speaking | The effect follows the voice. The words go into the field, or stand above the effect |
| Tap on ■ | The keys come back at once, and so does the height |
| Text ready, usually 0.1 to 0.3 s after the tap | It goes into the field, or corrects the words that stand there |
| Text not ready after 2 s | The wide key says "Text follows, 3 s", as before. The next dictation can begin |
| Tap on ✕ | The keys come back at once. The words leave the text field, and the dictation is gone for good. If it began right beside ✕, the first tap only asks (ADR-069) |

Yat Yat's box stays until the text is there, and its effect breaks into sparks that write. Here the keys come first. The operator asked for that: after the tap on stop, the preview disappears and the other keys are back. With the text there after 0.1 s, the figure would only flash, so it is left out (ADR-041).

**Notes while recording.** Four things are more important than the words, and take their place. Without a preview, they take the place of the effect:

| When | Note |
|---|---|
| The microphone does not hear yet, after 1.5 s | Starting… |
| iOS has taken the microphone away | Paused. Microphone in use |
| The model takes longer than 2 s to load, although it was prepared | Getting ready, 12 s |
| Somebody taps ✕, and the dictation began right beside it | Tap ✕ again to discard |

**Notes on the wide key.** The sentences are Yat Yat's where it has one. They are short, because in "All keys" the key is only 192 to 211 points wide, and 269 on the folded Duo. A test checks that each fits in all sizes and layouts, if need be with letters that are up to 30 % smaller. On keys lower than 40 points, the two lines stand side by side. These are the keys of a low screen, and those of the unfolded Duo when one holds it like an open book. Beside "Insert" there is no room for notes.

| When | First line | Second line |
|---|---|---|
| Nothing was understood, for 1.2 s | Nothing heard | |
| The text takes longer | Dictate | Text follows, 3 s |
| Reading failed | Dictate | No text yet, trying again |
| The model cannot be loaded | The model did not load | Tap to try again |
| The permission for the microphone was taken away, and the app has not been open since | Allow the microphone | Open Yat Yat |
| Lockdown Mode | No microphone | Lockdown Mode is on |
| Another app has the microphone | The microphone is taken | By a call or another app |
| Anything else | The microphone did not start | Tap to try again |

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
- **Live preview:** each guess goes into `LiveWords`, a small value in the core library, and into nothing else. Tapping ■ clears the preview and records the destination field. Only the final text is inserted. This avoids a large correction or a lost edit when the host takes time to report typed words.

Two things differ with the live preview. Sending a message does not stop the recording, because none of its words were in that message. And when the operator leaves while speaking, the text is offered with "Insert" afterwards (R23). The text follows the cursor until the tap on ■. A different field after the tap gets an offer instead. The keyboard can distinguish fields only when iOS supplies their identifiers.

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

**The Mac's word lists must not be copied.** They take "um" and "er" out of German sentences. "Wir treffen uns um halb acht, und er bringt die 35 mm Kamera mit" becomes "Wir treffen uns halb acht, und bringt die 35 Kamera mit". In 862 recordings of German sentences that people had read aloud, the list of filler words spoiled 128, and the rule for repeated words 12 more. With our rules, only sounds went, there and in 647 English recordings.

| Rule | On the iPhone | At first |
|---|---|---|
| Filler words | The same, with the operator's list and the sounds of German. A filler in capital letters stays ("the ER"), and so does "mm" after a number. "Uh, iPhone" does not become "IPhone" | uh, um, uhm, umm, uhh, uhhh, hmm, hm, mmm, mm, mh, ehh, erm, äh, ähh, ähm, öh, öhm, ehm |
| Words said twice | Only for words that are never right twice. "Die die" and "had had" can be right, so can every digit of a phone number | the, these, and, or, but, if, then, let's, we, your, our, their, dass, weil, wenn |
| Personal dictionary | The same: whole words, any capital letters, at most 200 entries | empty |
| Sounds in brackets, like "[music]" | Left out. Parakeet cannot write a bracket | |

**"um" is a filler in English and a word in German,** as in "um zehn". So it stays where the text around it is German. Apple's language recognizer, a part of iOS, decides that from four words on each side, and only between English and German. An "Um" that stands alone goes. The same holds for "er", "ah" and "eh", if the operator adds them to the list.

In those recordings, it was right at all 79 places with "um" in German and at 3,130 places in English. With three words on each side it made 6 mistakes, with two 18, and with one 80. An answer takes 1 to 2 ms on the Mac, and the recognizer needs 3.7 MB of memory. Nobody has measured it on an iPhone yet.

Dictionary entries run in order and can expand the output of earlier entries. Before allocating a replacement, the keyboard counts the resulting UTF-16 units. If any step adds more than 16,384 units over the original length, it keeps the complete text from before the dictionary. This bounds the extra work while preserving long originals.

Yat Yat cleans only the final text, and its live words are raw. Here the live words are cleaned, too, otherwise words that already stand in the field would go again.

### Settings

All of them stay in the one file that the app writes. Each value is read on its own (R30). In the file, they have the names of Yat Yat's settings where it has the same one, so that a merged app can read both. The first five are ours. Yat Yat keeps its model under `active_model`, with other IDs, and its sizes are `compact`, `regular` and `large`. So the merge has to translate these two.

| Name in the file | Values | At first |
|---|---|---|
| `mayUseMicrophone`, `model` | yes or no, a model | no, `v3` |
| `microphoneAnsweredAt` | when the app wrote `mayUseMicrophone`, in seconds since 2001 | none |
| `keepsMicrophoneReady` | yes, no ("Instant start") | yes |
| `layout` | `all`, `pages`, `noEmoji` (All keys, Two pages, No emoji) | `all` |
| `live_transcription` | yes, no ("Live preview") | no |
| `overlay_size` | `smaller`, `system`, `larger` | `system` |
| `overlay_effect` | an ID of the seven effects | `ribbon` |
| `filler_words`, `collapse_repeats`, `dictionary` | words, yes or no, pairs of `from` and `to` | see clean-up |
| `keep_history` | yes, no | yes |

The keyboard holds one copy of all values. It reads the file when it appears, every 0.25 s for at most 5 s until that works, then every 2 s while nobody speaks, and at each tap. While iOS does not let it read yet, it keeps what it has.

### History

When a text is ready, `Writer` stores it in the journal as before. Then it hands it to the history, which keeps it only if the settings file says so **at that moment**. The copy in memory does not count: iOS may have frozen the keyboard while the operator switched the history off.

Each text becomes one file, `history/<id>.json`, with the text, the time and the model. So two keyboard processes never overwrite each other. The keyboard keeps the newest 20. A problem while writing is ignored, because history must never hold up a dictation.

**The journal is something else.** A text that could not be inserted waits there, no matter whether the history is on. Without the journal, the key "Insert" would have nothing to offer. The text goes when it is inserted or discarded, and after 7 days at the latest. At most 50 wait.

`Journal::store` has to say whether this process was the first. Otherwise, a keyboard that iOS has frozen for minutes could bring back a text that the operator has deleted.

The app reads the folder every second while the page is open. A text that is copied there stays on this iPhone. Otherwise, iOS would also offer it to the operator's Mac. Switching history off also deletes what is there, after a question, and the app empties the folder at each start while it is off. The folder is not in any backup, like everything else in the shared folder.

### The app

**The way through it** (R25). The app opens with the history. The icon with three sliders at the top right leads to the preferences, and each of their four rows opens a page. The settings key in the keyboard leads to the preferences, too. On the iPhone Duo, history and preferences are two tabs. iOS draws them as icons beside the page, and at the bottom when the Duo is unfolded and upright (F21). The app knows a Duo by the name of its model, `iPhone19,4`.

**The look** (R40). Every page is Apple's own list, so the measures, the text size and the names for VoiceOver come from iOS. Ours are only the colors, in `App/Parts/Style.swift`, and a thin line around each card. In the dark look, the page is black and the cards are dark gray. The accent color is Yat Yat's, and switches have Apple's green. With "Increase Contrast", text and lines get stronger.

| Page | Content, in this order |
|---|---|
| History | The last texts by day, each with its time and at most two lines. A tap copies and says "Copied" for 1.2 s. At the bottom Clear history. Without texts, one gray line in the middle says what comes here, or that the history is off |
| Preferences | Appearance with the name of the effect, Models with the one in use, Cleanup, General |
| Appearance | Menus for the animation (7), the layout and the size. *Preview:* the switch Live preview, and the keyboard as it will look |
| Models | One row for each model on the iPhone, with its size and a switch. One switch is always on. Below them, in a card of its own, Download model opens a menu with the others; with the largest letters it shows no plus. While it runs, the row shows the progress and ✕, after a break Resume. A model that is not in use can be deleted |
| Cleanup | Collapse repeated words. *Filler words* and *Dictionary,* each with the number of its entries, open a page of their own: chips with ✕, and pairs of what was heard and what to write. Both pages have Add word. When the filler words differ from the standard list, Reset to defaults brings it back |
| General | Live preview, with the same value as on the page Appearance. Instant start, Keep history, Re-run setup. *About:* version, licenses |

What deletes texts or a model is a red row with a bin at the end of its page, and it asks first. There is one exception: whoever switches Keep history off also deletes the saved texts. The app asks before that, too.

**The preview** is drawn by the keyboard's own views: the recording view with an artificial voice, and the keys in the chosen layout and size. Each stands on a panel like iOS's, round at the top and square at the bottom. On the Duo, the panels are in line with the cards, and the globe is a key in the row. On the other iPhones, the panels go from edge to edge, and the globe stands below the row, as iOS draws it (ADR-052). While such an iPhone is held sideways, the preview shows no globe, because iOS draws it beside the row then. Of all these keys, only > and < do something.

### The setup

**One screen, three rows, one button** (R28). The button does the first thing that is missing and not on its way yet. One line above it says why, or what to tap.

| Row | The fact | How the app knows | The button |
|---|---|---|---|
| Microphone | The app may use it | iOS says so | "Allow microphone". After a no, iOS does not ask again, so the button opens the Settings app |
| Speech model | All files are there and checked | The app's own download | "Download model". Then the row shows the progress |
| Keyboard | Switched on, and Full Access | iOS's list of keyboards, which is not documented (F23), and for Full Access the keyboard's own report. A fresh report is enough for both | "Open Settings" |

- **Only facts count, never taps.** The app looks at them once a second, and a row gets its check mark when its fact is true.
- **The model comes before the keyboard,** because its download goes on while somebody is in the Settings app. iOS allows that for about half a minute. After that, the download waits until the app is back.
- **No keyboard comes up during the download,** because nobody could use it. If it is switched on already, its row says "On". When the model is there, our keyboard comes by itself and reports Full Access. If no report comes within 5 s, the line asks for Full Access and explains the globe key.
- **Two more screens** follow by themselves: "Getting ready", see below, and "Try it" with a text field, our keyboard and the button "Done". The check mark at the top right does the same as that button.
- **✕ closes the setup at any time.** A banner at the top of the app then names what is missing, and "Fix" in it leads back. The setup opens at each start until somebody has finished or closed it. "Re-run setup" on the page General begins it anew.

**Getting ready.** iOS prepares a speech model for the Neural Engine, the part of the chip that runs it. It does so again after each update of the app or of iOS, and only for the program that uses the model. So the keyboard has to be open. On this screen, a text field that nobody sees brings it up, and the setup goes on when the keyboard reports that the model works. The bar is in the keyboard (R36). Meanwhile the phone does not go dark, for at most 5 minutes. It does not go dark during a download either, however long that takes, because iOS would end the download.

- **After an update,** the app opens this one screen by itself and closes it when the model works. On the operator's iPhone, that took 46 s, and they did not have to tap anything.
- **To bring up our own keyboard,** and not the one that was used last, the app uses a call that Apple does not document. Where it does not work, a sentence explains the globe key after 5 s. After an update it comes after 15 s, because iOS once needed 11 s there to start the new keyboard.
- **Who does not open the app** after an update finds the line with the bar the next time the keyboard opens. The preparation goes on only while the keyboard is open.
- **Another model** has to get ready, too, after somebody has chosen it. The banner leads there, and the next start of the app opens the screen.
- **What iOS has prepared** stays on the disk for ever, also for versions that are gone. After some installs, that was 706 MB on the operator's iPhone, 595 MB of them from one preparation that was interrupted. So before its first load, the keyboard deletes what belongs to another version of Yat Yat or iOS, and what a process that is gone has left unfinished (ADR-053).

**The keyboard's report** is a small file that only the keyboard writes: when it was last on the screen, how far the model is, and why it could not be loaded. It is written each time the keyboard appears, every 2 s until the model is ready, and then only when something changes. iOS allows that only with Full Access, so a fresh report proves the access. The app can never learn that Full Access was taken away. It only sees that no report comes. So the banner says nothing about that, but the line in the keyboard does.

### Name, icons and credits

The name under the icon, in the list of keyboards and in iOS's Settings becomes "Yat Yat". The identifiers of the app and the keyboard stay, so the permission, the models and the signing keep working.

**Every icon, one by one.** Pictures are copied from the original's files. The four signs of the pages are letters in the original, drawn by certain fonts of the Mac. iOS has the same fonts, but takes others by itself, so each font is named. The app makes a picture of 22 points from each letter, because the fonts draw them in different sizes:

| Icon | Where on the Mac | On the iPhone |
|---|---|---|
| App icon, the smiling microphone | `icon-assets/source/yatyat_icon.svg` | `App/AppIcon.icon`, our conversion of that picture. 1 of 255 steps away on average. Same picture in light and dark. iOS makes the tinted one. The setup shows it, too. `src-tauri/icons/ios` must not be used, it holds an older icon |
| Menu bar, at rest | `src-tauri/resources/tray-idle.png` | `tray-idle`, on the Dictate key |
| General ⚙︎ | `src/settings/SettingsApp.tsx` | Letter of AppleSymbols |
| Appearance ◐ | the same | Letter of Hiragino Sans W4 |
| Models ▣ | the same | Letter of Apple SD Gothic Neo |
| Cleanup ✦ | the same | Letter of Menlo |
| History and preferences | have none on the Mac | Apple's symbols `clock.arrow.circlepath`, a clock with an arrow that goes back, and `slider.horizontal.3`, three sliders |
| ✕ and ■ on keys | `src/overlay/OverlayApp.tsx`, has no ■ | Apple's symbols, like the signs on all other keys |
| Face and arrow on the emoji key | has none | `emoji.face.grinning`, the sign of Apple's own emoji key, and Apple's symbol `chevron.down` |
| Signs on the keys >, < and settings | has none | Apple's symbols `chevron.right`, `chevron.left` and `slider.horizontal.3` |
| All other signs in the app, such as +, the bin and the check mark | letters in `CleanupSection.tsx` and `Onboarding.tsx` | Apple's symbols |
| Switch | `styles.css` | Apple's, in its green |

The effects, the clean-up and the icons come from Yat Yat. Its license asks for its notice, which is in the repository and in the app, on the page General under "Licenses". The emoji picker and the two speech models are named there, too.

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
| iOS ends the keyboard while it prepares the model | The keyboard comes back and begins again. That happened once in 12 times |
| That happens twice in a row | It does not try again for a day. The app says why, and a tap on the wide key begins again |
| iOS ends the keyboard twice in a row while somebody speaks | The same. The spoken words wait in the journal until that tap, but the key does not say that |
| A download stops | The setup and the page Models say why, and a tap goes on from there. If iOS has ended the app, the setup goes on by itself at the next start |
| Full Access is switched off later | iOS ends the keyboard, and the next one shows its line (R36). The app cannot see it |
| The permission for the microphone is taken away later | A keyboard that starts after that asks iOS and shows its line (R36). The app sees it when it is open the next time, and from then on its banner and every keyboard say so. Before that, a keyboard that was open already may keep its keys. A tap on the wide key then asks iOS for the microphone, and the keyboard shows the note if iOS refuses; a simulated iPhone did not refuse after XCTest reset the permission |
| The permission for the microphone is given back in the Settings app | A keyboard that starts after that has its keys. One that was open already may keep its line until Yat Yat is opened again, as the line says |
| Less than 3 GB are free | The preparation does not begin by itself, and the app says why. A tap on the wide key tries it anyway |
| The settings cannot be read yet | The keyboard keeps its last values, or shows the standard ones, and tries again after 0.25 s |
| An unknown effect, size or layout, for example after going back to an older version | The standard one |
| iOS does not tell the height of Apple's keys any more | Ours keep fixed heights: 43 points, 45 on the folded Duo, 39 or 46 on the unfolded one, and 32 on a low screen (Duo 33). They do not follow the larger display any more |
| iOS does not give out Apple's emoji sign any more | The key shows `face.smiling`, a sign that everybody may use |
| iOS does not let the keyboard open the app any more | The settings key does nothing, and all other keys work |
| The effect is too slow on an iPhone | It drops pictures, and its waves become slower. The speech model does not wait for it |

## Migration

| Step | Content | Gate | Way back |
|---|---|---|---|
| W10 | **The core:** settings read one by one, clean-up, live words, history, effects and level, the keyboard's report, the rules of the setup. Visible: filler words are gone | Core tests, accuracy with the real model as before, `script/test` | Revert |
| W11 | **The keyboard:** sizes, the recording view, the effects, both versions, the microphone before the tap, the emoji, the layouts, and the line for the time when nobody can dictate yet. The new name and the app icon | UI tests in Messages for both versions, pictures beside the original, a dictation on the operator's iPhone | Revert |
| W12 | **The app:** its pages with the history first, the section icons, the credits, Parakeet V3 as the standard and Ultra as an addition | UI tests, pictures of every page in light and dark. `script/speech` with V3 | Revert |
| W13 | **The setup** on one screen, "Getting ready" and the banner | UI test from a fresh install to the first dictation, and one after an update | Revert. The old welcome returns |
| W14 | **Small things:** N6 to N9, each only if it works | Own test for each | Each on its own |

W11, W12 and W13 come in one pull request. The states between them would have to be built and tested, and nobody would ever use them.

After each pull request, the app works, and everything that was there before is still there, except the six old themes, the key that hides the keyboard, and the undo after a cancel (ADR-051). The texts that name the app change together with its name.

**No data moves.** The operator is the only user and develops the app. They delete it whenever its files change, and the setup begins anew.

## Test strategy

| Requirement | How it is tested | Where |
|---|---|---|
| R20, R21 | The keys have their height and stand in one row. The recording view replaces them and goes with the tap on stop. The last key never moves, and on the Duo the first one does not either. Every note fits on the wide key in all sizes and layouts | Unit tests of the views, UI test on 18 Pro and Duo |
| R20, the colors | A picture of our keyboard beside Apple's, in fields and apps that are light, dark, or follow the phone | By eye and by measuring the pictures |
| R22 | Text field: the test from before. Live preview: Messages stays empty while the sentence plays, then holds it once. The switches in the app change the file that the keyboard reads | UI tests |
| R23 | The tests for lost words from before: leaving, cancel, a change of the field, a second dictation, a keyboard that ends, another app that comes to the front. Leaving is tested in both versions, the rest with the text field | `DeliveryTests`, `ViewsOnScreenTests`, UI tests |
| R24 | Pictures of every effect in one size and with Yat Yat's colors against those of the original, drawn with its own code. With our own colors and sizes, only that they can be seen well | Unit test with stored pictures |
| R25, R40 | Every page opens, and what is chosen there is in the file that the keyboard reads. The keyboard looks as it was chosen | `AppTests`. Pictures of every page in light and dark by eye |
| R29, R33 | The app icon, the recording view and the menu bar icon beside those of the Mac | By eye |
| R26 | 20 at most, two processes, off writes nothing even with an old copy of the settings, deleted texts never come back. A tap copies a text | `HistoryTests`, `WriterTests`, `JournalTests`, `AppTests` |
| R27 | Yat Yat's own cases. Sentences in German and English from which no word may go, and "um" in both languages. Fillers, then a line break by hand, then the rest | `CleanupTests`, `CleanupAsInYatYatTests`, `CleanupWhileTypingTests` |
| R28 | Which fact counts, and when the setup opens by itself. From a fresh install to the first dictation. No keyboard during the download, also when iOS does not say which keyboards are on. After an update. Closed, banner, and back | `SetupFactsTests`, `SetupTests`, `WelcomeTests` |
| R30 | A file with one broken value keeps the others, also after the next change. A file with Yat Yat's names is understood | `SettingsTests` |
| R31 | Every page of the app, and the first and the last screen of the setup, in the normal and in the largest text size: a name for VoiceOver, large enough to tap, easy to read, nothing cut off | The accessibility check of Xcode in `AppTests`. Three of its parts are wrong in some places, and left out there: the fonts everywhere, texts that are cut off on the pages inside Cleanup and General, and the contrast in the setup. The reasons are in the test. "Reduce Motion" by hand |
| R32 | Processor time and memory for one minute of recording | Once on the operator's iPhone, with Apple's Instruments |
| R34 | The effect draws although nothing else on the screen changes. The keyboard's height stays the same without a preview. Each dictation notes its late pictures | Unit tests, films of the simulator, events of the iPhone |
| R35 | The microphone is open before the tap, closes after its time, when the keyboard goes, also while it is opening, and without a sign of life. It stays closed when the switch is off. Sound from before the tap is never sent. After an update, the app gets the model ready without a tap | `WebMicrophoneTests` with the real web page, UI tests, events of the iPhone. Music, calls and headphones by hand |
| R36 | No keys without the model, without the permission for the microphone, without Full Access, and while iOS prepares the model. Then all of them. During one try, the bar never goes back and is never full too early | `ModelWaitTests`, `KeyRowTests`, `StatusTests`, and `SettingsTests` and `SetupTests` for the newer answer about the microphone and its time. UI tests that take the model or the permission away and bring it back, also while a keyboard is open, and one without Full Access |
| R37 | The picker opens and closes with its key, types an emoji, and goes when somebody speaks or turns the page | Tests of the views, UI test |
| R38 | A released keyboard view leaves nothing behind. Of 60 openings in a row, the last ten need less than 2 MB more than those in the middle. Once and by hand: 41 MB after 50 openings and 40 MB after 300, 33 MB at the start and 34 MB after ten pauses of 3.5 minutes | Unit tests, UI test on the Duo, events of the iPhone |
| R39, R42 | Each layout has its keys, and they fill the row. With all keys, Dictate is in the middle. Return has one place in all layouts, and delete covers its usual one. A tap on > shows the second page, a tap on < or a swipe leads back, and the settings key opens the preferences of the app | `KeyRowTests`, UI test on 18 Pro |
| R41 | The keys are as high as Apple's, the small ones are as wide, and they stand where its last row stands. That is tested for each way to hold an iPhone, also for the unfolded Duo. On the iPhone of the test, iOS names the height that we expect. In both other sizes, the height, the corners, the signs, the letters, the time, the dot and the effect are smaller or larger by the same factor. The words follow the text size of iOS, and the keys do not | `KeyPanelTests`, `KeyRowTests`. Pictures of all five simulated iPhones, measured beside Apple's keyboard |
| R43 | A quick second tap, a slip from delete to return and a tap on a key that has just come do nothing. An offer waits while the second page or the emoji are open. A dictation that began beside ✕ is still there after a quick double tap on ✕, and a slower second tap cancels it | `KeyPanelTests`, `KeyRowTests`, UI test on 18 Pro |

## Observability

The event file gets, for each dictation:

- the version, the size and the effect, and the number of words that the clean-up took out,
- how many pictures the effect drew, how many were late, and the longest time between two,
- how many blocks of sound arrived, how many were empty, and how much never came,
- whether the microphone was open before the tap, and what was wrong with it if it was useless,
- how often iOS swapped what it knows of the text field, and how long that took at most,
- how warm the phone was, and whether it saved power.

Each time the keyboard appears and goes, it notes its memory with one decimal. When it appears, it also notes whether it has Full Access, how many keyboard views still exist, and how many of them have keys. The app notes at each start which parts of the setup are there, and each change while the setup is open. These are numbers and names of settings, never words, and not the name of a microphone, which often holds the name of its owner. `script/events` shows them after a day of use, beside the numbers from before for the first sound, the text and the memory.

## Risks and open questions

| Risk or question | What we do |
|---|---|
| The orange dot before the tap bothers, or looks as if somebody listens. In the first 18 minutes, it was on for 180 s without a dictation, and 4 of 24 openings were used | It goes after 10 s. The switch "Instant start" ends it. The operator tells us whether it is worth it |
| iOS does not tell us whether another app records. A keyboard that only appears could end a voice memo that runs in the background | We try it once with Voice Memos (#25) |
| iOS shows its volume display when the microphone opens, as the operator saw in the first version | Since then, the page opens the microphone before the part that plays sound. The operator tells us whether it still comes |
| iOS ended the keyboard once in 12 times while it prepared the model, with 145 MB where 59 are usual | It came back and began again. Whether it would have finished, we do not know. If it happens more often, the events show it, and #26 looks into it |
| The bar during the one-time setup is a guess | It follows the last time and gets slower near the end, so it never waits at 100 % for long |
| Without Full Access, the keyboard has no keys at all (ADR-061). Apple's rules for the App Store ask that a keyboard works without it | Only the operator has this app. Before it goes to others, we have to look at this again (#21) |
| The language around an "um" is guessed wrongly | It was right at all 3,209 places, but those sentences were read aloud. "um" can be taken off the list |
| Apple changes its keys in a later iOS | The height follows by itself, as long as a row differs by less than 3.5 points from the usual one in `Look/AppleKeys.swift`. Everything else is measured again with each new iOS. Until then, our keys look a little different, and all of them work |
| iOS drops a call that Apple does not document: for the height of the keys, for the emoji sign, or for opening the app | The keyboard can do without each of them, see "When something goes wrong" |
| Somebody forgets that the second page is open and wants to speak. The finger hits the settings key or delete | The first page comes back by itself when the keyboard appears and after a message. The operator tells us whether that is enough |
| The jump of the height with a live preview bothers, or a form stays shifted after the dictation | The standard version does not grow at all |
| The effects on the iPhone: heat and stutter, while the model works | Each dictation notes both. 30 pictures a second cost half. The longest step of the waves has to be 1/20 s then, as with "Reduce Motion" |
| The level: our page records with echo cancellation, and speech is loud there. The effects may stand at the top | One constant shifts the level. Set on the operator's iPhone |
| Nobody feels the light tap at the first sound, because iOS leaves out vibrations while something records | One call allows them. It was lost for some versions and is back. Whether it counts when a web page records, only the iPhone can tell |
| The keyboard clears two private parts of iOS's keyboard view, or each old view would stay in memory for ever | It does so only if iOS still has them, and a test notices when that changes |
| Return where ■ was sends a message by accident | 0.5 s without taps. The operator tells us whether that is enough |
| Is Matrix missed? The operator had asked for it (R17), and Yat Yat has nothing like it | Out for now. N9 brings it back as an effect |
| iOS changes its undocumented list of keyboards, or the call that brings up our own | The setup has a way on without both: the keyboard's own report, and a sentence that explains the globe key |
| Apple does not allow undocumented calls in apps that others get | Only the operator has this app. They go before anything is handed to others (#21) |
| Who decides about differences between the two later? | The operator and Yat Yat's maintainer. Two faults go to the maintainer now: words that stop settling, and word lists that spoil German |
| Not doing it: the projects drift apart, and the merge costs more with each month | This program |

**Tried on the operator's iPhone Duo,** all on 2026-12-14. In the night: the recording view with the live preview, which the operator has switched on themselves, the smallest size of that time (44 points), the microphone before the tap, nine dictations with two late pictures, and the preparation of the model in the app. They like the look. In the morning: the new pages, and the setup from a fresh install to its last screen. They then asked for the changes in ADR-061 and for the button "Done". In the version with the text field, there have only been three dictations.

**Tried on the operator's iPhone Air,** from 13:00 on 2026-12-14, with the version before ADR-067 to ADR-070. The setup, with the changes in ADR-061, took 81 s from the first start of the app until the model worked. 31 s of them were the download, and in 28.4 s iOS prepared the model. On the Duo, iOS needs 48 s for that. In the first dictation, the text was there 122 ms after the last sound, and no picture of the effect was late. In the next two, the first sound came 17 and 14 ms after the tap. The keyboard may use 177 MB, as on the Duo. It used 27 MB, and 54 MB at most.

**Never tried on an iPhone:** the 17 Pro, the 18 Pro and the 18 Pro Max, the unfolded Duo, an iPhone held sideways, heat and cost of drawing over a longer time. The same goes for all that ADR-067 to ADR-070 have changed: the sizes and layouts of the keys, the question that ✕ asks, and the key that opens the app. All numbers on fillers come from sentences read aloud, not from free speech.

## Decision records

**ADR-028: Yat Yat's look and behavior, exactly, wherever an iPhone allows it.** Decided by the operator. Replaces ADR-018 and ADR-019. The maintainer of Yat Yat agrees, and the projects will merge. It holds for the recording view, the effects, the settings, the name and the app icon. Replaced by ADR-057 for the look of the pages, by ADR-058 for the way through them, and by ADR-060 for the setup. What else differs is in ADR-031, 033, 036, 040 to 042, 045, 049, 059, 064 and 067 to 070.

**ADR-029: The architecture stays.** Decided by the operator. The keyboard does everything. The app never records.

**ADR-030: Only the recording view while somebody speaks, and it may be higher than the keys.** Decided by the operator. Replaces the parts of R1 and ADR-016 on the height and on cancel. Our globe is not there while recording, so on the Duo one taps stop first. The operator would accept a globe at the left if something could get stuck without it. Nothing can: ✕ and ■ work 0.35 s after the tap. The agent decided that this is enough.

**ADR-031: Live preview or text field, as a switch, with the text field at first.** The two versions are decided by the operator. The agent first chose the preview as standard and changed that after the operator had tried it and found it less smooth than before: iOS lets a keyboard grow only in a jump, and the app behind it jumps, too. The standard is the agent's choice. On the Mac, live words are off at first, too. The operator uses the preview and has not confirmed the standard. Changes ADR-015: the preview is back, as a choice. With the preview, a text whose operator has left before the tap on ■ is offered and does not complete itself. Alternative: the journal could also keep the field and the text before the cursor. But a chat has no name that iOS gives us, and a text in the wrong chat is worse than one tap.

**ADR-032: Draw it anew instead of showing Yat Yat's web code or Apple's lists.** Decided by the agent. It holds for the keyboard, see "Options". Replaced by ADR-057 for the pages of the app.

**ADR-033: Stop at the right, cancel at the left, both as keys.** Decided by the agent. The operator named a stop button, which Yat Yat does not have. Its cancel button stays, because without it nobody could end a recording that has not started yet. Alternatives, drawn and compared: a wide stop key below, which takes 50 points more from the app, round buttons as on the Mac, which are harder to hit, and the words in the same line as the effect, which shows only a few of them. The last one is used on low screens.

**ADR-034: 50 points as the standard height, 60 as Large, and parts a little larger than on the Mac.** Replaced by ADR-067. The operator had decided that the sizes may differ from the Mac's, so that the proportions look right on a phone, and had found 60 points too high. The agent chose the numbers.

**ADR-035: History on a page of its own, in the place of Hotkey, off at first.** The operator wanted a history only if the keyboard can hand its texts to the app without a new architecture. It can: it writes into the shared folder already, and the app only reads there. That holds. The agent decided on the place and on the standard. Replaced by ADR-058 for the place, and by ADR-059 for the standard.

**ADR-036: Own standard lists for the clean-up.** Decided by the agent. Yat Yat's lists spoil 16 of 100 German sentences, and the operator speaks German and English. So no list had a word that can be right in one of the two languages. It holds for the words said twice. Replaced by ADR-064 for the filler words.

**ADR-037: The stylesheet's colors in the app, darker ones with "Increase Contrast".** Decided by the agent. Replaced by ADR-057. The new pages also have stronger colors for those who have asked iOS for more contrast.

**ADR-038: Full Access is known only from the keyboard's report.** Decided by the agent. Replaces ADR-025, which looked whether the keyboard's event file exists. That file stays for ever, so an old yes would count.

**ADR-039: Yat Yat's names in the settings file, our own identifiers for app and keyboard.** Decided by the agent. Nobody has a file with other names yet, so this costs nothing now and helps at the merge. New identifiers would cost the permission, the models and the signing on the operator's iPhone. They can change at the merge, with a plan for that.

**ADR-040: The original is corrected where it has faults.** Decided by the agent. The rule for settled words (see "The text") and the word lists (ADR-036 and ADR-064). The maintainer hears of both now, see "Risks". Seven slips in the layout of the Mac's pages, such as a gray error text, are told at the merge. The iPhone does not have those pages any more (ADR-057).

**ADR-041: No "Writing" figure.** Decided by the agent. On the Mac, sparks write while one waits for the text. Here the keys come back with the tap on stop (ADR-045), and the text follows after a tenth of a second. The figure was ported and then taken out again: it could only show while the model was not ready, and now there are no keys then (ADR-050). A text that takes longer than 2 s is named on the wide key.

**ADR-042: No choice of colors, and no frame around the recording view.** Decided by the operator: only the animation can be chosen. iOS does not let a keyboard color the panel, and colored keys on a gray panel would look wrong. A box on the panel would be a rectangle within a rectangle. The keys have iOS's color. For the effects, the agent chose the colors of iOS 27, one set for light and one for dark, because the operator asked for the colors that fit the look of iOS best. Replaces ADR-020.

**ADR-043: The first and the last key stay, and the rest changes in a quarter of a second.** Decided by the agent. The first version let all keys fade and a box slide in, and the operator found it less smooth than before. What does not move cannot stutter. What comes also grows from 90 %, until 0.4 s. Since ADR-067, the first key stays only on the Duo. On the other iPhones it is wider than ✕, so ✕ fades in over it. Alternative: no transition at all, which looks like a fault.

**ADR-044: The microphone is open before the tap, for at most 10 s.** Decided by the agent. The operator had asked whether the keyboard can do more when it opens, so that the wait after the tap goes away. They have not said yet whether the orange dot is all right. It costs an orange dot that shows before anybody speaks. What is heard before the tap goes nowhere, and a switch ends all of it. Alternatives: only warming up Apple's sound process, which saved nothing that we could measure, or keeping the microphone open the whole time, which costs battery and trust.

**ADR-045: The keys come back with the tap on stop, not with the text.** Decided by the operator. The agent had first waited for the text, as the Mac does. The text usually follows within 0.3 s.

**ADR-046: The app gets the model ready, in the setup and after each update.** The operator asked that the setup does this. The agent added the updates, because iOS forgets the prepared model then. Only the program that uses the model can do it, so the app opens the keyboard for it. Alternative: a push in the background, which iOS gives neither program for a whole minute.

**ADR-047: Only the newest view counts, and one that comes too early belongs to another app.** Decided by the agent. A keyboard view can keep its window although another app has taken over its place. Who asked each view whether it was still there got a wrong yes, and the microphone stayed open. And iOS tells the old view too late: tried in the simulator, a change between two apps with open keyboards showed the new view first in 9 of 9 cases, and a dictation went on and wrote into the other app. Inside one app, iOS hid the old view first in all of 14 kinds of changes: the next field, a field of another kind, a sheet, an alert, a web page, another window, a password field, and back. So a new view beside an old one ends the dictation. Alternative: iOS also reports that the app in front has changed, but it does that for a look at the Control Center, too. What it reports when an app is out of sight is used (ADR-055).

**ADR-048: Nothing is carried over from older versions.** Decided by the operator, who is the only user so far and can throw old data away. The code that deleted older folders and models is gone, and unknown files stay unread.

**ADR-049: A ready-made emoji picker in the place of the key for hiding.** Decided by the operator, who hardly used the key for hiding, and only on the condition that a finished component can be used. The agent chose ISEmojiView: it is small, made of Apple's own views, under the MIT license, and it knows skin tones and the last ones used. Alternatives: EmojiKit, which needs more code around it, and a switch to Apple's emoji keyboard, which no public call can do. Who wants to hide the keyboard swipes it down or taps beside it, as everywhere on the iPhone.

**ADR-050: No keys while iOS prepares the model.** Decided by the operator: only a text that says that this happens once and asks to wait, and if possible a small bar in the same line of keys. Replaces the rule that one can dictate during that minute and the text follows. iOS gives no progress, so the bar is a guess. The words, the limits and the globe on the Duo are the agent's. ADR-061 extends this to everything that can be missing.

**ADR-051: No "undo" after a cancel.** Decided by the operator, who had tried it and did not like it. So ✕ deletes the sound at the tap, also if iOS ends the keyboard a moment later. Nothing waits for a change of mind. Only a dictation that began right beside ✕ needs a second tap (ADR-069).

**ADR-052: The preview in the app always shows a globe.** Decided by the operator. It stands where the iPhone has it: in the row on the Duo, and below the row on the others, where iOS draws it. At first it stood in the row on every iPhone, so that the row looked symmetric. Since ADR-067, the row is symmetric without it. The agent made one exception. While an iPhone other than the Duo is held sideways, the preview shows no globe, because iOS draws it beside the row then.

**ADR-053: The keyboard deletes what iOS has prepared for other versions.** Decided by the agent. iOS keeps it for ever. A small note beside it names the version that it belongs to. Without that note nothing would tell a preparation that is in use from an old one. Alternative: ask the operator to delete the app now and then.

**ADR-054: The keyboard helps iOS to release its old views.** Decided by the agent. In iOS 27, a keyboard view owns two small views that own it, so neither is ever released, 3 to 10 KB for each opening. The keyboard cuts that tie when its view goes. It is private to iOS, so this goes before anything is handed to others (#21).

**ADR-055: The keyboard closes a view whose app has gone out of sight.** Decided by the agent. When another app starts, iOS forgot to take our view away in 3 of 6 tries in the simulator. After the way back, that view stood there again, and what it typed arrived nowhere: neither with "return", nor after a tap into the field. Five ways were tried. Closing the view at the moment when iOS says that the app is out of sight works: iOS makes a new one for the way back, and its text arrives. Alternatives: ending the whole keyboard at that moment works, too, but the speech model has to be loaded again. Hiding the keyboard at that moment changes nothing. Closing the view only after the way back brings Apple's keyboard instead of ours.

**ADR-056: The sound goes to the disk in pieces of 0.3 s.** Decided by the agent. Before, each of the 23 blocks per second was its own write. iOS itself complained in a report on the operator's iPhone: more than 1 GB of writes in 70 minutes, for 26 dictations. Now there are 3 a second. If iOS ends the keyboard in the middle, up to 0.3 s more can be lost.

**ADR-057: The pages follow ChatGPT's app for iPhone, and are made of Apple's parts.** Decided by the operator, after they had used pages that looked like the Mac's. Those took too much space. The pages have to save space and be easy to skim, and ChatGPT's app is the example for that. For the same reason, all texts are short. The agent chose Apple's list, switches, menus and dialogs. Their measures are nearly those of that app, and text size, VoiceOver and contrast come with them. Nothing is copied from it, neither code nor pictures. Replaces ADR-037, and for the pages ADR-028 and ADR-032. The price: the app and the Mac's settings no longer look alike, and the merge has to deal with that. Alternatives: the Mac's pages, which were built, or the same look as views of our own, which would rebuild Apple's list by hand.

**ADR-058: The history first, and four rows behind one icon.** Decided by the operator, from pictures of nine ways through the app. Before, a bar at the bottom had five icons with small words, which looked old-fashioned. On the Duo, they wanted two icons, one for the history and one for the preferences. The order of the rows and a new sign for the history are their wish, too, because the old one looked like a pie chart. The price is one more tap for every setting. Replaces the place in ADR-035. Alternatives: one sheet with all settings behind the icon (the agent's choice), a switch between the two at the top or at the bottom, or a round button at the bottom. One long list, a menu at the side or in the title, and a bar without words were drawn, too.

**ADR-059: The history is on at first.** Decided by the operator. The app opens with it now (ADR-058), and while it is off, that page is empty. The texts stay on the iPhone, in no backup, and at most 20 of them. Replaces the standard in ADR-035. Alternative: off at first, as on the Mac. The agent had chosen that for privacy.

**ADR-060: The setup is one screen with three parts.** The operator asked for a setup with as little as possible, after ChatGPT's app and with the newest parts of iOS 27. The agent chose how. All three parts are on one screen, so nobody has to count steps. The model comes before the keyboard, see "The setup". There is no button for "later", because ✕ does the same. The button "Done" is the operator's wish again, because the check mark at the top is easy to miss. As on the Mac, only checked facts count. Replaces ADR-028 for the setup. Alternative: Yat Yat's screens, one for each step, which were built first.

**ADR-061: One line instead of the keys whenever nobody can dictate, and no keyboard during the download.** Decided by the operator, after the setup on their iPhone. The keyboard was there during the download, when nobody could do anything with it. And the line has to show whenever the keyboard is not ready yet. The words and the order of the questions are the agent's. Extends ADR-050. The price: without Full Access, not even delete and return are there, and the App Store asks for more, see "Risks". Alternative: all keys, with notes on the wide key such as "Allow Full Access", as before.

**ADR-062: The keyboard asks for Full Access once, when it appears.** Decided by the agent. We had read that the first answer can be wrong (F16), so the keyboard waited for up to 5 s before it believed a no. In iOS 27.2, the answer comes from iOS's own list of permissions each time. It was right from the first moment in all 191 openings that the operator's iPhone has recorded (F29). So the line of ADR-061 is there at once. Alternative: keep waiting, and show keys that do nothing meanwhile.

**ADR-063: Parakeet V3 is the standard, and Parakeet Ultra can be added.** Decided by the operator. Yat Yat on the Mac recommends V3, too. It makes slightly more mistakes. In 862 German recordings, 4.99 % of the words were wrong, with Ultra 4.40 %. In 588 English ones, it was 6.92 % and 6.41 %. Both need 632 MB. `script/speech` measures V3 now. In all 2,620 recordings of its English test set, 2.11 % of the words are wrong, and 2.3 % are allowed. In every tenth of them, it is 2.26 %, and 2.5 % are allowed. Replaces the standard in ADR-021. Alternative: Ultra as before.

**ADR-064: The operator's list of filler words, and "um" stays only in German.** Decided by the operator: all words of their list are on the standard list, "um" too. Twelve of the 19 sounds are theirs, and seven were there before, such as "ähm". For "um", that means: the keyboard takes it out of every text that is not German, and leaves it in German ones. The agent chose Apple's recognizer to tell the languages apart, because it works offline. Four words on each side were enough in all recordings, see "Text clean-up". Replaces ADR-036 for the filler words. Alternatives: "um" on no list, which leaves it in every English text, or one language for the whole text, which fails as soon as somebody mixes the two.

**ADR-065: The preview looks like the real keyboard, and its switch is on two pages.** Decided by the operator. The preview stood in cards and later between two thin lines, which no real keyboard has. The switch "Live preview" belongs to the preview, because one sees there what it does. It is also on the page General, as before, for now. The globe in the preview stays (ADR-052). Alternatives: a card with a margin, as before, and one place for the switch, which the operator wants to decide later.

**ADR-066: The first key stands above iOS's globe.** Replaced by ADR-067. The operator saw that iOS's globe was out of line with our row, and wanted it lined up as on the Duo. A keyboard can neither hide nor move that globe (F28). So the agent moved our keys: the first and the last one became so wide that the middle of the first one was right above the globe.

**ADR-067: The keys are as large as Apple's, and the row is symmetric.** Decided by the operator. The choices are the size of Apple's keyboard, a smaller one and a larger one, and all three follow the larger display of iOS. Return is as small as delete. The emoji key has exactly Apple's sign, and is as wide as delete and return together, except on the Duo. The agent chose the names, the factors 0.88 and 1.2, and the way to the numbers. The agent also decided that only the words follow the text size of iOS. The keys do not, because Apple's do not. Replaces ADR-034 and ADR-066. The price: on some iPhones, the keys are lower than the 44 points that Apple recommends for a finger, as Apple's own keys are. And two calls are not documented. Alternative: heights of our own, as before.

**ADR-068: Three layouts, with All keys as the standard.** The operator wanted the app to offer several layouts, and described two of them: the symmetric row, and the wide Dictate with a second page. Decided by the agent: the names, the third layout, the standard, and the place of the settings key. Three other agents drew layouts, and a fourth one compared them. It asked how many taps the common things need, how far a thumb has to go, what a tap out of habit can do, whether the row is symmetric, and how quickly one understands it. Five ideas were rejected. Only a Dictate key: Two pages has nearly the same key and still reaches delete and return. Keys that come only after a dictation: delete would stand where Dictate was, so whoever wants to speak again would delete letters. Delete at the left: ✕ comes up exactly there while somebody speaks, and a right thumb would have to cross the screen. A second page that opens by itself: the keys would change under a finger that wants to speak again. Both pages side by side on a wide screen: turning the iPhone must not change what somebody has chosen.

**ADR-069: ✕ asks first when the dictation began beside it.** Decided by the agent. Without the question, one tap out of habit would cost all words, see "✕ asks first" under "The keyboard before a dictation". Everywhere else, ✕ still acts at once. Alternatives: ✕ and ■ on swapped sides after such a start, which puts ✕ where everybody taps to stop. Or no ✕ after such a start, which takes it away from most dictations that begin right after a tap on the globe. Or an undo, which the operator does not want (ADR-051).

**ADR-070: A key that opens the app.** Decided by the agent, after an idea of the operator. The key opens the address `yatyat://preferences`, and the app shows its preferences. Apple's documentation does not say how a keyboard can do that. But the object that stands for the running program opens addresses for a keyboard, too (F31). That works in the simulators of the Air and the Duo, from Messages. On a real iPhone, nobody has tried it yet. The key is only on the second page, so that nobody leaves the keyboard by accident. Like the other calls that are not documented, it goes before anything is handed to others (#21).

# Using the Yat Yat keyboard

After [setup](../README.md#dictate-your-first-sentence), hold the globe key in a text field and choose **Yat Yat**.
Tap **Dictate** to start. Tap the red square, timer or animation to stop. Tap **✕** to discard the recording.

## Where the words appear

| Live preview | While you speak | After you stop |
| --- | --- | --- |
| Off (default) | Words appear in the text field. | The keyboard corrects the draft. |
| On | Words appear above the keys. | The keyboard inserts the final text once. |

If you change fields or move the cursor while the keyboard finishes, look for **Insert**.
Tap it in the field where you want the words. If you left mid-dictation, return to the original draft.
When the words already there still match, the keyboard can offer just the missing ending.

## Recording limits and recovery

- Recording stops after ten minutes or one minute without speech. If live words pause, the keyboard can still record.
- The keyboard saves audio on the phone as you speak. If saving stalls for a minute, it stops and retries.
  **Couldn’t save audio** means the unsaved part was lost. Free up space before recording again.
- After installation or an iOS update, keep the keyboard open while the model prepares. This can take about a minute.
- **Instant start** can open the microphone for up to ten seconds when the keyboard appears.
  The orange dot can appear before you tap. Recording starts only when you tap **Dictate**.
  Turn off **Instant start** in **General** to wait until the tap.

## Preferences

Open Yat Yat to copy a recent transcript or tap the sliders to change preferences.

| Page | Controls |
| --- | --- |
| Appearance | Animation, key layout, key size and live preview |
| Models | Parakeet V3 or the optional Parakeet Ultra |
| Cleanup | Filler words, repeated words and your dictionary |
| General | Live preview, instant start, the last 20 transcripts and setup |

See [how the keyboard records and transcribes](design/2026-12-13-offline-dictation-keyboard.md)
and [how the iPhone design relates to desktop](design/2026-12-13-yat-yat-on-the-iphone.md).

## Credits

The effects, icons and cleanup rules come from [Yat Yat](../../README.md) by Jorge Pereira.
The emoji picker is [ISEmojiView](https://github.com/isaced/ISEmojiView) by isaced.
Both use the MIT license. See the [vendor changes](../Vendor/ISEmojiView/CHANGES.md).

The speech models are NVIDIA’s Parakeet V3 and Moondream’s Parakeet Ultra, converted to Core ML by FluidInference.
The tests use LibriSpeech recordings. The models and recordings use CC BY 4.0.
See the [license texts](../Licenses).

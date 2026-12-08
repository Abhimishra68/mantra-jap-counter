# Mantra Jap Counter

A standalone Flutter application that counts mantra recitations using live speech recognition. Add any mantra and jap target (such as **Om Namah Shivaya** for **108** counts), tap the microphone, and chant — the counter increments **only** when the full mantra is recognised, ignoring incomplete fragments or other phrases.

---

## Features

- **Voice-Verified Jap Counting**: Listens continuously in rolling sessions (`speech_to_text`), incrementing only on complete mantra matches and showing real-time `✓ Matched +1` / `✗ Not the mantra` feedback chips alongside the live `Heard:` transcript.
- **Custom Mantras & Targets**: Add, edit, reset, or delete mantras with quick target chips (`11`, `21`, `51`, `108`, `1008`) or any custom target (`>= 1`). Seeded out of the box with `Om Namah Shivaya`, `Hare Krishna Hare Krishna Krishna Krishna Hare Hare`, and `Om Gam Ganapataye Namah`.
- **Progress Ring & Mala Tracking**: Animated circular progress ring (`CustomPainter`) displaying current count, target, and mala number, with haptic feedback on each count and on mala completion.
- **Completion Dialog & Next Mala**: Automatically stops the mic on target completion, triggers heavy haptic feedback, and lets you immediately advance to the next mala (`malasCompleted + 1`, `count -> 0`).
- **Manual Fallback Controls**: `−1` undo, `+1` manual tap, and confirmed `Reset` controls always work even if microphone permissions or speech recognition are unavailable.
- **Persistent Local Storage & Screen Wakelock**: Saves progress, completed malas, lifetime count, selected language, and match strictness in `SharedPreferences`, and keeps the screen awake (`wakelock_plus`) while listening.

---

## How Mantra Matching Works

The pure-Dart matcher in `lib/core/mantra_matcher.dart` handles both English/Latin phonetic spellings and Devanagari output from the speech recogniser:

1. **Devanagari Transliteration (`transliterateDevanagari`)**: Converts Devanagari script (e.g. `ओम नमः शिवाय`) into phonetic Latin form (`oma namah shivaaya`) when Devanagari Unicode characters are present.
2. **Phonetic Normalisation (`phoneticKey`)**: Absorbs common speech-to-text spelling variations (`aum -> om`, `sh -> s`, `ph -> f`, `w -> v`, `z -> j`, `q -> k`, `ck -> k`, `ee -> i`, `oo -> u`, drops silent `h` and duplicate letters, and trims trailing `a` on longer words) so `shivaya`, `shivay`, `shivaay`, and `शिवाय` all map to `sivay`.
3. **Fuzzy Sliding Window (`MantraMatcher.countOccurrences`)**: Scans heard words with a greedy window around the target word count (`max(1, n - 2)` to `n + 2`) using normalised Levenshtein similarity. This tolerates merged or split words (such as `om namahshivaya`), counts multiple repetitions in one phrase, and rejects partial fragments (`om namah`) or unrelated chants (`hare krishna hare rama`).
4. **Per-Session Monotonic Counting (`MantraCountTracker`)**: Tracks matches already counted within the active listening session so growing partial transcripts and repeated final results never double-count. On final results, the controller stops and cleanly restarts a fresh session.

---

## Running the App

### Chrome (Web)

```powershell
cd d:\Downloads\jobs\mantra_jap_counter
flutter run -d chrome --web-port 8686
```

Open `http://localhost:8686` in Google Chrome, allow microphone access when prompted, open a mantra card, and tap the mic button to start chanting.

### Android Phone (Physical Device)

1. Enable **Developer options** and **USB debugging** on your Android phone and connect it via USB.
2. Verify it appears with `flutter devices`.
3. Run:

```powershell
cd d:\Downloads\jobs\mantra_jap_counter
flutter run
```

*(If building an APK locally fails due to Android SDK licenses, run `flutter doctor --android-licenses` first.)*

---

## Adjusting Speech Language & Strictness

Tap the **Settings** (gear) icon in the top-right of the counter screen:

- **Speech language**: Defaults to `en_IN` (or `hi_IN` / system locale if unavailable). **Tip:** `hi_IN` (Hindi) often captures Sanskrit mantras accurately, while `en_IN` works well for mixed/English phonetics.
- **Match strictness** (`60%` to `95%`, default `75%`): Slide toward **Lenient** if valid chants are occasionally skipped, or toward **Strict** if background speech causes false positives.
- **Keep screen awake**: Toggle `WakelockPlus` during active listening.

---

## Known Limits

- **Android restart beep**: Android's system `SpeechRecognizer` plays a short start/stop chime whenever a recognition session finishes and automatically restarts.
- **Recogniser & locale dependency**: Recognition accuracy depends on the device/browser speech engine (Chrome Web Speech API or Android Google Speech Services) and selected locale.
- **Internet connectivity**: On many Android devices and in Chrome Web Speech API, audio is processed remotely by Google's recogniser, so an active internet connection may be required.

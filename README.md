# Mantra Jap Counter — Web App & Month-Wise Naam Jap Tracker

A responsive Flutter web & mobile application for counting mantra recitations via live speech recognition or digital mala taps, paired with **Month-Wise Naam Jap Analytics**, daily streaks, heatmaps, and JSON backup/restore.

**Live Web App:** https://abhimishra68.github.io/mantra-jap-counter/

---

## Key Features

- **Voice-Verified Jap Counting**: Listens continuously (`speech_to_text` / Chrome & Edge Web Speech API) with exponential backoff on network glitches, incrementing **only** when the full mantra is recognized (`✓ Matched +1` / `✗ Not the mantra`).
- **Digital Mala & Keyboard Mode**: Tap the central progress ring (`ProgressRing`) like digital beads, use `+1` / `−1` / `Reset`, or use desktop keyboard shortcuts (`Space` / `Enter` = `+1`, `Backspace` = `−1`, `M` = toggle Mic).
- **Month-Wise Naam Jap Analytics (`Monthly Stats` tab)**:
  - **12-Month Interactive Bar Chart**: Compare Jan–Dec Naam Jap totals for any year and tap any month to drill down.
  - **KPI Cards & MoM Growth**: Selected month japs (with % vs previous month), malas completed, active days & daily average, and current/best streak.
  - **Daily Activity Calendar Heatmap**: 5-level saffron intensity grid showing daily consistency for the selected month.
  - **Mantra-Wise Breakdown & All-Months History**: Percentage share per mantra (retaining historical names even if edited/deleted) and one-tap **Share Summary** to clipboard.
  - **Log Past Jap**: Manually record physical mala sessions for today or any past date.
- **Custom Mantras, Preset Library & Auto-Advance**: Seeded defaults + 10-mantra Preset Library (Om Namah Shivaya, Radha Naam, Ram Naam, Hare Krishna, Gayatri, etc.), optional Auto-Advance Mala mode, and daily goal progress banner.
- **Light / Dark / System Theme & JSON Backup**: Toggle themes from the AppBar and export/restore all mantras, history, and settings as portable JSON.

---

## Voice Recognition Tech Stack (3 Production Engines)

Switch engines anytime on the **Chant & Count** screen:

1. **Gemini Live AI (`gemini-2.5-flash-native-audio-preview-12-2025`)** — *Production Neural Raw Audio*:
   - Streams raw **16kHz 16-bit PCM microphone audio** via Web Audio API directly over bidirectional WebSocket (`BidiGenerateContent`).
   - Primed with your exact mantra + aliases via `systemInstruction`, fusing real-time `inputAudioTranscription` AND raw-audio function calling (`record_mantra_jap`) with zero double-counting — accurately catching slow, fast, whispered, or approximate chants (e.g. `om nmh shivy`).
   - Connect using either a free personal key from [Google AI Studio](https://aistudio.google.com/apikey) (stored locally in your browser only and stripped from exported backups) OR a self-hosted WebSocket proxy using [cloudflare-worker/gemini-live-proxy.js](cloudflare-worker/gemini-live-proxy.js) so mass users never need a key.
2. **Smart Voice (Free — Hindi/Sanskrit `hi-IN` Fixed)**:
   - Uses Chrome/Edge Web Speech API (`continuous = true`, `maxAlternatives = 5`, BCP-47 locales).
   - Auto-detects Indic/Sanskrit mantras (`Om Namah Shivaya`, `Radha Radha`, `Hare Krishna`, etc.) to default to **`hi-IN`** instead of English `en-IN` (preventing English dictionary hallucinations), and rotates cleanly on finalized boundaries every 5 segments / 18s to eliminate Chrome's continuous-session decoder drift.
3. **Rapid Pulse (100% On-Device, Zero-Latency Offline Mic VAD)**:
   - Pure Web Audio API RMS energy-envelope detector with adaptive ambient noise floor and live volume bar — counts every spoken vocal burst in **< 30ms** offline at any speed (even ultra-fast Naam Jap).

---

## How Mantra Matching Works

The pure-Dart matcher in `lib/core/mantra_matcher.dart` handles both English/Latin phonetic spellings and Devanagari output:

1. **Devanagari Transliteration (`transliterateDevanagari`)**: Converts Devanagari script (e.g. `ओम नमः शिवाय`) into phonetic Latin form (`oma namah shivaaya`).
2. **Phonetic Normalisation (`phoneticKey`)**: Absorbs common speech-to-text spelling variations (`aum -> om`, `sh -> s`, `ph -> f`, `w -> v`, `z -> j`, `q -> k`, `ck -> k`, `ee -> i`, `oo -> u`, silent `h`, duplicate characters, trailing `a`).
3. **Fuzzy Sliding Window (`MantraMatcher.countOccurrences`)**: Scans heard words with a greedy window around the target word count (`max(1, n - 2)` to `n + 2`) using normalised Levenshtein similarity.
4. **Per-Session Monotonic Counting (`MantraCountTracker`)**: Ensures growing partial transcripts and repeated final results never double-count.

---

## Verification & QA

See [QA_TEST_REPORT.md](QA_TEST_REPORT.md) for the complete pre-deployment QA audit, latency/stress test results, and cross-browser compatibility matrix.

```powershell
cd d:\Downloads\jobs\mantra_jap_counter
flutter analyze
flutter test
flutter build web --release --base-href "/mantra-jap-counter/"
```

---

## Running Locally

### Web (Chrome)

```powershell
cd d:\Downloads\jobs\mantra_jap_counter
flutter run -d chrome --web-port 8686
```

### Known Browser Notes

- **Voice recognition on Web**: The Web Speech API works best in **Google Chrome** and **Microsoft Edge** over **HTTPS** (or `localhost`). In browsers without Web Speech support (e.g. Firefox), the app automatically falls back to Digital Mala / `+1` / Keyboard mode with an informational banner.

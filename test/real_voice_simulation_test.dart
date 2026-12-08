import 'package:flutter_test/flutter_test.dart';
import 'package:mantra_jap_counter/controllers/jap_counter_controller.dart';
import 'package:mantra_jap_counter/core/mantra_matcher.dart';
import 'package:mantra_jap_counter/models/app_settings.dart';
import 'package:mantra_jap_counter/models/mantra.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

class _ReplaySpeechEngine implements SpeechEngine {
  bool _listening = false;
  int listenCalls = 0;
  void Function(String status)? _onStatus;
  void Function(SpeechSegmentEvent event)? _onSegment;

  @override
  bool get isListening => _listening;

  @override
  bool get isContinuousStream => true;

  @override
  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(SpeechRecognitionError error)? onError,
  }) async {
    _onStatus = onStatus;
    return true;
  }

  @override
  Future<List<LocaleName>> locales() async => [
    LocaleName('hi-IN', 'Hindi / Sanskrit (India)'),
    LocaleName('en-IN', 'English (India)'),
  ];

  @override
  Future<LocaleName?> systemLocale() async =>
      LocaleName('hi-IN', 'Hindi / Sanskrit (India)');

  @override
  Future<void> listen({
    required void Function(SpeechSegmentEvent event) onSegment,
    String? localeId,
    SpeechEngineConfig? config,
    void Function(double level)? onAudioLevel,
    void Function(String message)? onDiagnostic,
  }) async {
    _onSegment = onSegment;
    _listening = true;
    listenCalls++;
    onDiagnostic?.call('SESSION #$listenCalls start');
  }

  @override
  Future<void> stop() async => _listening = false;

  @override
  Future<void> cancel() async => _listening = false;

  void emit(
    String text, {
    required int segmentIndex,
    bool isFinal = false,
    int? directCount,
    bool isTurnComplete = false,
  }) {
    _onSegment?.call(
      SpeechSegmentEvent(
        segmentIndex: segmentIndex,
        alternatives: text.isEmpty ? const [] : [text],
        isFinal: isFinal,
        isContinuousStream: true,
        directCount: directCount,
        isTurnComplete: isTurnComplete,
      ),
    );
  }

  void simulateAutoRotationEnd() {
    _listening = false;
    _onStatus?.call('done');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Real 22-second voice recording replay (00:00–00:22 Om Namah Shivay)', () {
    test(
      'Scenario A (Smart Voice hi-IN): cold-start guard, 20 chants incl. murmurs, Upamshu whispers & anti-drift rotation',
      () async {
        final fake = _ReplaySpeechEngine();
        final controller = JapCounterController(
          mantra: Mantra(
            id: 'shiv',
            text: 'Om Namah Shivaya',
            target: 108,
            createdAt: DateTime(2026, 12, 8),
          ),
          whisperAssist: true,
          onMantraChanged: (_) {},
          restartDelay: const Duration(milliseconds: 5),
          speechEngine: fake,
        );

        await controller.init();
        expect(controller.localeId, 'hi-IN');
        await controller.startListening();

        // Cold-start safety: standalone "शिवाय" or incomplete "ओम नमः" BEFORE
        // any confirmed full chant MUST NOT count!
        fake.emit('शिवाय', segmentIndex: 0, isFinal: true);
        fake.emit('ओम नमः', segmentIndex: 1, isFinal: true);
        expect(controller.mantra.count, 0);

        // 00:00–00:05: 5 rapid continuous "ओम नमः शिवाय" with zero pause
        fake.emit(
          'ओम नमः शिवाय ओम नमः शिवाय ओम नमः शिवाय ओम नमः शिवाय ओम नमः शिवाय',
          segmentIndex: 2,
          isFinal: false,
        );
        expect(controller.mantra.count, 5);

        // 00:06–00:08: murmured "ओम शिवाय" (#6) + "नमः शिवाय" (#7, #8)
        fake.emit(
          'ओम नमः शिवाय ओम नमः शिवाय ओम नमः शिवाय ओम नमः शिवाय ओम नमः शिवाय '
          'ओम शिवाय नमः शिवाय नमः शिवाय',
          segmentIndex: 2,
          isFinal: true,
        );
        expect(controller.mantra.count, 8);

        // 00:10–00:13: Resume after inhale -> 3 full + 1 murmured "ओम शिवाय" (#9..#12)
        fake.emit(
          'ओम नमः शिवाय ओम नमः शिवाय ओम शिवाय ओम नमः शिवाय',
          segmentIndex: 3,
          isFinal: true,
        );
        expect(controller.mantra.count, 12);

        // 00:14–00:18: 5 soft whispered Upamshu chants where only "शिवाय"/"सिवाय"/"शिवा"
        // reaches the mic, ending with split tail "ओम नमः" right before anti-drift rotation!
        fake.emit(
          'शिवाय सिवाय शिवाय शिवा शिवाय ओम नमः',
          segmentIndex: 4,
          isFinal: true,
        );
        expect(controller.mantra.count, 17);

        // Incomplete fragment or unrelated mantra STILL rejected even during active flow!
        fake.emit('हरे कृष्ण हरे राम', segmentIndex: 5, isFinal: false);
        expect(controller.mantra.count, 17);

        // 00:19.0: Anti-drift session rotation! Fresh recognition instance starts
        // with segmentIndex 0 while preserving carried tail ("ओम नमः") & whisper flow.
        fake.simulateAutoRotationEnd();
        await Future<void>.delayed(const Duration(milliseconds: 25));
        expect(fake.listenCalls, 2);

        // 00:19–00:22: Fresh session hears "शिवाय" (completing carried "ओम नमः" = #18)
        // + whispered "ओम नमः शिवाय" (#19) + "नमः शिवाय" (#20)
        fake.emit(
          'शिवाय ओम नमः शिवाय नमः शिवाय',
          segmentIndex: 0,
          isFinal: true,
        );
        expect(controller.mantra.count, 20);
        expect(controller.traceLog, isNotEmpty);

        controller.dispose();
      },
    );

    test(
      'Scenario B (Gemini Live AI): verbatim Devanagari BPE chunking + toolCall fusion without double counting',
      () async {
        final fake = _ReplaySpeechEngine();
        final controller = JapCounterController(
          mantra: Mantra(
            id: 'shiv',
            text: 'Om Namah Shivaya',
            target: 108,
            createdAt: DateTime(2026, 12, 8),
          ),
          voiceEngineMode: VoiceEngineMode.geminiLive,
          geminiApiKey: 'AIza-test',
          whisperAssist: true,
          onMantraChanged: (_) {},
          speechEngine: fake,
        );

        await controller.init();
        await controller.startListening();

        // Simulate exact verbatim BPE sub-word accumulation ("शिवा" + "य " -> "शिवाय ")
        final chunks = ['ओम ', 'नम', 'ः ', 'शिवा', 'य ', 'ओम ', 'शिवा', 'य'];
        final buf = StringBuffer();
        for (final c in chunks) {
          buf.write(c);
          fake.emit(buf.toString().trim(), segmentIndex: 0, isFinal: false);
        }
        // 1 full + 1 murmured "ओम शिवाय" counted in real time via neural transcript
        expect(controller.mantra.count, 2);

        // Gemini Live also invokes toolCall for 3 total chants in that turn
        // (catching 1 extra ultra-soft whisper that text missed) -> adds only +1!
        fake.emit(
          'om namah shivay x3',
          segmentIndex: 0,
          directCount: 3,
        );
        expect(controller.mantra.count, 3);

        // Turn completes cleanly
        fake.emit('', segmentIndex: 0, isFinal: true, isTurnComplete: true);
        expect(controller.mantra.count, 3);

        controller.dispose();
      },
    );

    test(
      'Scenario C (Acoustic Pulse VAD): continuous no-pause chants, breath ZCR rejection, whisper drop & syllable anti-double-count',
      () {
        // Multi-word mantra auto-scales minGapMs so "Om" + "Namah" + "Shivay"
        // (300ms apart) count as ONE mantra, not 3!
        final gap = MantraMatcher.recommendedAcousticMinGapMs(
          'Om Namah Shivaya',
        );
        expect(gap, 750);

        final detector = AcousticPulseDetector(
          sensitivity: 0.65,
          minGapMs: gap,
          minBurstMs: 100,
        );

        var count = 0;

        // 0..320ms: quiet room floor
        for (var t = 0; t <= 320; t += 40) {
          if (detector.processFrame(0.010, t, zcr: 0.06)) count++;
        }
        expect(count, 0);

        // 00:00–00:05: 5 continuous rapid chants (~1040ms each) with NO dead
        // silence between them (rms dips only to 0.09 between 0.22 peaks!)
        // AND intra-chant syllable dips at +300ms/+600ms (must NOT double count!).
        for (var c = 0; c < 5; c++) {
          final base = 400 + c * 1040;
          // "Om" (0..240ms) -> "Namah" (320..560ms) -> "Shivay" (640..840ms) -> cadence valley (880..1000ms)
          final frames = [
            (0, 0.21),
            (40, 0.22),
            (80, 0.21),
            (120, 0.20),
            (160, 0.19),
            (240, 0.14), // intra-chant syllable dip (< minGapMs)
            (320, 0.20),
            (440, 0.19),
            (560, 0.15),
            (640, 0.22),
            (760, 0.18),
            (880, 0.09), // cadence valley (still > release, NO dead silence!)
            (960, 0.085),
          ];
          for (final (offset, rms) in frames) {
            if (detector.processFrame(rms, base + offset, zcr: 0.10)) {
              count++;
            }
          }
        }
        expect(count, 5);

        // 00:09.2: Loud breath inhale (high ZCR = 0.52) -> MUST NOT trigger!
        for (var t = 5800; t <= 6200; t += 40) {
          if (detector.processFrame(0.16, t, zcr: 0.52)) count++;
        }
        expect(count, 5);

        // Brief silence after inhale so burst resets cleanly
        for (var t = 6240; t <= 6400; t += 40) {
          if (detector.processFrame(0.010, t, zcr: 0.06)) count++;
        }

        // 00:14–00:18: 5 soft whispered Upamshu chants (low rms = 0.055,
        // breathy voiced zcr = 0.22) spaced ~1000ms apart -> ALL 5 detected!
        for (var w = 0; w < 5; w++) {
          final base = 6600 + w * 1000;
          for (var offset = 0; offset <= 360; offset += 40) {
            if (detector.processFrame(0.055, base + offset, zcr: 0.22)) {
              count++;
            }
          }
          for (var offset = 440; offset <= 800; offset += 40) {
            if (detector.processFrame(0.011, base + offset, zcr: 0.08)) {
              count++;
            }
          }
        }
        expect(count, 10);
      },
    );

    test(
      'Scenario D (Microsoft Edge quirk): silent segment-0 overwrite resets slot counter & populates Live Monitor report',
      () async {
        final fake = _ReplaySpeechEngine();
        final controller = JapCounterController(
          mantra: Mantra(
            id: 'shiv',
            text: 'Om Namah Shivaya',
            target: 108,
            createdAt: DateTime(2026, 12, 8),
          ),
          onMantraChanged: (_) {},
          speechEngine: fake,
        );

        await controller.init();
        await controller.startListening();

        // Edge accumulates 3 chants in segment 0
        fake.emit(
          'ओम नमः शिवाय ओम नमः शिवाय ओम नमः शिवाय',
          segmentIndex: 0,
          isFinal: false,
        );
        expect(controller.mantra.count, 3);

        // Edge silently resets segment 0 to a brand-new disjoint short utterance
        // (without firing onend!). Must NOT be swallowed by stale prevCount=3!
        fake.emit(
          'om nmh shivy',
          segmentIndex: 0,
          isFinal: true,
        );
        expect(controller.mantra.count, 4);

        final report = controller.buildDiagnosticReport();
        expect(report, contains('Target Phonetics: "omnamsivay"'));
        expect(report, contains('Last Heard: "om nmh shivy"'));
        expect(report, contains('Live Event Trace'));

        controller.dispose();
      },
    );
  });
}

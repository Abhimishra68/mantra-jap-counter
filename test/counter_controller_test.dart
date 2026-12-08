import 'package:flutter_test/flutter_test.dart';
import 'package:mantra_jap_counter/controllers/jap_counter_controller.dart';
import 'package:mantra_jap_counter/models/mantra.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

class FakeSpeechEngine implements SpeechEngine {
  FakeSpeechEngine({this.continuous = false});

  bool available = true;
  bool throwOnInit = false;
  final bool continuous;
  bool _listening = false;
  int listenCalls = 0;
  int stopCalls = 0;
  String? lastLocaleId;

  void Function(String status)? _onStatus;
  void Function(SpeechRecognitionError error)? _onError;
  void Function(SpeechSegmentEvent event)? _onSegment;

  @override
  bool get isListening => _listening;

  @override
  bool get isContinuousStream => continuous;

  @override
  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(SpeechRecognitionError error)? onError,
  }) async {
    _onStatus = onStatus;
    _onError = onError;
    if (throwOnInit) throw Exception('Speech init failed');
    return available;
  }

  @override
  Future<List<LocaleName>> locales() async => [
    LocaleName('en-IN', 'English (India)'),
    LocaleName('hi-IN', 'Hindi (India)'),
  ];

  @override
  Future<LocaleName?> systemLocale() async =>
      LocaleName('en-IN', 'English (India)');

  @override
  Future<void> listen({
    required void Function(SpeechSegmentEvent event) onSegment,
    String? localeId,
    SpeechEngineConfig? config,
    void Function(double level)? onAudioLevel,
    void Function(String message)? onDiagnostic,
  }) async {
    _onSegment = onSegment;
    lastLocaleId = localeId ?? config?.localeId;
    _listening = true;
    listenCalls++;
  }

  @override
  Future<void> stop() async {
    _listening = false;
    stopCalls++;
  }

  @override
  Future<void> cancel() async {
    _listening = false;
  }

  void emitResult(
    String words, {
    bool finalResult = false,
    int segmentIndex = 0,
    List<String>? extraAlternatives,
  }) {
    _onSegment?.call(
      SpeechSegmentEvent(
        segmentIndex: segmentIndex,
        alternatives: [words, ...?extraAlternatives],
        isFinal: finalResult,
        isContinuousStream: continuous,
      ),
    );
  }

  void emitStatus(String status) {
    if (status == 'done' || status == 'notListening') {
      _listening = false;
    }
    _onStatus?.call(status);
  }

  void emitError(String errorMsg, {bool permanent = false}) {
    _listening = false;
    _onError?.call(SpeechRecognitionError(errorMsg, permanent));
  }
}

Mantra _testMantra({
  int target = 108,
  int count = 0,
  String? localeId,
  double threshold = 0.75,
}) {
  return Mantra(
    id: 'm1',
    text: 'Om Namah Shivaya',
    target: target,
    count: count,
    localeId: localeId,
    threshold: threshold,
    createdAt: DateTime(2026, 1, 1),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JapCounterController latency, resilience & stress tests', () {
    test('low-latency burst partial results never double-count', () async {
      final fake = FakeSpeechEngine();
      var totalDelta = 0;
      final controller = JapCounterController(
        mantra: _testMantra(),
        onMantraChanged: (_) {},
        onJapDelta: (d) => totalDelta += d,
        restartDelay: const Duration(milliseconds: 5),
        speechEngine: fake,
      );

      await controller.init();
      await controller.startListening();

      final partials = [
        'om',
        'om namah',
        'om namah shivaya',
        'om namah shivaya om',
        'om namah shivaya om namah shivaya',
      ];
      for (final p in partials) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        fake.emitResult(p, finalResult: false);
      }
      fake.emitResult(
        'om namah shivaya om namah shivaya',
        finalResult: true,
      );

      expect(controller.mantra.count, 2);
      expect(controller.mantra.lifetimeCount, 2);
      expect(totalDelta, 2);
      expect(controller.feedback, MatchFeedback.matched);

      controller.dispose();
    });

    test(
      'continuous web stream counts rapid chants with zero mic restarts & bridges split segments',
      () async {
        final fake = FakeSpeechEngine(continuous: true);
        final controller = JapCounterController(
          mantra: _testMantra(localeId: 'hi_IN'),
          onMantraChanged: (_) {},
          restartDelay: const Duration(milliseconds: 5),
          speechEngine: fake,
        );

        await controller.init();
        await controller.startListening();

        // Verifies BCP-47 hyphen normalization on Web Speech API
        expect(fake.lastLocaleId, 'hi-IN');

        // Segment 0: rapid chant + trailing half-chant ("om namah")
        fake.emitResult('om nmh shivy', segmentIndex: 0, finalResult: false);
        expect(controller.mantra.count, 1);
        expect(controller.lastMatchScore, greaterThanOrEqualTo(0.85));

        fake.emitResult(
          'om nmh shivy om namah',
          segmentIndex: 0,
          finalResult: true,
        );
        expect(controller.mantra.count, 1);
        // Must NOT stop the continuous web stream on finalResult!
        expect(fake.stopCalls, 0);

        // Segment 1: starts with "shivay" completing segment 0's tail + 1 full chant!
        fake.emitResult(
          'shivay om namah shivay',
          segmentIndex: 1,
          finalResult: false,
        );
        expect(controller.mantra.count, 3);

        // Segment 2: primary hypothesis misheard, secondary alternative matches!
        fake.emitResult(
          'home number seven',
          extraAlternatives: const ['om nmh shivy'],
          segmentIndex: 2,
          finalResult: true,
        );
        expect(controller.mantra.count, 4);
        expect(fake.stopCalls, 0);
        expect(fake.listenCalls, 1);

        controller.dispose();
      },
    );

    test('rapidMode lowers effectiveThreshold safely and catches slurred speech', () async {
      final fake = FakeSpeechEngine(continuous: true);
      final controller = JapCounterController(
        mantra: _testMantra(threshold: 0.78),
        onMantraChanged: (_) {},
        speechEngine: fake,
      );

      await controller.init();
      expect(controller.effectiveThreshold, closeTo(0.78, 0.001));

      controller.setRapidMode(true);
      expect(controller.effectiveThreshold, closeTo(0.66, 0.001));

      await controller.startListening();
      fake.emitResult('home number shivaya', segmentIndex: 0, finalResult: true);
      expect(controller.mantra.count, 1);

      controller.dispose();
    });

    test('high-latency delayed result after stopListening is ignored', () async {
      final fake = FakeSpeechEngine();
      final controller = JapCounterController(
        mantra: _testMantra(),
        onMantraChanged: (_) {},
        restartDelay: const Duration(milliseconds: 5),
        speechEngine: fake,
      );

      await controller.init();
      await controller.startListening();
      await controller.stopListening();

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fake.emitResult('om namah shivaya', finalResult: true);

      expect(controller.mantra.count, 0);
      controller.dispose();

      expect(
        () => fake.emitResult('om namah shivaya', finalResult: true),
        returnsNormally,
      );
    });

    test('permission denial stops listening cleanly without restart loop', () async {
      final fake = FakeSpeechEngine();
      final controller = JapCounterController(
        mantra: _testMantra(),
        onMantraChanged: (_) {},
        restartDelay: const Duration(milliseconds: 5),
        speechEngine: fake,
      );

      await controller.init();
      await controller.startListening();
      fake.emitError('not-allowed', permanent: true);

      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(controller.isListening, isFalse);
      expect(fake.listenCalls, 1);
      expect(controller.statusMessage.toLowerCase(), contains('permission'));

      controller.dispose();
    });

    test('network error backs off and pauses after maxConsecutiveNetworkErrors', () async {
      final fake = FakeSpeechEngine();
      final controller = JapCounterController(
        mantra: _testMantra(),
        onMantraChanged: (_) {},
        restartDelay: const Duration(milliseconds: 5),
        maxConsecutiveNetworkErrors: 3,
        speechEngine: fake,
      );

      await controller.init();
      await controller.startListening();

      fake.emitError('network');
      expect(controller.isListening, isTrue);
      fake.emitError('network');
      expect(controller.isListening, isTrue);
      fake.emitError('network');
      expect(controller.isListening, isFalse);
      expect(controller.statusMessage.toLowerCase(), contains('network error'));

      controller.dispose();
    });

    test('benign no-speech status restarts session smoothly', () async {
      final fake = FakeSpeechEngine();
      final controller = JapCounterController(
        mantra: _testMantra(),
        onMantraChanged: (_) {},
        restartDelay: const Duration(milliseconds: 5),
        speechEngine: fake,
      );

      await controller.init();
      await controller.startListening();
      expect(fake.listenCalls, 1);

      fake.emitStatus('done');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fake.listenCalls, 2);

      controller.dispose();
    });

    test('stress test: 500 rapid manual taps & undos stay exact', () async {
      final fake = FakeSpeechEngine()..available = false;
      var historyDelta = 0;
      final controller = JapCounterController(
        mantra: _testMantra(target: 1000),
        onMantraChanged: (_) {},
        onJapDelta: (d) => historyDelta += d,
        speechEngine: fake,
      );

      await controller.init();

      for (var i = 0; i < 500; i++) {
        controller.manualIncrement();
      }
      for (var i = 0; i < 120; i++) {
        controller.undo();
      }

      expect(controller.mantra.count, 380);
      expect(controller.mantra.lifetimeCount, 380);
      expect(historyDelta, 380);

      controller.dispose();
    });

    test('auto-advance mala resets count and keeps listening', () async {
      final fake = FakeSpeechEngine();
      var malas = 0;
      final controller = JapCounterController(
        mantra: _testMantra(target: 2, count: 1),
        autoAdvanceMala: true,
        onMantraChanged: (_) {},
        onMalaCompleted: () => malas++,
        speechEngine: fake,
      );

      await controller.init();
      await controller.startListening();
      fake.emitResult('om namah shivaya', finalResult: true);

      expect(controller.mantra.count, 0);
      expect(controller.mantra.malasCompleted, 1);
      expect(malas, 1);
      expect(controller.isListening, isTrue);
      expect(controller.malaJustAutoAdvanced, isTrue);

      controller.dispose();
    });
  });
}

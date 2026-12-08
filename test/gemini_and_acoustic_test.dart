import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mantra_jap_counter/controllers/jap_counter_controller.dart';
import 'package:mantra_jap_counter/core/mantra_matcher.dart';
import 'package:mantra_jap_counter/models/app_settings.dart';
import 'package:mantra_jap_counter/models/jap_history.dart';
import 'package:mantra_jap_counter/models/mantra.dart';
import 'package:mantra_jap_counter/services/mantra_repository.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

class _MultiModeFakeEngine implements SpeechEngine {
  bool _listening = false;
  SpeechEngineConfig? lastConfig;
  void Function(SpeechSegmentEvent event)? _onSegment;
  void Function(double level)? _onAudioLevel;

  @override
  bool get isListening => _listening;

  @override
  bool get isContinuousStream => true;

  @override
  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(SpeechRecognitionError error)? onError,
  }) async => true;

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
    lastConfig = config;
    _onSegment = onSegment;
    _onAudioLevel = onAudioLevel;
    _listening = true;
  }

  @override
  Future<void> stop() async => _listening = false;

  @override
  Future<void> cancel() async => _listening = false;

  void emit(SpeechSegmentEvent event) => _onSegment?.call(event);
  void emitLevel(double level) => _onAudioLevel?.call(level);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GeminiLiveProtocol wire format & parsing', () {
    test('builds valid setup, audio chunk, and toolResponse payloads', () {
      final url = GeminiLiveProtocol.buildWebSocketUrl(apiKey: 'test-key');
      expect(url, contains('BidiGenerateContent?key=test-key'));

      final proxyUrl = GeminiLiveProtocol.buildWebSocketUrl(
        apiKey: 'ignored',
        proxyUrl: 'wss://proxy.example.com',
      );
      expect(proxyUrl, 'wss://proxy.example.com');

      final setup = GeminiLiveProtocol.buildSetupPayload(
        model: 'gemini-2.5-flash-native-audio-preview-12-2025',
        mantraText: 'Om Namah Shivaya',
        aliases: const ['Om Nmh Shivy'],
      );
      final setupObj = setup['setup'] as Map<String, dynamic>;
      expect(
        setupObj['model'],
        'models/gemini-2.5-flash-native-audio-preview-12-2025',
      );
      expect(setupObj['inputAudioTranscription'], isA<Map>());
      expect(jsonEncode(setupObj['systemInstruction']), contains('Om Namah Shivaya'));
      expect(jsonEncode(setupObj['tools']), contains('record_mantra_jap'));

      final audio = GeminiLiveProtocol.buildAudioChunkPayload('AAAA');
      expect(
        (audio['realtimeInput'] as Map)['audio']['mimeType'],
        'audio/pcm;rate=16000',
      );
    });

    test('parses setupComplete, inputTranscription, turnComplete, and toolCalls', () {
      final s1 = GeminiLiveProtocol.parseServerMessage('{"setupComplete":{}}');
      expect(s1.setupComplete, isTrue);

      final s2 = GeminiLiveProtocol.parseServerMessage(
        jsonEncode({
          'serverContent': {
            'inputTranscription': {'text': 'ओम नमः शिवाय'},
            'turnComplete': true,
          },
        }),
      );
      expect(s2.inputTranscript, 'ओम नमः शिवाय');
      expect(s2.turnComplete, isTrue);

      final s3 = GeminiLiveProtocol.parseServerMessage(
        jsonEncode({
          'toolCall': {
            'functionCalls': [
              {
                'id': 'call_1',
                'name': 'record_mantra_jap',
                'args': {'count': 2, 'heard': 'om nmh shivy x2'},
              },
            ],
          },
        }),
      );
      expect(s3.toolCalls.length, 1);
      expect(s3.toolCalls.first.count, 2);
      expect(s3.toolCalls.first.heard, 'om nmh shivy x2');

      final resp = GeminiLiveProtocol.buildToolResponsePayload(s3.toolCalls);
      expect(
        ((resp['toolResponse'] as Map)['functionResponses'] as List).first['id'],
        'call_1',
      );
    });
  });

  group('AcousticPulseDetector on-device VAD', () {
    test('detects distinct slow & rapid chants while rejecting steady ambient noise', () {
      final detector = AcousticPulseDetector(
        sensitivity: 0.60,
        minGapMs: 250,
        minBurstMs: 100,
      );

      var pulses = 0;
      // 400ms steady low ambient room noise -> 0 pulses
      for (var t = 0; t <= 400; t += 40) {
        if (detector.processFrame(0.015, t)) pulses++;
      }
      expect(pulses, 0);

      // Chant 1: 440..640ms loud burst -> fires 1 pulse
      for (var t = 440; t <= 640; t += 40) {
        if (detector.processFrame(0.22, t)) pulses++;
      }
      expect(pulses, 1);

      // Brief breath silence 680..760ms
      for (var t = 680; t <= 760; t += 40) {
        if (detector.processFrame(0.012, t)) pulses++;
      }

      // Chant 2: 800..960ms rapid chant -> fires 2nd pulse
      for (var t = 800; t <= 960; t += 40) {
        if (detector.processFrame(0.20, t)) pulses++;
      }
      expect(pulses, 2);

      // Brief breath + Chant 3: 1120..1280ms -> fires 3rd pulse
      detector.processFrame(0.010, 1040);
      for (var t = 1120; t <= 1280; t += 40) {
        if (detector.processFrame(0.18, t)) pulses++;
      }
      expect(pulses, 3);
    });
  });

  group('Indic locale auto-selection, Gemini Live fusion & security', () {
    test('auto-selects hi-IN for Indic Latin mantras like Om Namah Shivaya', () async {
      expect(MantraMatcher.isLikelyIndicMantra('Om Namah Shivaya'), isTrue);
      expect(MantraMatcher.isLikelyIndicMantra('Radha Radha'), isTrue);
      expect(MantraMatcher.isLikelyIndicMantra('Peace and Love'), isFalse);

      final fake = _MultiModeFakeEngine();
      final controller = JapCounterController(
        mantra: Mantra(
          id: 'm1',
          text: 'Om Namah Shivaya',
          target: 108,
          createdAt: DateTime(2026, 1, 1),
        ),
        onMantraChanged: (_) {},
        speechEngine: fake,
      );

      await controller.init();
      expect(controller.localeId, 'hi-IN');
      controller.dispose();
    });

    test('Gemini Live fusion counts both neural transcripts and toolCall without double counting', () async {
      final fake = _MultiModeFakeEngine();
      final controller = JapCounterController(
        mantra: Mantra(
          id: 'm1',
          text: 'Om Namah Shivaya',
          target: 108,
          createdAt: DateTime(2026, 1, 1),
        ),
        voiceEngineMode: VoiceEngineMode.geminiLive,
        geminiApiKey: 'AIza-demo',
        onMantraChanged: (_) {},
        speechEngine: fake,
      );

      await controller.init();
      await controller.startListening();
      expect(fake.lastConfig?.mode, VoiceEngineMode.geminiLive);

      // Step 1: Streaming neural inputTranscription detects 1 chant
      fake.emit(
        const SpeechSegmentEvent(
          segmentIndex: 0,
          alternatives: ['ओम नमः शिवाय'],
          isFinal: false,
          isContinuousStream: true,
        ),
      );
      expect(controller.mantra.count, 1);

      // Step 2: Gemini toolCall confirms 1 chant for same turn -> NO double count!
      fake.emit(
        const SpeechSegmentEvent(
          segmentIndex: 0,
          alternatives: ['om namah shivay'],
          isFinal: false,
          isContinuousStream: true,
          directCount: 1,
        ),
      );
      expect(controller.mantra.count, 1);

      // Step 3: Gemini hears a second soft/rapid chant in same turn via raw audio -> +1!
      fake.emit(
        const SpeechSegmentEvent(
          segmentIndex: 0,
          alternatives: ['om nmh shivy'],
          isFinal: false,
          isContinuousStream: true,
          directCount: 1,
        ),
      );
      expect(controller.mantra.count, 2);

      // Step 4: Turn completes cleanly; next turn counts fresh
      fake.emit(
        const SpeechSegmentEvent(
          segmentIndex: 0,
          alternatives: [],
          isFinal: true,
          isContinuousStream: true,
          isTurnComplete: true,
        ),
      );
      fake.emit(
        const SpeechSegmentEvent(
          segmentIndex: 1,
          alternatives: ['om namah shivay'],
          isFinal: false,
          isContinuousStream: true,
          directCount: 1,
        ),
      );
      expect(controller.mantra.count, 3);

      controller.dispose();
    });

    test('Acoustic Pulse mode counts zero-latency pulses & updates mic meter', () async {
      final fake = _MultiModeFakeEngine();
      final controller = JapCounterController(
        mantra: Mantra(
          id: 'm1',
          text: 'Radha Radha',
          target: 108,
          createdAt: DateTime(2026, 1, 1),
        ),
        voiceEngineMode: VoiceEngineMode.acousticPulse,
        onMantraChanged: (_) {},
        speechEngine: fake,
      );

      await controller.init();
      await controller.startListening();
      fake.emitLevel(0.75);
      expect(controller.audioLevel, closeTo(0.75, 0.01));

      for (var i = 1; i <= 5; i++) {
        fake.emit(
          SpeechSegmentEvent(
            segmentIndex: i,
            alternatives: const ['Radha Radha'],
            isFinal: true,
            isContinuousStream: true,
            directCount: 1,
          ),
        );
      }
      expect(controller.mantra.count, 5);
      controller.dispose();
    });

    test('Backup export strips private geminiApiKey for user security', () {
      final repo = MantraRepository();
      final jsonStr = repo.encodeBackup(
        mantras: repo.defaultMantras(),
        history: JapHistory.empty(),
        settings: const AppSettings(
          geminiApiKey: 'AIza-SUPER-SECRET',
          geminiProxyUrl: 'wss://proxy.example.com',
        ),
      );
      expect(jsonStr, isNot(contains('AIza-SUPER-SECRET')));
      expect(jsonStr, contains('wss://proxy.example.com'));
    });
  });
}

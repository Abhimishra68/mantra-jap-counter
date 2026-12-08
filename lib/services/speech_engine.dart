import 'dart:convert';
import 'dart:math';

import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../models/app_settings.dart';

/// Configuration passed into [SpeechEngine.listen] so platform engines can
/// switch cleanly between Browser Web Speech, Gemini Live AI, and Acoustic Pulse.
class SpeechEngineConfig {
  const SpeechEngineConfig({
    this.mode = VoiceEngineMode.browserSpeech,
    this.mantraText = '',
    this.aliases = const [],
    this.localeId,
    this.geminiApiKey = '',
    this.geminiProxyUrl = '',
    this.geminiModel = AppSettings.defaultGeminiLiveModel,
    this.acousticSensitivity = 0.55,
    this.acousticMinGapMs = 300,
  });

  final VoiceEngineMode mode;
  final String mantraText;
  final List<String> aliases;
  final String? localeId;
  final String geminiApiKey;
  final String geminiProxyUrl;
  final String geminiModel;
  final double acousticSensitivity;
  final int acousticMinGapMs;
}

/// Represents an incremental or finalized speech segment with all top
/// hypotheses returned by the recognition engine, or a direct neural/acoustic
/// count signal ([directCount]).
class SpeechSegmentEvent {
  const SpeechSegmentEvent({
    required this.segmentIndex,
    required this.alternatives,
    required this.isFinal,
    required this.isContinuousStream,
    this.directCount,
    this.isTurnComplete = false,
  });

  final int segmentIndex;
  final List<String> alternatives;
  final bool isFinal;
  final bool isContinuousStream;

  /// Direct repetition count reported by Gemini Live's `record_mantra_jap`
  /// tool call or by on-device Acoustic Pulse detection.
  final int? directCount;

  /// Signals the end of a Gemini Live conversational turn so per-turn fusion
  /// counters can reset cleanly.
  final bool isTurnComplete;

  String get primaryText => alternatives.isNotEmpty ? alternatives.first : '';
}

/// Platform-agnostic speech recognition contract.
abstract class SpeechEngine {
  bool get isListening;
  bool get isContinuousStream;

  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(SpeechRecognitionError error)? onError,
  });

  Future<List<LocaleName>> locales();

  Future<LocaleName?> systemLocale();

  Future<void> listen({
    required void Function(SpeechSegmentEvent event) onSegment,
    String? localeId,
    SpeechEngineConfig? config,
    void Function(double level)? onAudioLevel,
    void Function(String message)? onDiagnostic,
  });

  Future<void> stop();

  Future<void> cancel();
}

/// Converts underscore locales (`en_IN`, `hi_IN`) to BCP-47 (`en-IN`, `hi-IN`).
String normalizeBcp47Locale(String? localeId) {
  final raw = localeId?.trim() ?? '';
  if (raw.isEmpty) return 'hi-IN';
  return raw.replaceAll('_', '-');
}

// ---------------------------------------------------------------------------
// Gemini Live API (`BidiGenerateContent`) Pure-Dart Wire Protocol
// ---------------------------------------------------------------------------

class GeminiToolCall {
  const GeminiToolCall({
    required this.id,
    required this.name,
    required this.count,
    required this.heard,
  });

  final String id;
  final String name;
  final int count;
  final String heard;
}

class GeminiServerEvent {
  const GeminiServerEvent({
    this.setupComplete = false,
    this.inputTranscript = '',
    this.turnComplete = false,
    this.toolCalls = const [],
  });

  final bool setupComplete;
  final String inputTranscript;
  final bool turnComplete;
  final List<GeminiToolCall> toolCalls;
}

class GeminiLiveProtocol {
  static const String defaultEndpoint =
      'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent';

  static String buildWebSocketUrl({
    required String apiKey,
    String proxyUrl = '',
  }) {
    final proxy = proxyUrl.trim();
    if (proxy.isNotEmpty) return proxy;
    return '$defaultEndpoint?key=${Uri.encodeQueryComponent(apiKey.trim())}';
  }

  static Map<String, dynamic> buildSetupPayload({
    required String model,
    required String mantraText,
    List<String> aliases = const [],
  }) {
    final cleanModel = model.trim().isEmpty
        ? AppSettings.defaultGeminiLiveModel
        : model.trim();
    final fullModel =
        cleanModel.startsWith('models/') ? cleanModel : 'models/$cleanModel';

    final variantsNote = aliases.isEmpty
        ? ''
        : ' Accepted spoken variants/aliases: ${aliases.map((a) => '"$a"').join(', ')}.';

    final instruction =
        'You are a silent, ultra-low-latency real-time Mantra Jap Counter engine. '
        'The user is chanting the target mantra: "$mantraText".$variantsNote '
        'Listen carefully to the live audio stream. In real Naam Jap, users often '
        'chant continuously with zero pauses between repetitions and gradually shift '
        'into soft whispered (Upamshu) chanting where leading syllables like "om" or '
        '"namah" become very quiet while the main name (e.g. "shivay") stays audible. '
        'Detect EVERY complete recitation — whether spoken slowly, rapidly, softly/'
        'whispered, in Hindi/Sanskrit/English accent, or slurred/approximate '
        '(e.g. "om nmh shivy", "om shivay", "namah shivay", or rhythmic whispered '
        'repetitions during continuous chanting). '
        'Immediately invoke `record_mantra_jap` with `count` (integer >= 1) and '
        '`heard` (short transcript) whenever you hear one or more recitations. '
        'Ignore breath inhales, silence, ambient room noise, or unrelated speech. '
        'Do not speak back or hold a conversation.';

    return {
      'setup': {
        'model': fullModel,
        'generationConfig': {
          'responseModalities': ['AUDIO'],
        },
        'systemInstruction': {
          'parts': [
            {'text': instruction},
          ],
        },
        'inputAudioTranscription': {},
        'tools': [
          {
            'functionDeclarations': [
              {
                'name': 'record_mantra_jap',
                'description':
                    'Record one or more complete recitations of the target mantra heard in the live audio stream.',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'count': {
                      'type': 'INTEGER',
                      'description':
                          'Number of complete mantra recitations just heard (>= 1).',
                    },
                    'heard': {
                      'type': 'STRING',
                      'description':
                          'Short transcript of what the user chanted.',
                    },
                  },
                  'required': ['count'],
                },
              },
            ],
          },
        ],
      },
    };
  }

  static Map<String, dynamic> buildAudioChunkPayload(String base64Pcm16k) {
    return {
      'realtimeInput': {
        'audio': {
          'mimeType': 'audio/pcm;rate=16000',
          'data': base64Pcm16k,
        },
      },
    };
  }

  static Map<String, dynamic> buildToolResponsePayload(
    List<GeminiToolCall> calls,
  ) {
    return {
      'toolResponse': {
        'functionResponses': [
          for (final call in calls)
            {
              'id': call.id,
              'name': call.name,
              'response': {'status': 'recorded', 'count': call.count},
            },
        ],
      },
    };
  }

  static GeminiServerEvent parseServerMessage(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return const GeminiServerEvent();
      final map = Map<String, dynamic>.from(decoded);

      final setupComplete = map.containsKey('setupComplete');

      var inputTranscript = '';
      var turnComplete = false;
      final serverContent = map['serverContent'];
      if (serverContent is Map) {
        final sc = Map<String, dynamic>.from(serverContent);
        turnComplete = sc['turnComplete'] == true;
        final inputTx = sc['inputTranscription'];
        if (inputTx is Map) {
          inputTranscript = inputTx['text']?.toString() ?? '';
        }
      }

      final toolCalls = <GeminiToolCall>[];
      final rawToolCall = map['toolCall'];
      if (rawToolCall is Map) {
        final fnCalls = rawToolCall['functionCalls'];
        if (fnCalls is List) {
          for (final item in fnCalls.whereType<Map>()) {
            final name = item['name']?.toString() ?? '';
            final id = item['id']?.toString() ?? '';
            final args = item['args'] is Map
                ? Map<String, dynamic>.from(item['args'] as Map)
                : const <String, dynamic>{};
            if (name == 'record_mantra_jap') {
              final rawCount = args['count'];
              final parsedCount = rawCount is num
                  ? max(1, rawCount.toInt())
                  : (int.tryParse(rawCount?.toString() ?? '') ?? 1);
              final heard = args['heard']?.toString().trim() ?? '';
              toolCalls.add(
                GeminiToolCall(
                  id: id,
                  name: name,
                  count: max(1, parsedCount),
                  heard: heard,
                ),
              );
            }
          }
        }
      }

      return GeminiServerEvent(
        setupComplete: setupComplete,
        inputTranscript: inputTranscript,
        turnComplete: turnComplete,
        toolCalls: toolCalls,
      );
    } catch (_) {
      return const GeminiServerEvent();
    }
  }
}

// ---------------------------------------------------------------------------
// On-Device Acoustic Chant Pulse Detector (Zero-Latency Offline Voice VAD)
// ---------------------------------------------------------------------------

class AcousticPulseDetector {
  AcousticPulseDetector({
    double sensitivity = 0.55,
    int minGapMs = 700,
    this.minBurstMs = 110,
    this.maxBreathZcr = 0.36,
  }) : _sensitivity = sensitivity.clamp(0.10, 1.0),
       _minGapMs = minGapMs.clamp(140, 2000);

  double _sensitivity;
  int _minGapMs;
  final int minBurstMs;

  /// Frames whose zero-crossing rate exceeds [maxBreathZcr] (sharp breath
  /// inhales / hiss / mic taps) are rejected as non-chant noise.
  final double maxBreathZcr;

  double _noiseFloor = 0.012;
  bool _inBurst = false;
  bool _firedThisBurst = false;
  bool _sawValley = false;
  double _burstPeak = 0.0;
  double _valleyMin = 1.0;
  int _burstStartMs = 0;
  int _lastPulseMs = -10000;

  double get noiseFloor => _noiseFloor;
  double get sensitivity => _sensitivity;
  int get minGapMs => _minGapMs;

  void updateConfig({double? sensitivity, int? minGapMs}) {
    if (sensitivity != null) _sensitivity = sensitivity.clamp(0.10, 1.0);
    if (minGapMs != null) _minGapMs = minGapMs.clamp(140, 2000);
  }

  void reset() {
    _noiseFloor = 0.012;
    _inBurst = false;
    _firedThisBurst = false;
    _sawValley = false;
    _burstPeak = 0.0;
    _valleyMin = 1.0;
    _burstStartMs = 0;
    _lastPulseMs = -10000;
  }

  double get triggerThreshold {
    // sensitivity 1.0 -> soft Upamshu whispers trigger (~1.65x floor + 0.008)
    // sensitivity 0.1 -> loud speech required (~4.4x floor + 0.050)
    final mult = 4.65 - (_sensitivity * 3.0);
    final bias = 0.054 - (_sensitivity * 0.046);
    return (_noiseFloor * mult + bias).clamp(0.014, 0.35);
  }

  double get releaseThreshold => triggerThreshold * 0.65;

  /// Feeds an RMS audio energy sample in `[0.0, 1.0]`, optional zero-crossing
  /// rate [zcr] in `[0.0, 1.0]`, and monotonic [timestampMs].
  ///
  /// Handles three real-world Naam Jap patterns:
  /// 1. Standard chants with brief pauses (silence release + onset).
  /// 2. Continuous no-pause chanting (`Om Namah Shivay—Om Namah Shivay`) via
  ///    relative valley-to-peak re-arming even when energy stays above noise floor.
  /// 3. Breath inhales (`zcr > maxBreathZcr`) rejected cleanly, while gradual
  ///    loud -> soft whisper transitions stay tracked above the room noise floor.
  bool processFrame(double rms, int timestampMs, {double zcr = 0.08}) {
    final level = rms.clamp(0.0, 1.0);
    final trig = triggerThreshold;
    final rel = releaseThreshold;

    // Reject sharp high-ZCR pure inhale hiss / mic tap spikes.
    if (zcr > maxBreathZcr) {
      if (_inBurst && level < rel) {
        _inBurst = false;
        _firedThisBurst = false;
        _sawValley = false;
        _burstPeak = 0.0;
      }
      return false;
    }

    if (!_inBurst) {
      if (level >= trig) {
        _inBurst = true;
        _firedThisBurst = false;
        _sawValley = false;
        _burstPeak = level;
        _valleyMin = level;
        _burstStartMs = timestampMs;
      } else {
        // Adapt ambient room noise floor smoothly during non-burst frames.
        _noiseFloor = (_noiseFloor * 0.94 + level * 0.06).clamp(0.004, 0.10);
      }
      return false;
    }

    // Full silence release re-arms immediately for the next chant.
    if (level < rel) {
      _inBurst = false;
      _firedThisBurst = false;
      _sawValley = false;
      _burstPeak = 0.0;
      _valleyMin = 1.0;
      return false;
    }

    // Track local envelope peak inside this burst.
    if (level > _burstPeak) {
      _burstPeak = level;
    }

    // Continuous chanting valley-to-peak re-arming:
    // If we already counted this burst and energy dips to <= 62% of peak
    // (the natural cadence dip between back-to-back chants with zero silence),
    // mark a valley; when energy rises back >= 1.25x the valley after minGapMs,
    // start a fresh chant pulse cleanly!
    if (_firedThisBurst) {
      if (level <= _burstPeak * 0.62) {
        _sawValley = true;
        if (level < _valleyMin) _valleyMin = level;
      } else if (_sawValley &&
          level >= max(trig, _valleyMin * 1.25) &&
          (timestampMs - _lastPulseMs) >= _minGapMs) {
        _firedThisBurst = false;
        _sawValley = false;
        _burstPeak = level;
        _valleyMin = level;
        _burstStartMs = timestampMs;
      }
    }

    if (!_firedThisBurst &&
        (timestampMs - _burstStartMs) >= minBurstMs &&
        (timestampMs - _lastPulseMs) >= _minGapMs) {
      _firedThisBurst = true;
      _sawValley = false;
      _valleyMin = level;
      _lastPulseMs = timestampMs;
      return true;
    }

    return false;
  }
}

class DefaultSpeechEngine implements SpeechEngine {
  DefaultSpeechEngine([SpeechToText? speech])
    : _speech = speech ?? SpeechToText();

  final SpeechToText _speech;

  @override
  bool get isListening => _speech.isListening;

  @override
  bool get isContinuousStream => false;

  @override
  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(SpeechRecognitionError error)? onError,
  }) {
    return _speech.initialize(onStatus: onStatus, onError: onError);
  }

  @override
  Future<List<LocaleName>> locales() => _speech.locales();

  @override
  Future<LocaleName?> systemLocale() => _speech.systemLocale();

  @override
  Future<void> listen({
    required void Function(SpeechSegmentEvent event) onSegment,
    String? localeId,
    SpeechEngineConfig? config,
    void Function(double level)? onAudioLevel,
    void Function(String message)? onDiagnostic,
  }) {
    return _speech.listen(
      onResult: (result) {
        final alts = result.alternates
            .map((a) => a.recognizedWords)
            .where((w) => w.trim().isNotEmpty)
            .toList(growable: false);
        onSegment(
          SpeechSegmentEvent(
            segmentIndex: 0,
            alternatives: alts.isEmpty ? [result.recognizedWords] : alts,
            isFinal: result.finalResult,
            isContinuousStream: false,
          ),
        );
      },
      listenOptions: SpeechListenOptions(
        localeId: localeId ?? config?.localeId,
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 4),
        partialResults: true,
        cancelOnError: false,
        listenMode: ListenMode.dictation,
      ),
    );
  }

  @override
  Future<void> stop() => _speech.stop();

  @override
  Future<void> cancel() => _speech.cancel();
}

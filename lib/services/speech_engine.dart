import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Represents an incremental or finalized speech segment with all top
/// hypotheses returned by the recognition engine.
class SpeechSegmentEvent {
  const SpeechSegmentEvent({
    required this.segmentIndex,
    required this.alternatives,
    required this.isFinal,
    required this.isContinuousStream,
  });

  final int segmentIndex;
  final List<String> alternatives;
  final bool isFinal;
  final bool isContinuousStream;

  String get primaryText => alternatives.isNotEmpty ? alternatives.first : '';
}

/// Platform-agnostic speech recognition contract.
///
/// On Web, [WebSpeechEngine] drives the browser's `SpeechRecognition` API
/// directly in continuous mode with `maxAlternatives = 5` and BCP-47 locales,
/// eliminating `speech_to_text_web`'s 2-second restart dead zone.
/// On mobile/desktop and in tests, [DefaultSpeechEngine] wraps `speech_to_text`.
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
  });

  Future<void> stop();

  Future<void> cancel();
}

/// Converts underscore locales (`en_IN`, `hi_IN`) to BCP-47 (`en-IN`, `hi-IN`).
String normalizeBcp47Locale(String? localeId) {
  final raw = localeId?.trim() ?? '';
  if (raw.isEmpty) return 'en-IN';
  return raw.replaceAll('_', '-');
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
        localeId: localeId,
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

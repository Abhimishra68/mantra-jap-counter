import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'speech_engine.dart';

SpeechEngine createPlatformSpeechEngine([SpeechToText? speech]) {
  return WebSpeechEngine();
}

/// Direct browser Web Speech API engine (`SpeechRecognition` /
/// `webkitSpeechRecognition`) optimized for continuous, low-latency rapid
/// mantra chanting:
/// - `continuous = true`, `interimResults = true`, `maxAlternatives = 5`
/// - Proper BCP-47 hyphenated `lang` (`en-IN`, `hi-IN`, etc.)
/// - Incremental `event.resultIndex` segment streaming (no 2s restart blackouts)
class WebSpeechEngine implements SpeechEngine {
  static final List<LocaleName> supportedWebLocales = [
    LocaleName('en-IN', 'English (India)'),
    LocaleName('hi-IN', 'Hindi / Sanskrit (India)'),
    LocaleName('en-US', 'English (US)'),
    LocaleName('mr-IN', 'Marathi (India)'),
    LocaleName('gu-IN', 'Gujarati (India)'),
    LocaleName('bn-IN', 'Bengali (India)'),
    LocaleName('pa-IN', 'Punjabi (India)'),
    LocaleName('ta-IN', 'Tamil (India)'),
    LocaleName('te-IN', 'Telugu (India)'),
  ];

  JSObject? _recognition;
  bool _listening = false;
  int _generation = 0;

  void Function(String status)? _onStatus;
  void Function(SpeechRecognitionError error)? _onError;

  static JSFunction? _constructor() {
    if (globalContext.has('SpeechRecognition')) {
      return globalContext['SpeechRecognition'] as JSFunction?;
    }
    if (globalContext.has('webkitSpeechRecognition')) {
      return globalContext['webkitSpeechRecognition'] as JSFunction?;
    }
    return null;
  }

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
    _onError = onError;
    return _constructor() != null;
  }

  @override
  Future<List<LocaleName>> locales() async => supportedWebLocales;

  @override
  Future<LocaleName?> systemLocale() async => supportedWebLocales.first;

  @override
  Future<void> listen({
    required void Function(SpeechSegmentEvent event) onSegment,
    String? localeId,
  }) async {
    final ctor = _constructor();
    if (ctor == null) {
      _onError?.call(SpeechRecognitionError('not-supported', true));
      return;
    }

    // Abort any lingering previous recognition instance so Chrome never throws
    // InvalidStateError on fast reconnects.
    _teardownCurrent(abort: true);

    final gen = ++_generation;
    final rec = ctor.callAsConstructor<JSObject>();
    _recognition = rec;

    rec['continuous'] = true.toJS;
    rec['interimResults'] = true.toJS;
    rec['maxAlternatives'] = 5.toJS;
    rec['lang'] = normalizeBcp47Locale(localeId).toJS;

    rec['onstart'] = (() {
      if (gen != _generation) return;
      _listening = true;
      _onStatus?.call('listening');
    }).toJS;

    rec['onend'] = (() {
      if (gen != _generation) return;
      _listening = false;
      _onStatus?.call('done');
    }).toJS;

    rec['onerror'] = ((JSObject event) {
      if (gen != _generation) return;
      final errCode = (event['error'] as JSString?)?.toDart ?? 'unknown';
      final isPermanent =
          errCode == 'not-allowed' ||
          errCode == 'service-not-allowed' ||
          errCode == 'audio-capture';
      if (isPermanent) {
        _listening = false;
      }
      _onError?.call(SpeechRecognitionError(errCode, isPermanent));
    }).toJS;

    rec['onresult'] = ((JSObject event) {
      if (gen != _generation) return;
      final startIdx = (event['resultIndex'] as JSNumber?)?.toDartInt ?? 0;
      final results = event['results'] as JSObject?;
      if (results == null) return;
      final len = (results['length'] as JSNumber?)?.toDartInt ?? 0;

      for (var i = startIdx; i < len; i++) {
        final seg = results.callMethod<JSObject?>('item'.toJS, i.toJS);
        if (seg == null) continue;
        final isFinal = (seg['isFinal'] as JSBoolean?)?.toDart ?? false;
        final altLen = (seg['length'] as JSNumber?)?.toDartInt ?? 0;

        final alts = <String>[];
        for (var a = 0; a < altLen && a < 5; a++) {
          final alt = seg.callMethod<JSObject?>('item'.toJS, a.toJS);
          final transcript = (alt?['transcript'] as JSString?)?.toDart ?? '';
          if (transcript.trim().isNotEmpty) {
            alts.add(transcript.trim());
          }
        }
        if (alts.isEmpty) continue;

        onSegment(
          SpeechSegmentEvent(
            segmentIndex: i,
            alternatives: alts,
            isFinal: isFinal,
            isContinuousStream: true,
          ),
        );
      }
    }).toJS;

    rec.callMethod<JSAny?>('start'.toJS);
    _listening = true;
  }

  void _teardownCurrent({required bool abort}) {
    final prev = _recognition;
    _recognition = null;
    _listening = false;
    if (prev == null) return;
    try {
      prev.callMethod<JSAny?>(abort ? 'abort'.toJS : 'stop'.toJS);
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    _generation++;
    _teardownCurrent(abort: false);
  }

  @override
  Future<void> cancel() async {
    _generation++;
    _teardownCurrent(abort: true);
  }
}

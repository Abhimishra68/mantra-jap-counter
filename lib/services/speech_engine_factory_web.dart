import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math';
import 'dart:typed_data';

import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../models/app_settings.dart';
import 'speech_engine.dart';

SpeechEngine createPlatformSpeechEngine([SpeechToText? speech]) {
  return AdaptiveWebSpeechEngine();
}

// ---------------------------------------------------------------------------
// Shared Browser Web Audio Helpers (Wasm-safe pure dart:js_interop)
// ---------------------------------------------------------------------------

String _detectBrowserName() {
  try {
    final nav = globalContext['navigator'];
    if (nav != null && nav.isA<JSObject>()) {
      final ua = ((nav as JSObject)['userAgent'] as JSString?)?.toDart ?? '';
      if (ua.contains('Edg/')) return 'Microsoft Edge';
      if (ua.contains('Chrome/')) return 'Google Chrome';
      if (ua.contains('Safari/')) return 'Safari';
      if (ua.contains('Firefox/')) return 'Firefox';
    }
  } catch (_) {}
  return 'Web Browser';
}

bool _hasBrowserMediaDevices() {
  final nav = globalContext['navigator'];
  if (nav == null || !nav.isA<JSObject>()) return false;
  return (nav as JSObject).has('mediaDevices');
}

Future<JSObject> _openMicrophoneStream() async {
  final nav = globalContext['navigator'] as JSObject;
  final mediaDevices = nav['mediaDevices'] as JSObject;
  final constraints = {
    'audio': {
      'echoCancellation': true,
      'noiseSuppression': true,
      'autoGainControl': true,
      'channelCount': 1,
    },
  }.jsify();
  final promise = mediaDevices.callMethod<JSPromise<JSObject>>(
    'getUserMedia'.toJS,
    constraints,
  );
  return promise.toDart;
}

void _stopMediaStream(JSObject? stream) {
  if (stream == null) return;
  try {
    final tracks =
        stream.callMethod<JSArray<JSObject>>('getTracks'.toJS).toDart;
    for (final track in tracks) {
      track.callMethod<JSAny?>('stop'.toJS);
    }
  } catch (_) {}
}

JSObject _createAudioContext() {
  final ctor = (globalContext.has('AudioContext')
      ? globalContext['AudioContext']
      : globalContext['webkitAudioContext']) as JSFunction;
  return ctor.callAsConstructor<JSObject>();
}

double _computeRms(Float32List samples) {
  if (samples.isEmpty) return 0.0;
  var sumSq = 0.0;
  for (var i = 0; i < samples.length; i++) {
    final s = samples[i];
    sumSq += s * s;
  }
  return sqrt(sumSq / samples.length);
}

/// Computes normalized zero-crossing rate in `[0.0, 1.0]` so high-frequency
/// breath inhales / hiss spikes (`zcr > 0.36`) are distinguished from voiced chants.
double _computeZcr(Float32List samples) {
  if (samples.length < 2) return 0.0;
  var crossings = 0;
  for (var i = 1; i < samples.length; i++) {
    final prev = samples[i - 1];
    final curr = samples[i];
    if ((prev >= 0 && curr < 0) || (prev < 0 && curr >= 0)) {
      crossings++;
    }
  }
  return crossings / (samples.length - 1);
}

/// Linearly resamples mono float32 audio from [sourceRate] to 16,000 Hz
/// signed 16-bit little-endian PCM bytes for Gemini Live API.
Uint8List _downsampleToPcm16k(Float32List input, double sourceRate) {
  const targetRate = 16000.0;
  if (input.isEmpty) return Uint8List(0);

  if ((sourceRate - targetRate).abs() < 100) {
    final out = ByteData(input.length * 2);
    for (var i = 0; i < input.length; i++) {
      final clamped = input[i].clamp(-1.0, 1.0);
      final pcm = (clamped * 32767.0).round().clamp(-32768, 32767);
      out.setInt16(i * 2, pcm, Endian.little);
    }
    return out.buffer.asUint8List();
  }

  final ratio = sourceRate / targetRate;
  final outLen = max(1, (input.length / ratio).floor());
  final out = ByteData(outLen * 2);
  for (var i = 0; i < outLen; i++) {
    final srcPos = i * ratio;
    final idx0 = srcPos.floor();
    final idx1 = min(idx0 + 1, input.length - 1);
    final frac = srcPos - idx0;
    final sample = (input[idx0] * (1.0 - frac) + input[idx1] * frac).clamp(
      -1.0,
      1.0,
    );
    final pcm = (sample * 32767.0).round().clamp(-32768, 32767);
    out.setInt16(i * 2, pcm, Endian.little);
  }
  return out.buffer.asUint8List();
}

// ---------------------------------------------------------------------------
// 1. Anti-Drift Browser Web Speech Engine (`hi-IN` / BCP-47 + Auto-Rotation)
// ---------------------------------------------------------------------------

class WebSpeechEngine implements SpeechEngine {
  static final List<LocaleName> supportedWebLocales = [
    LocaleName('hi-IN', 'Hindi / Sanskrit (India) — Best for Mantras'),
    LocaleName('en-IN', 'English (India)'),
    LocaleName('en-US', 'English (US)'),
    LocaleName('mr-IN', 'Marathi (India)'),
    LocaleName('gu-IN', 'Gujarati (India)'),
    LocaleName('bn-IN', 'Bengali (India)'),
    LocaleName('pa-IN', 'Punjabi (India)'),
    LocaleName('ta-IN', 'Tamil (India)'),
    LocaleName('te-IN', 'Telugu (India)'),
  ];

  // Rotate Chrome's continuous session periodically on clean final boundaries
  // so Chrome's language model never drifts into hallucinating unrelated words.
  static const int _maxFinalSegmentsPerSession = 5;
  static const Duration _maxSessionAgeBeforeRotate = Duration(seconds: 18);

  JSObject? _recognition;
  bool _listening = false;
  int _generation = 0;
  int _finalSegmentsInSession = 0;
  int _lastResultsLen = 0;
  int _segmentEpochOffset = 0;
  DateTime? _sessionStartedAt;
  DateTime? _lastActivityAt;
  Timer? _rotationWatchdog;
  Timer? _activityWatchdog;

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

  static bool get isSupported => _constructor() != null;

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
    return isSupported;
  }

  @override
  Future<List<LocaleName>> locales() async => supportedWebLocales;

  @override
  Future<LocaleName?> systemLocale() async => supportedWebLocales.first;

  @override
  Future<void> listen({
    required void Function(SpeechSegmentEvent event) onSegment,
    String? localeId,
    SpeechEngineConfig? config,
    void Function(double level)? onAudioLevel,
    void Function(String message)? onDiagnostic,
  }) async {
    final ctor = _constructor();
    if (ctor == null) {
      _onError?.call(
        SpeechRecognitionError(
          'Browser SpeechRecognition not supported — switch to Gemini Live AI or Rapid Pulse mode',
          true,
        ),
      );
      return;
    }

    _teardownCurrent(abort: true);

    final gen = ++_generation;
    _finalSegmentsInSession = 0;
    _lastResultsLen = 0;
    _segmentEpochOffset = 0;
    _sessionStartedAt = DateTime.now();
    _lastActivityAt = _sessionStartedAt;

    final lang = normalizeBcp47Locale(localeId ?? config?.localeId);
    final browser = _detectBrowserName();
    onDiagnostic?.call('SESSION #$gen start • $browser • lang=$lang');

    final rec = ctor.callAsConstructor<JSObject>();
    _recognition = rec;

    rec['continuous'] = true.toJS;
    rec['interimResults'] = true.toJS;
    rec['maxAlternatives'] = 5.toJS;
    rec['lang'] = lang.toJS;

    rec['onstart'] = (() {
      if (gen != _generation) return;
      _listening = true;
      _lastActivityAt = DateTime.now();
      onDiagnostic?.call('MIC ACTIVE (onstart)');
      _onStatus?.call('listening');
    }).toJS;

    rec['onsoundstart'] = (() {
      if (gen != _generation) return;
      _lastActivityAt = DateTime.now();
    }).toJS;

    rec['onspeechstart'] = (() {
      if (gen != _generation) return;
      _lastActivityAt = DateTime.now();
      onDiagnostic?.call('SPEECH DETECTED (onspeechstart)');
    }).toJS;

    rec['onnomatch'] = (() {
      if (gen != _generation) return;
      _lastActivityAt = DateTime.now();
      onDiagnostic?.call('NO MATCH from browser STT (onnomatch)');
    }).toJS;

    rec['onend'] = (() {
      if (gen != _generation) return;
      _cancelWatchdogs();
      _listening = false;
      onDiagnostic?.call('SESSION #$gen ended (onend) -> reconnecting');
      _onStatus?.call('done');
    }).toJS;

    rec['onerror'] = ((JSObject event) {
      if (gen != _generation) return;
      final errCode = (event['error'] as JSString?)?.toDart ?? 'unknown';
      final isPermanent =
          errCode == 'not-allowed' ||
          errCode == 'service-not-allowed' ||
          errCode == 'audio-capture';
      onDiagnostic?.call(
        'STT ERROR: "$errCode"${isPermanent ? " (permanent)" : " -> recycling mic"}',
      );
      // Critical Microsoft Edge fix: Edge often drops `onend` after `network`
      // or `no-speech` errors. Always mark `_listening = false` and abort
      // faulted instances so the controller can cleanly spin up a fresh session.
      _cancelWatchdogs();
      _listening = false;
      if (errCode == 'network' || errCode == 'aborted' || isPermanent) {
        try {
          rec.callMethod<JSAny?>('abort'.toJS);
        } catch (_) {}
      }
      _onError?.call(SpeechRecognitionError(errCode, isPermanent));
    }).toJS;

    rec['onresult'] = ((JSObject event) {
      if (gen != _generation) return;
      _lastActivityAt = DateTime.now();
      final startIdx = (event['resultIndex'] as JSNumber?)?.toDartInt ?? 0;
      final results = event['results'] as JSObject?;
      if (results == null) return;
      final len = (results['length'] as JSNumber?)?.toDartInt ?? 0;

      // Critical Microsoft Edge fix: detect silent mid-session `event.results`
      // array resets so new utterances at index 0 aren't swallowed by prior counts.
      if (len < _lastResultsLen) {
        _segmentEpochOffset += max(1, _lastResultsLen);
        onDiagnostic?.call(
          '⚠ Edge silent results reset (len $_lastResultsLen -> $len) • offset=$_segmentEpochOffset',
        );
      }
      _lastResultsLen = len;

      var sawFinal = false;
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

        if (isFinal) {
          sawFinal = true;
          _finalSegmentsInSession++;
        }

        final virtualIdx = _segmentEpochOffset + i;
        onDiagnostic?.call(
          'RAW seg#$virtualIdx [${isFinal ? "FINAL" : "interim"}]: ${alts.map((a) => '"$a"').join(" | ")}',
        );

        onSegment(
          SpeechSegmentEvent(
            segmentIndex: virtualIdx,
            alternatives: alts,
            isFinal: isFinal,
            isContinuousStream: true,
          ),
        );
      }

      // Refresh recognition engine cleanly after several finalized utterances
      // so neither Chrome nor Edge accumulates decoder drift.
      if (sawFinal && _sessionStartedAt != null) {
        final age = DateTime.now().difference(_sessionStartedAt!);
        if (_finalSegmentsInSession >= _maxFinalSegmentsPerSession ||
            age >= _maxSessionAgeBeforeRotate) {
          onDiagnostic?.call('Anti-drift rotation triggered -> refreshing session');
          try {
            rec.callMethod<JSAny?>('stop'.toJS);
          } catch (_) {}
          // Edge dropped-onend watchdog: if onend doesn't fire within 1.2s,
          // force-abort and notify controller to start a fresh instance.
          _rotationWatchdog?.cancel();
          _rotationWatchdog = Timer(const Duration(milliseconds: 1200), () {
            if (gen != _generation || !_listening) return;
            onDiagnostic?.call(
              '⚠ Edge dropped onend on rotation -> forcing fresh session',
            );
            _teardownCurrent(abort: true);
            _onStatus?.call('done');
          });
        }
      }
    }).toJS;

    // Edge zombie-mic watchdog: if no speech/sound/result arrives for 14s,
    // recycle the recognizer cleanly so the mic never silently dies.
    _activityWatchdog = Timer.periodic(const Duration(seconds: 4), (_) {
      if (gen != _generation || !_listening) return;
      final last = _lastActivityAt;
      if (last != null &&
          DateTime.now().difference(last) >= const Duration(seconds: 14)) {
        onDiagnostic?.call(
          '⚠ 14s idle/stall watchdog -> refreshing browser recognizer',
        );
        _teardownCurrent(abort: true);
        _onStatus?.call('done');
      }
    });

    rec.callMethod<JSAny?>('start'.toJS);
    _listening = true;
  }

  void _cancelWatchdogs() {
    _rotationWatchdog?.cancel();
    _rotationWatchdog = null;
    _activityWatchdog?.cancel();
    _activityWatchdog = null;
  }

  void _teardownCurrent({required bool abort}) {
    _cancelWatchdogs();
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

// ---------------------------------------------------------------------------
// 2. Gemini Live AI Native Audio Engine (WebSocket + 16kHz Raw PCM)
// ---------------------------------------------------------------------------

class GeminiLiveWebSpeechEngine implements SpeechEngine {
  JSObject? _ws;
  JSObject? _mediaStream;
  JSObject? _audioCtx;
  JSObject? _processorNode;
  JSObject? _sourceNode;
  JSObject? _silentGain;

  bool _listening = false;
  bool _setupComplete = false;
  int _generation = 0;
  int _turnIndex = 0;
  final StringBuffer _turnTranscript = StringBuffer();

  void Function(String status)? _onStatus;
  void Function(SpeechRecognitionError error)? _onError;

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
    return globalContext.has('WebSocket') && _hasBrowserMediaDevices();
  }

  @override
  Future<List<LocaleName>> locales() async =>
      WebSpeechEngine.supportedWebLocales;

  @override
  Future<LocaleName?> systemLocale() async =>
      WebSpeechEngine.supportedWebLocales.first;

  @override
  Future<void> listen({
    required void Function(SpeechSegmentEvent event) onSegment,
    String? localeId,
    SpeechEngineConfig? config,
    void Function(double level)? onAudioLevel,
    void Function(String message)? onDiagnostic,
  }) async {
    final cfg = config ?? const SpeechEngineConfig();
    if (cfg.geminiApiKey.trim().isEmpty && cfg.geminiProxyUrl.trim().isEmpty) {
      _onError?.call(
        SpeechRecognitionError(
          'gemini-key-missing: Add your Gemini API key or proxy URL in Settings to use Gemini Live AI.',
          true,
        ),
      );
      return;
    }

    await _teardown();
    final gen = ++_generation;
    _setupComplete = false;
    _turnIndex = 0;
    _turnTranscript.clear();
    onDiagnostic?.call(
      'GEMINI LIVE connecting (${_detectBrowserName()}) • model=${cfg.geminiModel}',
    );

    // Acquire microphone stream first so browser prompts cleanly on user tap.
    try {
      _mediaStream = await _openMicrophoneStream();
    } catch (e) {
      if (gen != _generation) return;
      _onError?.call(SpeechRecognitionError('not-allowed: $e', true));
      return;
    }

    if (gen != _generation) {
      _stopMediaStream(_mediaStream);
      _mediaStream = null;
      return;
    }

    final url = GeminiLiveProtocol.buildWebSocketUrl(
      apiKey: cfg.geminiApiKey,
      proxyUrl: cfg.geminiProxyUrl,
    );

    final wsCtor = globalContext['WebSocket'] as JSFunction;
    final ws = wsCtor.callAsConstructor<JSObject>(url.toJS);
    _ws = ws;
    _listening = true;

    void handleServerJson(String raw) {
      if (gen != _generation) return;
      final parsed = GeminiLiveProtocol.parseServerMessage(raw);

      if (parsed.setupComplete && !_setupComplete) {
        _setupComplete = true;
        _startAudioStreaming(gen, onAudioLevel);
        _onStatus?.call('listening');
      }

      if (parsed.inputTranscript.isNotEmpty) {
        // Concatenate Gemini Live BPE transcript chunks verbatim so Devanagari
        // words split across chunks (e.g. "शिवा" + "य ") are never broken by
        // injected spaces.
        _turnTranscript.write(parsed.inputTranscript);
        final text = _turnTranscript.toString().trim();
        if (text.isNotEmpty) {
          onSegment(
            SpeechSegmentEvent(
              segmentIndex: _turnIndex,
              alternatives: [text],
              isFinal: false,
              isContinuousStream: true,
            ),
          );
        }
      }

      if (parsed.toolCalls.isNotEmpty) {
        // Acknowledge tool calls immediately so Gemini Live keeps streaming.
        try {
          final readyState = (ws['readyState'] as JSNumber?)?.toDartInt ?? 0;
          if (readyState == 1) {
            ws.callMethod<JSAny?>(
              'send'.toJS,
              jsonEncode(
                GeminiLiveProtocol.buildToolResponsePayload(parsed.toolCalls),
              ).toJS,
            );
          }
        } catch (_) {}

        var totalToolCount = 0;
        var lastHeard = '';
        for (final call in parsed.toolCalls) {
          totalToolCount += call.count;
          if (call.heard.isNotEmpty) lastHeard = call.heard;
        }
        if (totalToolCount > 0) {
          onSegment(
            SpeechSegmentEvent(
              segmentIndex: _turnIndex,
              alternatives: [
                if (lastHeard.isNotEmpty)
                  lastHeard
                else if (_turnTranscript.isNotEmpty)
                  _turnTranscript.toString().trim()
                else
                  cfg.mantraText,
              ],
              isFinal: false,
              isContinuousStream: true,
              directCount: totalToolCount,
            ),
          );
        }
      }

      if (parsed.turnComplete) {
        final finalTx = _turnTranscript.toString().trim();
        onSegment(
          SpeechSegmentEvent(
            segmentIndex: _turnIndex,
            alternatives: [if (finalTx.isNotEmpty) finalTx],
            isFinal: true,
            isContinuousStream: true,
            isTurnComplete: true,
          ),
        );
        _turnIndex++;
        _turnTranscript.clear();
      }
    }

    ws['onopen'] = (() {
      if (gen != _generation) return;
      final setupPayload = GeminiLiveProtocol.buildSetupPayload(
        model: cfg.geminiModel,
        mantraText: cfg.mantraText,
        aliases: cfg.aliases,
      );
      ws.callMethod<JSAny?>('send'.toJS, jsonEncode(setupPayload).toJS);
    }).toJS;

    ws['onmessage'] = ((JSObject event) {
      if (gen != _generation) return;
      final data = event['data'];
      if (data == null) return;
      if (data.isA<JSString>()) {
        handleServerJson((data as JSString).toDart);
      } else if (data.isA<JSObject>()) {
        final obj = data as JSObject;
        if (obj.has('text')) {
          final promise = obj.callMethod<JSPromise<JSString>>('text'.toJS);
          promise.toDart.then((jsStr) => handleServerJson(jsStr.toDart));
        }
      }
    }).toJS;

    ws['onerror'] = ((JSObject _) {
      if (gen != _generation) return;
      _onError?.call(
        SpeechRecognitionError(
          'network: Gemini Live WebSocket error (check API key, model ID, or network)',
          false,
        ),
      );
    }).toJS;

    ws['onclose'] = ((JSObject event) {
      if (gen != _generation) return;
      final code = (event['code'] as JSNumber?)?.toDartInt ?? 1000;
      final reason = (event['reason'] as JSString?)?.toDart ?? '';
      _listening = false;
      _teardownAudioOnly();
      if (code == 1008 || code == 1003 || code == 4001 || code == 4003) {
        _onError?.call(
          SpeechRecognitionError(
            'gemini-auth: Gemini Live rejected connection ($code${reason.isNotEmpty ? ': $reason' : ''}). Check your API key or model.',
            true,
          ),
        );
      } else {
        _onStatus?.call('done');
      }
    }).toJS;
  }

  void _startAudioStreaming(
    int gen,
    void Function(double level)? onAudioLevel,
  ) {
    final stream = _mediaStream;
    final ws = _ws;
    if (stream == null || ws == null || gen != _generation) return;

    final audioCtx = _createAudioContext();
    _audioCtx = audioCtx;
    final sourceRate =
        (audioCtx['sampleRate'] as JSNumber?)?.toDartDouble ?? 48000.0;

    final source = audioCtx.callMethod<JSObject>(
      'createMediaStreamSource'.toJS,
      stream,
    );
    _sourceNode = source;

    // 4096 samples at 48kHz ~= 85ms low-latency frames
    final processor = audioCtx.callMethod<JSObject>(
      'createScriptProcessor'.toJS,
      4096.toJS,
      1.toJS,
      1.toJS,
    );
    _processorNode = processor;

    // Route through zero-gain node so browser executes audio callback silently
    final gain = audioCtx.callMethod<JSObject>('createGain'.toJS);
    final gainParam = gain['gain'] as JSObject;
    gainParam['value'] = 0.0.toJS;
    _silentGain = gain;

    processor['onaudioprocess'] = ((JSObject event) {
      if (gen != _generation || !_setupComplete) return;
      final readyState = (ws['readyState'] as JSNumber?)?.toDartInt ?? 0;
      if (readyState != 1) return;

      final inputBuffer = event['inputBuffer'] as JSObject;
      final samples = inputBuffer
          .callMethod<JSFloat32Array>('getChannelData'.toJS, 0.toJS)
          .toDart;
      final rms = _computeRms(samples);
      onAudioLevel?.call((rms * 4.5).clamp(0.0, 1.0));

      final pcmBytes = _downsampleToPcm16k(samples, sourceRate);
      if (pcmBytes.isEmpty) return;

      final payload = GeminiLiveProtocol.buildAudioChunkPayload(
        base64Encode(pcmBytes),
      );
      try {
        ws.callMethod<JSAny?>('send'.toJS, jsonEncode(payload).toJS);
      } catch (_) {}
    }).toJS;

    source.callMethod<JSAny?>('connect'.toJS, processor);
    processor.callMethod<JSAny?>('connect'.toJS, gain);
    final dest = audioCtx['destination'] as JSObject;
    gain.callMethod<JSAny?>('connect'.toJS, dest);
  }

  void _teardownAudioOnly() {
    try {
      _processorNode?.callMethod<JSAny?>('disconnect'.toJS);
      _sourceNode?.callMethod<JSAny?>('disconnect'.toJS);
      _silentGain?.callMethod<JSAny?>('disconnect'.toJS);
    } catch (_) {}
    _processorNode = null;
    _sourceNode = null;
    _silentGain = null;

    _stopMediaStream(_mediaStream);
    _mediaStream = null;

    if (_audioCtx != null) {
      try {
        _audioCtx!.callMethod<JSAny?>('close'.toJS);
      } catch (_) {}
      _audioCtx = null;
    }
  }

  Future<void> _teardown() async {
    _listening = false;
    _setupComplete = false;
    _teardownAudioOnly();
    final prevWs = _ws;
    _ws = null;
    if (prevWs != null) {
      try {
        prevWs.callMethod<JSAny?>('close'.toJS);
      } catch (_) {}
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    await _teardown();
  }

  @override
  Future<void> cancel() async {
    _generation++;
    await _teardown();
  }
}

// ---------------------------------------------------------------------------
// 3. On-Device Zero-Latency Acoustic Chant Pulse Engine (Offline Web Audio)
// ---------------------------------------------------------------------------

class AcousticPulseWebEngine implements SpeechEngine {
  final AcousticPulseDetector _detector = AcousticPulseDetector();
  JSObject? _mediaStream;
  JSObject? _audioCtx;
  JSObject? _processorNode;
  JSObject? _sourceNode;
  JSObject? _silentGain;

  bool _listening = false;
  int _generation = 0;
  int _pulseSeq = 0;

  void Function(String status)? _onStatus;
  void Function(SpeechRecognitionError error)? _onError;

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
    return _hasBrowserMediaDevices();
  }

  @override
  Future<List<LocaleName>> locales() async =>
      WebSpeechEngine.supportedWebLocales;

  @override
  Future<LocaleName?> systemLocale() async =>
      WebSpeechEngine.supportedWebLocales.first;

  @override
  Future<void> listen({
    required void Function(SpeechSegmentEvent event) onSegment,
    String? localeId,
    SpeechEngineConfig? config,
    void Function(double level)? onAudioLevel,
    void Function(String message)? onDiagnostic,
  }) async {
    await _teardown();
    final gen = ++_generation;
    _pulseSeq = 0;
    _detector.reset();
    if (config != null) {
      _detector.updateConfig(
        sensitivity: config.acousticSensitivity,
        minGapMs: config.acousticMinGapMs,
      );
    }
    onDiagnostic?.call(
      'RAPID PULSE active (${_detectBrowserName()}) • sens=${(_detector.sensitivity * 100).round()}% • gap=${_detector.minGapMs}ms',
    );

    try {
      _mediaStream = await _openMicrophoneStream();
    } catch (e) {
      if (gen != _generation) return;
      _onError?.call(SpeechRecognitionError('not-allowed: $e', true));
      return;
    }

    if (gen != _generation) {
      _stopMediaStream(_mediaStream);
      _mediaStream = null;
      return;
    }

    final audioCtx = _createAudioContext();
    _audioCtx = audioCtx;

    final source = audioCtx.callMethod<JSObject>(
      'createMediaStreamSource'.toJS,
      _mediaStream!,
    );
    _sourceNode = source;

    // 2048 samples @ 48kHz ~= 42ms frame cadence -> ultra-low latency
    final processor = audioCtx.callMethod<JSObject>(
      'createScriptProcessor'.toJS,
      2048.toJS,
      1.toJS,
      1.toJS,
    );
    _processorNode = processor;

    final gain = audioCtx.callMethod<JSObject>('createGain'.toJS);
    (gain['gain'] as JSObject)['value'] = 0.0.toJS;
    _silentGain = gain;

    final sw = Stopwatch()..start();

    processor['onaudioprocess'] = ((JSObject event) {
      if (gen != _generation || !_listening) return;
      final inputBuffer = event['inputBuffer'] as JSObject;
      final samples = inputBuffer
          .callMethod<JSFloat32Array>('getChannelData'.toJS, 0.toJS)
          .toDart;
      final rms = _computeRms(samples);
      final zcr = _computeZcr(samples);
      onAudioLevel?.call((rms * 4.5).clamp(0.0, 1.0));

      if (_detector.processFrame(rms, sw.elapsedMilliseconds, zcr: zcr)) {
        _pulseSeq++;
        onSegment(
          SpeechSegmentEvent(
            segmentIndex: _pulseSeq,
            alternatives: [config?.mantraText ?? 'Chant pulse'],
            isFinal: true,
            isContinuousStream: true,
            directCount: 1,
          ),
        );
      }
    }).toJS;

    source.callMethod<JSAny?>('connect'.toJS, processor);
    processor.callMethod<JSAny?>('connect'.toJS, gain);
    gain.callMethod<JSAny?>('connect'.toJS, audioCtx['destination'] as JSObject);

    _listening = true;
    _onStatus?.call('listening');
  }

  Future<void> _teardown() async {
    _listening = false;
    try {
      _processorNode?.callMethod<JSAny?>('disconnect'.toJS);
      _sourceNode?.callMethod<JSAny?>('disconnect'.toJS);
      _silentGain?.callMethod<JSAny?>('disconnect'.toJS);
    } catch (_) {}
    _processorNode = null;
    _sourceNode = null;
    _silentGain = null;

    _stopMediaStream(_mediaStream);
    _mediaStream = null;

    if (_audioCtx != null) {
      try {
        _audioCtx!.callMethod<JSAny?>('close'.toJS);
      } catch (_) {}
      _audioCtx = null;
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    await _teardown();
  }

  @override
  Future<void> cancel() async {
    _generation++;
    await _teardown();
  }
}

// ---------------------------------------------------------------------------
// Adaptive Router Engine (switches cleanly between all 3 Web Engines)
// ---------------------------------------------------------------------------

class AdaptiveWebSpeechEngine implements SpeechEngine {
  final WebSpeechEngine _browserEngine = WebSpeechEngine();
  final GeminiLiveWebSpeechEngine _geminiEngine = GeminiLiveWebSpeechEngine();
  final AcousticPulseWebEngine _acousticEngine = AcousticPulseWebEngine();

  late SpeechEngine _active = _browserEngine;

  @override
  bool get isListening => _active.isListening;

  @override
  bool get isContinuousStream => true;

  @override
  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(SpeechRecognitionError error)? onError,
  }) async {
    final results = await Future.wait([
      _browserEngine.initialize(onStatus: onStatus, onError: onError),
      _geminiEngine.initialize(onStatus: onStatus, onError: onError),
      _acousticEngine.initialize(onStatus: onStatus, onError: onError),
    ]);
    return results.any((ok) => ok);
  }

  @override
  Future<List<LocaleName>> locales() async =>
      WebSpeechEngine.supportedWebLocales;

  @override
  Future<LocaleName?> systemLocale() async =>
      WebSpeechEngine.supportedWebLocales.first;

  @override
  Future<void> listen({
    required void Function(SpeechSegmentEvent event) onSegment,
    String? localeId,
    SpeechEngineConfig? config,
    void Function(double level)? onAudioLevel,
    void Function(String message)? onDiagnostic,
  }) async {
    await _active.stop();
    final mode = config?.mode ?? VoiceEngineMode.browserSpeech;
    _active = switch (mode) {
      VoiceEngineMode.geminiLive => _geminiEngine,
      VoiceEngineMode.acousticPulse => _acousticEngine,
      VoiceEngineMode.browserSpeech => _browserEngine,
    };
    await _active.listen(
      onSegment: onSegment,
      localeId: localeId,
      config: config,
      onAudioLevel: onAudioLevel,
      onDiagnostic: onDiagnostic,
    );
  }

  @override
  Future<void> stop() => _active.stop();

  @override
  Future<void> cancel() => _active.cancel();
}

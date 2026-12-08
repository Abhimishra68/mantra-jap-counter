import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/mantra_matcher.dart';
import '../models/app_settings.dart';
import '../models/mantra.dart';
import '../services/speech_engine.dart';
import '../services/speech_engine_factory_stub.dart'
    if (dart.library.js_interop) '../services/speech_engine_factory_web.dart';

export '../services/speech_engine.dart'
    show
        SpeechEngine,
        SpeechEngineConfig,
        SpeechSegmentEvent,
        DefaultSpeechEngine,
        GeminiLiveProtocol,
        AcousticPulseDetector,
        normalizeBcp47Locale;

enum MatchFeedback { none, matched, notMatched }

class JapCounterController extends ChangeNotifier {
  JapCounterController({
    required Mantra mantra,
    required this.onMantraChanged,
    this.onJapDelta,
    this.onMalaCompleted,
    this.onJapProgress,
    this.autoAdvanceMala = false,
    this.tapAnywhereToCount = true,
    this.rapidMode = false,
    this.whisperAssist = true,
    this.voiceEngineMode = VoiceEngineMode.browserSpeech,
    this.geminiApiKey = '',
    this.geminiProxyUrl = '',
    this.geminiModel = AppSettings.defaultGeminiLiveModel,
    this.acousticSensitivity = 0.55,
    int acousticMinGapMs = 0,
    Duration? restartDelay,
    this.maxConsecutiveNetworkErrors = 5,
    SpeechToText? speech,
    SpeechEngine? speechEngine,
  }) : _mantra = mantra,
       _speech = speechEngine ?? createPlatformSpeechEngine(speech),
       acousticMinGapMs = acousticMinGapMs <= 0
           ? MantraMatcher.recommendedAcousticMinGapMs(mantra.text)
           : acousticMinGapMs.clamp(140, 2000),
       restartDelay =
           restartDelay ?? Duration(milliseconds: kIsWeb ? 60 : 250) {
    _rebuildMatcher();
  }

  static const Duration whisperFlowWindow = Duration(seconds: 10);
  static const int _maxTraceEntries = 40;

  static final List<LocaleName> webFallbackLocales = [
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

  final ValueChanged<Mantra> onMantraChanged;
  final ValueChanged<int>? onJapDelta;
  final VoidCallback? onMalaCompleted;
  final void Function(Mantra updated, int delta, bool malaCompleted)?
  onJapProgress;
  final SpeechEngine _speech;
  final Duration restartDelay;
  final int maxConsecutiveNetworkErrors;

  late MantraMatcher _matcher;
  Mantra _mantra;
  bool speechAvailable = false;
  bool _wantListening = false;
  bool _disposed = false;
  Timer? _restartTimer;
  int _consecutiveErrors = 0;

  // Per-segment / per-turn monotonic tracking.
  // `_carriedTail` & `_lastConfirmedFlowAt` survive automatic anti-drift
  // session rotations and clear only on manual stop/reset or silence timeout.
  final Map<int, int> _segmentCounts = {};
  final Map<int, int> _segmentToolCounts = {};
  final Map<int, String> _segmentLastText = {};
  String _carriedTail = '';
  DateTime? _lastSegmentAt;
  DateTime? _lastConfirmedFlowAt;
  DateTime? _lastLevelNotifyAt;
  final List<String> _traceLog = [];

  String lastHeard = '';
  String lastHeardPhonetics = '';
  List<String> lastAlternatives = const [];
  String lastDecisionReason = 'Tap mic to start live monitoring…';
  double lastMatchScore = 0.0;
  bool lastMatchWasWhisper = false;
  double audioLevel = 0.0;
  MatchFeedback feedback = MatchFeedback.none;
  int lastDelta = 1;
  String statusMessage = '';
  List<LocaleName> locales = const [];
  String? localeId;
  bool keepAwake = true;
  bool autoAdvanceMala;
  bool tapAnywhereToCount;
  bool rapidMode;
  bool whisperAssist;
  VoiceEngineMode voiceEngineMode;
  String geminiApiKey;
  String geminiProxyUrl;
  String geminiModel;
  double acousticSensitivity;
  int acousticMinGapMs;
  bool targetJustReached = false;
  bool malaJustAutoAdvanced = false;

  Mantra get mantra => _mantra;
  bool get isListening => _wantListening;
  int get consecutiveErrors => _consecutiveErrors;
  List<String> get traceLog => List.unmodifiable(_traceLog);
  String get targetPhoneticKey => _matcher.targetKey;
  String? get whisperAnchorKey => _matcher.whisperAnchorKey;
  bool get hasGeminiCredentials =>
      geminiApiKey.trim().isNotEmpty || geminiProxyUrl.trim().isNotEmpty;

  String buildDiagnosticReport() {
    final buf = StringBuffer()
      ..writeln('=== Mantra Jap Counter — Live Mic & Match Monitor ===')
      ..writeln('Mantra: "${_mantra.text}"')
      ..writeln('Target Phonetics: "${_matcher.targetKey}" (words: ${_matcher.targetWords})')
      ..writeln('Whisper Anchor: "${_matcher.whisperAnchorKey ?? "none"}" (assist=$whisperAssist, flowActive=$isWhisperFlowActive)')
      ..writeln('Aliases: ${_mantra.aliases}')
      ..writeln('Engine: ${voiceEngineMode.name} | Locale: ${localeId ?? "auto"} | Listening: $_wantListening')
      ..writeln('Strictness: ${(_mantra.threshold * 100).round()}% (Effective: ${(effectiveThreshold * 100).round()}%, rapidMode=$rapidMode)')
      ..writeln('Count: ${_mantra.count} / ${_mantra.target} | Lifetime: ${_mantra.lifetimeCount}')
      ..writeln('Last Heard: "$lastHeard"')
      ..writeln('Last Heard Phonetics: "$lastHeardPhonetics"')
      ..writeln('Last Alternatives: $lastAlternatives')
      ..writeln('Last Score: ${(lastMatchScore * 100).round()}%')
      ..writeln('Last Decision: $lastDecisionReason')
      ..writeln('Status: ${statusMessage.isEmpty ? "OK" : statusMessage}')
      ..writeln('\n--- Live Event Trace (newest first) ---');
    for (final line in _traceLog) {
      buf.writeln(line);
    }
    return buf.toString().trim();
  }

  void clearTraceLog() {
    _traceLog.clear();
    notifyListeners();
  }

  bool get isWhisperFlowActive => _isInWhisperFlow(DateTime.now());

  bool _isInWhisperFlow(DateTime now) {
    if (!whisperAssist || _lastConfirmedFlowAt == null) return false;
    return now.difference(_lastConfirmedFlowAt!) <= whisperFlowWindow;
  }

  /// Effective phonetic match threshold (more lenient in Rapid Mode to absorb
  /// fast, slightly slurred pronunciations).
  double get effectiveThreshold {
    final base = _mantra.threshold;
    final adjusted = rapidMode ? max(0.55, base - 0.12) : base;
    return adjusted.clamp(0.50, 0.95);
  }

  void _rebuildMatcher() {
    _matcher = MantraMatcher(
      _mantra.text,
      threshold: effectiveThreshold,
      aliases: _mantra.aliases,
    );
  }

  /// Resets only per-session segment index counters during automatic anti-drift
  /// rotation so `_carriedTail` and `_lastConfirmedFlowAt` are preserved.
  void _resetSegmentIndicesOnly() {
    _segmentCounts.clear();
    _segmentToolCounts.clear();
    _segmentLastText.clear();
  }

  /// Full state reset on manual stop, engine switch, or count reset.
  void _resetAllStreamState() {
    _segmentCounts.clear();
    _segmentToolCounts.clear();
    _segmentLastText.clear();
    _carriedTail = '';
    _lastSegmentAt = null;
    _lastConfirmedFlowAt = null;
    audioLevel = 0.0;
  }

  void _appendTrace(String entry) {
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}.'
        '${now.millisecond.toString().padLeft(3, '0')}';
    _traceLog.insert(0, '[$ts] $entry');
    if (_traceLog.length > _maxTraceEntries) {
      _traceLog.removeRange(_maxTraceEntries, _traceLog.length);
    }
  }

  void _onEngineDiagnostic(String message) {
    if (_disposed) return;
    _appendTrace(message);
    notifyListeners();
  }

  Future<void> init() async {
    try {
      speechAvailable = await _speech.initialize(
        onStatus: _onStatus,
        onError: _onError,
      );
    } catch (_) {
      speechAvailable = false;
    }

    if (_disposed) return;

    if (speechAvailable) {
      try {
        locales = await _speech.locales();
      } catch (_) {
        locales = const [];
      }
      if (_disposed) return;

      if (locales.isEmpty) {
        locales = webFallbackLocales;
      }

      var chosen = _mantra.localeId;
      if (chosen != null && chosen.isNotEmpty) {
        chosen = _matchAvailableLocale(chosen) ??
            (_speech.isContinuousStream ? normalizeBcp47Locale(chosen) : chosen);
      } else {
        final preferHindi = MantraMatcher.isLikelyIndicMantra(_mantra.text);
        chosen = preferHindi
            ? (_findLocale(const ['hi-IN', 'hi_IN']) ??
                _findLocale(const ['en-IN', 'en_IN']))
            : (_findLocale(const ['en-IN', 'en_IN']) ??
                _findLocale(const ['hi-IN', 'hi_IN']));
        chosen ??= (await _safeSystemLocale())?.localeId ?? locales.first.localeId;
      }
      localeId = chosen;
      statusMessage = '';
    } else {
      locales = webFallbackLocales;
      statusMessage =
          'Speech recognition unavailable or mic permission denied';
    }

    if (!_disposed) {
      notifyListeners();
    }
  }

  String? _matchAvailableLocale(String requested) {
    final normalized = normalizeBcp47Locale(requested).toLowerCase();
    for (final loc in locales) {
      if (normalizeBcp47Locale(loc.localeId).toLowerCase() == normalized) {
        return loc.localeId;
      }
    }
    return null;
  }

  String? _findLocale(List<String> candidates) {
    for (final target in candidates) {
      for (final loc in locales) {
        if (loc.localeId.toLowerCase() == target.toLowerCase()) {
          return loc.localeId;
        }
      }
    }
    return null;
  }

  Future<LocaleName?> _safeSystemLocale() async {
    try {
      return await _speech.systemLocale();
    } catch (_) {
      return null;
    }
  }

  SpeechEngineConfig _buildEngineConfig() {
    return SpeechEngineConfig(
      mode: voiceEngineMode,
      mantraText: _mantra.text,
      aliases: _mantra.aliases,
      localeId: _speech.isContinuousStream
          ? normalizeBcp47Locale(localeId)
          : localeId,
      geminiApiKey: geminiApiKey,
      geminiProxyUrl: geminiProxyUrl,
      geminiModel: geminiModel,
      acousticSensitivity: acousticSensitivity,
      acousticMinGapMs: acousticMinGapMs,
    );
  }

  Future<void> startListening() async {
    if (_disposed || _mantra.isComplete || !speechAvailable) return;

    _wantListening = true;
    _consecutiveErrors = 0;
    feedback = MatchFeedback.none;
    lastMatchWasWhisper = false;
    statusMessage = voiceEngineMode == VoiceEngineMode.geminiLive
        ? 'Connecting to Gemini Live AI…'
        : '';
    if (keepAwake) {
      unawaited(_safeEnableWakelock());
    }
    notifyListeners();
    await _startSession(preserveFlow: false);
  }

  Future<void> _startSession({bool preserveFlow = true}) async {
    if (_disposed || !_wantListening || _speech.isListening) return;

    if (preserveFlow) {
      _resetSegmentIndicesOnly();
    } else {
      _resetAllStreamState();
    }
    final cfg = _buildEngineConfig();

    try {
      await _speech.listen(
        onSegment: _onSegment,
        localeId: cfg.localeId,
        config: cfg,
        onAudioLevel: _onAudioLevel,
        onDiagnostic: _onEngineDiagnostic,
      );
    } catch (e) {
      _appendTrace('⚠ listen() exception: $e');
      if (_wantListening && !_disposed) {
        _scheduleRestart();
      }
    }
  }

  void _onAudioLevel(double level) {
    if (_disposed || !_wantListening) return;
    audioLevel = level.clamp(0.0, 1.0);
    final now = DateTime.now();
    if (_lastLevelNotifyAt == null ||
        now.difference(_lastLevelNotifyAt!).inMilliseconds >= 65) {
      _lastLevelNotifyAt = now;
      notifyListeners();
    }
  }

  void _onSegment(SpeechSegmentEvent event) {
    if (_disposed || !_wantListening) return;

    _consecutiveErrors = 0;
    statusMessage = '';
    final now = DateTime.now();

    // 1. On-Device Zero-Latency Acoustic Pulse Mode
    if (voiceEngineMode == VoiceEngineMode.acousticPulse) {
      final pulseCount = event.directCount ?? 0;
      if (pulseCount > 0) {
        lastHeard = 'Vocal chant pulse';
        lastMatchScore = 1.0;
        lastMatchWasWhisper = false;
        _increment(pulseCount);
        feedback = MatchFeedback.matched;
        _appendTrace('✓ +$pulseCount Acoustic Pulse');
        if (!_disposed) notifyListeners();
      }
      return;
    }

    // 2. Gemini Live AI Neural Fusion Mode (inputTranscription + toolCall)
    if (voiceEngineMode == VoiceEngineMode.geminiLive) {
      final idx = event.segmentIndex;
      final prevCredited = _segmentCounts[idx] ?? 0;

      if (event.directCount != null && event.directCount! > 0) {
        final nextToolTotal =
            (_segmentToolCounts[idx] ?? 0) + event.directCount!;
        _segmentToolCounts[idx] = nextToolTotal;
        if (event.primaryText.isNotEmpty) {
          lastHeard = event.primaryText;
        }
        lastMatchScore = 1.0;
        lastMatchWasWhisper = false;
        _lastConfirmedFlowAt = now;
        if (nextToolTotal > prevCredited) {
          final delta = nextToolTotal - prevCredited;
          _segmentCounts[idx] = nextToolTotal;
          _increment(delta);
          feedback = MatchFeedback.matched;
          _appendTrace('✓ +$delta Gemini AI audio: "$lastHeard"');
        }
      } else if (event.alternatives.isNotEmpty) {
        final rawAlts = event.alternatives
            .map((a) => a.trim())
            .where((a) => a.isNotEmpty)
            .toList(growable: false);
        if (rawAlts.isNotEmpty) {
          final analysis = _matcher.analyzeAlternatives(
            rawAlts,
            allowWhisperFlow: whisperAssist,
            hasPriorFlow: _isInWhisperFlow(now),
          );
          lastHeard = rawAlts.first;
          lastMatchScore = analysis.bestScore;
          if (analysis.count > prevCredited) {
            final delta = analysis.count - prevCredited;
            _segmentCounts[idx] = analysis.count;
            _lastConfirmedFlowAt = now;
            lastMatchWasWhisper =
                analysis.fullMatchCount == 0 && analysis.whisperMatchCount > 0;
            _increment(delta);
            feedback = MatchFeedback.matched;
            final tag = lastMatchWasWhisper ? 'Whisper flow' : 'Gemini text';
            _appendTrace(
              '✓ +$delta $tag (${(analysis.bestScore * 100).round()}%): "$lastHeard"',
            );
          } else if (event.isTurnComplete && prevCredited == 0) {
            feedback = MatchFeedback.notMatched;
            _appendTrace(
              '✗ Skipped (${(analysis.bestScore * 100).round()}%): "$lastHeard"',
            );
          }
        }
      }

      if (event.isTurnComplete) {
        _segmentCounts.remove(idx);
        _segmentToolCounts.remove(idx);
      }

      if (!_disposed) notifyListeners();
      return;
    }

    // 3. Browser / Native Speech Recognition Mode (with cross-segment bridging
    //    and Upamshu soft/whispered flow continuation)
    if (_lastSegmentAt != null &&
        now.difference(_lastSegmentAt!) > const Duration(seconds: 4)) {
      _carriedTail = '';
    }

    final rawAlts = event.alternatives
        .map((a) => a.trim())
        .where((a) => a.isNotEmpty)
        .toList(growable: false);
    if (rawAlts.isEmpty) return;

    // Microsoft Edge safety: if Edge reuses the same segmentIndex for a
    // brand-new shorter disjoint phrase without firing `onend`, reset the
    // stale count for that slot so the new utterance isn't swallowed.
    final prevText = _segmentLastText[event.segmentIndex];
    if (prevText != null &&
        (_segmentCounts[event.segmentIndex] ?? 0) > 0 &&
        rawAlts.first.length * 2 < prevText.length &&
        !prevText.toLowerCase().contains(rawAlts.first.toLowerCase())) {
      _segmentCounts[event.segmentIndex] = 0;
      _appendTrace(
        '⚠ Browser overwrote seg#${event.segmentIndex} -> reset slot count',
      );
    }
    _segmentLastText[event.segmentIndex] = rawAlts.first;

    final candidates = <String>[
      ...rawAlts,
      if (_carriedTail.isNotEmpty)
        for (final alt in rawAlts) '$_carriedTail $alt',
    ];

    final flowBefore = _isInWhisperFlow(now);
    final analysis = _matcher.analyzeAlternatives(
      candidates,
      allowWhisperFlow: whisperAssist,
      hasPriorFlow: flowBefore,
    );
    lastHeard = rawAlts.first;
    lastAlternatives = rawAlts;
    lastHeardPhonetics = phoneticWords(rawAlts.first).join(' ');
    lastMatchScore = analysis.bestScore;

    final scorePct = (analysis.bestScore * 100).round();
    final needPct = (effectiveThreshold * 100).round();
    final prevCount = _segmentCounts[event.segmentIndex] ?? 0;

    if (analysis.count > prevCount) {
      final delta = analysis.count - prevCount;
      _segmentCounts[event.segmentIndex] = analysis.count;
      _lastConfirmedFlowAt = now;
      lastMatchWasWhisper =
          analysis.fullMatchCount == 0 && analysis.whisperMatchCount > 0;
      _increment(delta);
      feedback = MatchFeedback.matched;
      final tag = lastMatchWasWhisper ? 'Whisper flow' : 'Matched';
      lastDecisionReason =
          '✓ +$delta $tag ($scorePct% >= $needPct%) • "$lastHeard" [$lastHeardPhonetics]';
      _appendTrace(lastDecisionReason);
    } else if (analysis.count == prevCount && prevCount > 0) {
      lastDecisionReason =
          'Already counted $prevCount× in seg#${event.segmentIndex} (waiting for next chant)';
    } else {
      lastDecisionReason =
          '✗ Mismatch ($scorePct% < $needPct%): heard [$lastHeardPhonetics] vs target [${_matcher.targetKey}]'
          '${!flowBefore && whisperAssist ? " • Say full mantra once to lock Whisper Flow" : ""}';
      if (event.isFinal && prevCount == 0) {
        feedback = MatchFeedback.notMatched;
        lastMatchWasWhisper = false;
        _appendTrace(lastDecisionReason);
      }
    }

    if (event.isFinal) {
      _carriedTail = analysis.unmatchedTail;
      _lastSegmentAt = now;

      if (!event.isContinuousStream && _wantListening) {
        unawaited(_safeStopSpeech());
      }
    }

    if (!_disposed) {
      notifyListeners();
    }
  }

  void _onStatus(String status) {
    if (_disposed) return;
    if (status == 'listening') {
      statusMessage = '';
    } else if ((status == 'done' || status == 'notListening') &&
        _wantListening) {
      _scheduleRestart();
    }
    notifyListeners();
  }

  void _onError(SpeechRecognitionError error) {
    if (_disposed) return;

    final msg = error.errorMsg.toLowerCase();
    if (msg.contains('gemini-key-missing') || msg.contains('gemini-auth')) {
      _wantListening = false;
      _cancelRestartTimer();
      statusMessage = error.errorMsg
          .replaceFirst(RegExp(r'^gemini-[a-z-]+:\s*'), '');
      unawaited(_safeDisableWakelock());
    } else if (msg.contains('permission') ||
        msg.contains('not-allowed') ||
        msg.contains('service-not-allowed')) {
      _wantListening = false;
      _cancelRestartTimer();
      statusMessage =
          'Microphone permission denied — allow mic access in browser settings.';
      unawaited(_safeDisableWakelock());
    } else if (msg.contains('audio-capture')) {
      _wantListening = false;
      _cancelRestartTimer();
      statusMessage = 'No microphone detected on this device.';
      unawaited(_safeDisableWakelock());
    } else if (msg.contains('network')) {
      _consecutiveErrors++;
      if (_consecutiveErrors >= maxConsecutiveNetworkErrors) {
        _wantListening = false;
        _cancelRestartTimer();
        statusMessage =
            'Network error — speech recognition paused. Check internet or switch to Rapid Pulse / manual.';
        unawaited(_safeDisableWakelock());
      } else if (_wantListening) {
        final backoffMs = min(
          4000,
          max(250, restartDelay.inMilliseconds) *
              (1 << (_consecutiveErrors - 1)),
        );
        statusMessage = 'Network glitch — reconnecting speech engine…';
        _scheduleRestart(delay: Duration(milliseconds: backoffMs));
      }
    } else if (error.permanent) {
      _wantListening = false;
      _cancelRestartTimer();
      statusMessage = error.errorMsg;
      unawaited(_safeDisableWakelock());
    } else if (_wantListening) {
      _scheduleRestart();
    }

    if (!_disposed) {
      notifyListeners();
    }
  }

  void _cancelRestartTimer() {
    _restartTimer?.cancel();
    _restartTimer = null;
  }

  void _scheduleRestart({Duration? delay}) {
    if (_restartTimer != null || !_wantListening || _disposed) return;
    _restartTimer = Timer(delay ?? restartDelay, () {
      _restartTimer = null;
      if (!_disposed && _wantListening) {
        unawaited(_startSession(preserveFlow: true));
      }
    });
  }

  void _increment(int delta) {
    if (delta <= 0) return;
    final newCount = min(_mantra.target, _mantra.count + delta);
    final added = newCount - _mantra.count;
    if (added <= 0) return;

    lastDelta = added;
    _mantra = _mantra.copyWith(
      count: newCount,
      lifetimeCount: _mantra.lifetimeCount + added,
    );
    _safeHapticSelection();

    var completedMalaNow = false;
    if (newCount >= _mantra.target) {
      _safeHapticHeavy();
      if (autoAdvanceMala) {
        _mantra = _mantra.copyWith(
          count: 0,
          malasCompleted: _mantra.malasCompleted + 1,
        );
        malaJustAutoAdvanced = true;
        completedMalaNow = true;
      } else {
        targetJustReached = true;
        unawaited(stopListening());
      }
    }

    if (onJapProgress != null) {
      onJapProgress!(_mantra, added, completedMalaNow);
    } else {
      onMantraChanged(_mantra);
      onJapDelta?.call(added);
      if (completedMalaNow) {
        onMalaCompleted?.call();
      }
    }
  }

  void manualIncrement() {
    if (_disposed || _mantra.isComplete) return;
    _increment(1);
    feedback = MatchFeedback.none;
    notifyListeners();
  }

  void undo() {
    if (_disposed || _mantra.count <= 0) return;
    _mantra = _mantra.copyWith(
      count: max(0, _mantra.count - 1),
      lifetimeCount: max(0, _mantra.lifetimeCount - 1),
    );
    targetJustReached = false;
    if (onJapProgress != null) {
      onJapProgress!(_mantra, -1, false);
    } else {
      onMantraChanged(_mantra);
      onJapDelta?.call(-1);
    }
    notifyListeners();
  }

  void resetCount() {
    if (_disposed) return;
    _mantra = _mantra.copyWith(count: 0);
    lastHeard = '';
    lastMatchScore = 0.0;
    lastMatchWasWhisper = false;
    feedback = MatchFeedback.none;
    targetJustReached = false;
    _resetAllStreamState();
    _traceLog.clear();
    onMantraChanged(_mantra);
    notifyListeners();
  }

  void startNextMala() {
    if (_disposed) return;
    _mantra = _mantra.copyWith(
      count: 0,
      malasCompleted: _mantra.malasCompleted + 1,
    );
    targetJustReached = false;
    feedback = MatchFeedback.none;
    lastHeard = '';
    lastMatchScore = 0.0;
    lastMatchWasWhisper = false;
    if (onJapProgress != null) {
      onJapProgress!(_mantra, 0, true);
    } else {
      onMantraChanged(_mantra);
      onMalaCompleted?.call();
    }
    notifyListeners();
  }

  void acknowledgeTargetReached() {
    targetJustReached = false;
  }

  void acknowledgeAutoAdvance() {
    malaJustAutoAdvanced = false;
  }

  Future<void> setVoiceEngineMode(VoiceEngineMode mode) async {
    if (voiceEngineMode == mode) return;
    final wasListening = _wantListening;
    if (wasListening) {
      await stopListening();
    }
    voiceEngineMode = mode;
    statusMessage = '';
    feedback = MatchFeedback.none;
    lastHeard = '';
    lastMatchScore = 0.0;
    lastMatchWasWhisper = false;
    audioLevel = 0.0;
    notifyListeners();
    if (wasListening &&
        (mode != VoiceEngineMode.geminiLive || hasGeminiCredentials)) {
      await startListening();
    }
  }

  void setGeminiConfig({
    String? apiKey,
    String? proxyUrl,
    String? model,
  }) {
    if (apiKey != null) geminiApiKey = apiKey.trim();
    if (proxyUrl != null) geminiProxyUrl = proxyUrl.trim();
    if (model != null && model.trim().isNotEmpty) geminiModel = model.trim();
    statusMessage = '';
    notifyListeners();
  }

  Future<void> setAcousticConfig({
    double? sensitivity,
    int? minGapMs,
  }) async {
    if (sensitivity != null) {
      acousticSensitivity = sensitivity.clamp(0.10, 1.0);
    }
    if (minGapMs != null) {
      acousticMinGapMs = minGapMs <= 0
          ? MantraMatcher.recommendedAcousticMinGapMs(_mantra.text)
          : minGapMs.clamp(140, 2000);
    }
    notifyListeners();
    if (_wantListening && voiceEngineMode == VoiceEngineMode.acousticPulse) {
      await stopListening();
      await startListening();
    }
  }

  Future<void> setLocale(String? newLocaleId) async {
    localeId = newLocaleId;
    _mantra = _mantra.copyWith(
      localeId: newLocaleId,
      clearLocaleId: newLocaleId == null || newLocaleId.isEmpty,
    );
    onMantraChanged(_mantra);
    notifyListeners();
    if (_wantListening && voiceEngineMode == VoiceEngineMode.browserSpeech) {
      await _safeStopSpeech();
      if (_speech.isContinuousStream && _wantListening && !_disposed) {
        _scheduleRestart();
      }
    }
  }

  void setThreshold(double newThreshold) {
    _mantra = _mantra.copyWith(threshold: newThreshold.clamp(0.50, 0.95));
    _rebuildMatcher();
    onMantraChanged(_mantra);
    notifyListeners();
  }

  void setRapidMode(bool enabled) {
    if (rapidMode == enabled) return;
    rapidMode = enabled;
    _rebuildMatcher();
    notifyListeners();
  }

  void setWhisperAssist(bool enabled) {
    if (whisperAssist == enabled) return;
    whisperAssist = enabled;
    notifyListeners();
  }

  Future<void> setKeepAwake(bool enabled) async {
    keepAwake = enabled;
    if (!enabled) {
      await _safeDisableWakelock();
    } else if (_wantListening) {
      await _safeEnableWakelock();
    }
    notifyListeners();
  }

  void setAutoAdvanceMala(bool enabled) {
    autoAdvanceMala = enabled;
    notifyListeners();
  }

  void setTapAnywhereToCount(bool enabled) {
    tapAnywhereToCount = enabled;
    notifyListeners();
  }

  Future<void> stopListening() async {
    _wantListening = false;
    _cancelRestartTimer();
    _resetAllStreamState();
    await _safeStopSpeech();
    await _safeDisableWakelock();
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> _safeStopSpeech() async {
    try {
      await _speech.stop();
    } catch (_) {}
  }

  Future<void> _safeEnableWakelock() async {
    if (kIsWeb) return;
    try {
      await WakelockPlus.enable();
    } catch (_) {}
  }

  Future<void> _safeDisableWakelock() async {
    if (kIsWeb) return;
    try {
      await WakelockPlus.disable();
    } catch (_) {}
  }

  void _safeHapticSelection() {
    if (kIsWeb) return;
    try {
      unawaited(HapticFeedback.selectionClick());
    } catch (_) {}
  }

  void _safeHapticHeavy() {
    if (kIsWeb) return;
    try {
      unawaited(HapticFeedback.heavyImpact());
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _wantListening = false;
    _cancelRestartTimer();
    unawaited(_speech.cancel().catchError((_) {}));
    unawaited(_safeDisableWakelock());
    super.dispose();
  }
}

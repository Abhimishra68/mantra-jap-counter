import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/mantra_matcher.dart';
import '../models/mantra.dart';
import '../services/speech_engine.dart';
import '../services/speech_engine_factory_stub.dart'
    if (dart.library.js_interop) '../services/speech_engine_factory_web.dart';

export '../services/speech_engine.dart'
    show SpeechEngine, SpeechSegmentEvent, DefaultSpeechEngine, normalizeBcp47Locale;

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
    Duration? restartDelay,
    this.maxConsecutiveNetworkErrors = 5,
    SpeechToText? speech,
    SpeechEngine? speechEngine,
  }) : _mantra = mantra,
       _speech = speechEngine ?? createPlatformSpeechEngine(speech),
       restartDelay =
           restartDelay ??
           Duration(milliseconds: kIsWeb ? 60 : 250) {
    _rebuildMatcher();
  }

  static final List<LocaleName> webFallbackLocales = [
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

  // Continuous-stream segment tracking (prevents double counting while keeping
  // the mic open with zero restart gaps during rapid chanting).
  final Map<int, int> _segmentCounts = {};
  String _carriedTail = '';
  DateTime? _lastSegmentAt;

  String lastHeard = '';
  double lastMatchScore = 0.0;
  MatchFeedback feedback = MatchFeedback.none;
  int lastDelta = 1;
  String statusMessage = '';
  List<LocaleName> locales = const [];
  String? localeId;
  bool keepAwake = true;
  bool autoAdvanceMala;
  bool tapAnywhereToCount;
  bool rapidMode;
  bool targetJustReached = false;
  bool malaJustAutoAdvanced = false;

  Mantra get mantra => _mantra;
  bool get isListening => _wantListening;
  int get consecutiveErrors => _consecutiveErrors;

  /// Effective phonetic match threshold (slightly more lenient in Rapid Mode
  /// to absorb fast, slurred pronunciations).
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

  void _resetStreamState() {
    _segmentCounts.clear();
    _carriedTail = '';
    _lastSegmentAt = null;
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
        // Automatically prefer Hindi/Sanskrit locale if the mantra uses Devanagari.
        final preferHindi = MantraMatcher.containsDevanagari(_mantra.text);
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

  Future<void> startListening() async {
    if (_disposed || _mantra.isComplete || !speechAvailable) return;

    _wantListening = true;
    _consecutiveErrors = 0;
    feedback = MatchFeedback.none;
    statusMessage = '';
    if (keepAwake) {
      unawaited(_safeEnableWakelock());
    }
    notifyListeners();
    await _startSession();
  }

  Future<void> _startSession() async {
    if (_disposed || !_wantListening || _speech.isListening) return;

    _resetStreamState();

    try {
      await _speech.listen(
        onSegment: _onSegment,
        localeId: _speech.isContinuousStream
            ? normalizeBcp47Locale(localeId)
            : localeId,
      );
    } catch (_) {
      if (_wantListening && !_disposed) {
        _scheduleRestart();
      }
    }
  }

  void _onSegment(SpeechSegmentEvent event) {
    if (_disposed || !_wantListening) return;

    _consecutiveErrors = 0;
    statusMessage = '';

    final now = DateTime.now();
    if (_lastSegmentAt != null &&
        now.difference(_lastSegmentAt!) > const Duration(seconds: 3)) {
      _carriedTail = '';
    }

    final rawAlts = event.alternatives
        .map((a) => a.trim())
        .where((a) => a.isNotEmpty)
        .toList(growable: false);
    if (rawAlts.isEmpty) return;

    // Combine unmatched tail from previous finalized segment so a chant split
    // across two browser VAD segments still counts seamlessly.
    final candidates = <String>[
      ...rawAlts,
      if (_carriedTail.isNotEmpty)
        for (final alt in rawAlts) '$_carriedTail $alt',
    ];

    final analysis = _matcher.analyzeAlternatives(candidates);
    lastHeard = rawAlts.first;
    lastMatchScore = analysis.bestScore;

    final prevCount = _segmentCounts[event.segmentIndex] ?? 0;
    if (analysis.count > prevCount) {
      final delta = analysis.count - prevCount;
      _segmentCounts[event.segmentIndex] = analysis.count;
      _increment(delta);
      feedback = MatchFeedback.matched;
    } else if (event.isFinal && prevCount == 0) {
      feedback = MatchFeedback.notMatched;
    }

    if (event.isFinal) {
      _carriedTail = analysis.unmatchedTail;
      _lastSegmentAt = now;

      // On non-continuous (mobile/native) engines, stop and start a clean
      // session. On continuous Web Speech API, NEVER stop the mic — keep
      // streaming the next segment with zero latency!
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
    if ((status == 'done' || status == 'notListening') && _wantListening) {
      _scheduleRestart();
    }
    notifyListeners();
  }

  void _onError(SpeechRecognitionError error) {
    if (_disposed) return;

    final msg = error.errorMsg.toLowerCase();
    if (msg.contains('permission') ||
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
            'Network error — speech recognition paused. Check internet or count manually.';
        unawaited(_safeDisableWakelock());
      } else if (_wantListening) {
        final backoffMs = min(
          4000,
          max(250, restartDelay.inMilliseconds) * (1 << (_consecutiveErrors - 1)),
        );
        statusMessage = 'Network glitch — reconnecting speech engine…';
        _scheduleRestart(delay: Duration(milliseconds: backoffMs));
      }
    } else if (_wantListening) {
      // Benign silence timeouts (`no-speech`, `aborted`) reconnect fast.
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
        unawaited(_startSession());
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
    feedback = MatchFeedback.none;
    targetJustReached = false;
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

  Future<void> setLocale(String? newLocaleId) async {
    localeId = newLocaleId;
    _mantra = _mantra.copyWith(
      localeId: newLocaleId,
      clearLocaleId: newLocaleId == null || newLocaleId.isEmpty,
    );
    onMantraChanged(_mantra);
    notifyListeners();
    if (_wantListening) {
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
    _resetStreamState();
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

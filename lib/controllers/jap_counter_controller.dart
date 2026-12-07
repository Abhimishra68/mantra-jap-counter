import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/mantra_matcher.dart';
import '../models/mantra.dart';

enum MatchFeedback { none, matched, notMatched }

/// Abstraction over speech recognition so tests can simulate low-latency,
/// high-latency, network failures, and permission denials deterministically.
abstract class SpeechEngine {
  bool get isListening;

  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(SpeechRecognitionError error)? onError,
  });

  Future<List<LocaleName>> locales();

  Future<LocaleName?> systemLocale();

  Future<void> listen({
    required void Function(SpeechRecognitionResult result) onResult,
    required SpeechListenOptions listenOptions,
  });

  Future<void> stop();

  Future<void> cancel();
}

class DefaultSpeechEngine implements SpeechEngine {
  DefaultSpeechEngine([SpeechToText? speech]) : _speech = speech ?? SpeechToText();

  final SpeechToText _speech;

  @override
  bool get isListening => _speech.isListening;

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
    required void Function(SpeechRecognitionResult result) onResult,
    required SpeechListenOptions listenOptions,
  }) {
    return _speech.listen(onResult: onResult, listenOptions: listenOptions);
  }

  @override
  Future<void> stop() => _speech.stop();

  @override
  Future<void> cancel() => _speech.cancel();
}

class JapCounterController extends ChangeNotifier {
  JapCounterController({
    required Mantra mantra,
    required this.onMantraChanged,
    this.onJapDelta,
    this.onMalaCompleted,
    this.autoAdvanceMala = false,
    this.tapAnywhereToCount = true,
    this.restartDelay = const Duration(milliseconds: 350),
    this.maxConsecutiveNetworkErrors = 5,
    SpeechToText? speech,
    SpeechEngine? speechEngine,
  }) : _mantra = mantra,
       _speech = speechEngine ?? DefaultSpeechEngine(speech),
       _tracker = MantraCountTracker(
         MantraMatcher(mantra.text, threshold: mantra.threshold),
       );

  static final List<LocaleName> webFallbackLocales = [
    LocaleName('en_IN', 'English (India)'),
    LocaleName('hi_IN', 'Hindi (India)'),
    LocaleName('en_US', 'English (US)'),
    LocaleName('sa_IN', 'Sanskrit (India)'),
  ];

  final ValueChanged<Mantra> onMantraChanged;
  final ValueChanged<int>? onJapDelta;
  final VoidCallback? onMalaCompleted;
  final SpeechEngine _speech;
  final MantraCountTracker _tracker;
  final Duration restartDelay;
  final int maxConsecutiveNetworkErrors;

  Mantra _mantra;
  bool speechAvailable = false;
  bool _wantListening = false;
  bool _disposed = false;
  Timer? _restartTimer;
  int _consecutiveErrors = 0;

  String lastHeard = '';
  MatchFeedback feedback = MatchFeedback.none;
  int lastDelta = 1;
  String statusMessage = '';
  List<LocaleName> locales = const [];
  String? localeId;
  bool keepAwake = true;
  bool autoAdvanceMala;
  bool tapAnywhereToCount;
  bool targetJustReached = false;
  bool malaJustAutoAdvanced = false;

  Mantra get mantra => _mantra;
  bool get isListening => _wantListening;
  int get consecutiveErrors => _consecutiveErrors;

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
      if (chosen == null || chosen.isEmpty) {
        chosen =
            _findLocale(const ['en_IN', 'en-IN']) ??
            _findLocale(const ['hi_IN', 'hi-IN']) ??
            (await _safeSystemLocale())?.localeId ??
            locales.first.localeId;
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

    _tracker.resetSession();

    try {
      await _speech.listen(
        onResult: _onResult,
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          listenFor: const Duration(seconds: 60),
          pauseFor: const Duration(seconds: 4),
          partialResults: true,
          cancelOnError: false,
          listenMode: ListenMode.dictation,
        ),
      );
    } catch (_) {
      if (_wantListening && !_disposed) {
        _scheduleRestart();
      }
    }
  }

  void _onResult(SpeechRecognitionResult result) {
    if (_disposed) return;
    // Ignore stale delayed results after user manually stopped listening.
    if (!_wantListening) return;

    _consecutiveErrors = 0;
    statusMessage = '';
    lastHeard = result.recognizedWords;
    final delta = _tracker.onResult(result.recognizedWords);

    if (delta > 0) {
      _increment(delta);
      feedback = MatchFeedback.matched;
    } else if (result.finalResult &&
        result.recognizedWords.trim().isNotEmpty &&
        feedback != MatchFeedback.matched) {
      feedback = MatchFeedback.notMatched;
    }

    if (result.finalResult && _wantListening) {
      unawaited(_safeStopSpeech());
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
          5000,
          restartDelay.inMilliseconds * (1 << (_consecutiveErrors - 1)),
        );
        statusMessage = 'Network glitch — reconnecting speech engine…';
        _scheduleRestart(delay: Duration(milliseconds: backoffMs));
      }
    } else if (_wantListening) {
      // Benign silence timeouts (`no-speech`, `aborted`, etc.) restart smoothly.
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

    onJapDelta?.call(added);

    if (newCount >= _mantra.target) {
      _safeHapticHeavy();
      if (autoAdvanceMala) {
        _mantra = _mantra.copyWith(
          count: 0,
          malasCompleted: _mantra.malasCompleted + 1,
        );
        malaJustAutoAdvanced = true;
        onMalaCompleted?.call();
      } else {
        targetJustReached = true;
        unawaited(stopListening());
      }
    }

    onMantraChanged(_mantra);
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
    onJapDelta?.call(-1);
    onMantraChanged(_mantra);
    notifyListeners();
  }

  void resetCount() {
    if (_disposed) return;
    _mantra = _mantra.copyWith(count: 0);
    lastHeard = '';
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
    onMalaCompleted?.call();
    onMantraChanged(_mantra);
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
    }
  }

  void setThreshold(double newThreshold) {
    _mantra = _mantra.copyWith(threshold: newThreshold);
    _tracker.matcher = MantraMatcher(_mantra.text, threshold: newThreshold);
    onMantraChanged(_mantra);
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

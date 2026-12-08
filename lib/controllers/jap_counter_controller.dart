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

class JapCounterController extends ChangeNotifier {
  JapCounterController({
    required Mantra mantra,
    required this.onMantraChanged,
    SpeechToText? speech,
  }) : _mantra = mantra,
       _speech = speech ?? SpeechToText(),
       _tracker = MantraCountTracker(
         MantraMatcher(mantra.text, threshold: mantra.threshold),
       );

  final ValueChanged<Mantra> onMantraChanged;
  final SpeechToText _speech;
  final MantraCountTracker _tracker;

  Mantra _mantra;
  bool speechAvailable = false;
  bool _wantListening = false;
  bool _restartPending = false;
  bool _sessionHadMatch = false;
  bool _disposed = false;

  String lastHeard = '';
  MatchFeedback feedback = MatchFeedback.none;
  int lastDelta = 1;
  String statusMessage = '';
  List<LocaleName> locales = const [];
  String? localeId;
  bool keepAwake = true;
  bool targetJustReached = false;

  Mantra get mantra => _mantra;
  bool get isListening => _wantListening;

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

      var chosen = _mantra.localeId;
      if (chosen == null || chosen.isEmpty) {
        chosen =
            _findLocale(const ['en_IN', 'en-IN']) ??
            _findLocale(const ['hi_IN', 'hi-IN']) ??
            (await _safeSystemLocale())?.localeId;
      }
      localeId = chosen;
      statusMessage = '';
    } else {
      statusMessage =
          'Speech recognition not available / mic permission denied';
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
    if (_mantra.isComplete || !speechAvailable) return;

    _wantListening = true;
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
    _sessionHadMatch = false;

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
      if (_wantListening) {
        _scheduleRestart();
      }
    }
  }

  void _onResult(SpeechRecognitionResult result) {
    if (_disposed) return;

    lastHeard = result.recognizedWords;
    final delta = _tracker.onResult(result.recognizedWords);

    if (delta > 0) {
      _increment(delta);
      _sessionHadMatch = true;
      feedback = MatchFeedback.matched;
    } else if (result.finalResult &&
        result.recognizedWords.trim().isNotEmpty &&
        !_sessionHadMatch) {
      feedback = MatchFeedback.notMatched;
    }

    if (result.finalResult && _wantListening) {
      unawaited(_safeStopSpeech());
    }

    notifyListeners();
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
    if (msg.contains('permission') || msg.contains('not-allowed')) {
      _wantListening = false;
      statusMessage = 'Microphone permission denied';
      unawaited(_safeDisableWakelock());
    } else if (_wantListening) {
      _scheduleRestart();
    }

    notifyListeners();
  }

  void _scheduleRestart() {
    if (_restartPending || !_wantListening || _disposed) return;
    _restartPending = true;

    Future<void>.delayed(const Duration(milliseconds: 300), () {
      _restartPending = false;
      if (!_disposed && _wantListening) {
        unawaited(_startSession());
      }
    });
  }

  void _increment(int delta) {
    final newCount = min(_mantra.target, _mantra.count + delta);
    final added = newCount - _mantra.count;
    if (added <= 0) return;

    lastDelta = added;
    _mantra = _mantra.copyWith(
      count: newCount,
      lifetimeCount: _mantra.lifetimeCount + added,
    );
    unawaited(HapticFeedback.selectionClick());

    if (newCount >= _mantra.target) {
      unawaited(HapticFeedback.heavyImpact());
      targetJustReached = true;
      unawaited(stopListening());
    }

    onMantraChanged(_mantra);
  }

  void manualIncrement() {
    if (_mantra.isComplete) return;
    _increment(1);
    feedback = MatchFeedback.none;
    notifyListeners();
  }

  void undo() {
    if (_mantra.count <= 0) return;
    _mantra = _mantra.copyWith(
      count: max(0, _mantra.count - 1),
      lifetimeCount: max(0, _mantra.lifetimeCount - 1),
    );
    targetJustReached = false;
    onMantraChanged(_mantra);
    notifyListeners();
  }

  void resetCount() {
    _mantra = _mantra.copyWith(count: 0);
    lastHeard = '';
    feedback = MatchFeedback.none;
    targetJustReached = false;
    onMantraChanged(_mantra);
    notifyListeners();
  }

  void startNextMala() {
    _mantra = _mantra.copyWith(
      count: 0,
      malasCompleted: _mantra.malasCompleted + 1,
    );
    targetJustReached = false;
    feedback = MatchFeedback.none;
    lastHeard = '';
    onMantraChanged(_mantra);
    notifyListeners();
  }

  void acknowledgeTargetReached() {
    targetJustReached = false;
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

  Future<void> stopListening() async {
    _wantListening = false;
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
    try {
      await WakelockPlus.enable();
    } catch (_) {}
  }

  Future<void> _safeDisableWakelock() async {
    try {
      await WakelockPlus.disable();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _wantListening = false;
    unawaited(_speech.cancel().catchError((_) {}));
    unawaited(_safeDisableWakelock());
    super.dispose();
  }
}

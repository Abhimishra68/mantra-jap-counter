import 'dart:math';

import 'package:flutter/material.dart';

import '../models/app_settings.dart';
import '../models/jap_history.dart';
import '../models/mantra.dart';
import '../services/mantra_repository.dart';

class MantraPreset {
  const MantraPreset({
    required this.text,
    required this.target,
    required this.category,
  });

  final String text;
  final int target;
  final String category;
}

class MantraListController extends ChangeNotifier {
  MantraListController({MantraRepository? repository})
    : _repository = repository ?? MantraRepository();

  static const List<MantraPreset> presetLibrary = [
    MantraPreset(text: 'Om Namah Shivaya', target: 108, category: 'Shiva'),
    MantraPreset(text: 'Radha Radha', target: 108, category: 'Radha Naam'),
    MantraPreset(
      text: 'Shri Ram Jai Ram Jai Jai Ram',
      target: 108,
      category: 'Ram Naam',
    ),
    MantraPreset(
      text: 'Hare Krishna Hare Krishna Krishna Krishna Hare Hare',
      target: 108,
      category: 'Krishna',
    ),
    MantraPreset(
      text: 'Om Bhur Bhuvah Svah Tat Savitur Varenyam',
      target: 108,
      category: 'Gayatri',
    ),
    MantraPreset(
      text: 'Om Gam Ganapataye Namah',
      target: 108,
      category: 'Ganesha',
    ),
    MantraPreset(
      text: 'Om Tryambakam Yajamahe Sugandhim Pushtivardhanam',
      target: 108,
      category: 'Mahamrityunjaya',
    ),
    MantraPreset(text: 'Waheguru', target: 108, category: 'Sikhism'),
    MantraPreset(
      text: 'Om Namo Bhagavate Vasudevaya',
      target: 108,
      category: 'Vishnu',
    ),
    MantraPreset(
      text: 'Om Mani Padme Hum',
      target: 108,
      category: 'Compassion',
    ),
  ];

  final MantraRepository _repository;

  List<Mantra> _mantras = [];
  JapHistory _history = JapHistory.empty();
  AppSettings _settings = const AppSettings();
  bool _loading = true;

  List<Mantra> get mantras => List.unmodifiable(_mantras);
  JapHistory get history => _history;
  AppSettings get settings => _settings;
  bool get isLoading => _loading;

  int todayCount([DateTime? now]) => _history.totalForDate(now ?? DateTime.now());

  int thisMonthCount([DateTime? now]) {
    final dt = now ?? DateTime.now();
    return _history.totalForMonth(dt.year, dt.month);
  }

  int currentStreak([DateTime? now]) => _history.currentStreak(today: now);

  int get longestStreak => _history.longestStreak();

  double dailyGoalProgress([DateTime? now]) {
    if (_settings.dailyGoal <= 0) return 0.0;
    return (todayCount(now) / _settings.dailyGoal).clamp(0.0, 1.0);
  }

  Map<String, String> get currentMantraNames => {
    for (final m in _mantras) m.id: m.text,
  };

  Future<void> load() async {
    _loading = true;
    notifyListeners();
    final results = await Future.wait([
      _repository.loadAll(),
      _repository.loadHistory(),
      _repository.loadSettings(),
    ]);
    _mantras = results[0] as List<Mantra>;
    _history = results[1] as JapHistory;
    _settings = results[2] as AppSettings;
    _loading = false;
    notifyListeners();
  }

  Future<void> add(String text, int target) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty || target < 1) return;

    final clampedTarget = min(target, 1000000);
    final created = Mantra(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      text: cleaned,
      target: clampedTarget,
      createdAt: DateTime.now(),
    );
    _mantras = [..._mantras, created];
    await _repository.saveAll(_mantras);
    notifyListeners();
  }

  Future<void> update(Mantra updated) async {
    final index = _mantras.indexWhere((m) => m.id == updated.id);
    if (index == -1) return;

    final safeTarget = max(1, min(updated.target, 1000000));
    final normalized = updated.copyWith(
      target: safeTarget,
      count: min(max(0, updated.count), safeTarget),
    );

    final next = List<Mantra>.from(_mantras);
    next[index] = normalized;
    _mantras = next;
    await _repository.saveAll(_mantras);
    notifyListeners();
  }

  Future<void> recordJap(
    Mantra updated,
    int delta, {
    DateTime? at,
  }) async {
    await update(updated);
    if (delta != 0) {
      _history = _history.recordJap(
        mantraId: updated.id,
        mantraText: updated.text,
        delta: delta,
        at: at,
      );
      await _repository.saveHistory(_history);
      notifyListeners();
    }
  }

  Future<void> recordMalaCompleted(
    Mantra updated, {
    DateTime? at,
  }) async {
    await update(updated);
    _history = _history.recordMala(
      mantraId: updated.id,
      mantraText: updated.text,
      delta: 1,
      at: at,
    );
    await _repository.saveHistory(_history);
    notifyListeners();
  }

  Future<void> logManualHistoryEntry({
    required String mantraId,
    required String mantraText,
    required int count,
    int malas = 0,
    required DateTime date,
  }) async {
    if (count <= 0 && malas <= 0) return;

    var nextHistory = _history;
    if (count > 0) {
      nextHistory = nextHistory.recordJap(
        mantraId: mantraId,
        mantraText: mantraText,
        delta: count,
        at: date,
      );
    }
    if (malas > 0) {
      nextHistory = nextHistory.recordMala(
        mantraId: mantraId,
        mantraText: mantraText,
        delta: malas,
        at: date,
      );
    }
    _history = nextHistory;

    final index = _mantras.indexWhere((m) => m.id == mantraId);
    if (index != -1) {
      final existing = _mantras[index];
      final updated = existing.copyWith(
        lifetimeCount: existing.lifetimeCount + max(0, count),
        malasCompleted: existing.malasCompleted + max(0, malas),
      );
      final nextMantras = List<Mantra>.from(_mantras);
      nextMantras[index] = updated;
      _mantras = nextMantras;
      await _repository.saveAll(_mantras);
    }

    await _repository.saveHistory(_history);
    notifyListeners();
  }

  Future<void> delete(String id) async {
    _mantras = _mantras.where((m) => m.id != id).toList();
    await _repository.saveAll(_mantras);
    notifyListeners();
  }

  Future<void> resetCount(String id) async {
    final index = _mantras.indexWhere((m) => m.id == id);
    if (index == -1) return;
    await update(_mantras[index].copyWith(count: 0));
  }

  Future<void> updateSettings(AppSettings next) async {
    _settings = next;
    await _repository.saveSettings(next);
    notifyListeners();
  }

  Future<void> toggleThemeMode() async {
    final nextMode = switch (_settings.themeMode) {
      ThemeMode.system => ThemeMode.light,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.system,
    };
    await updateSettings(_settings.copyWith(themeMode: nextMode));
  }

  String exportBackup() {
    return _repository.encodeBackup(
      mantras: _mantras,
      history: _history,
      settings: _settings,
    );
  }

  Future<String?> importBackup(String raw) async {
    try {
      final payload = _repository.parseBackup(raw);
      _mantras = payload.mantras;
      _history = payload.history;
      _settings = payload.settings;
      await Future.wait([
        _repository.saveAll(_mantras),
        _repository.saveHistory(_history),
        _repository.saveSettings(_settings),
      ]);
      notifyListeners();
      return null;
    } on FormatException catch (e) {
      return e.message;
    } catch (_) {
      return 'Could not import backup JSON. Please check the file contents.';
    }
  }
}

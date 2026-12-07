import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings.dart';
import '../models/jap_history.dart';
import '../models/mantra.dart';

class MantraBackupPayload {
  const MantraBackupPayload({
    required this.mantras,
    required this.history,
    required this.settings,
  });

  final List<Mantra> mantras;
  final JapHistory history;
  final AppSettings settings;
}

class MantraRepository {
  static const String storageKey = 'mantras_v1';
  static const String historyStorageKey = 'jap_history_v1';
  static const String settingsStorageKey = 'app_settings_v1';

  Future<void> _writeChain = Future<void>.value();

  Future<void> _enqueueWrite(Future<void> Function() task) {
    final next = _writeChain.then((_) => task(), onError: (_) => task());
    _writeChain = next.catchError((_) {});
    return next;
  }

  List<Mantra> defaultMantras() {
    final now = DateTime.now();
    return [
      Mantra(
        id: 'default_1',
        text: 'Om Namah Shivaya',
        target: 108,
        createdAt: now,
      ),
      Mantra(
        id: 'default_2',
        text: 'Hare Krishna Hare Krishna Krishna Krishna Hare Hare',
        target: 108,
        createdAt: now.add(const Duration(milliseconds: 1)),
      ),
      Mantra(
        id: 'default_3',
        text: 'Om Gam Ganapataye Namah',
        target: 108,
        createdAt: now.add(const Duration(milliseconds: 2)),
      ),
    ];
  }

  Future<List<Mantra>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);

    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List<dynamic>) {
          final items = decoded
              .whereType<Map>()
              .map((e) => Mantra.fromJson(Map<String, dynamic>.from(e)))
              .where((m) => m.text.trim().isNotEmpty)
              .toList();
          if (items.isNotEmpty) {
            return items;
          }
        }
      } catch (_) {
        // Recover gracefully from corrupted storage instead of crashing startup.
      }
    }

    final defaults = defaultMantras();
    await saveAll(defaults);
    return defaults;
  }

  Future<void> saveAll(List<Mantra> mantras) {
    final encoded = jsonEncode(mantras.map((m) => m.toJson()).toList());
    return _enqueueWrite(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, encoded);
    });
  }

  Future<JapHistory> loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(historyStorageKey);
    if (raw == null || raw.isEmpty) {
      return JapHistory.empty();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return JapHistory.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // Recover gracefully from corrupted history JSON.
    }
    return JapHistory.empty();
  }

  Future<void> saveHistory(JapHistory history) {
    final encoded = jsonEncode(history.toJson());
    return _enqueueWrite(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(historyStorageKey, encoded);
    });
  }

  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(settingsStorageKey);
    if (raw == null || raw.isEmpty) {
      return const AppSettings();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return AppSettings.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // Fall back to default settings.
    }
    return const AppSettings();
  }

  Future<void> saveSettings(AppSettings settings) {
    final encoded = jsonEncode(settings.toJson());
    return _enqueueWrite(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(settingsStorageKey, encoded);
    });
  }

  String encodeBackup({
    required List<Mantra> mantras,
    required JapHistory history,
    required AppSettings settings,
  }) {
    return const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'mantras': mantras.map((m) => m.toJson()).toList(),
      'history': history.toJson(),
      'settings': settings.toJson(includeSecrets: false),
    });
  }

  MantraBackupPayload parseBackup(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Backup JSON is empty.');
    }
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) {
      throw const FormatException('Invalid backup format: expected JSON object.');
    }
    final map = Map<String, dynamic>.from(decoded);
    final rawMantras = map['mantras'];
    if (rawMantras is! List) {
      throw const FormatException('Invalid backup: missing "mantras" list.');
    }

    final mantras = rawMantras
        .whereType<Map>()
        .map((e) => Mantra.fromJson(Map<String, dynamic>.from(e)))
        .where((m) => m.text.trim().isNotEmpty)
        .toList();
    if (mantras.isEmpty) {
      throw const FormatException('Backup contains no valid mantras.');
    }

    final rawHistory = map['history'];
    final history = rawHistory is Map
        ? JapHistory.fromJson(Map<String, dynamic>.from(rawHistory))
        : JapHistory.empty();

    final rawSettings = map['settings'];
    final settings = rawSettings is Map
        ? AppSettings.fromJson(Map<String, dynamic>.from(rawSettings))
        : const AppSettings();

    return MantraBackupPayload(
      mantras: mantras,
      history: history,
      settings: settings,
    );
  }
}

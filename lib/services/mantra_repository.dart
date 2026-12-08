import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/mantra.dart';

class MantraRepository {
  static const String storageKey = 'mantras_v1';

  Future<List<Mantra>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);

    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw) as List<dynamic>;
      final items = decoded
          .map((e) => Mantra.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (items.isNotEmpty) {
        return items;
      }
    }

    final now = DateTime.now();
    final defaults = [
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

    await saveAll(defaults);
    return defaults;
  }

  Future<void> saveAll(List<Mantra> mantras) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(mantras.map((m) => m.toJson()).toList());
    await prefs.setString(storageKey, encoded);
  }
}

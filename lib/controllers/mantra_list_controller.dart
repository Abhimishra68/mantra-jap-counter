import 'package:flutter/foundation.dart';

import '../models/mantra.dart';
import '../services/mantra_repository.dart';

class MantraListController extends ChangeNotifier {
  MantraListController({MantraRepository? repository})
    : _repository = repository ?? MantraRepository();

  final MantraRepository _repository;

  List<Mantra> _mantras = [];
  bool _loading = true;

  List<Mantra> get mantras => List.unmodifiable(_mantras);
  bool get isLoading => _loading;

  Future<void> load() async {
    _loading = true;
    notifyListeners();
    _mantras = await _repository.loadAll();
    _loading = false;
    notifyListeners();
  }

  Future<void> add(String text, int target) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty || target < 1) return;

    final created = Mantra(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      text: cleaned,
      target: target,
      createdAt: DateTime.now(),
    );
    _mantras = [..._mantras, created];
    await _repository.saveAll(_mantras);
    notifyListeners();
  }

  Future<void> update(Mantra updated) async {
    final index = _mantras.indexWhere((m) => m.id == updated.id);
    if (index == -1) return;

    final next = List<Mantra>.from(_mantras);
    next[index] = updated;
    _mantras = next;
    await _repository.saveAll(_mantras);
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
}

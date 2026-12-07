import 'package:flutter_test/flutter_test.dart';
import 'package:mantra_jap_counter/models/mantra.dart';

void main() {
  test('Mantra toJson/fromJson round trip preserves all fields', () {
    final created = DateTime.utc(2026, 12, 7, 13, 0, 0);
    final original = Mantra(
      id: 'm1',
      text: 'Om Namah Shivaya',
      target: 108,
      count: 27,
      malasCompleted: 2,
      lifetimeCount: 243,
      localeId: 'hi_IN',
      threshold: 0.80,
      aliases: const ['Om Nama Shivay', 'ॐ नमः शिवाय'],
      category: 'Shiva',
      createdAt: created,
    );

    final restored = Mantra.fromJson(original.toJson());

    expect(restored.id, original.id);
    expect(restored.text, original.text);
    expect(restored.target, original.target);
    expect(restored.count, original.count);
    expect(restored.malasCompleted, original.malasCompleted);
    expect(restored.lifetimeCount, original.lifetimeCount);
    expect(restored.localeId, original.localeId);
    expect(restored.threshold, original.threshold);
    expect(restored.aliases, original.aliases);
    expect(restored.category, original.category);
    expect(restored.createdAt, original.createdAt);
    expect(restored.progress, closeTo(0.25, 0.0001));
    expect(restored.isComplete, isFalse);
  });

  test('Mantra.fromJson handles legacy payloads missing aliases & category', () {
    final legacy = {
      'id': 'legacy_1',
      'text': 'Ram Ram',
      'target': 108,
      'createdAt': '2026-01-01T00:00:00.000Z',
    };

    final restored = Mantra.fromJson(legacy);
    expect(restored.aliases, isEmpty);
    expect(restored.category, isNull);
  });
}

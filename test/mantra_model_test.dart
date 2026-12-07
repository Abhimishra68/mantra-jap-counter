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
    expect(restored.createdAt, original.createdAt);
    expect(restored.progress, closeTo(0.25, 0.0001));
    expect(restored.isComplete, isFalse);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mantra_jap_counter/core/mantra_matcher.dart';

void main() {
  group('transliterateDevanagari & phoneticKey', () {
    test('transliterates common Devanagari mantra words', () {
      expect(transliterateDevanagari('ओम'), 'oma');
      expect(transliterateDevanagari('नमः'), 'namah');
      expect(transliterateDevanagari('शिवाय'), 'shivaaya');
    });

    test('normalises phonetic keys', () {
      expect(phoneticKey('shivaaya'), 'sivay');
      expect(phoneticKey('shivaya'), 'sivay');
      expect(phoneticKey('shivay'), 'sivay');
      expect(phoneticKey('om'), 'om');
      expect(phoneticKey('oma'), 'om');
      expect(phoneticKey('namah'), 'nam');
      expect(phoneticKey('namaha'), 'nam');
      expect(phoneticKey('raam'), 'ram');
    });

    test('Devanagari and Latin phoneticWords match', () {
      expect(phoneticWords('ओम नमः शिवाय'), ['om', 'nam', 'sivay']);
      expect(phoneticWords('ओम नमः शिवाय'), phoneticWords('om namah shivaya'));
    });
  });

  group('MantraMatcher', () {
    test('counts full repetitions and rejects wrong or incomplete mantras', () {
      final m = MantraMatcher('Om Namah Shivaya');

      expect(m.countOccurrences('om namah shivaya om namah shivay'), 2);
      expect(
        m.countOccurrences(
          'om namah shivaya om namah shivaya om namah shivaya',
        ),
        3,
      );
      expect(m.countOccurrences('ओम नमः शिवाय ओम नमः शिवाय'), 2);
      expect(m.countOccurrences('om namahshivaya'), 1);
      expect(m.countOccurrences('om namah'), 0);
      expect(m.countOccurrences('hare krishna hare rama'), 0);
    });

    test('counts short single-word mantras cleanly', () {
      expect(MantraMatcher('Ram').countOccurrences('ram ram ram'), 3);
    });
  });

  group('MantraCountTracker', () {
    test('tracks monotonic deltas within a session and resets cleanly', () {
      final tracker = MantraCountTracker(MantraMatcher('Om Namah Shivaya'));

      expect(tracker.onResult('om namah'), 0);
      expect(tracker.onResult('om namah shivaya'), 1);
      expect(tracker.onResult('om namah shivaya om'), 0);
      expect(tracker.onResult('om namah shivaya om namah shivaya'), 1);
      expect(tracker.onResult('om namah shivaya om namah shivaya'), 0);

      tracker.resetSession();
      expect(tracker.onResult('om namah shivaya'), 1);
    });
  });
}

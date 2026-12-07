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

    test('matches vowel-dropped and fast STT slurs like "om nmh shivy"', () {
      final m = MantraMatcher('Om Namah Shivaya', threshold: 0.75);

      final analysis = m.analyze('om nmh shivy');
      expect(analysis.count, 1);
      expect(analysis.bestScore, greaterThanOrEqualTo(0.85));

      expect(m.countOccurrences('om nmh shivy om nmh shivy'), 2);
      expect(m.countOccurrences('om namo shiva'), 1);
      expect(m.countOccurrences('om nmh shiv'), 1);
      expect(m.countOccurrences('om namah shiv'), 1);

      // Still rejects incomplete phrases even at lenient 60%
      final lenient = MantraMatcher('Om Namah Shivaya', threshold: 0.60);
      expect(lenient.countOccurrences('om namah'), 0);
      expect(lenient.countOccurrences('hare krishna hare rama'), 0);
    });

    test('handles rapid merged Naam Jap with zero spaces and boundary merges', () {
      final ram = MantraMatcher('Ram', threshold: 0.75);
      expect(ram.countOccurrences('ram ram ram'), 3);
      expect(ram.countOccurrences('ramramramram'), 4);
      // Anti-false-positive: never match embedded substrings in unrelated words
      expect(ram.countOccurrences('program dramatic rambling'), 0);

      final shiv = MantraMatcher('Om Namah Shivaya', threshold: 0.75);
      expect(shiv.countOccurrences('om namah shivayom namah shivay'), 2);
      expect(
        shiv.countOccurrences('omnamahshivayomnamahshivayomnamahshivay'),
        3,
      );

      final radha = MantraMatcher('Radha Radha', threshold: 0.75);
      expect(radha.countOccurrences('radharadharadharadha'), 2);
      expect(radha.countOccurrences('radhe radhe'), 1);
    });

    test('analyzeAlternatives rescues match from secondary STT hypothesis', () {
      final m = MantraMatcher('Om Namah Shivaya', threshold: 0.75);
      final res = m.analyzeAlternatives([
        'home number seven',
        'om nmh shivy',
      ]);
      expect(res.count, 1);
      expect(res.bestScore, greaterThanOrEqualTo(0.85));
    });

    test('handles punctuation, mixed script, and emojis/digits safely', () {
      final m = MantraMatcher('Om Namah Shivaya');
      expect(
        m.countOccurrences('Om, Namah Shivaya! ... ओम नमः शिवाय।'),
        2,
      );
      expect(MantraMatcher('12345 🙏🔥').isValid, isFalse);
      expect(MantraMatcher('12345 🙏🔥').countOccurrences('om namah'), 0);
    });

    test('supports long mantras like Gayatri and strict vs lenient threshold', () {
      const gayatri = 'Om Bhur Bhuvah Svah Tat Savitur Varenyam';
      final lenient = MantraMatcher(gayatri, threshold: 0.60);
      final strict = MantraMatcher(gayatri, threshold: 0.95);

      const noisyHeard = 'om bhur bhuva swa tat savitur varenyam';
      expect(lenient.countOccurrences(noisyHeard), 1);

      const slightlyOff = 'om bhur buva swa tat savitur varenya';
      expect(lenient.countOccurrences(slightlyOff), 1);
      expect(strict.countOccurrences(slightlyOff), 0);
    });

    test('supports spoken aliases, recommendedThreshold, and Devanagari detection', () {
      final matcher = MantraMatcher(
        'Radha Radha',
        threshold: 0.80,
        aliases: const ['Radhe Radhe', 'राधे राधे'],
      );
      expect(matcher.countOccurrences('radha radha radhe radhe'), 2);
      expect(matcher.countOccurrences('राधे राधे'), 1);

      expect(MantraMatcher.containsDevanagari('ॐ नमः शिवाय'), isTrue);
      expect(MantraMatcher.containsDevanagari('Om Namah Shivaya'), isFalse);

      expect(MantraMatcher.recommendedThreshold('Ram'), 0.80);
      expect(MantraMatcher.recommendedThreshold('Om Namah Shivaya'), 0.75);
      expect(
        MantraMatcher.recommendedThreshold(
          'Hare Krishna Hare Krishna Krishna Krishna Hare Hare',
        ),
        0.68,
      );
    });

    test('performance: matches 1000-word transcript in under 150ms', () {
      final m = MantraMatcher('Om Namah Shivaya');
      final longTranscript = List.filled(333, 'om namah shivaya').join(' ');

      final sw = Stopwatch()..start();
      final count = m.countOccurrences(longTranscript);
      sw.stop();

      expect(count, 333);
      expect(sw.elapsedMilliseconds, lessThan(150));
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

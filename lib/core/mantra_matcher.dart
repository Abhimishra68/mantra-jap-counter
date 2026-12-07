import 'dart:math';
import 'dart:typed_data';

const Map<String, String> _devanagariConsonants = {
  // Velars
  'क': 'k',
  'ख': 'kh',
  'ग': 'g',
  'घ': 'gh',
  'ङ': 'n',
  // Palatals
  'च': 'ch',
  'छ': 'chh',
  'ज': 'j',
  'झ': 'jh',
  'ञ': 'n',
  // Retroflex
  'ट': 't',
  'ठ': 'th',
  'ड': 'd',
  'ढ': 'dh',
  'ण': 'n',
  // Dentals
  'त': 't',
  'थ': 'th',
  'द': 'd',
  'ध': 'dh',
  'न': 'n',
  // Labials
  'प': 'p',
  'फ': 'ph',
  'ब': 'b',
  'भ': 'bh',
  'म': 'm',
  // Others
  'य': 'y',
  'र': 'r',
  'ल': 'l',
  'व': 'v',
  'श': 'sh',
  'ष': 'sh',
  'स': 's',
  'ह': 'h',
};

const Map<String, String> _devanagariVowels = {
  'अ': 'a',
  'आ': 'aa',
  'इ': 'i',
  'ई': 'ii',
  'उ': 'u',
  'ऊ': 'uu',
  'ए': 'e',
  'ऐ': 'ai',
  'ओ': 'o',
  'औ': 'au',
  'ऋ': 'ri',
};

const Map<String, String> _devanagariMatras = {
  'ा': 'aa',
  'ि': 'i',
  'ी': 'ii',
  'ु': 'u',
  'ू': 'uu',
  'े': 'e',
  'ै': 'ai',
  'ो': 'o',
  'ौ': 'au',
  'ृ': 'ri',
};

const Map<String, String> _devanagariSigns = {
  'ं': 'm',
  'ः': 'h',
  'ँ': 'n',
  '।': ' ',
  '॥': ' ',
};

final RegExp _devanagariRange = RegExp(r'[\u0900-\u097F]');
final RegExp _nonAlpha = RegExp(r'[^a-z]+');
final RegExp _repeatedChar = RegExp(r'(.)\1+');

/// Transliterates Devanagari text into rough Latin phonetics so Hindi/Sanskrit
/// STT transcripts match Latin-typed mantras.
String transliterateDevanagari(String input) {
  if (!_devanagariRange.hasMatch(input)) {
    return input;
  }

  final chars = input.runes.map(String.fromCharCode).toList(growable: false);
  final out = StringBuffer();
  var i = 0;

  while (i < chars.length) {
    final ch = chars[i];
    if (ch == 'ॐ') {
      out.write('om');
      i++;
      continue;
    }

    final consonant = _devanagariConsonants[ch];
    if (consonant != null) {
      out.write(consonant);
      i++;

      // Skip optional nukta
      if (i < chars.length && chars[i] == '़') {
        i++;
      }

      if (i < chars.length) {
        final next = chars[i];
        final matra = _devanagariMatras[next];
        if (matra != null) {
          out.write(matra);
          i++;
        } else if (next == '्') {
          // Virama suppresses the inherent 'a'
          i++;
        } else {
          out.write('a');
        }
      } else {
        out.write('a');
      }
      continue;
    }

    final vowel = _devanagariVowels[ch];
    if (vowel != null) {
      out.write(vowel);
      i++;
      continue;
    }

    final sign = _devanagariSigns[ch];
    if (sign != null) {
      out.write(sign);
      i++;
      continue;
    }

    out.write(ch);
    i++;
  }

  return out.toString();
}

/// Normalises a lowercase alphabetic word to a phonetic key that absorbs
/// common Sanskrit/Hindi STT spelling variations.
String phoneticKey(String w) {
  var s = w;
  s = s.replaceAll('aum', 'om');
  s = s.replaceAll('ksh', 'ks');
  s = s.replaceAll('sh', 's');
  s = s.replaceAll('ph', 'f');
  s = s.replaceAll('w', 'v');
  s = s.replaceAll('z', 'j');
  s = s.replaceAll('q', 'k');
  s = s.replaceAll('ck', 'k');
  s = s.replaceAll('ee', 'i');
  s = s.replaceAll('oo', 'u');
  s = s.replaceAll('h', '');
  s = s.replaceAllMapped(_repeatedChar, (m) => m[1]!);
  if (s.length > 2 && s.endsWith('a')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/// Extracts phonetic word keys from Latin or Devanagari text.
List<String> phoneticWords(String text) {
  final normalised = transliterateDevanagari(text.toLowerCase());
  final parts = normalised.split(_nonAlpha);
  final result = <String>[];
  for (final part in parts) {
    if (part.isEmpty) continue;
    final key = phoneticKey(part);
    if (key.isNotEmpty) {
      result.add(key);
    }
  }
  return result;
}

/// Computes normalised Levenshtein similarity in `[0.0, 1.0]`.
double similarity(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0.0;
  if (a == b) return 1.0;

  var prev = List<int>.generate(b.length + 1, (j) => j);
  var curr = List<int>.filled(b.length + 1, 0);

  for (var i = 1; i <= a.length; i++) {
    curr[0] = i;
    final ca = a.codeUnitAt(i - 1);
    for (var j = 1; j <= b.length; j++) {
      final cost = ca == b.codeUnitAt(j - 1) ? 0 : 1;
      final del = prev[j] + 1;
      final ins = curr[j - 1] + 1;
      final sub = prev[j - 1] + cost;
      curr[j] = min(del, min(ins, sub));
    }
    final tmp = prev;
    prev = curr;
    curr = tmp;
  }

  final dist = prev[b.length];
  return 1.0 - dist / max(a.length, b.length);
}

bool _isVowelCode(int c) =>
    c == 97 || c == 101 || c == 105 || c == 111 || c == 117; // a e i o u

double _charWeight(int c) {
  if (_isVowelCode(c)) return 0.35;
  if (c == 121) return 0.60; // 'y' semi-vowel
  return 1.0;
}

double _subCost(int a, int b) {
  if (a == b) return 0.0;
  final va = _isVowelCode(a);
  final vb = _isVowelCode(b);
  if (va && vb) return 0.30;
  // Semi-vowel y <-> i/e
  if ((a == 121 && (b == 105 || b == 101)) ||
      (b == 121 && (a == 105 || a == 101))) {
    return 0.30;
  }
  // Closely related Indic/STT consonant confusions
  final lo = a < b ? a : b;
  final hi = a < b ? b : a;
  // b/p (98/112), b/v (98/118), c/s (99/115), d/t (100/116),
  // g/j (103/106), g/k (103/107), l/r (108/114), m/n (109/110)
  if ((lo == 98 && (hi == 112 || hi == 118)) ||
      (lo == 99 && hi == 115) ||
      (lo == 100 && hi == 116) ||
      (lo == 103 && (hi == 106 || hi == 107)) ||
      (lo == 108 && hi == 114) ||
      (lo == 109 && hi == 110)) {
    return 0.55;
  }
  return 1.0;
}

/// Computes Indic-aware weighted phonetic similarity in `[0.0, 1.0]`.
///
/// Vowel drops/substitutions (e.g. `om nmh shivy` vs `om namah shivaya`,
/// `radhe` vs `radha`, `namo` vs `namah`) incur low cost (`0.30–0.35`), while
/// missing or mismatched consonants pay full cost (`1.0`) so partial or
/// unrelated chants are still firmly rejected.
double weightedPhoneticSimilarity(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0.0;
  if (a == b) return 1.0;

  final n = a.length;
  final m = b.length;
  var prev = Float64List(m + 1);
  var curr = Float64List(m + 1);

  var weightB = 0.0;
  for (var j = 1; j <= m; j++) {
    final wb = _charWeight(b.codeUnitAt(j - 1));
    weightB += wb;
    prev[j] = weightB;
  }

  var weightA = 0.0;
  for (var i = 1; i <= n; i++) {
    final ca = a.codeUnitAt(i - 1);
    final wa = _charWeight(ca);
    weightA += wa;
    curr[0] = weightA;

    for (var j = 1; j <= m; j++) {
      final cb = b.codeUnitAt(j - 1);
      final wb = _charWeight(cb);
      final del = prev[j] + wa;
      final ins = curr[j - 1] + wb;
      final sub = prev[j - 1] + _subCost(ca, cb);
      var best = del < ins ? del : ins;
      if (sub < best) best = sub;
      curr[j] = best;
    }

    final tmp = prev;
    prev = curr;
    curr = tmp;
  }

  final maxWeight = weightA > weightB ? weightA : weightB;
  if (maxWeight <= 0.0) return 0.0;
  return (1.0 - (prev[m] / maxWeight)).clamp(0.0, 1.0);
}

class MatchAnalysis {
  const MatchAnalysis({
    required this.count,
    required this.bestScore,
    required this.matchedText,
    this.unmatchedTail = '',
  });

  final int count;
  final double bestScore;
  final String matchedText;
  final String unmatchedTail;
}

/// Counts full mantra occurrences in a speech recognition transcript using a
/// boundary-aware weighted phonetic stream matcher across the primary mantra
/// and optional aliases. Handles vowel-dropped STT variants (`om nmh shivy`)
/// as well as rapid merged chants (`ramramram`, `shivayom namah shivay`).
class MantraMatcher {
  MantraMatcher(
    String mantra, {
    this.threshold = 0.75,
    List<String> aliases = const [],
  }) : targetWords = phoneticWords(mantra),
       targetKey = phoneticWords(mantra).join(),
       _targets = _buildTargets(mantra, aliases);

  final double threshold;
  final List<String> targetWords;
  final String targetKey;
  final List<({List<String> words, String key})> _targets;

  static bool containsDevanagari(String text) =>
      _devanagariRange.hasMatch(text);

  static const Set<String> _indicMantraStems = {
    'om',
    'aum',
    'namah',
    'namo',
    'shiv',
    'shiva',
    'shivay',
    'shivaya',
    'radha',
    'radhe',
    'ram',
    'rama',
    'shri',
    'sri',
    'jai',
    'krishna',
    'krishn',
    'hare',
    'ganapataye',
    'ganesh',
    'ganesha',
    'gam',
    'gayatri',
    'bhur',
    'bhuvah',
    'tryambakam',
    'waheguru',
    'satnam',
    'vasudevaya',
    'bhagavate',
    'narayan',
    'narayana',
    'govind',
    'govinda',
    'hari',
    'hanuman',
    'durga',
    'devi',
    'kali',
    'mata',
    'guru',
    'swaha',
    'svaha',
    'soham',
    'mahadev',
    'shambhu',
    'mani',
    'padme',
    'hum',
    'vitthal',
    'vitthala',
    'sai',
    'baba',
  };

  /// Returns true when the mantra uses Devanagari or common Sanskrit/Hindi/
  /// Indic devotional vocabulary where Chrome's `hi-IN` model vastly
  /// outperforms `en-IN`.
  static bool isLikelyIndicMantra(String text) {
    if (containsDevanagari(text)) return true;
    final lowerWords = text.toLowerCase().split(_nonAlpha);
    for (final w in lowerWords) {
      if (_indicMantraStems.contains(w)) return true;
    }
    return false;
  }

  static double recommendedThreshold(String mantra) {
    final wordCount = phoneticWords(mantra).length;
    if (wordCount <= 2) return 0.80;
    if (wordCount <= 5) return 0.75;
    return 0.68;
  }

  static List<({List<String> words, String key})> _buildTargets(
    String primary,
    List<String> aliases,
  ) {
    final specs = <({List<String> words, String key})>[];
    final seenKeys = <String>{};

    void addCandidate(String raw) {
      final words = phoneticWords(raw);
      final key = words.join();
      if (key.isNotEmpty && seenKeys.add(key)) {
        specs.add((words: words, key: key));
      }
    }

    addCandidate(primary);
    for (final alias in aliases) {
      addCandidate(alias);
    }
    return List.unmodifiable(specs);
  }

  bool get isValid => _targets.isNotEmpty;

  int countOccurrences(String heard) => analyze(heard).count;

  /// Evaluates multiple STT alternatives for the same utterance and returns
  /// the strongest match result (highest count, breaking ties by best score).
  MatchAnalysis analyzeAlternatives(List<String> alternatives) {
    MatchAnalysis best = const MatchAnalysis(
      count: 0,
      bestScore: 0.0,
      matchedText: '',
    );
    for (final alt in alternatives) {
      if (alt.trim().isEmpty) continue;
      final res = analyze(alt);
      if (res.count > best.count ||
          (res.count == best.count && res.bestScore > best.bestScore)) {
        best = res;
      }
    }
    return best;
  }

  MatchAnalysis analyze(String heard) {
    if (!isValid) {
      return MatchAnalysis(count: 0, bestScore: 0.0, matchedText: heard);
    }
    final words = phoneticWords(heard);
    if (words.isEmpty) {
      return MatchAnalysis(count: 0, bestScore: 0.0, matchedText: heard);
    }

    // Build concatenated phonetic stream + word boundary offsets.
    final startsList = <int>[];
    final endsList = <int>[];
    final streamBuf = StringBuffer();
    var cursor = 0;
    for (final w in words) {
      startsList.add(cursor);
      streamBuf.write(w);
      cursor += w.length;
      endsList.add(cursor);
    }
    final stream = streamBuf.toString();
    final totalLen = stream.length;

    final isWordStart = Uint8List(totalLen + 1);
    final isWordEnd = Uint8List(totalLen + 1);
    for (final s in startsList) {
      isWordStart[s] = 1;
    }
    for (final e in endsList) {
      isWordEnd[e] = 1;
    }

    var count = 0;
    var bestOverallScore = 0.0;
    var pos = 0;
    var lastMatchEnd = -1;
    var lastConsumedEnd = 0;

    while (pos < totalLen) {
      // Only start a match at a word boundary or immediately chained after a
      // previous match so embedded substrings like "ram" inside "program" fail.
      if (isWordStart[pos] == 0 && pos != lastMatchEnd) {
        pos = _nextWordStartAfter(pos, startsList, totalLen);
        continue;
      }

      var bestSim = -1.0;
      var bestEnd = -1;

      // 1. Evaluate word-aligned end positions around each target length.
      for (final target in _targets) {
        final targetLen = target.key.length;
        final minSpan = max(1, (targetLen * 0.55).floor());
        final maxSpan = max(targetLen + 3, (targetLen * 1.45).ceil());

        // Binary-search into endsList so 1000-word transcripts stay O(N).
        final startIdx = _lowerBound(endsList, pos + minSpan);
        for (var k = startIdx; k < endsList.length; k++) {
          final end = endsList[k];
          final span = end - pos;
          if (span > maxSpan) break;
          final cand = stream.substring(pos, end);
          final sim = weightedPhoneticSimilarity(cand, target.key);
          if (sim > bestOverallScore) bestOverallScore = sim;
          if (sim > bestSim) {
            bestSim = sim;
            bestEnd = end;
          }
        }
      }

      // 2. Check mid-word splits for rapid merged speech (`ramramram`,
      // `om namah shivayom namah shivay`) when word-aligned span is not a
      // near-exact match and a merged token crosses the expected target end.
      if (bestSim < 0.96) {
        final midThreshold = max(threshold, 0.78);
        for (final target in _targets) {
          final targetLen = target.key.length;
          final minSpan = max(1, (targetLen * 0.72).floor());
          final maxSpan = min(totalLen - pos, (targetLen * 1.25).ceil());
          if (maxSpan < minSpan) continue;

          final expectedEnd = pos + targetLen;
          final crossesMergedToken =
              expectedEnd < totalLen && isWordEnd[expectedEnd] == 0;
          if (!crossesMergedToken && bestSim >= threshold) continue;

          for (var span = minSpan; span <= maxSpan; span++) {
            final end = pos + span;
            if (end >= totalLen || isWordEnd[end] == 1) continue;
            final cand = stream.substring(pos, end);
            final sim = weightedPhoneticSimilarity(cand, target.key);
            if (sim < midThreshold) continue;
            if (sim > bestSim &&
                _hasValidContinuation(
                  stream,
                  end,
                  totalLen,
                  isWordEnd,
                  midThreshold,
                )) {
              bestSim = sim;
              bestEnd = end;
              if (sim > bestOverallScore) bestOverallScore = sim;
            }
          }
        }
      }

      if (bestSim >= threshold && bestEnd > pos) {
        count++;
        lastMatchEnd = bestEnd;
        lastConsumedEnd = bestEnd;
        pos = bestEnd;
      } else {
        pos = _nextWordStartAfter(pos, startsList, totalLen);
      }
    }

    // Collect trailing unmatched words (capped to targetWords.length - 1) so
    // continuous speech streams can bridge chants split across Chrome segments.
    final tailWords = <String>[];
    final maxTailWords = max(1, targetWords.length);
    for (var idx = 0; idx < words.length; idx++) {
      if (startsList[idx] >= lastConsumedEnd) {
        tailWords.add(words[idx]);
      }
    }
    final cappedTail = tailWords.length > maxTailWords
        ? tailWords.sublist(tailWords.length - maxTailWords)
        : tailWords;

    return MatchAnalysis(
      count: count,
      bestScore: bestOverallScore,
      matchedText: heard,
      unmatchedTail: cappedTail.join(' '),
    );
  }

  bool _hasValidContinuation(
    String stream,
    int start,
    int totalLen,
    Uint8List isWordEnd,
    double minSim,
  ) {
    for (final target in _targets) {
      final targetLen = target.key.length;
      final minSpan = max(1, (targetLen * 0.72).floor());
      final maxSpan = min(totalLen - start, (targetLen * 1.25).ceil());
      for (var span = minSpan; span <= maxSpan; span++) {
        final end = start + span;
        final cand = stream.substring(start, end);
        final sim = weightedPhoneticSimilarity(cand, target.key);
        if (sim >= minSim) {
          if (end == totalLen || isWordEnd[end] == 1) {
            return true;
          }
          // Allow one further chained repetition (e.g. ram|ram|ram).
          if (end + minSpan <= totalLen) {
            final nextEnd = min(totalLen, end + targetLen);
            final nextSim = weightedPhoneticSimilarity(
              stream.substring(end, nextEnd),
              target.key,
            );
            if (nextSim >= minSim) return true;
          }
        }
      }
    }
    return false;
  }

  int _lowerBound(List<int> sorted, int target) {
    var lo = 0;
    var hi = sorted.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (sorted[mid] < target) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  int _nextWordStartAfter(int pos, List<int> starts, int totalLen) {
    final idx = _lowerBound(starts, pos + 1);
    return idx < starts.length ? starts[idx] : totalLen;
  }
}

/// Tracks monotonic mantra increments within a single STT listen session so
/// growing partial results and repeated final results never double-count.
class MantraCountTracker {
  MantraCountTracker(this.matcher);

  MantraMatcher matcher;
  int _sessionCounted = 0;

  void resetSession() {
    _sessionCounted = 0;
  }

  int onResult(String text) {
    final c = matcher.countOccurrences(text);
    if (c <= _sessionCounted) return 0;
    final delta = c - _sessionCounted;
    _sessionCounted = c;
    return delta;
  }

  MatchAnalysis onAlternatives(List<String> alternatives, void Function(int delta) onDelta) {
    final analysis = matcher.analyzeAlternatives(alternatives);
    if (analysis.count > _sessionCounted) {
      final delta = analysis.count - _sessionCounted;
      _sessionCounted = analysis.count;
      onDelta(delta);
    }
    return analysis;
  }
}

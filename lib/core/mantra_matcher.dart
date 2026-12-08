import 'dart:math';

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

/// Counts full mantra occurrences in a speech recognition transcript using a
/// greedy phonetic sliding window.
class MantraMatcher {
  MantraMatcher(String mantra, {this.threshold = 0.75})
    : targetWords = phoneticWords(mantra),
      targetKey = phoneticWords(mantra).join();

  final double threshold;
  final List<String> targetWords;
  final String targetKey;

  bool get isValid => targetKey.isNotEmpty;

  int countOccurrences(String heard) {
    if (!isValid) return 0;
    final words = phoneticWords(heard);
    if (words.isEmpty) return 0;

    final n = targetWords.length;
    final minLen = max(1, n - 2);
    final maxLen = n + 2;

    var count = 0;
    var i = 0;

    while (i < words.length) {
      var bestSim = -1.0;
      var bestLen = 1;

      for (var len = minLen; len <= maxLen && i + len <= words.length; len++) {
        final cand = words.sublist(i, i + len).join();
        final sim = similarity(cand, targetKey);
        if (sim > bestSim) {
          bestSim = sim;
          bestLen = len;
        }
      }

      if (bestSim >= threshold) {
        count++;
        i += bestLen;
      } else {
        i++;
      }
    }

    return count;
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
}

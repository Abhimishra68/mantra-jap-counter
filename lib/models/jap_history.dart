import 'dart:math';

class MonthlySummary {
  const MonthlySummary({
    required this.year,
    required this.month,
    required this.totalJaps,
    required this.totalMalas,
    required this.activeDays,
    required this.bestDayCount,
    required this.dailyAverage,
    this.growthPercent,
  });

  final int year;
  final int month;
  final int totalJaps;
  final int totalMalas;
  final int activeDays;
  final int bestDayCount;
  final double dailyAverage;
  final double? growthPercent;

  String get monthKey => JapHistory.monthKey(year, month);
}

class MantraMonthBreakdown {
  const MantraMonthBreakdown({
    required this.mantraId,
    required this.name,
    required this.count,
    required this.malas,
    required this.share,
  });

  final String mantraId;
  final String name;
  final int count;
  final int malas;
  final double share;
}

class JapHistory {
  JapHistory({
    Map<String, Map<String, int>>? dailyCounts,
    Map<String, Map<String, int>>? dailyMalas,
    Map<String, String>? mantraNames,
  }) : dailyCounts = _freezeNestedMap(dailyCounts ?? const {}),
       dailyMalas = _freezeNestedMap(dailyMalas ?? const {}),
       mantraNames = Map.unmodifiable(Map<String, String>.from(mantraNames ?? const {}));

  factory JapHistory.empty() => JapHistory();

  final Map<String, Map<String, int>> dailyCounts;
  final Map<String, Map<String, int>> dailyMalas;
  final Map<String, String> mantraNames;

  static Map<String, Map<String, int>> _freezeNestedMap(
    Map<String, Map<String, int>> source,
  ) {
    final result = <String, Map<String, int>>{};
    for (final entry in source.entries) {
      if (entry.value.isNotEmpty) {
        result[entry.key] = Map.unmodifiable(Map<String, int>.from(entry.value));
      }
    }
    return Map.unmodifiable(result);
  }

  static String dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String monthKey(int year, int month) {
    final y = year.toString().padLeft(4, '0');
    final m = month.toString().padLeft(2, '0');
    return '$y-$m';
  }

  static DateTime? tryParseDateKey(String key) {
    final parts = key.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final dt = DateTime(y, m, d);
    if (dt.year != y || dt.month != m || dt.day != d) return null;
    return dt;
  }

  static int daysInMonth(int year, int month) {
    return DateTime(year, month + 1, 0).day;
  }

  JapHistory recordJap({
    required String mantraId,
    required String mantraText,
    required int delta,
    DateTime? at,
  }) {
    final dt = at ?? DateTime.now();
    final key = dateKey(dt);
    final nextCounts = <String, Map<String, int>>{
      for (final e in dailyCounts.entries) e.key: Map<String, int>.from(e.value),
    };
    final dayMap = nextCounts.putIfAbsent(key, () => <String, int>{});
    final updated = max(0, (dayMap[mantraId] ?? 0) + delta);
    if (updated == 0) {
      dayMap.remove(mantraId);
      if (dayMap.isEmpty) {
        nextCounts.remove(key);
      }
    } else {
      dayMap[mantraId] = updated;
    }

    final nextNames = Map<String, String>.from(mantraNames);
    if (mantraText.trim().isNotEmpty) {
      nextNames[mantraId] = mantraText.trim();
    }

    return JapHistory(
      dailyCounts: nextCounts,
      dailyMalas: dailyMalas,
      mantraNames: nextNames,
    );
  }

  JapHistory recordMala({
    required String mantraId,
    required String mantraText,
    int delta = 1,
    DateTime? at,
  }) {
    final dt = at ?? DateTime.now();
    final key = dateKey(dt);
    final nextMalas = <String, Map<String, int>>{
      for (final e in dailyMalas.entries) e.key: Map<String, int>.from(e.value),
    };
    final dayMap = nextMalas.putIfAbsent(key, () => <String, int>{});
    final updated = max(0, (dayMap[mantraId] ?? 0) + delta);
    if (updated == 0) {
      dayMap.remove(mantraId);
      if (dayMap.isEmpty) {
        nextMalas.remove(key);
      }
    } else {
      dayMap[mantraId] = updated;
    }

    final nextNames = Map<String, String>.from(mantraNames);
    if (mantraText.trim().isNotEmpty) {
      nextNames[mantraId] = mantraText.trim();
    }

    return JapHistory(
      dailyCounts: dailyCounts,
      dailyMalas: nextMalas,
      mantraNames: nextNames,
    );
  }

  int totalForDate(DateTime dt) {
    final dayMap = dailyCounts[dateKey(dt)];
    if (dayMap == null) return 0;
    var sum = 0;
    for (final v in dayMap.values) {
      sum += v;
    }
    return sum;
  }

  int malasForDate(DateTime dt) {
    final dayMap = dailyMalas[dateKey(dt)];
    if (dayMap == null) return 0;
    var sum = 0;
    for (final v in dayMap.values) {
      sum += v;
    }
    return sum;
  }

  int totalForMonth(int year, int month) {
    final prefix = '${monthKey(year, month)}-';
    var sum = 0;
    for (final entry in dailyCounts.entries) {
      if (entry.key.startsWith(prefix)) {
        for (final v in entry.value.values) {
          sum += v;
        }
      }
    }
    return sum;
  }

  int malasForMonth(int year, int month) {
    final prefix = '${monthKey(year, month)}-';
    var sum = 0;
    for (final entry in dailyMalas.entries) {
      if (entry.key.startsWith(prefix)) {
        for (final v in entry.value.values) {
          sum += v;
        }
      }
    }
    return sum;
  }

  int activeDaysInMonth(int year, int month) {
    final prefix = '${monthKey(year, month)}-';
    var count = 0;
    for (final entry in dailyCounts.entries) {
      if (entry.key.startsWith(prefix)) {
        final dayTotal = entry.value.values.fold<int>(0, (a, b) => a + b);
        if (dayTotal > 0) count++;
      }
    }
    return count;
  }

  int totalForYear(int year) {
    final prefix = '${year.toString().padLeft(4, '0')}-';
    var sum = 0;
    for (final entry in dailyCounts.entries) {
      if (entry.key.startsWith(prefix)) {
        for (final v in entry.value.values) {
          sum += v;
        }
      }
    }
    return sum;
  }

  int get allTimeTotal {
    var sum = 0;
    for (final dayMap in dailyCounts.values) {
      for (final v in dayMap.values) {
        sum += v;
      }
    }
    return sum;
  }

  int get allTimeMalas {
    var sum = 0;
    for (final dayMap in dailyMalas.values) {
      for (final v in dayMap.values) {
        sum += v;
      }
    }
    return sum;
  }

  Map<int, int> monthlyTotalsForYear(int year) {
    final result = <int, int>{for (var m = 1; m <= 12; m++) m: 0};
    final prefix = '${year.toString().padLeft(4, '0')}-';
    for (final entry in dailyCounts.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final parts = entry.key.split('-');
      if (parts.length != 3) continue;
      final m = int.tryParse(parts[1]);
      if (m == null || m < 1 || m > 12) continue;
      var daySum = 0;
      for (final v in entry.value.values) {
        daySum += v;
      }
      result[m] = (result[m] ?? 0) + daySum;
    }
    return result;
  }

  Map<int, int> dailyTotalsForMonth(int year, int month) {
    final totalDays = daysInMonth(year, month);
    final result = <int, int>{for (var d = 1; d <= totalDays; d++) d: 0};
    final prefix = '${monthKey(year, month)}-';
    for (final entry in dailyCounts.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final parts = entry.key.split('-');
      if (parts.length != 3) continue;
      final d = int.tryParse(parts[2]);
      if (d == null || d < 1 || d > totalDays) continue;
      var daySum = 0;
      for (final v in entry.value.values) {
        daySum += v;
      }
      result[d] = (result[d] ?? 0) + daySum;
    }
    return result;
  }

  List<MantraMonthBreakdown> mantraBreakdownForMonth(
    int year,
    int month, {
    Map<String, String>? currentNames,
  }) {
    final prefix = '${monthKey(year, month)}-';
    final countByMantra = <String, int>{};
    final malasByMantra = <String, int>{};

    for (final entry in dailyCounts.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      for (final m in entry.value.entries) {
        countByMantra[m.key] = (countByMantra[m.key] ?? 0) + m.value;
      }
    }

    for (final entry in dailyMalas.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      for (final m in entry.value.entries) {
        malasByMantra[m.key] = (malasByMantra[m.key] ?? 0) + m.value;
      }
    }

    final ids = <String>{...countByMantra.keys, ...malasByMantra.keys};
    final grandTotal = countByMantra.values.fold<int>(0, (a, b) => a + b);

    final list = <MantraMonthBreakdown>[];
    for (final id in ids) {
      final count = countByMantra[id] ?? 0;
      final malas = malasByMantra[id] ?? 0;
      if (count <= 0 && malas <= 0) continue;
      final name = currentNames?[id] ?? mantraNames[id] ?? 'Deleted Mantra';
      final share = grandTotal > 0 ? count / grandTotal : 0.0;
      list.add(
        MantraMonthBreakdown(
          mantraId: id,
          name: name,
          count: count,
          malas: malas,
          share: share,
        ),
      );
    }

    list.sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      if (byCount != 0) return byCount;
      return b.malas.compareTo(a.malas);
    });
    return list;
  }

  List<MonthlySummary> allMonthlySummaries() {
    final totalJapsByMonth = <String, int>{};
    final totalMalasByMonth = <String, int>{};
    final activeDaysByMonth = <String, int>{};
    final bestDayByMonth = <String, int>{};

    for (final entry in dailyCounts.entries) {
      if (entry.key.length < 7) continue;
      final mk = entry.key.substring(0, 7);
      var daySum = 0;
      for (final v in entry.value.values) {
        daySum += v;
      }
      if (daySum <= 0) continue;
      totalJapsByMonth[mk] = (totalJapsByMonth[mk] ?? 0) + daySum;
      activeDaysByMonth[mk] = (activeDaysByMonth[mk] ?? 0) + 1;
      final prevBest = bestDayByMonth[mk] ?? 0;
      if (daySum > prevBest) {
        bestDayByMonth[mk] = daySum;
      }
    }

    for (final entry in dailyMalas.entries) {
      if (entry.key.length < 7) continue;
      final mk = entry.key.substring(0, 7);
      var dayMalas = 0;
      for (final v in entry.value.values) {
        dayMalas += v;
      }
      if (dayMalas > 0) {
        totalMalasByMonth[mk] = (totalMalasByMonth[mk] ?? 0) + dayMalas;
      }
    }

    final monthKeys = <String>{
      ...totalJapsByMonth.keys,
      ...totalMalasByMonth.keys,
    };

    final parsedMonths = <(int, int, String)>[];
    for (final mk in monthKeys) {
      final parts = mk.split('-');
      if (parts.length != 2) continue;
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (y == null || m == null || m < 1 || m > 12) continue;
      parsedMonths.add((y, m, mk));
    }

    // Sort ascending first so growthPercent compares cleanly with previous month.
    parsedMonths.sort((a, b) {
      final yCmp = a.$1.compareTo(b.$1);
      return yCmp != 0 ? yCmp : a.$2.compareTo(b.$2);
    });

    final summaries = <MonthlySummary>[];
    for (final (y, m, mk) in parsedMonths) {
      final totalJaps = totalJapsByMonth[mk] ?? 0;
      final totalMalas = totalMalasByMonth[mk] ?? 0;
      if (totalJaps <= 0 && totalMalas <= 0) continue;

      final activeDays = activeDaysByMonth[mk] ?? 0;
      final bestDay = bestDayByMonth[mk] ?? 0;
      final avg = activeDays > 0 ? totalJaps / activeDays : 0.0;

      final prevYear = m == 1 ? y - 1 : y;
      final prevMonth = m == 1 ? 12 : m - 1;
      final prevTotal = totalJapsByMonth[monthKey(prevYear, prevMonth)] ?? 0;
      double? growth;
      if (prevTotal > 0) {
        growth = ((totalJaps - prevTotal) / prevTotal) * 100.0;
      }

      summaries.add(
        MonthlySummary(
          year: y,
          month: m,
          totalJaps: totalJaps,
          totalMalas: totalMalas,
          activeDays: activeDays,
          bestDayCount: bestDay,
          dailyAverage: avg,
          growthPercent: growth,
        ),
      );
    }

    return summaries.reversed.toList();
  }

  int currentStreak({DateTime? today}) {
    final ref = today ?? DateTime.now();
    var cursor = DateTime(ref.year, ref.month, ref.day);
    if (totalForDate(cursor) == 0) {
      cursor = cursor.subtract(const Duration(days: 1));
      if (totalForDate(cursor) == 0) {
        return 0;
      }
    }

    var streak = 0;
    while (totalForDate(cursor) > 0) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  int longestStreak() {
    final activeDates = <DateTime>[];
    for (final entry in dailyCounts.entries) {
      final total = entry.value.values.fold<int>(0, (a, b) => a + b);
      if (total <= 0) continue;
      final dt = tryParseDateKey(entry.key);
      if (dt != null) activeDates.add(dt);
    }
    if (activeDates.isEmpty) return 0;

    activeDates.sort();
    var best = 1;
    var current = 1;
    for (var i = 1; i < activeDates.length; i++) {
      final diff = activeDates[i].difference(activeDates[i - 1]).inDays;
      if (diff == 1) {
        current++;
        if (current > best) best = current;
      } else if (diff > 1) {
        current = 1;
      }
    }
    return best;
  }

  List<int> availableYears({DateTime? now}) {
    final currentYear = (now ?? DateTime.now()).year;
    final years = <int>{currentYear};
    for (final key in dailyCounts.keys) {
      if (key.length >= 4) {
        final y = int.tryParse(key.substring(0, 4));
        if (y != null && y >= 1900 && y <= 2999) {
          years.add(y);
        }
      }
    }
    for (final key in dailyMalas.keys) {
      if (key.length >= 4) {
        final y = int.tryParse(key.substring(0, 4));
        if (y != null && y >= 1900 && y <= 2999) {
          years.add(y);
        }
      }
    }
    final list = years.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  Map<String, dynamic> toJson() {
    return {
      'dailyCounts': dailyCounts,
      'dailyMalas': dailyMalas,
      'mantraNames': mantraNames,
    };
  }

  factory JapHistory.fromJson(Map<String, dynamic> json) {
    Map<String, Map<String, int>> parseNested(dynamic raw) {
      final result = <String, Map<String, int>>{};
      if (raw is! Map) return result;
      for (final dayEntry in raw.entries) {
        final dateStr = dayEntry.key?.toString();
        if (dateStr == null || tryParseDateKey(dateStr) == null) continue;
        final inner = dayEntry.value;
        if (inner is! Map) continue;
        final dayMap = <String, int>{};
        for (final mEntry in inner.entries) {
          final id = mEntry.key?.toString();
          final val = mEntry.value;
          if (id == null || id.isEmpty || val is! num) continue;
          final intVal = val.toInt();
          if (intVal > 0) {
            dayMap[id] = intVal;
          }
        }
        if (dayMap.isNotEmpty) {
          result[dateStr] = dayMap;
        }
      }
      return result;
    }

    final names = <String, String>{};
    final rawNames = json['mantraNames'];
    if (rawNames is Map) {
      for (final entry in rawNames.entries) {
        final k = entry.key?.toString();
        final v = entry.value?.toString();
        if (k != null && k.isNotEmpty && v != null && v.trim().isNotEmpty) {
          names[k] = v.trim();
        }
      }
    }

    return JapHistory(
      dailyCounts: parseNested(json['dailyCounts']),
      dailyMalas: parseNested(json['dailyMalas']),
      mantraNames: names,
    );
  }
}

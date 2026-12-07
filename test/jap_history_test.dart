import 'package:flutter_test/flutter_test.dart';
import 'package:mantra_jap_counter/models/app_settings.dart';
import 'package:mantra_jap_counter/models/jap_history.dart';
import 'package:mantra_jap_counter/models/mantra.dart';
import 'package:mantra_jap_counter/services/mantra_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('JapHistory aggregations & edge cases', () {
    test('tracks month-wise totals across leap year and year rollover', () {
      var h = JapHistory.empty();
      h = h.recordJap(
        mantraId: 'm1',
        mantraText: 'Om Namah Shivaya',
        delta: 108,
        at: DateTime(2024, 2, 29),
      );
      h = h.recordMala(
        mantraId: 'm1',
        mantraText: 'Om Namah Shivaya',
        delta: 1,
        at: DateTime(2024, 2, 29),
      );
      h = h.recordJap(
        mantraId: 'm1',
        mantraText: 'Om Namah Shivaya',
        delta: 54,
        at: DateTime(2025, 12, 31),
      );
      h = h.recordJap(
        mantraId: 'm2',
        mantraText: 'Radha Radha',
        delta: 216,
        at: DateTime(2026, 1, 1),
      );

      expect(h.totalForMonth(2024, 2), 108);
      expect(h.malasForMonth(2024, 2), 1);
      expect(h.totalForMonth(2025, 12), 54);
      expect(h.totalForMonth(2026, 1), 216);
      expect(h.totalForYear(2024), 108);
      expect(h.totalForYear(2025), 54);
      expect(h.totalForYear(2026), 216);
      expect(h.allTimeTotal, 378);
      expect(h.allTimeMalas, 1);

      final janDaily = h.dailyTotalsForMonth(2026, 1);
      expect(janDaily.length, 31);
      expect(janDaily[1], 216);
      expect(janDaily[2], 0);

      final feb2024Daily = h.dailyTotalsForMonth(2024, 2);
      expect(feb2024Daily.length, 29);
      expect(feb2024Daily[29], 108);
    });

    test('undo clamps at zero and retains historical deleted mantra names', () {
      var h = JapHistory.empty();
      final day = DateTime(2026, 5, 10);
      h = h.recordJap(
        mantraId: 'deleted_m',
        mantraText: 'Ram Ram',
        delta: 5,
        at: day,
      );
      h = h.recordJap(
        mantraId: 'deleted_m',
        mantraText: 'Ram Ram',
        delta: -10,
        at: day,
      );
      expect(h.totalForDate(day), 0);

      h = h.recordJap(
        mantraId: 'deleted_m',
        mantraText: 'Ram Ram',
        delta: 108,
        at: day,
      );
      final breakdown = h.mantraBreakdownForMonth(2026, 5);
      expect(breakdown.length, 1);
      expect(breakdown.first.name, 'Ram Ram');
      expect(breakdown.first.count, 108);
      expect(breakdown.first.share, closeTo(1.0, 0.0001));
    });

    test('computes current and longest streaks accurately', () {
      var h = JapHistory.empty();
      // 3-day streak ending yesterday (relative to 2026-03-02)
      h = h.recordJap(
        mantraId: 'm1',
        mantraText: 'Om',
        delta: 10,
        at: DateTime(2026, 2, 27),
      );
      h = h.recordJap(
        mantraId: 'm1',
        mantraText: 'Om',
        delta: 10,
        at: DateTime(2026, 2, 28),
      );
      h = h.recordJap(
        mantraId: 'm1',
        mantraText: 'Om',
        delta: 10,
        at: DateTime(2026, 3, 1),
      );

      expect(h.currentStreak(today: DateTime(2026, 3, 2)), 3);
      // Broken if today is 2026-03-03 and neither Mar 2 nor Mar 3 has japs
      expect(h.currentStreak(today: DateTime(2026, 3, 3)), 0);
      expect(h.longestStreak(), 3);
    });

    test('monthlySummaries computes MoM growth across months', () {
      var h = JapHistory.empty();
      h = h.recordJap(
        mantraId: 'm1',
        mantraText: 'Om',
        delta: 100,
        at: DateTime(2026, 1, 15),
      );
      h = h.recordJap(
        mantraId: 'm1',
        mantraText: 'Om',
        delta: 150,
        at: DateTime(2026, 2, 15),
      );

      final summaries = h.allMonthlySummaries();
      expect(summaries.length, 2);
      expect(summaries.first.month, 2);
      expect(summaries.first.growthPercent, closeTo(50.0, 0.01));
      expect(summaries.last.month, 1);
      expect(summaries.last.growthPercent, isNull);
    });

    test('performance: aggregates 365 days x 5 mantras in under 150ms', () {
      final rawCounts = <String, Map<String, int>>{};
      final names = <String, String>{};
      final start = DateTime(2026, 1, 1);
      for (var d = 0; d < 365; d++) {
        final dt = start.add(Duration(days: d));
        final dk = JapHistory.dateKey(dt);
        rawCounts[dk] = {
          for (var m = 1; m <= 5; m++) 'm$m': 108 * m,
        };
      }
      for (var m = 1; m <= 5; m++) {
        names['m$m'] = 'Mantra $m';
      }
      final h = JapHistory(dailyCounts: rawCounts, mantraNames: names);

      final sw = Stopwatch()..start();
      final yearTotals = h.monthlyTotalsForYear(2026);
      final summaries = h.allMonthlySummaries();
      final streak = h.longestStreak();
      sw.stop();

      expect(yearTotals.length, 12);
      expect(summaries.length, 12);
      expect(streak, 365);
      expect(sw.elapsedMilliseconds, lessThan(150));
    });
  });

  group('MantraRepository resilience, write queue & backup', () {
    test('recovers cleanly from corrupted SharedPreferences JSON', () async {
      SharedPreferences.setMockInitialValues({
        MantraRepository.storageKey: '{not valid json!!!',
        MantraRepository.historyStorageKey: 'corrupt-history',
        MantraRepository.settingsStorageKey: '12345',
      });

      final repo = MantraRepository();
      final mantras = await repo.loadAll();
      final history = await repo.loadHistory();
      final settings = await repo.loadSettings();

      expect(mantras.length, 3);
      expect(history.allTimeTotal, 0);
      expect(settings.dailyGoal, 108);
    });

    test('handles concurrent rapid writes without losing latest state', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = MantraRepository();
      final base = repo.defaultMantras();

      final futures = <Future<void>>[];
      for (var i = 1; i <= 50; i++) {
        final updated = [base.first.copyWith(count: i)];
        futures.add(repo.saveAll(updated));
      }
      await Future.wait(futures);

      final loaded = await repo.loadAll();
      expect(loaded.first.count, 50);
    });

    test('export and parseBackup round trip and reject invalid payloads', () {
      final repo = MantraRepository();
      final mantra = Mantra(
        id: 'm1',
        text: 'Om Namah Shivaya',
        target: 108,
        count: 27,
        createdAt: DateTime(2026, 1, 1),
      );
      final history = JapHistory.empty().recordJap(
        mantraId: 'm1',
        mantraText: 'Om Namah Shivaya',
        delta: 27,
        at: DateTime(2026, 1, 1),
      );
      const settings = AppSettings(dailyGoal: 324, autoAdvanceMala: true);

      final jsonStr = repo.encodeBackup(
        mantras: [mantra],
        history: history,
        settings: settings,
      );
      final parsed = repo.parseBackup(jsonStr);

      expect(parsed.mantras.single.count, 27);
      expect(parsed.history.allTimeTotal, 27);
      expect(parsed.settings.dailyGoal, 324);
      expect(parsed.settings.autoAdvanceMala, isTrue);

      expect(() => repo.parseBackup(''), throwsFormatException);
      expect(() => repo.parseBackup('{"foo":"bar"}'), throwsFormatException);
    });
  });
}

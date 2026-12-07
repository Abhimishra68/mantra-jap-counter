import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/mantra_list_controller.dart';
import '../models/jap_history.dart';
import '../widgets/month_heatmap.dart';
import '../widgets/monthly_bar_chart.dart';

class MonthlyStatsScreen extends StatefulWidget {
  const MonthlyStatsScreen({
    super.key,
    required this.controller,
    this.onStartChantingRequested,
  });

  final MantraListController controller;
  final VoidCallback? onStartChantingRequested;

  @override
  State<MonthlyStatsScreen> createState() => _MonthlyStatsScreenState();
}

class _MonthlyStatsScreenState extends State<MonthlyStatsScreen> {
  static const List<String> _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  late int _selectedYear;
  late int _selectedMonth;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedYear = now.year;
    _selectedMonth = now.month;
  }

  Future<void> _showLogPastJapDialog() async {
    final mantras = widget.controller.mantras;
    if (mantras.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add a mantra first before logging japs.')),
      );
      return;
    }

    final result = await showDialog<_LogPastJapResult>(
      context: context,
      builder: (_) => _LogPastJapDialog(
        mantras: mantras,
        initialYear: _selectedYear,
        initialMonth: _selectedMonth,
      ),
    );

    if (result != null) {
      await widget.controller.logManualHistoryEntry(
        mantraId: result.mantraId,
        mantraText: result.mantraText,
        count: result.count,
        malas: result.malas,
        date: result.date,
      );
      if (mounted) {
        setState(() {
          _selectedYear = result.date.year;
          _selectedMonth = result.date.month;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Logged ${result.count} japs for ${JapHistory.dateKey(result.date)}.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _copyMonthlySummary(
    JapHistory history,
    List<MantraMonthBreakdown> breakdown,
  ) async {
    final monthName = _monthNames[_selectedMonth - 1];
    final total = history.totalForMonth(_selectedYear, _selectedMonth);
    final malas = history.malasForMonth(_selectedYear, _selectedMonth);
    final activeDays = history.activeDaysInMonth(_selectedYear, _selectedMonth);
    final buf = StringBuffer()
      ..writeln('🙏 Naam Jap Summary — $monthName $_selectedYear')
      ..writeln('Total Naam Jap: $total')
      ..writeln('Malas Completed: $malas')
      ..writeln('Active Days: $activeDays');
    if (breakdown.isNotEmpty) {
      buf.writeln('\nMantra Breakdown:');
      for (final b in breakdown) {
        buf.writeln('• ${b.name}: ${b.count} (${b.malas} malas)');
      }
    }
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Monthly Naam Jap summary copied!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        if (widget.controller.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }

        final history = widget.controller.history;
        final years = history.availableYears();
        if (!years.contains(_selectedYear)) {
          _selectedYear = years.first;
        }

        final monthlyTotals = history.monthlyTotalsForYear(_selectedYear);
        final monthTotal = history.totalForMonth(_selectedYear, _selectedMonth);
        final monthMalas = history.malasForMonth(_selectedYear, _selectedMonth);
        final activeDays = history.activeDaysInMonth(
          _selectedYear,
          _selectedMonth,
        );
        final dailyAvg = activeDays > 0 ? (monthTotal / activeDays) : 0.0;
        final yearTotal = history.totalForYear(_selectedYear);
        final streak = history.currentStreak();
        final bestStreak = history.longestStreak();

        final prevYear = _selectedMonth == 1
            ? _selectedYear - 1
            : _selectedYear;
        final prevMonth = _selectedMonth == 1 ? 12 : _selectedMonth - 1;
        final prevTotal = history.totalForMonth(prevYear, prevMonth);
        final growthPct = prevTotal > 0
            ? ((monthTotal - prevTotal) / prevTotal) * 100.0
            : null;

        final dailyTotals = history.dailyTotalsForMonth(
          _selectedYear,
          _selectedMonth,
        );
        final breakdown = history.mantraBreakdownForMonth(
          _selectedYear,
          _selectedMonth,
          currentNames: widget.controller.currentMantraNames,
        );
        final allSummaries = history.allMonthlySummaries();

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
              children: [
                // Header & Year Switcher
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Wrap(
                          spacing: 4,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            IconButton(
                              tooltip: 'Previous year',
                              onPressed: () {
                                setState(() {
                                  _selectedYear--;
                                });
                              },
                              icon: const Icon(Icons.chevron_left),
                            ),
                            Text(
                              '$_selectedYear',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            IconButton(
                              tooltip: 'Next year',
                              onPressed: () {
                                setState(() {
                                  _selectedYear++;
                                });
                              },
                              icon: const Icon(Icons.chevron_right),
                            ),
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${_monthNames[_selectedMonth - 1]} • Year: $yearTotal',
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      color: scheme.onPrimaryContainer,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _showLogPastJapDialog,
                              icon: const Icon(Icons.edit_calendar, size: 18),
                              label: const Text('Log Past Jap'),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: () =>
                                  _copyMonthlySummary(history, breakdown),
                              icon: const Icon(Icons.share, size: 18),
                              label: const Text('Share Summary'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                if (history.allTimeTotal == 0)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Icon(
                            Icons.insights,
                            size: 52,
                            color: scheme.primary,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No Naam Jap history yet',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Start chanting any mantra or log chants from your physical mala to see month-wise progress, daily heatmaps, and streaks.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              if (widget.onStartChantingRequested != null)
                                FilledButton.icon(
                                  onPressed: widget.onStartChantingRequested,
                                  icon: const Icon(Icons.mic),
                                  label: const Text('Start Chanting'),
                                ),
                              OutlinedButton.icon(
                                onPressed: _showLogPastJapDialog,
                                icon: const Icon(Icons.add),
                                label: const Text('Log Physical Mala'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                if (history.allTimeTotal == 0) const SizedBox(height: 12),

                // 4 KPI Cards
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 680;
                    final cardWidth = isWide
                        ? (constraints.maxWidth - 36) / 4
                        : (constraints.maxWidth - 12) / 2;

                    final growthText = growthPct == null
                        ? 'Selected month'
                        : '${growthPct >= 0 ? '+' : ''}${growthPct.toStringAsFixed(0)}% vs prev month';

                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _KpiCard(
                          width: cardWidth,
                          title: '${_monthNames[_selectedMonth - 1]} Japs',
                          value: '$monthTotal',
                          subtitle: growthText,
                          icon: Icons.auto_awesome,
                          highlight: growthPct != null && growthPct > 0,
                        ),
                        _KpiCard(
                          width: cardWidth,
                          title: 'Malas Completed',
                          value: '$monthMalas',
                          subtitle: 'All-time: ${history.allTimeMalas}',
                          icon: Icons.radio_button_checked,
                        ),
                        _KpiCard(
                          width: cardWidth,
                          title: 'Active Days',
                          value: '$activeDays',
                          subtitle: 'Avg ${dailyAvg.round()}/day',
                          icon: Icons.calendar_month,
                        ),
                        _KpiCard(
                          width: cardWidth,
                          title: 'Current Streak',
                          value: '$streak d',
                          subtitle: 'Best: $bestStreak d',
                          icon: Icons.local_fire_department,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),

                // 12-Month Bar Chart
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Month-Wise Naam Jap ($_selectedYear)',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              'Tap a month',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        MonthlyBarChart(
                          monthlyTotals: monthlyTotals,
                          selectedMonth: _selectedMonth,
                          onMonthSelected: (m) {
                            setState(() {
                              _selectedMonth = m;
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Deep-Dive: Daily Heatmap + Mantra Breakdown
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 700;
                    final heatmapCard = Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Daily Activity — ${_monthNames[_selectedMonth - 1]} $_selectedYear',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 12),
                            MonthHeatmap(
                              year: _selectedYear,
                              month: _selectedMonth,
                              dailyTotals: dailyTotals,
                            ),
                          ],
                        ),
                      ),
                    );

                    final breakdownCard = Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Mantra-Wise Breakdown',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 12),
                            if (breakdown.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 20,
                                ),
                                child: Text(
                                  'No chants recorded in ${_monthNames[_selectedMonth - 1]} $_selectedYear.',
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                              )
                            else
                              for (final item in breakdown) ...[
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${item.count} (${(item.share * 100).round()}%)',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: item.share.clamp(0.0, 1.0),
                                    minHeight: 7,
                                  ),
                                ),
                                if (item.malas > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      '${item.malas} mala${item.malas == 1 ? '' : 's'} completed',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                const SizedBox(height: 12),
                              ],
                          ],
                        ),
                      ),
                    );

                    if (isWide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 6, child: heatmapCard),
                          const SizedBox(width: 12),
                          Expanded(flex: 5, child: breakdownCard),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        heatmapCard,
                        const SizedBox(height: 12),
                        breakdownCard,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),

                // All Months History
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'All Months History',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        if (allSummaries.isEmpty)
                          Text(
                            'Your month-by-month Naam Jap log will appear here as you chant.',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          )
                        else
                          for (final summary in allSummaries)
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              selected:
                                  summary.year == _selectedYear &&
                                  summary.month == _selectedMonth,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              onTap: () {
                                setState(() {
                                  _selectedYear = summary.year;
                                  _selectedMonth = summary.month;
                                });
                              },
                              leading: CircleAvatar(
                                backgroundColor: scheme.primaryContainer,
                                child: Text(
                                  _monthNames[summary.month - 1].substring(
                                    0,
                                    3,
                                  ),
                                  style: Theme.of(context).textTheme.labelMedium
                                      ?.copyWith(
                                        color: scheme.onPrimaryContainer,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                              title: Text(
                                '${_monthNames[summary.month - 1]} ${summary.year}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${summary.activeDays} active days • Best day: ${summary.bestDayCount} • Malas: ${summary.totalMalas}',
                              ),
                              trailing: Text(
                                '${summary.totalJaps}',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w800,
                                    ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.width,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    this.highlight = false,
  });

  final double width;
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: scheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                value,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: highlight
                      ? Colors.green.shade700
                      : scheme.onSurfaceVariant,
                  fontWeight: highlight ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LogPastJapResult {
  const _LogPastJapResult({
    required this.mantraId,
    required this.mantraText,
    required this.count,
    required this.malas,
    required this.date,
  });

  final String mantraId;
  final String mantraText;
  final int count;
  final int malas;
  final DateTime date;
}

class _LogPastJapDialog extends StatefulWidget {
  const _LogPastJapDialog({
    required this.mantras,
    required this.initialYear,
    required this.initialMonth,
  });

  final List<dynamic> mantras;
  final int initialYear;
  final int initialMonth;

  @override
  State<_LogPastJapDialog> createState() => _LogPastJapDialogState();
}

class _LogPastJapDialogState extends State<_LogPastJapDialog> {
  final _formKey = GlobalKey<FormState>();
  final _countController = TextEditingController(text: '108');
  final _malasController = TextEditingController(text: '1');
  late dynamic _selectedMantra;
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    _selectedMantra = widget.mantras.first;
    final now = DateTime.now();
    _selectedDate =
        widget.initialYear == now.year && widget.initialMonth == now.month
        ? DateTime(now.year, now.month, now.day)
        : DateTime(widget.initialYear, widget.initialMonth, 1);
  }

  @override
  void dispose() {
    _countController.dispose();
    _malasController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return AlertDialog(
      title: const Text('Log Naam Jap Session'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _selectedMantra.id as String,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Mantra',
                  border: OutlineInputBorder(),
                ),
                items: widget.mantras
                    .map(
                      (m) => DropdownMenuItem<String>(
                        value: m.id as String,
                        child: Text(
                          m.text as String,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (id) {
                  if (id == null) return;
                  final found = widget.mantras.firstWhere((m) => m.id == id);
                  setState(() {
                    _selectedMantra = found;
                  });
                },
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _selectedDate,
                    firstDate: DateTime(2020, 1, 1),
                    lastDate: DateTime(now.year + 1, 12, 31),
                  );
                  if (picked != null) {
                    setState(() {
                      _selectedDate = picked;
                    });
                  }
                },
                icon: const Icon(Icons.calendar_today),
                label: Text('Date: ${JapHistory.dateKey(_selectedDate)}'),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _countController,
                decoration: const InputDecoration(
                  labelText: 'Naam Jap count',
                  hintText: 'e.g. 108',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (value) {
                  final n = int.tryParse(value ?? '');
                  if (n == null || n < 1 || n > 1000000) {
                    return 'Enter a count between 1 and 1,000,000';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _malasController,
                decoration: const InputDecoration(
                  labelText: 'Malas completed (optional)',
                  hintText: 'e.g. 1',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState?.validate() ?? false) {
              Navigator.of(context).pop(
                _LogPastJapResult(
                  mantraId: _selectedMantra.id as String,
                  mantraText: _selectedMantra.text as String,
                  count: int.parse(_countController.text.trim()),
                  malas: int.tryParse(_malasController.text.trim()) ?? 0,
                  date: _selectedDate,
                ),
              );
            }
          },
          child: const Text('Save Entry'),
        ),
      ],
    );
  }
}

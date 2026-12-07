import 'package:flutter/material.dart';

import '../models/jap_history.dart';

class MonthHeatmap extends StatefulWidget {
  const MonthHeatmap({
    super.key,
    required this.year,
    required this.month,
    required this.dailyTotals,
  });

  final int year;
  final int month;
  final Map<int, int> dailyTotals;

  @override
  State<MonthHeatmap> createState() => _MonthHeatmapState();
}

class _MonthHeatmapState extends State<MonthHeatmap> {
  int? _selectedDay;

  static const List<String> _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const List<String> _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  void didUpdateWidget(covariant MonthHeatmap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.year != widget.year || oldWidget.month != widget.month) {
      _selectedDay = null;
    }
  }

  Color _cellColor(ColorScheme scheme, int count) {
    if (count <= 0) return scheme.surfaceContainerHighest;
    if (count <= 54) return scheme.primary.withValues(alpha: 0.25);
    if (count <= 108) return scheme.primary.withValues(alpha: 0.50);
    if (count <= 324) return scheme.primary.withValues(alpha: 0.78);
    return scheme.primary;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final daysInMonth = JapHistory.daysInMonth(widget.year, widget.month);
    final firstWeekday = DateTime(widget.year, widget.month, 1).weekday; // 1..7
    final leadingBlanks = firstWeekday - 1;
    final totalCells = leadingBlanks + daysInMonth;
    final rows = (totalCells / 7).ceil();

    final selectedCount = _selectedDay != null
        ? (widget.dailyTotals[_selectedDay!] ?? 0)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: _weekdays
              .map(
                (label) => Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 6),
        for (var r = 0; r < rows; r++)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: List.generate(7, (c) {
                final cellIndex = r * 7 + c;
                final day = cellIndex - leadingBlanks + 1;
                if (day < 1 || day > daysInMonth) {
                  return const Expanded(child: SizedBox(height: 32));
                }
                final count = widget.dailyTotals[day] ?? 0;
                final isSelected = _selectedDay == day;
                final bg = _cellColor(scheme, count);
                final textColor = count > 108
                    ? scheme.onPrimary
                    : scheme.onSurface;

                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Tooltip(
                      message:
                          '$day ${_monthNames[widget.month - 1]} ${widget.year}: $count japs',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          setState(() {
                            _selectedDay = isSelected ? null : day;
                          });
                        },
                        child: Container(
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(8),
                            border: isSelected
                                ? Border.all(color: scheme.onSurface, width: 1.6)
                                : null,
                          ),
                          child: Text(
                            '$day',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: textColor,
                                  fontWeight: count > 0
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Less',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 6),
                for (final sample in const [0, 27, 108, 216, 400])
                  Container(
                    width: 14,
                    height: 14,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: _cellColor(scheme, sample),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                Text(
                  'More',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (_selectedDay != null && selectedCount != null)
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
                  '$_selectedDay ${_monthNames[widget.month - 1]}: $selectedCount japs',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

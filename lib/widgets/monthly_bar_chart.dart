import 'package:flutter/material.dart';

class MonthlyBarChart extends StatelessWidget {
  const MonthlyBarChart({
    super.key,
    required this.monthlyTotals,
    required this.selectedMonth,
    required this.onMonthSelected,
  });

  final Map<int, int> monthlyTotals;
  final int selectedMonth;
  final ValueChanged<int> onMonthSelected;

  static const List<String> _shortMonths = [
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

  static String formatCompact(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(value >= 10000 ? 0 : 1)}k';
    }
    return '$value';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    var maxVal = 0;
    for (var m = 1; m <= 12; m++) {
      final v = monthlyTotals[m] ?? 0;
      if (v > maxVal) maxVal = v;
    }

    return SizedBox(
      height: 190,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(12, (index) {
          final month = index + 1;
          final count = monthlyTotals[month] ?? 0;
          final isSelected = month == selectedMonth;
          final ratio = maxVal > 0 ? (count / maxVal).clamp(0.0, 1.0) : 0.0;
          final barHeight = count == 0 ? 6.0 : (14.0 + ratio * 108.0);

          return Expanded(
            child: Semantics(
              button: true,
              selected: isSelected,
              label: '${_shortMonths[index]}: $count japs',
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onMonthSelected(month),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 4,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SizedBox(
                        height: 18,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            count > 0 ? formatCompact(count) : '',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  fontWeight: isSelected
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  color: isSelected
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        height: barHeight,
                        width: double.infinity,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? scheme.primary
                              : count > 0
                              ? scheme.primary.withValues(alpha: 0.42)
                              : scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                          border: isSelected
                              ? Border.all(color: scheme.onPrimaryContainer, width: 1.2)
                              : null,
                        ),
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _shortMonths[index],
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                fontWeight: isSelected
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: isSelected
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

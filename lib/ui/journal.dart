import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import 'design.dart';
import 'strings.dart';
import 'forms.dart';

export 'memory_library.dart';

class MonthGrid extends StatelessWidget {
  const MonthGrid({
    super.key,
    required this.month,
    required this.counts,
    this.selected,
    this.onDay,
  });
  final DateTime month;
  final Map<String, int> counts;
  final String? selected;
  final ValueChanged<DateTime>? onDay;
  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month, 1);
    final count = DateTime(month.year, month.month + 1, 0).day;
    final cells = List<DateTime?>.generate(
      ((first.weekday - 1 + count) / 7).ceil() * 7,
      (index) {
        final day = index - first.weekday + 2;
        return day < 1 || day > count
            ? null
            : DateTime(month.year, month.month, day);
      },
    );
    return Panel(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              MaterialLocalizations.of(context).formatMonthYear(month),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Row(
            children: [
              // Named in the app's language, Monday first like the grid.
              for (var day = 1; day <= 7; day++)
                Expanded(
                  child: Center(
                    child: Text(
                      MaterialLocalizations.of(context).narrowWeekdays[day % 7],
                    ),
                  ),
                ),
            ],
          ),
          for (var row = 0; row < cells.length; row += 7)
            Row(
              children: [
                for (final date in cells.skip(row).take(7))
                  Expanded(
                    child: date == null
                        ? const SizedBox(height: 48)
                        : Semantics(
                            button: onDay != null,
                            selected: dayKey(date) == selected,
                            label: MiyoriStrings.of(context).dayEntries(
                              displayDate(context, dayKey(date)),
                              counts[dayKey(date)] ?? 0,
                            ),
                            excludeSemantics: true,
                            child: InkWell(
                              onTap: onDay == null ? null : () => onDay!(date),
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                height: 48,
                                decoration: BoxDecoration(
                                  color: dayKey(date) == selected
                                      ? Theme.of(context)
                                            .colorScheme
                                            .primaryContainer
                                      : null,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text('${date.day}'),
                                    if ((counts[dayKey(date)] ?? 0) > 0)
                                      Icon(
                                        Icons.circle,
                                        size: 6,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Image for a mood face, or null for "Custom".
String? moodFace(String mood) => switch (mood) {
  'Missing you' => 'assets/illustrations/keobong/moods/mood-missing.webp',
  'Not sure' => 'assets/illustrations/keobong/moods/mood-unsure.webp',
  'Custom' => null,
  _ => 'assets/illustrations/keobong/moods/mood-${mood.toLowerCase()}.webp',
};

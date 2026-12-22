import 'package:material_ui/material_ui.dart';

import '../core/calendar.dart';
import '../core/cloud_account.dart';
import '../core/domain.dart' show civil;
import 'design.dart';
import 'field_dialog.dart';
import 'forms.dart';
import 'strings.dart';

class CloudCounterCard extends StatelessWidget {
  const CloudCounterCard(this.account, {super.key});

  final CloudAccount account;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final ledger = account.plans;
    if (ledger == null) return const SizedBox.shrink();
    final row = ledger.row(ledger.couple);
    final date = world.relationshipStart;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LocalizedText(
            'Shared relationship date',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          if (row != null) Text(displayDate(context, date)),
          LocalizedText(
            row == null
                ? 'Choose a start date to use in both of your love counters.'
                : row.failed
                ? 'Review your change in Cloud space.'
                : row.queue.isNotEmpty
                ? 'Waiting to sync'
                : 'Synced with your partner',
          ),
          const SizedBox(height: 8),
          if (row?.failed != true)
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today_outlined),
              label: LocalizedText(
                row == null ? 'Share start date' : 'Change shared start date',
              ),
              onPressed: () => protect(context, () async {
                final today = civil(DateTime.now());
                final first = DateTime(1900);
                final existing = parseCalendarDay(date);
                final selected = await showDatePicker(
                  context: context,
                  builder: pickerRoom,
                  firstDate: first,
                  lastDate: today,
                  initialDate:
                      existing != null &&
                          !existing.isBefore(first) &&
                          !existing.isAfter(today)
                      ? existing
                      : today,
                  helpText: context.miyoriLabel('Shared relationship date'),
                  confirmText: context.miyoriLabel('Share date'),
                );
                if (selected == null || !context.mounted) return;
                await account.shareStartDate(
                  ledger,
                  selected,
                  row?.entry.operation ?? '',
                );
              }),
            ),
        ],
      ),
    );
  }
}

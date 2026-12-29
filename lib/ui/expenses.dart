import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/backup.dart';
import '../core/domain.dart';
import '../core/expenses.dart';
import 'cloud_space.dart';
import 'design.dart';
import 'forms.dart';
import 'kept.dart';
import 'strings.dart';
import 'transfer.dart';
import 'trash.dart';

String _amountLabel(BuildContext context, int minor, String currency) {
  final vi = MiyoriStrings.of(context).vi;
  return '${formatExpenseAmount(minor, currency, decimal: vi ? ',' : '.')} $currency';
}

Widget expenseEditor(
  BuildContext context, {
  Entry? entry,
  bool shared = false,
  String? title,
  String? date,
}) {
  final world = WorldScope.of(context);
  return EntryEditor(
    title: entry == null ? 'Add an expense' : 'Edit expense',
    kind: 'expense',
    existing: entry,
    initial: {
      'title': title ?? '',
      'currency': MiyoriStrings.of(context).vi ? 'VND' : 'USD',
      'date': date ?? dayKey(DateTime.now()),
      'category': expenseCategories.first,
      'payer': world.myName,
      'body': '',
    },
    visibility: !shared && (entry == null || entry.owner == world.me),
    personal: entry?.isPrivate ?? true,
    fields: [
      const Field('title', 'Expense title', required: true),
      Field('currency', 'Currency', choices: expenseCurrencies.keys.toList()),
      const Field('amount', 'Amount', number: true, required: true),
      const Field('date', 'Date', date: true, required: true),
      const Field('category', 'Category', choices: expenseCategories),
      const Field('payer', 'Paid by', required: true),
      const Field('body', 'Notes', lines: 3),
    ],
    normalize: (values) {
      final currency = values['currency'] as String;
      final amount = expenseAmount(values['amount'] as String, currency);
      if (amount == null) {
        throw const FormatException(
          'Enter a positive amount using the selected currency’s decimal places.',
        );
      }
      final expense = {
        ...values,
        'amount': formatExpenseAmount(amount, currency),
      };
      if (!validExpense(expense)) {
        throw const FormatException(
          'Check the date and shorten the expense details.',
        );
      }
      return expense;
    },
  );
}

class CoupleExpenses extends StatefulWidget {
  const CoupleExpenses({super.key});

  @override
  State<CoupleExpenses> createState() => _CoupleExpensesState();
}

class _CoupleExpensesState extends State<CoupleExpenses> {
  String? _currency;
  bool _exporting = false;

  Future<void> _export(List<Entry> items) async {
    if (_exporting ||
        !await confirm(
          context,
          'Export shown expenses?',
          'The CSV contains the dates, amounts, names and notes shown in this view. Choose where to send or save it.',
          'Export CSV',
        ) ||
        !mounted ||
        _exporting) {
      return;
    }
    setState(() => _exporting = true);
    await protect(context, () async {
      final temp = await getTemporaryDirectory();
      final file = File('${temp.path}/miyori-expenses-${uuid.v4()}.csv');
      try {
        await file.writeAsString('\uFEFF${expensesCsv(items)}', flush: true);
        if (!mounted) return;
        if (Platform.isAndroid) {
          final saved = await const MethodChannel('miyori/documents')
              .invokeMethod<bool>('saveExpenses', {'path': file.path});
          if (mounted && saved == true) note(context, 'Expense CSV saved.');
        } else {
          await shareFile(context, file.path);
        }
      } finally {
        if (await file.exists()) await file.delete();
      }
    });
    if (mounted) setState(() => _exporting = false);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final all = world
        .list('expense')
        .where((item) => validExpense(item.data))
        .toList();
    final totals = expenseTotals(all);
    final keys = totals.keys.toList()..sort();
    final filter = totals.containsKey(_currency) ? _currency : null;
    final shown = all
        .where((item) => filter == null || item.data['currency'] == filter)
        .toList();
    final colors = Theme.of(context).colorScheme;
    return Frame(
      title: 'Couple Expenses',
      localizeTitle: true,
      children: [
        Panel(
          tone: CandyTone.butter,
          stitched: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Burst(
                trigger: all.length,
                kind: BurstKind.coins,
                count: 9,
                radius: 54,
                child: Icon(
                  Icons.savings_rounded,
                  size: 40,
                  color: colors.primary,
                ),
              ),
              const SizedBox(height: 12),
              LocalizedText(
                'Dates, trips and little treats',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => page(context, expenseEditor(context)),
                icon: const Icon(Icons.add),
                label: const LocalizedText('Add an expense'),
              ),
            ],
          ),
        ),
        if (all.isEmpty)
          const Empty(
            'No expenses yet',
            'Save what you spent on a date or trip and see totals by currency.',
            Icons.receipt_long_outlined,
            localize: true,
          )
        else ...[
          const Section('Totals by currency', localize: true),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: const LocalizedText('All currencies'),
                selected: filter == null,
                onSelected: (_) => setState(() => _currency = null),
              ),
              for (final currency in keys)
                ChoiceChip(
                  label: Text(
                    _amountLabel(context, totals[currency]!, currency),
                  ),
                  selected: filter == currency,
                  onSelected: (selected) =>
                      setState(() => _currency = selected ? currency : null),
                ),
            ],
          ),
          if (filter != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Center(
                child: RollingNumber(
                  _amountLabel(context, totals[filter]!, filter),
                  size: 40,
                ),
              ),
            ),
          OutlinedButton.icon(
            onPressed: _exporting ? null : () => _export(shown),
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Export CSV'),
          ),
          for (final item in shown)
            Kept(
              id: item.id,
              view: filter,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  item.isPrivate ? Icons.lock_outline : Icons.receipt_outlined,
                  color: colors.primary,
                ),
                title: Text(item.title),
                subtitle: Text(
                  '${_amountLabel(context, expenseAmount(item.data['amount'] as String, item.data['currency'] as String)!, item.data['currency'] as String)} · ${displayDate(context, item.date)}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => page(context, ExpenseDetail(item.id)),
              ),
            ),
        ],
      ],
    );
  }
}

class ExpenseDetail extends StatelessWidget {
  const ExpenseDetail(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final account = CloudScope.maybeOf(context);
    final ledger = account?.plans;
    final row = ledger?.row(id);
    final item = world.entry(id);
    if (item == null ||
        item.deleted ||
        item.kind != 'expense' ||
        !validExpense(item.data)) {
      return const Frame(
        title: 'Couple Expenses',
        localizeTitle: true,
        children: [
          Empty(
            'This item is unavailable',
            'It may have been removed or stored on another device.',
            Icons.receipt_long_outlined,
            localize: true,
            art: 'error',
          ),
        ],
      );
    }
    final currency = item.data['currency'] as String;
    final amount = expenseAmount(item.data['amount'] as String, currency)!;
    final labels = context.miyoriLabel;
    return Frame(
      title: 'Couple Expenses',
      localizeTitle: true,
      actions: [
        IconButton(
          tooltip: labels('Edit expense'),
          onPressed: () => page(
            context,
            expenseEditor(context, entry: item, shared: row != null),
          ),
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: labels('Remove expense'),
          onPressed: () => protect(context, () async {
            if (!await confirm(
              context,
              'Remove expense?',
              'This entry will be removed from the totals.',
              'Remove',
            )) {
              return;
            }
            final gone = await world.save(
              'expense',
              {},
              id: id,
              merge: true,
              deleted: true,
              expectedOperation: item.operation,
            );
            if (!context.mounted) return;
            offerUndo(context, 'Removed.', before: item, after: gone);
            Navigator.pop(context);
          }),
          icon: const Icon(Icons.delete_outline),
        ),
      ],
      children: [
        Text(item.title, style: Theme.of(context).textTheme.headlineMedium),
        Text(
          _amountLabel(context, amount, currency),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 10),
        Text(
          '${displayDate(context, item.date)} · ${labels(item.data['category'] as String)}',
        ),
        Text('${labels('Paid by')} · ${item.data['payer']}'),
        if (item.isPrivate) const LocalizedText('Private'),
        if (item.body.isNotEmpty) ...[
          const Section('Notes', localize: true),
          SelectableText(item.body),
        ],
        if (row != null)
          LocalizedText(
            row.failed
                ? 'Review your change in Cloud space.'
                : row.queue.isEmpty
                ? 'Synced with your partner'
                : 'Waiting to sync',
          ),
        if (account?.publishable.any((entry) => entry.id == id) == true)
          FilledButton.tonalIcon(
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const LocalizedText('Share expense to cloud'),
            onPressed: () => protect(context, () async {
              if (!await confirm(
                context,
                'Share this expense?',
                'Your partner can see and edit its amount, payer and notes.',
                'Share',
              )) {
                return;
              }
              if (!identical(account!.plans, ledger)) {
                throw const FormatException('Cloud space is unavailable.');
              }
              await account.publish(id, item.operation);
            }),
          ),
        if (row == null && canTransfer(item))
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share selected items'),
            onPressed: () => page(context, TransferView(selection: [item])),
          ),
      ],
    );
  }
}

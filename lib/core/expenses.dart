import 'calendar.dart';
import 'domain.dart';

const expenseCurrencies = {
  'VND': 0,
  'USD': 2,
  'EUR': 2,
  'GBP': 2,
  'JPY': 0,
  'KRW': 0,
  'THB': 2,
  'SGD': 2,
  'AUD': 2,
  'CAD': 2,
  'CHF': 2,
  'CNY': 2,
  'HKD': 2,
  'IDR': 2,
  'INR': 2,
  'MYR': 2,
  'NZD': 2,
  'PHP': 2,
  'TWD': 2,
  'KWD': 3,
};
const expenseCategories = [
  'Food and drinks',
  'Transport',
  'Accommodation',
  'Activities',
  'Gifts',
  'Other',
];
final _amountPattern = RegExp(r'^([0-9]{1,11})(?:[.,]([0-9]{1,3}))?$');

int? expenseAmount(String value, String currency) {
  final decimalPlaces = expenseCurrencies[currency];
  final match = _amountPattern.firstMatch(value.trim());
  if (decimalPlaces == null || match == null) return null;
  final fraction = match[2] ?? '';
  if (fraction.length > decimalPlaces) return null;
  final amount = int.parse(
    '${match[1]}${fraction.padRight(decimalPlaces, '0')}',
  );
  return amount > 0 ? amount : null;
}

String formatExpenseAmount(int minor, String currency, {String decimal = '.'}) {
  final places = expenseCurrencies[currency] ?? 2;
  if (places == 0) return minor.toString();
  final digits = minor.toString().padLeft(places + 1, '0');
  return '${digits.substring(0, digits.length - places)}$decimal${digits.substring(digits.length - places)}';
}

bool validExpense(Json data) {
  final currency = data['currency'];
  final amount = data['amount'];
  final title = data['title'];
  final body = data['body'];
  final payer = data['payer'];
  final date = parseCalendarDay(data['date']);
  if (data.length != 7 ||
      currency is! String ||
      amount is! String ||
      title is! String ||
      title.trim().isEmpty ||
      title.runes.length > 140 ||
      body is! String ||
      body.runes.length > 1000 ||
      payer is! String ||
      payer.trim().isEmpty ||
      payer.runes.length > 100 ||
      date == null ||
      date.year < 1900 ||
      date.year > 2200 ||
      !expenseCategories.contains(data['category'])) {
    return false;
  }
  final minor = expenseAmount(amount, currency);
  return minor != null && formatExpenseAmount(minor, currency) == amount;
}

Map<String, int> expenseTotals(Iterable<Entry> entries) {
  final result = <String, int>{};
  for (final entry in entries) {
    if (entry.deleted || !validExpense(entry.data)) continue;
    final currency = entry.data['currency'] as String;
    final amount = expenseAmount(entry.data['amount'] as String, currency)!;
    result.update(
      currency,
      (current) => current + amount,
      ifAbsent: () => amount,
    );
  }
  return result;
}

String expensesCsv(Iterable<Entry> entries) {
  String cell(String value) {
    final safe = RegExp(r'^[\s\x00-\x1F]*[=+@-]|^[\t\r\n]').hasMatch(value)
        ? "'$value"
        : value;
    return '"${safe.replaceAll('"', '""')}"';
  }

  return [
    'date,title,amount,currency,category,payer,notes',
    for (final expense in entries)
      if (!expense.deleted && validExpense(expense.data))
        [
          for (final key in [
            'date',
            'title',
            'amount',
            'currency',
            'category',
            'payer',
            'body',
          ])
            cell(expense.data[key] as String),
        ].join(','),
  ].join('\r\n');
}

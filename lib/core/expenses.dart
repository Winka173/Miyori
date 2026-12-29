/// Shape of the expenses of earlier versions, kept so that stored records,
/// backups and the cloud mirror still read them.
library;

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

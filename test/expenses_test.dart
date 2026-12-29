import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_plans.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/expenses.dart';

Entry expense(
  String amount,
  String currency, {
  String title = 'Train',
  bool deleted = false,
}) => Entry(
  id: uuid.v4(),
  kind: 'expense',
  owner: uuid.v4(),
  operation: uuid.v4(),
  updated: DateTime.utc(2026, 12, 8),
  deleted: deleted,
  data: {
    'title': title,
    'amount': amount,
    'currency': currency,
    'date': '2026-12-08',
    'category': 'Transport',
    'payer': 'Ari',
    'body': 'Night train, platform "B"',
  },
);

void main() {
  test('amounts use exact currency precision', () {
    expect(expenseAmount('23,5', 'USD'), 2350);
    expect(expenseAmount('23.5', 'VND'), isNull);
    expect(expenseAmount('001.125', 'KWD'), 1125);
    expect(expenseAmount('0', 'VND'), isNull);
    expect(expenseAmount('-10', 'USD'), isNull);
    expect(formatExpenseAmount(55, 'KWD', decimal: ','), '0,055');
  });

  test('a stored expense keeps its canonical amount', () {
    final item = expense('0.10', 'USD', title: ' =1+2');
    expect(cloudPlanPayload('expense', item.data), item.data);
    expect(cloudPlanPayload('expense', expense('0.1', 'USD').data), isNull);
    expect(
      cloudPlanPayload('expense', {...item.data, 'date': '2026-02-30'}),
      isNull,
    );
  });
}

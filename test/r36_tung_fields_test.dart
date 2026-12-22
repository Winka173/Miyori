import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/calendar.dart';
import 'package:miyori/ui/field_dialog.dart';
import 'package:miyori/ui/plans.dart';

import 'support/screen.dart';

const _size = Size(780, 360), _keyboard = 230.0;

Future<BuildContext> _page(WidgetTester tester, double text) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = _size
    ..padding = const FakeViewPadding(top: 24)
    ..viewPadding = const FakeViewPadding(top: 24);
  addTearDown(tester.view.reset);
  late BuildContext page;
  await tester.pumpWidget(
    themed(
      Builder(
        builder: (context) {
          page = context;
          return const Scaffold();
        },
      ),
      text: text,
    ),
  );
  return page;
}

/// Taps the first field, opens the keyboard and types.
Future<void> _type(WidgetTester tester, String typed, String name) async {
  final field = find
      .descendant(
        of: find.byType(TextField),
        matching: find.byType(EditableText),
      )
      .first;
  await tester.tap(field);
  await tester.pump();
  tester.view.viewInsets = const FakeViewPadding(bottom: _keyboard);
  await tester.pumpAndSettle();
  await tester.enterText(field, typed);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  await shot(tester, name, keyboard: _keyboard);
  final line = tester.getRect(field);
  expect(line.top, greaterThanOrEqualTo(24));
  expect(line.bottom, lessThanOrEqualTo(_size.height - _keyboard));
  expect(field.hitTestable(), findsOneWidget);
  // The box around the line is not squashed.
  final box = tester.getRect(find.byType(InputDecorator).first);
  expect(box.height, greaterThanOrEqualTo(line.height + 12));
}

void main() {
  setUpAll(loadAppFonts);

  // TUNG36-miyori-01 and 04
  for (final text in [1.0, 2.0]) {
    testWidgets('the time zone field stays in view, text $text', (
      tester,
    ) async {
      initializeCalendarZones();
      final page = await _page(tester, text);
      pickCalendarZone(page, '');
      await tester.pumpAndSettle();
      await _type(tester, 'ho chi', 'zone-$text');
      final match = find.text('Asia/Ho Chi Minh');
      await tester.scrollUntilVisible(
        match,
        40,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(match.hitTestable(), findsOneWidget);
      expect(find.byType(TextField, skipOffstage: false), findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.text('ho chi'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('typed dates and times stay in view, text $text', (
      tester,
    ) async {
      final page = await _page(tester, text);
      final day = DateTime(2026, 12, 22);
      showDatePicker(
        context: page,
        builder: pickerRoom,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        initialDate: day,
        initialEntryMode: DatePickerEntryMode.input,
      );
      await tester.pumpAndSettle();
      await _type(tester, '24/12/2026', 'date-$text');
      Navigator.of(page).pop();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      showTimePicker(
        context: page,
        builder: pickerRoom,
        initialTime: const TimeOfDay(hour: 9, minute: 5),
        initialEntryMode: TimePickerEntryMode.input,
      );
      await tester.pumpAndSettle();
      await _type(tester, '10', 'time-$text');
      Navigator.of(page).pop();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      showDateRangePicker(
        context: page,
        builder: pickerRoom,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        initialEntryMode: DatePickerEntryMode.input,
      );
      await tester.pumpAndSettle();
      await _type(tester, '24/12/2026', 'range-$text');
    });
  }

  testWidgets('a tap beside a picker still closes it', (tester) async {
    final page = await _page(tester, 1);
    showDatePicker(
      context: page,
      builder: pickerRoom,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tapAt(const Offset(10, 200));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
  });

  test('every date and time picker makes room for the keyboard', () {
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final call in RegExp(
        r'show(Date|Time|DateRange)Picker\(\s*context: \w+,\s*(.*)',
      ).allMatches(source)) {
        expect(call[2], startsWith('builder: pickerRoom'), reason: file.path);
      }
      expect(
        RegExp(r'show(Date|Time|DateRange)Picker\((?!\s*context: \w+,)')
            .hasMatch(source),
        isFalse,
        reason: file.path,
      );
    }
  });

  // The one sheet with a field is tried above; a new one has to be as well.
  test('no other bottom sheet has a field', () {
    final sheets = <String>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final match in RegExp(
        r'showModalBottomSheet<[^(]*\(',
      ).allMatches(source)) {
        var depth = 0, end = match.end - 1;
        do {
          if (source[end] == '(') depth++;
          if (source[end] == ')') depth--;
          end++;
        } while (depth > 0 && end < source.length);
        final body = source.substring(match.start, end);
        final field = RegExp(r'Text(Form)?Field\(');
        if (field.hasMatch(body)) sheets.add(file.path);
        for (final name in RegExp(r'\b(_?[A-Z]\w+)\(').allMatches(body)) {
          final start = source.indexOf('class ${name[1]} ');
          if (start < 0) continue;
          final state = source.indexOf(
            'class _${name[1]!.replaceFirst('_', '')}State ',
          );
          final from = state < 0 ? start : state;
          final next = source.indexOf('\n}', from);
          if (field.hasMatch(source.substring(from, next))) {
            sheets.add(name[1]!);
          }
        }
      }
    }
    expect(sheets, {'_EventZoneSheet'});
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/strings.dart';

import 'support/screen.dart';

void main() {
  setUpAll(loadAppFonts);

  // TUNG35-miyori-08
  test('a chip with a mark of its own never gets the tick on top', () {
    for (final file in Directory('lib/ui').listSync()) {
      if (file is! File) continue;
      final source = file.readAsStringSync();
      for (final match in RegExp(
        r'(?<!\w)(Choice|Filter)Chip\(',
      ).allMatches(source)) {
        var depth = 0, end = match.end - 1;
        do {
          if (source[end] == '(') depth++;
          if (source[end] == ')') depth--;
          end++;
        } while (depth > 0);
        final chip = source.substring(match.start, end);
        if (!chip.contains('avatar:')) continue;
        expect(chip, contains('showCheckmark:'), reason: file.path);
      }
    }
  });

  testWidgets('a chosen chip shows one clean tick', (tester) async {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(780, 520);
    addTearDown(tester.view.reset);
    Widget chip(String label, bool selected, {IconData? icon, Color? color}) =>
        ChoiceChip(
          showCheckmark: false,
          avatar: ChipMark(selected: selected, icon: icon, color: color),
          label: LocalizedText(label),
          selected: selected,
          onSelected: (_) {},
        );
    await tester.pumpWidget(
      themed(
        Scaffold(
          body: Wrap(
            spacing: 8,
            children: [
              chip('Timeline', true, icon: Icons.view_agenda_outlined),
              chip('Timeline', false, icon: Icons.view_agenda_outlined),
              for (final color in [Colors.black, Colors.amber, Colors.white])
                for (final on in [true, false]) chip('Mint', on, color: color),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsNWidgets(4));
    expect(find.byIcon(Icons.view_agenda_outlined), findsOneWidget);
    await shot(tester, 'chips');
  });
}

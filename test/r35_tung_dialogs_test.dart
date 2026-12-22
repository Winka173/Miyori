import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/cloud_photo_gallery.dart';
import 'package:miyori/ui/cloud_question_page.dart';
import 'package:miyori/ui/cloud_security.dart';
import 'package:miyori/ui/e2ee_settings.dart';
import 'package:miyori/ui/forms.dart';
import 'package:miyori/ui/scrapbook.dart';
import 'package:miyori/ui/transfer.dart';
import 'package:miyori/ui/world_views.dart';

import 'support/screen.dart';

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

Future<Object?> _show(BuildContext context, Widget dialog) =>
    showDialog<Object>(context: context, builder: (_) => dialog);

final Map<String, Future<Object?> Function(BuildContext)> _dialogs = {
  'answer': (c) => askText(c, 'Your answer', 'Your answer', initial: 'Hai ta'),
  'note': (c) => askText(c, 'Rename voice note', 'Name', initial: 'Chào'),
  'shared-answer': (c) => _show(c, const QuestionAnswerDialog('Hai ta')),
  'caption': (c) => _show(c, PhotoCaptionDialog(_pixel)),
  'code': (c) => _show(c, const AuthenticatorDialog(null, null)),
  'code-setup': (c) =>
      _show(c, const AuthenticatorDialog('ABCD', 'otpauth://totp/x')),
  'restore': (c) => _show(c, const RecoverySecretDialog()),
  'secret': (c) => showRecoverySecret(c, 'AAAAA-BBBBB-CCCCC-DDDDD-EEEEE'),
  'passphrase': (c) => _show(c, const PassphraseDialog(true)),
  'unlock': (c) => _show(c, const PassphraseDialog(false)),
  'layer-text': (c) => askLayerText(c, 'Yêu'),
  'constellation': (c) =>
      _show(c, const ConstellationDialog('Mùa hè', 'Ở biển')),
};

void main() {
  setUpAll(loadAppFonts);

  // TUNG35-miyori-01
  for (final entry in _dialogs.entries) {
    for (final (size, text, keyboard) in const [
      (Size(780, 360), 1.0, 200.0),
      (Size(780, 360), 2.0, 200.0),
      // Gboard with its number row leaves this much (TUNG36-miyori-01).
      (Size(780, 360), 1.0, 230.0),
      (Size(780, 360), 2.0, 230.0),
      (Size(390, 780), 1.0, 300.0),
      (Size(360, 640), 2.0, 280.0),
    ]) {
      testWidgets('${entry.key} is whole at $size, text $text, keyboard up', (
        tester,
      ) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = size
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
        entry.value(page);
        await tester.pumpAndSettle();
        if (entry.key == 'secret') {
          final saved = find.byType(FilledButton);
          await tester.ensureVisible(saved);
          await tester.pumpAndSettle();
          await tester.tap(saved);
          await tester.pumpAndSettle();
        }
        final fields = find.descendant(
          of: find.byType(TextField),
          matching: find.byType(EditableText),
        );
        for (var i = 0; i < fields.evaluate().length; i++) {
          final field = fields.at(i);
          await tester.ensureVisible(field);
          await tester.pumpAndSettle();
          await tester.tap(field, warnIfMissed: false);
          await tester.pump();
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
          await tester.pumpAndSettle();
          // Nothing typed or scrolled yet: the field is already in view.
          final opened = tester.getRect(field);
          final dialog = tester.getRect(
            find
                .descendant(
                  of: find.byType(Dialog),
                  matching: find.byType(Material),
                )
                .first,
          );
          expect(opened.top, greaterThanOrEqualTo(dialog.top + 8));
          expect(opened.top + 16 * text + 4, lessThanOrEqualTo(dialog.bottom));
          final typed = entry.key.startsWith('code') ? '12345' : 'Biển xanh';
          await tester.enterText(field, typed);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final free = Rect.fromLTRB(0, 24, size.width, size.height - keyboard);
          final sheet = tester.getRect(
            find
                .descendant(
                  of: find.byType(Dialog),
                  matching: find.byType(Material),
                )
                .first,
          );
          expect(sheet.top, greaterThanOrEqualTo(free.top));
          expect(sheet.bottom, lessThanOrEqualTo(free.bottom));
          // The line being typed is whole and inside the dialog.
          final editable = tester.widget<EditableText>(field);
          expect(editable.focusNode.hasFocus, isTrue);
          expect(editable.controller.text, typed);
          final line = tester.getRect(field);
          final height = 16 * text;
          expect(line.height, greaterThanOrEqualTo(height));
          expect(line.top, greaterThanOrEqualTo(sheet.top));
          expect(line.top + height, lessThanOrEqualTo(sheet.bottom));
          expect(field.hitTestable(at: Alignment.topCenter), findsOneWidget);
          await shot(
            tester,
            'dialog-${entry.key}-$i-${size.width.toInt()}-$text',
            keyboard: keyboard,
          );
        }
        // Every button is reached, inside the dialog.
        final buttons = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byWidgetPredicate(
            (w) => w is FilledButton || w is TextButton,
          ),
        );
        for (var i = 0; i < buttons.evaluate().length; i++) {
          await tester.ensureVisible(buttons.at(i));
          await tester.pumpAndSettle();
          final sheet = tester.getRect(
            find
                .descendant(
                  of: find.byType(Dialog),
                  matching: find.byType(Material),
                )
                .first,
          );
          final button = tester.getRect(buttons.at(i));
          expect(sheet.contains(button.center), isTrue);
          expect(button.left, greaterThanOrEqualTo(sheet.left));
          expect(button.right, lessThanOrEqualTo(sheet.right));
          expect(buttons.at(i).hitTestable(), findsOneWidget);
        }
        // The keyboard closes: what was typed is kept.
        final before = tester
            .widget<EditableText>(fields.first)
            .controller
            .text;
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(
          tester.widget<EditableText>(fields.first).controller.text,
          before,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  test('a dialog with a field is always a FieldDialog', () {
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final match in RegExp(
        r'(?<!\w)(Alert|Simple)Dialog\(',
      ).allMatches(source)) {
        var depth = 0, end = match.end - 1;
        do {
          if (source[end] == '(') depth++;
          if (source[end] == ')') depth--;
          end++;
        } while (depth > 0);
        expect(
          source.substring(match.start, end),
          isNot(matches(RegExp(r'Text(Form)?Field\('))),
          reason: file.path,
        );
      }
    }
  });
}

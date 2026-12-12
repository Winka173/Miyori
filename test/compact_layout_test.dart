import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/connect.dart';
import 'package:miyori/ui/couple_journal.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/home.dart';
import 'package:miyori/ui/inbox.dart';
import 'package:miyori/ui/memory_library.dart';
import 'package:miyori/ui/paywall.dart';
import 'package:miyori/ui/strings.dart';
import 'package:miyori/ui/together.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  for (final language in ['en', 'vi']) {
    testWidgets('Main destinations fit at 360 × 740 and 1.3× ($language)', (
      tester,
    ) async {
      expect(KeoBong.loops, isFalse);
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final world = (await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('miyori-layout');
        final vault = await Vault.open(
          databaseFactoryFfi,
          dir.path,
          SecretKey(newKey()),
        );
        final world = World(vault);
        addTearDown(() async {
          world.dispose();
          await vault.db.close();
          await dir.delete(recursive: true);
        });
        await world.initialize(tick: false);
        await world.localSpace('An', 'Minh', DateTime(2024, 2, 14));
        await world.setting('language', language);
        await world.save('memory', {'title': 'Đà Lạt', 'date': '2026-11-15'});
        await world.save('memory', {'title': 'Hội An', 'date': '2026-12-01'});
        return world;
      }))!;
      final strings = MiyoriStrings(language);

      Future<void> checkDestination(Type type) async {
        await tester.pumpAndSettle();
        final destination = find.byType(type).hitTestable();
        expect(destination, findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$type ($language)');

        final context = tester.element(destination);
        expect(Localizations.localeOf(context).languageCode, language);
        expect(MediaQuery.sizeOf(context), const Size(360, 740));
        expect(MediaQuery.textScalerOf(context).scale(10), 13);

        final scrollable = find.descendant(
          of: destination,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        );
        final position = tester
            .state<ScrollableState>(scrollable.first)
            .position;
        while (position.pixels < position.maxScrollExtent) {
          position.jumpTo(
            min(
              position.pixels + position.viewportDimension / 2,
              position.maxScrollExtent,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$type ($language)');
        }
        position.jumpTo(position.minScrollExtent);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$type ($language)');
      }

      await tester.pumpWidget(Miyori(world: world, platform: false));
      await checkDestination(Home);

      final navigation = find.byType(FloatingNavBar);
      Finder tab(String label) =>
          find.descendant(of: navigation, matching: find.text(label));

      await tester.tap(tab(strings.label('Together')));
      await checkDestination(TogetherDirectory);
      await tester.tap(tab(strings.label('Journal')));
      await checkDestination(CoupleJournal);
      await tester.tap(find.byTooltip(strings.label('Open Memories')));
      await checkDestination(Memories);
      await tester.tap(find.byType(BackButton).hitTestable());
      await tester.pumpAndSettle();

      await tester.tap(tab(strings.home));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(strings.settings));
      await checkDestination(SettingsView);
      final paywall = find.widgetWithText(ListTile, 'Miyori Plus');
      await tester.scrollUntilVisible(
        paywall.hitTestable(),
        180,
        scrollable: find
            .descendant(
              of: find.byType(SettingsView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(paywall.hitTestable());
      await checkDestination(Paywall);
      await tester.tap(find.byType(BackButton).hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton).hitTestable());
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.notifications_none).hitTestable());
      await checkDestination(Inbox);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });
  }
}

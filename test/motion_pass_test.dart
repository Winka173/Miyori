import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/brush.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/kept.dart';
import 'package:miyori/ui/look_studio.dart';

Widget _app(Widget home, {bool still = false, Object? look}) => MaterialApp(
  theme: miyoriTheme(Brightness.light),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    // The brush reads its shader once, on the real clock.
    child: look == null ? child! : PaintOver(look: look, child: child!),
  ),
  home: Scaffold(body: home),
);

void main() {
  group('a list', () {
    Widget list(List<String> ids, {Object? view, bool still = false}) => _app(
      still: still,
      Content(
        children: [
          for (final id in ids)
            Kept(
              id: id,
              view: view,
              child: SizedBox(height: 60, child: Text(id)),
            ),
        ],
      ),
    );

    testWidgets('lets one thing go: the row leaves, the gap closes', (
      tester,
    ) async {
      await tester.pumpWidget(list(['a', 'b', 'c']));
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(find.text('c')).dy;
      await tester.pumpWidget(list(['a', 'c']));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.text('b'), findsOneWidget);
      expect(tester.getTopLeft(find.text('c')).dy, before);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getTopLeft(find.text('c')).dy, lessThan(before));
      await tester.pumpAndSettle();
      expect(find.text('b'), findsNothing);
      expect(tester.getTopLeft(find.text('c')).dy, closeTo(before - 60, .1));
    });

    testWidgets('undo in the middle: the row is whole at once', (tester) async {
      await tester.pumpWidget(list(['a', 'b', 'c']));
      await tester.pumpAndSettle();
      final at = tester.getRect(find.text('b'));
      await tester.pumpWidget(list(['a', 'c']));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpWidget(list(['a', 'b', 'c']));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('b')), at);
      expect(find.text('b'), findsOneWidget);
    });

    testWidgets('a new thing rises into its place with one tick', (
      tester,
    ) async {
      final ticks = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            ticks.add(call.arguments);
          }
          return null;
        },
      );
      await tester.pumpWidget(list(['a']));
      await tester.pumpAndSettle();
      ticks.clear();
      await tester.pumpWidget(list(['a', 'b']));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 180));
      final on = tester.getTopLeft(find.text('b')).dy;
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('b')).dy, lessThan(on));
      expect(ticks, ['HapticFeedbackType.lightImpact']);
    });

    testWidgets('another filter or reduced motion: nothing plays', (
      tester,
    ) async {
      await tester.pumpWidget(list(['a', 'b'], view: 'All'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(list(['a'], view: 'Mine'));
      expect(find.text('b'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(list(['a', 'b'], still: true));
      await tester.pumpAndSettle();
      await tester.pumpWidget(list(['a'], still: true));
      expect(find.text('b'), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('a thing deleted on its own page waits for the list', (
      tester,
    ) async {
      final ids = ValueNotifier(['a', 'b']);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder(
            valueListenable: ids,
            builder: (context, all, _) => Content(
              children: [
                for (final id in all)
                  Kept(
                    id: id,
                    child: SizedBox(height: 60, child: Text(id)),
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const Text('page')),
      );
      await tester.pumpAndSettle();
      ids.value = ['a'];
      await tester.pump(const Duration(seconds: 2));
      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('b'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('b'), findsNothing);
    });
  });

  group('a new look', () {
    Future<PaintOverState> ready(
      WidgetTester tester, {
      bool still = false,
    }) async {
      await tester.pumpWidget(_app(const Text('home'), look: 0, still: still));
      final state = tester.state<PaintOverState>(find.byType(PaintOver));
      for (var i = 0; i < 40 && !state.ready; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      expect(state.ready, isTrue);
      return state;
    }

    testWidgets('is painted over the old one and leaves nothing behind', (
      tester,
    ) async {
      final state = await ready(tester);
      expect(state.painting, isFalse);
      await tester.pumpWidget(_app(const Text('home'), look: 1));
      expect(state.painting, isTrue);
      // The page under the brush can be used the whole time.
      expect(find.text('home').hitTestable(), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(state.painting, isTrue);
      await tester.pump(PaintOver.length);
      await tester.pump();
      expect(state.painting, isFalse);
    });

    testWidgets('is simply there under reduced motion', (tester) async {
      final state = await ready(tester, still: true);
      await tester.pumpWidget(_app(const Text('home'), look: 1, still: true));
      expect(state.painting, isFalse);
    });

    test('has its painted place and stickers', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      for (final look in MiyoriPalette.values) {
        for (final art in [look.scene, ...look.pieces]) {
          expect((await rootBundle.load(art)).lengthInBytes, isPositive);
        }
      }
    });
  });

  group('painted things that open', () {
    for (final kind in TreasureKind.values) {
      testWidgets('$kind opens once, also under reduced motion', (
        tester,
      ) async {
        for (final still in [false, true]) {
          var opened = 0;
          Widget at(bool opening) => _app(
            still: still,
            Center(
              child: Treasure(
                kind: kind,
                opening: opening,
                onOpened: () => opened++,
              ),
            ),
          );
          await tester.pumpWidget(at(false));
          await tester.pumpAndSettle();
          await tester.pumpWidget(at(true));
          await tester.pumpAndSettle();
          expect(opened, 1);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  });
}

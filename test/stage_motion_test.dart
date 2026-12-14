import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/stage_motion.dart';

Widget _host(Widget child, {bool still = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(body: Center(child: child)),
  ),
);

const _box = SizedBox(
  key: Key('chibi'),
  width: 80,
  height: 110,
  child: ColoredBox(color: Colors.pink),
);

void main() {
  testWidgets('a pose change squashes, puffs and settles', (tester) async {
    await tester.pumpWidget(_host(const PoseSwap(token: 'sulk', child: _box)));
    await tester.pumpWidget(_host(const PoseSwap(token: 'hug', child: _box)));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byType(CustomPaint), findsWidgets);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('chibi')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an act hops in and lands where it belongs', (tester) async {
    await tester.pumpWidget(
      _host(const HopIn(token: 'act/1', from: 70, child: _box)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final midway = tester.getCenter(find.byKey(const Key('chibi')));
    await tester.pump(const Duration(milliseconds: 900));
    final landed = tester.getCenter(find.byKey(const Key('chibi')));
    expect(midway.dx, greaterThan(landed.dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a held chibi follows the finger and drops back', (tester) async {
    await tester.pumpWidget(_host(const Grabbable(child: _box)));
    final home = tester.getCenter(find.byKey(const Key('chibi')));
    final gesture = await tester.startGesture(home);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(60, -40));
    await tester.pump();
    final held = tester.getCenter(find.byKey(const Key('chibi')));
    expect(held.dx, greaterThan(home.dx + 30));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 400));
    final dropped = tester.getCenter(find.byKey(const Key('chibi')));
    expect((dropped - home).distance, lessThan(1));
  });

  testWidgets('Reduce Motion keeps the chibi where it is', (tester) async {
    await tester.pumpWidget(_host(const Grabbable(child: _box), still: true));
    final home = tester.getCenter(find.byKey(const Key('chibi')));
    final gesture = await tester.startGesture(home);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(60, -40));
    await tester.pump();
    expect(tester.getCenter(find.byKey(const Key('chibi'))), home);
    await gesture.up();
  });

  testWidgets('the rain cloud and the make-up burst draw without errors', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RainCloud(size: 40, storm: true),
            SizedBox(width: 200, height: 120, child: MakeUpBurst(token: null)),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      _host(
        const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RainCloud(size: 40, storm: true),
            SizedBox(width: 200, height: 120, child: MakeUpBurst(token: 'hug')),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });
}

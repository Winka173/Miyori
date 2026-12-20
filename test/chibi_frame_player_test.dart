import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/chibi_frame_player.dart';
import 'package:miyori/ui/chibi_poses.dart';
import 'package:miyori/ui/keobong.dart';

void main() {
  test('24 fps clock crosses exact frame and loop boundaries', () {
    const frames = 12;
    for (final (micros, index, looped) in [
      (-1, 0, 0),
      (0, 0, 0),
      (41666, 0, 0),
      (41667, 1, 1),
      (125000, 3, 3),
      (499999, 11, 11),
      (500000, 11, 0),
      (1041667, 11, 1),
    ]) {
      final time = Duration(microseconds: micros);
      expect(ChibiFrameClock.frameAt(time, frames), index);
      expect(ChibiFrameClock.frameAt(time, frames, loop: true), looped);
    }
  });

  testWidgets('ticker plays, loops and gives way to the static pose', (
    tester,
  ) async {
    Widget host({bool still = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: const Center(
          child: ChibiFramePlayer(
            chibi: Chibi(full: true, size: 40),
            motion: ChibiMotion.walkSide,
            loop: true,
          ),
        ),
      ),
    );
    int frame() =>
        tester.widget<ChibiMotionFrame>(find.byType(ChibiMotionFrame)).frame;
    await tester.pumpWidget(host());
    expect(frame(), 0);
    await tester.pump(const Duration(milliseconds: 125));
    expect(frame(), 3);
    await tester.pump(const Duration(milliseconds: 375));
    expect(frame(), 0);
    await tester.pumpWidget(host(still: true));
    expect(find.byType(ChibiMotionFrame), findsNothing);
    expect(tester.widget<Chibi>(find.byType(Chibi)).frame, 0);
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(host());
    expect(frame(), 0);
    await tester.pumpWidget(const SizedBox());
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a turn shows the rear drawing before reversing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: ChibiFramePlayer(
            chibi: Chibi(full: true, size: 40),
            motion: ChibiMotion.paintedTurn,
            returnToStart: true,
          ),
        ),
      ),
    );
    int frame() =>
        tester.widget<ChibiMotionFrame>(find.byType(ChibiMotionFrame)).frame;
    await tester.pump(const Duration(milliseconds: 250));
    expect(frame(), 6);
    await tester.pump(const Duration(milliseconds: 42));
    expect(frame(), 5);
    await tester.pump(const Duration(milliseconds: 208));
    expect(find.byType(ChibiMotionFrame), findsNothing);
  });

  testWidgets(
    'the nav mascot hops with the painted clip when the tab changes',
    (tester) async {
      Widget host(int selected) => MaterialApp(
        home: Scaffold(
          bottomNavigationBar: FloatingNavBar(
            items: const [
              FloatingNavItem('Home', Icons.home_outlined, Icons.home),
              FloatingNavItem('Journal', Icons.book_outlined, Icons.book),
            ],
            selected: selected,
            onSelected: (_) {},
            mascot: const Chibi(size: 34),
          ),
        ),
      );
      await tester.pumpWidget(host(0));
      expect(find.byType(ChibiMotionFrame), findsNothing);
      await tester.pumpWidget(host(1));
      await tester.pump(const Duration(milliseconds: 220));
      final frame = tester.widget<ChibiMotionFrame>(
        find.byType(ChibiMotionFrame),
      );
      expect(frame.motion, ChibiMotion.jump);
      expect(frame.frame, 5);
      await tester.pumpAndSettle();
      expect(find.byType(ChibiFramePlayer), findsNothing);
    },
  );
}

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/pairing_moment.dart';

Widget _host(Widget child, {bool still = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: const Size(400, 800), disableAnimations: still),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  tearDown(() => ChibiDoze.dozing.value = false);

  group('chibi doze', () {
    testWidgets('a bust falls asleep and a tap wakes it', (tester) async {
      await tester.pumpWidget(
        _host(const LivelyChibi(Chibi(mood: ChibiMood.smile, size: 100))),
      );
      expect(tester.widget<Chibi>(find.byType(Chibi)).mood, ChibiMood.smile);

      ChibiDoze.dozing.value = true;
      await tester.pump();
      expect(tester.widget<Chibi>(find.byType(Chibi)).mood, ChibiMood.sleep);

      await tester.tap(find.byType(LivelyChibi));
      await tester.pumpAndSettle();
      expect(ChibiDoze.dozing.value, isFalse);
      expect(
        tester.widget<Chibi>(find.byType(Chibi)).mood,
        isNot(ChibiMood.sleep),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a standing chibi closes its eyes (blink drawing)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const LivelyChibi(Chibi(full: true, size: 100))),
      );
      ChibiDoze.dozing.value = true;
      await tester.pump();
      expect(tester.widget<Chibi>(find.byType(Chibi)).blink, isTrue);
      ChibiDoze.dozing.value = false;
      await tester.pumpAndSettle();
      expect(tester.widget<Chibi>(find.byType(Chibi)).blink, isFalse);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('pairing moment', () {
    testWidgets('the stationary hug ends by itself', (tester) async {
      var done = 0;
      await tester.pumpWidget(
        _host(PairingMoment(me: null, partner: null, onDone: () => done++)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      final poses = tester
          .widgetList<Chibi>(find.byType(Chibi))
          .map((c) => c.pose);
      expect(poses, everyElement(ChibiPose.hug));
      expect(find.text('You two are connected'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 700));
      expect(
        tester.widgetList<Chibi>(find.byType(Chibi)).map((c) => c.pose),
        everyElement(ChibiPose.hug),
      );
      expect(find.text('You two are connected'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      expect(done, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap skips it', (tester) async {
      var done = 0;
      await tester.pumpWidget(
        _host(PairingMoment(me: null, partner: null, onDone: () => done++)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tapAt(const Offset(200, 100));
      expect(done, 1);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('Reduce Motion shows the hug and the text at once', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          PairingMoment(me: null, partner: null, onDone: () {}),
          still: true,
        ),
      );
      await tester.pump();
      expect(
        tester.widgetList<Chibi>(find.byType(Chibi)).map((c) => c.pose),
        everyElement(ChibiPose.hug),
      );
      expect(find.text('You two are connected'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });
  });
}

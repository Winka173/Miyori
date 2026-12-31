import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/desk.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/premium.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/desk.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/pc_words.dart';
import 'package:miyori/ui/strings.dart';
import 'package:miyori/ui/vi_labels.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const account = '30000000-0000-4000-8000-000000000001';

class _Server implements BillingBackend, MicrosoftTickets {
  final proofs = <StoreProof>[];
  String? ticket = 'ticket-1';
  VerifyStatus says = VerifyStatus.verified;
  @override
  String? account;
  @override
  Listenable? get changes => null;
  @override
  Future<CloudEntitlement> entitlement() async => throw StateError('offline');
  @override
  Future<String?> microsoftTicket() async => ticket;
  @override
  Future<VerifyResult> verify(StoreProof proof) async {
    proofs.add(proof);
    return VerifyResult(says);
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final messenger = binding.defaultBinaryMessenger;
  const store = MethodChannel('miyori/store');

  /// Runs [body] as on a Windows PC.
  Future<void> pc(Future<void> Function() body) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  test('only a PC says PC, in both languages', () async {
    const en = MiyoriStrings('en'), vi = MiyoriStrings('vi');
    expect(en.label('Save to gallery'), 'Save to gallery');
    await pc(() async {
      expect(en.label('Save to gallery'), 'Save to Pictures');
      expect(vi.label('Save to gallery'), 'Lưu vào Pictures');
      expect(en.label('Cancel'), 'Cancel');
    });
    for (final MapEntry(:key, :value) in miyoriPcLabels.entries) {
      expect(miyoriViLabels, contains(key), reason: 'the phone lost $key');
      expect(miyoriViLabels, contains(value));
    }
  });

  test('a saved copy never replaces a file', () async {
    final dir = await Directory.systemTemp.createTemp('miyori-free');
    addTearDown(() => dir.delete(recursive: true));
    final first = freeFile(dir, 'print.png')..createSync();
    final second = freeFile(dir, 'print.png')..createSync();
    expect(first.path, isNot(second.path));
    expect(freeFile(dir, 'print.png').path, endsWith('print (3).png'));
  });

  group('Microsoft Store', () {
    var owned = false, answer = '';
    final asked = <MethodCall>[];
    setUp(() {
      owned = false;
      answer = '';
      asked.clear();
      messenger.setMockMethodCallHandler(store, (call) async {
        asked.add(call);
        if (call.method == 'key') return 'aaa.bbb.ccc';
        if (call.method == 'buy' && answer.isEmpty) owned = true;
        return {
          'status': answer.isNotEmpty ? answer : (owned ? 'owned' : 'ready'),
          'owned': owned,
          'price': r'$149.99',
          'title': 'Miyori Plus Lifetime',
        };
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(store, null));

    Premium make() => Premium(product: 'plus', windowsProduct: '9NBLGGH5WVP6');

    test('sells nothing without a Store ID', () async {
      await pc(() async {
        final premium = Premium(product: 'plus', windowsProduct: '');
        await premium.initialize();
        expect(premium.configured, isFalse);
        expect(asked, isEmpty);
        premium.dispose();
      });
    });

    test('shows the price, buys Lifetime and opens Plus', () async {
      await pc(() async {
        final premium = make();
        await premium.initialize();
        expect(premium.lifetime!.price, r'$149.99');
        expect(premium.active, isFalse);
        answer = 'canceled';
        await premium.purchase(premium.lifetime!);
        expect((premium.active, premium.waiting), (false, false));
        answer = '';
        await premium.purchase(premium.lifetime!);
        expect(premium.plan, PremiumPlan.lifetime);
        expect(asked.last.arguments, {'product': '9NBLGGH5WVP6'});
        premium.dispose();
      });
    });

    test('a refund closes Plus, an unreachable store does not', () async {
      await pc(() async {
        owned = true;
        final premium = make();
        await premium.initialize();
        expect(premium.active, isTrue);
        answer = 'unavailable';
        await premium.refresh();
        expect(premium.active, isTrue);
        answer = '';
        owned = false;
        await premium.refresh();
        expect(premium.active, isFalse);
        premium.dispose();
      });
    });

    test('a signed-in purchase goes to the server, once a day', () async {
      await pc(() async {
        owned = true;
        final server = _Server()..account = account;
        final premium = make()..attach(server);
        await premium.initialize();
        expect(server.proofs.single.toJson(), {
          'platform': 'microsoft',
          'key': 'aaa.bbb.ccc',
        });
        expect(asked.last.arguments, {
          'ticket': 'ticket-1',
          'account': account,
        });
        await premium.refresh();
        expect(server.proofs, hasLength(1));
        await premium.restore();
        expect(server.proofs, hasLength(2));
        premium.dispose();
      });
    });

    test('a server without Microsoft access leaves Plus on this PC', () async {
      await pc(() async {
        owned = true;
        final server = _Server()
          ..account = account
          ..ticket = null;
        final premium = make()..attach(server);
        await premium.initialize();
        expect(server.proofs, isEmpty);
        expect(premium.active, isTrue);
        premium.dispose();
      });
    });
  });

  testWidgets('a wide window has side tabs, a narrow one the phone bar', (
    tester,
  ) async {
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('miyori-desk'),
    ))!;
    final world = (await tester.runAsync(() async {
      final vault = await Vault.open(
        databaseFactoryFfi,
        dir.path,
        SecretKey(newKey()),
      );
      final world = World(vault);
      await world.initialize(tick: false);
      await world.localSpace('Ari', 'Bao', DateTime(2024, 2, 14));
      return world;
    }))!;
    addTearDown(
      () => tester.runAsync(() async {
        world.dispose();
        await world.vault.db.close();
        await dir.delete(recursive: true);
      }),
    );
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    await pc(() async {
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpWidget(Miyori(world: world, platform: false));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CandyRail), findsOneWidget);
      expect(find.byType(FloatingNavBar), findsNothing);
      // Two columns: today's mood stands beside the couple, not under them.
      expect(
        tester.getTopLeft(find.text('A moment for you')).dx,
        greaterThan(740),
      );
      expect(tester.getTopLeft(find.text('Coming up')).dx, lessThan(500));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Keepsakes'), findsOneWidget);
      // Home-screen widgets are a phone's.
      expect(find.text('Widget Studio'), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.byIcon(Icons.settings_rounded).last);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('Haptics'), findsNothing);
      expect(find.text('Reminders'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Keepsakes'), findsOneWidget);

      tester.view.physicalSize = const Size(600, 800);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(FloatingNavBar), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  testWidgets('an editor has its tools beside the page in a wide window', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    await pc(() async {
      const editor = MaterialApp(
        home: DeskEditor(height: 300, page: Text('page'), tools: Text('tools')),
      );
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpWidget(editor);
      expect(tester.getTopLeft(find.text('tools')).dx, 820);
      tester.view.physicalSize = const Size(600, 800);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('tools')).dy, 300);
    });
  });

  testWidgets('the wheel is a pinch, with Shift a turn', (tester) async {
    await pc(() async {
      final seen = <(double, double)>[];
      var ended = 0;
      await tester.pumpWidget(
        Center(
          child: WheelPinch(
            onScaleStart: (_) => seen.clear(),
            onScaleUpdate: (d) => seen.add((d.scale, d.rotation)),
            onScaleEnd: (_) => ended++,
            child: const ColoredBox(
              color: Colors.white,
              child: SizedBox.square(dimension: 200),
            ),
          ),
        ),
      );
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      mouse.hover(tester.getCenter(find.byType(WheelPinch)));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(seen.first.$1, greaterThan(1));
      expect(seen.last.$2, greaterThan(0));
      await tester.pump(const Duration(seconds: 1));
      expect(ended, 1);
    });
  });
}

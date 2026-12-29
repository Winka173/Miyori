import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/app_lock.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/composition.dart';
import 'package:miyori/core/premium.dart';
import 'package:miyori/core/print_layers.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/widget_snapshot.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/incoming_share.dart';
import 'package:miyori/ui/journal.dart';
import 'package:miyori/ui/paywall.dart';
import 'package:miyori/ui/plans.dart';
import 'package:miyori/ui/print_editor.dart';
import 'package:miyori/ui/print_frame_crop.dart';
import 'package:miyori/ui/print_layers_editor.dart';
import 'package:miyori/ui/world_views.dart' show TreeView;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  testWidgets(
    'Vietnamese scrapbook searches without accents and opens the matching memory',
    (tester) async {
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('miyori-scrapbook'),
      ))!;
      final world = (await tester.runAsync(() async {
        final vault = await Vault.open(
          databaseFactoryFfi,
          dir.path,
          SecretKey(newKey()),
        );
        final world = World(vault);
        await world.initialize(tick: false);
        await world.localSpace('An', 'Minh', DateTime(2024));
        await world.setting('language', 'vi');
        await world.save('memory', {
          'title': 'Một tối ở Đà Lạt',
          'body': 'Đèn trong sương',
          'date': '2025-12-08',
        });
        await world.save('memory', {
          'title': 'Cà phê sáng',
          'date': '2025-12-09',
        });
        await world.save('album', {'title': 'Những chuyến đi'});
        return world;
      }))!;
      addTearDown(() async {
        world.dispose();
        await world.vault.db.close();
        await dir.delete(recursive: true);
      });
      tester.view.physicalSize = const Size(375, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(Miyori(world: world, platform: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nhật ký').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mở Kỷ niệm'));
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextField, 'Tìm kỷ niệm');
      await tester.enterText(field, 'da lat');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final result = find.text('Một tối ở Đà Lạt');
      await tester.scrollUntilVisible(
        result.hitTestable(),
        160,
        scrollable: find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .first,
      );
      expect(find.text('Cà phê sáng'), findsNothing);
      await tester.tap(result.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Đèn trong sương'), findsOneWidget);
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      final albums = find.text('Album').hitTestable();
      final scrollbar = find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first;
      await tester.scrollUntilVisible(albums, -160, scrollable: scrollbar);
      await tester.tap(albums);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Những chuyến đi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quản lý kỷ niệm'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Một tối ở Đà Lạt'),
      );
      await tester.pumpAndSettle();
      final memory = world
          .list('memory')
          .singleWhere((entry) => entry.title == 'Một tối ở Đà Lạt');
      await tester.runAsync(() async {
        await tester.tap(find.text('Lưu'));
        for (
          var retry = 0;
          retry < 40 && world.list('album').single.data['members'] == null;
          retry++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();
      expect(world.list('album').single.data['members'], [memory.id]);
      expect(find.text('Một tối ở Đà Lạt'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('romance palettes maintain text contrast in light and dark mode', () {
    double contrast(Color foreground, Color background) {
      final light = foreground.computeLuminance();
      final dark = background.computeLuminance();
      return light > dark
          ? (light + .05) / (dark + .05)
          : (dark + .05) / (light + .05);
    }

    for (final palette in MiyoriPalette.values) {
      for (final mode in Brightness.values) {
        final colors = miyoriTheme(mode, palette: palette).colorScheme;
        expect(
          contrast(colors.onSurface, colors.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrast(colors.onPrimary, colors.primary),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrast(colors.onPrimaryContainer, colors.primaryContainer),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrast(colors.onTertiaryContainer, colors.tertiaryContainer),
          greaterThanOrEqualTo(4.5),
        );
      }
    }
  });

  testWidgets('pinching the crop preview commits the selected frame zoom', (
    tester,
  ) async {
    final (root, file) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-pinch');
      final file = await File('${root.path}/frame.png')
          .writeAsBytes(im.encodePng(im.Image(width: 24, height: 24)));
      return (root, file);
    }))!;
    addTearDown(() => root.delete(recursive: true));
    PrintFrameEdit? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<PrintFrameEdit>(
                  context: context,
                  builder: (_) => PrintFrameCrop(
                    file: file,
                    frameSize: const Size(300, 280),
                    initial: const PrintFrameEdit(),
                    mirrored: false,
                  ),
                );
              },
              child: const Text('Open crop'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Open crop'));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    await tester.pumpAndSettle();
    final crop = find.byKey(const ValueKey('frame-crop-gesture'));
    final midpoint = tester.getCenter(crop);
    final left = await tester.startGesture(
      midpoint - const Offset(24, 0),
      pointer: 1,
    );
    final right = await tester.startGesture(
      midpoint + const Offset(24, 0),
      pointer: 2,
    );
    for (var index = 0; index < 3; index++) {
      await left.moveBy(const Offset(-14, 0));
      await right.moveBy(const Offset(14, 0));
      await tester.pump();
    }
    await left.up();
    await right.up();
    expect(tester.widget<Slider>(find.byType(Slider)).value, greaterThan(1.2));
    await tester.runAsync(() async {
      await tester.tap(find.text('Apply crop'));
      await Future<void>.delayed(const Duration(milliseconds: 35));
    });
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result?.zoom, greaterThan(1.2));
  });

  testWidgets('print layers can be duplicated, reordered, locked and dragged', (
    tester,
  ) async {
    final backdrop = im.encodePng(im.Image(width: 80, height: 48));
    var layers = [const PrintLayer('Lower'), const PrintLayer('Upper')];
    await tester.pumpWidget(
      MaterialApp(
        home: PrintLayersEditor(
          backdrop: backdrop,
          printSize: const Size(600, 360),
          layers: layers,
          onChange: (next, _) => layers = next,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Duplicate layer'));
    await tester.pump();
    expect(layers.map((layer) => layer.text), ['Lower', 'Upper', 'Upper']);
    final added = layers.last;
    await tester.tap(find.byTooltip('Send layer backward'));
    await tester.pump();
    expect(layers[1], added);
    await tester.tap(find.byTooltip('Lock layer'));
    await tester.pump();
    expect(layers[1].locked, isTrue);
    await tester.tap(find.byTooltip('Unlock layer'));
    await tester.pump();
    final canvas = find.byKey(const ValueKey('print-layer-canvas'));
    final frame = tester.getRect(canvas);
    final position =
        frame.topLeft + Offset(frame.width * added.x, frame.height * added.y);
    await tester.dragFrom(position, const Offset(95, 35));
    await tester.pump();
    expect(layers.any((layer) => layer.x > .6), isTrue);
  });

  testWidgets(
    'a check-in can save a private note and prompt reply without a mood',
    (tester) async {
      final (world, root) = (await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp(
          'miyori-checkin-note',
        );
        final vault = await Vault.open(
          databaseFactoryFfi,
          root.path,
          SecretKey(newKey()),
        );
        final world = World(vault);
        await world.initialize(tick: false);
        await world.localSpace('Ari', 'June', DateTime(2024));
        return (world, root);
      }))!;
      addTearDown(() async {
        world.dispose();
        await world.vault.db.close();
        await root.delete(recursive: true);
      });
      tester.view.physicalSize = const Size(480, 880);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        WorldScope(
          world: world,
          child: MaterialApp(
            theme: miyoriTheme(Brightness.light),
            home: const Checkins(),
          ),
        ),
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Write a note'));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.text('No mood'), findsOneWidget);
      Finder field(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(field('body'), 'A quiet afternoon.');
      final reply = field('promptResponse');
      await tester.scrollUntilVisible(
        reply,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(reply, 'We walked by the river.');
      final privacy = find.text('Only for me');
      await tester.scrollUntilVisible(
        privacy,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(privacy);
      final save = find.text('Save');
      await tester.scrollUntilVisible(
        save,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(save));
      for (
        var i = 0;
        i < 40 && find.text('Today’s check-in').evaluate().isNotEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      final saved = world.list('checkin').single;
      expect(saved.title, isEmpty);
      expect(saved.isPrivate, isTrue);
      expect(saved.body, 'A quiet afternoon.');
      expect(saved.data['promptResponse'], 'We walked by the river.');
    },
  );

  testWidgets(
    'Vietnamese calendar form saves a selected IANA zone and user title',
    (tester) async {
      final (world, root) = (await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp(
          'miyori-calendar-ui',
        );
        final vault = await Vault.open(
          databaseFactoryFfi,
          root.path,
          SecretKey(newKey()),
        );
        final world = World(vault);
        await world.initialize(tick: false);
        await world.localSpace('Ari', 'June', DateTime(2024));
        return (world, root);
      }))!;
      addTearDown(() async {
        world.dispose();
        await world.vault.db.close();
        await root.delete(recursive: true);
      });
      tester.view.physicalSize = const Size(480, 880);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        WorldScope(
          world: world,
          child: MaterialApp(
            locale: const Locale('vi'),
            supportedLocales: const [Locale('vi'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: miyoriTheme(Brightness.light),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => page(
                    context,
                    eventEditor(
                      initial: {
                        'title': 'Calendar',
                        'date': '2027-05-04',
                        'time': '09:30',
                        'endTime': '10:15',
                      },
                    ),
                  ),
                  child: const Text('Open calendar test'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Open calendar test'));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.text('Thêm sự kiện'), findsOneWidget);
      expect(find.text('Ngày bắt đầu'), findsOneWidget);
      expect(find.text('Múi giờ (mặc định theo thiết bị)'), findsOneWidget);
      final timeZone = find.descendant(
        of: find.byKey(const ValueKey('timezone')),
        matching: find.byType(TextFormField),
      );
      await tester.scrollUntilVisible(
        timeZone,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(timeZone);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Tìm múi giờ'),
        'Ho Chi Minh',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Asia/Ho Chi Minh'));
      await tester.pumpAndSettle();
      final save = find.text('Lưu');
      await tester.scrollUntilVisible(
        save,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(save));
      for (
        var attempt = 0;
        attempt < 40 && find.text('Thêm sự kiện').evaluate().isNotEmpty;
        attempt++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      final event = world.list('event').single;
      expect(event.title, 'Calendar');
      expect(event.data['timezone'], 'Asia/Ho_Chi_Minh');
      expect(event.data['endTime'], '10:15');
    },
  );

  testWidgets(
    'print studio restores framing and supports undo at enlarged text',
    (tester) async {
      final setup = (await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp('miyori-print-ui');
        final vault = await Vault.open(
          databaseFactoryFfi,
          root.path,
          SecretKey(newKey()),
        );
        final world = World(vault);
        await world.initialize(tick: false);
        final booth = await world.save('booth_local', {
          'first': ['${uuid.v4()}.jpg', '${uuid.v4()}.jpg'],
          'phase': SessionPhase.processing.name,
        });
        await world.writeDraft('draft/print/${booth.id}', world.me, {
          'base': booth.operation,
          'recipe': {
            'frames': {
              '0': {'turns': 1},
            },
          },
        });
        return (world, booth, root);
      }))!;
      final (world, booth, root) = setup;
      final premium = Premium();
      addTearDown(() async {
        premium.dispose();
        world.dispose();
        await world.vault.db.close();
        await root.delete(recursive: true);
      });
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          WorldScope(
            world: world,
            child: PremiumScope(
              premium: premium,
              child: MaterialApp(
                theme: miyoriTheme(Brightness.dark),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(1.5),
                    disableAnimations: true,
                  ),
                  child: child!,
                ),
                home: PrintEditor(booth),
              ),
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pumpAndSettle();
      expect(find.text('Frame 1 rotation · 90°'), findsOneWidget);
      final rotate = find.widgetWithText(OutlinedButton, 'Rotate');
      await tester.scrollUntilVisible(rotate, 100);
      await tester.pumpAndSettle();
      await tester.tap(rotate);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, 240));
      await tester.pumpAndSettle();
      expect(find.text('Frame 1 rotation · 180°'), findsOneWidget);
      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Frame 1 rotation · 90°'), findsOneWidget);
      await tester.tap(find.byTooltip('Redo'));
      tester.view.physicalSize = const Size(812, 375);
      await tester.pumpAndSettle();
      expect(find.text('Frame 1 rotation · 180°'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 450));
      int? turns;
      for (var retry = 0; retry < 30 && turns != 2; retry++) {
        turns = await tester.runAsync<int?>(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          final stored = await world.vault.setting(
            'draft/print/${booth.id}',
            <String, dynamic>{},
          );
          return stored['recipe']?['frames']?['0']?['turns'] as int?;
        });
        await tester.pump();
      }
      expect(turns, 2);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('onboarding writes an actual persistent world, and tabs open', (
    tester,
  ) async {
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('miyori-ui'),
    );
    final world = (await tester.runAsync(() async {
      final vault = await Vault.open(
        databaseFactoryFfi,
        dir!.path,
        SecretKey(newKey()),
      );
      final world = World(vault);
      await world.initialize(tick: false);
      return world;
    }))!;
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await dir!.delete(recursive: true);
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> mountWelcome() async {
      await tester.runAsync(() async {
        await tester.pumpWidget(Miyori(world: world, platform: false));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
    }

    await mountWelcome();
    // The film plays by itself; Skip goes to its last page.
    expect(find.text('Send your heart over'), findsWidgets);
    await tester.runAsync(() async {
      await tester.tap(find.text('Skip'));
      await Future<void>.delayed(const Duration(milliseconds: 380));
    });
    await tester.pumpAndSettle();
    expect(find.text('Our little\nworld.'), findsOneWidget);
    await tester.runAsync(() => world.setting('language', 'vi'));
    await tester.pumpAndSettle();
    expect(find.text('Thế giới nhỏ\ncủa hai ta.'), findsOneWidget);
    expect(find.text('Tạo không gian của hai ta'), findsOneWidget);
    await tester.runAsync(() => world.setting('language', 'en'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Create our space'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    Future<void> next() async {
      final button = find.text('Continue');
      await tester.scrollUntilVisible(
        button,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(button);
        await Future<void>.delayed(const Duration(milliseconds: 60));
      });
      await tester.pumpAndSettle();
    }

    // An empty name is refused, then the flow walks name → look → partner.
    await next();
    expect(find.text('Enter your name.'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Your name'),
      'Ari',
    );
    await next();
    expect(find.text('Make your chibi'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Surprise me'));
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pumpAndSettle();
    await next();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Partner’s name'),
      'June',
    );
    await tester.runAsync(() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      var draft = <String, dynamic>{};
      for (var retry = 0; retry < 30 && draft['partner'] != 'June'; retry++) {
        draft = await world.vault.setting(
          'draft/onboarding',
          <String, dynamic>{},
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(draft['name'], 'Ari');
      expect(draft['partner'], 'June');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await mountWelcome();
    // The draft reopens on the partner step with everything kept.
    expect(find.widgetWithText(TextFormField, 'June'), findsOneWidget);
    await next();
    expect(find.text('Bring June in'), findsOneWidget);
    final button = find.text('Start our little world');
    await tester.scrollUntilVisible(
      button,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(button);
      for (var i = 0; i < 50 && world.profile == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pump();
    await tester.pump();
    final nav = find.byType(FloatingNavBar);
    Finder tab(String label) =>
        find.descendant(of: nav, matching: find.text(label));
    // The welcome celebration is still running over the new shell.
    final journalTab = tab('Journal');
    expect(journalTab.hitTestable(), findsOneWidget);
    await tester.tap(journalTab);
    await tester.pump();
    expect(tester.widget<FloatingNavBar>(nav).selected, 1);
    await tester.tap(tab('Home'));
    await tester.pump();
    expect(tester.widget<FloatingNavBar>(nav).selected, 0);
    await tester.pumpAndSettle();
    expect(world.profile?.title, 'Ari');
    expect(world.profile?.data['avatar'], isA<Map>());
    expect((world.profile?.data['avatar'] as Map)['hair'], isNotNull);
    final draft = await tester.runAsync(
      () => world.vault.setting('draft/onboarding', <String, dynamic>{}),
    );
    expect(draft, isEmpty);
    expect(world.space?.title, 'Our little world');
    expect(find.text('Hi, Ari'), findsOneWidget);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final themeRow = find.text('Theme Studio');
    await tester.scrollUntilVisible(
      themeRow,
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(themeRow);
    await tester.pumpAndSettle();
    // Swipe to the next look; the button paints the app with it.
    await tester.fling(find.byType(PageView), const Offset(-250, 0), 900);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paint our world'));
    await tester.pumpAndSettle();
    // Written in the tapped page's own zone: files need the real clock, the
    // app needs frames.
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    final settings = await tester.runAsync(
      () => world.vault.setting('preferences', <String, dynamic>{}),
    );
    expect(settings?['palette'], 'violet');
    expect(
      Theme.of(tester.element(find.text('Us').last)).colorScheme.primary,
      MiyoriPalette.violet.primary,
    );
    await tester.tap(find.text('Us').last);
    await tester.pumpAndSettle();
    // Keepsakes sit under the couple's profile on Us.
    await tester.ensureVisible(find.text('Photo booth').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Photo booth').last);
    await tester.pumpAndSettle();
    expect(find.text('Shoot on this device'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Journal').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open Memories'));
    await tester.pumpAndSettle();
    expect(find.text('The scrapbook'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Us').last);
    await tester.pumpAndSettle();
    // Our Galaxy and Our Firsts left Us (the firsts live in the timeline).
    expect(find.text('Our Galaxy'), findsNothing);
    expect(find.text('Our Firsts'), findsNothing);
    final tree = find.text('Relationship tree');
    await tester.ensureVisible(tree);
    await tester.tap(tree);
    await tester.pump();
    // The tile's icon pops for 240 ms before the page opens.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TreeView), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('app lock covers private screens and widget details', (
    tester,
  ) async {
    var approved = false;
    Future<bool> authenticate(String _) async => approved;
    final world = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-lock-ui');
      final vault = await Vault.open(
        databaseFactoryFfi,
        root.path,
        SecretKey(newKey()),
      );
      final world = World(vault);
      await world.initialize(tick: false);
      await world.localSpace('Ari', 'June', DateTime(2024, 1, 1));
      await world.setting('widget', true);
      await world.setting('widgetDetail', true);
      expect(
        widgetSnapshot(world, DateTime(2026))['avatar']['text'],
        'Ari & June',
      );
      final lock = AppLock(world, authenticate: authenticate);
      await lock.setEnabled(true);
      expect(lock.enabled, isFalse);
      approved = true;
      await lock.setEnabled(true);
      expect(lock.enabled, isTrue);
      expect(lock.locked, isFalse);
      expect(widgetSnapshot(world, DateTime(2026))['avatar']['text'], isNull);
      lock.dispose();
      return world;
    }))!;
    addTearDown(() async {
      world.dispose();
      final root = world.vault.mediaRoot.parent;
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    approved = false;
    await tester.pumpWidget(
      Miyori(world: world, platform: false, authenticate: authenticate),
    );
    expect(find.text('Hi, Ari'), findsNothing);
    expect(find.text('Your space is locked'), findsOneWidget);
    await tester.tap(find.text('Unlock Miyori'));
    await tester.pumpAndSettle();
    expect(
      find.text('Authentication was cancelled or unsuccessful.'),
      findsOneWidget,
    );
    expect(find.text('Hi, Ari'), findsNothing);
    approved = true;
    await tester.tap(find.text('Unlock Miyori'));
    await tester.pumpAndSettle();
    expect(find.text('Hi, Ari'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('Hi, Ari'), findsNothing);
    expect(find.text('Unlock Miyori'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Unlock Miyori'), findsOneWidget);
    expect(find.text('Hi, Ari'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('future capsule hides the body even when saved offline', (
    tester,
  ) async {
    final world = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('miyori-capsule');
      final vault = await Vault.open(
        databaseFactoryFfi,
        dir.path,
        SecretKey(newKey()),
      );
      final model = World(vault);
      await model.initialize(tick: false);
      await model.localSpace('Ari', 'June', DateTime(2024, 1, 1));
      await model.save('capsule', {
        'title': 'For next year',
        'body': 'Secret note',
      }, releaseAt: DateTime.now().add(const Duration(days: 365)));
      return model;
    }))!;
    addTearDown(() async {
      world.dispose();
      final root = world.vault.mediaRoot.parent;
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.tap(find.text('Us').last);
    await tester.pumpAndSettle();
    final capsules = find.text('Time capsules').hitTestable();
    await tester.scrollUntilVisible(
      capsules,
      180,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.tap(capsules);
    await tester.pumpAndSettle();
    await tester.tap(find.text('For next year'));
    await tester.pumpAndSettle();
    expect(find.text('Sealed for the future'), findsOneWidget);
    expect(find.text('Secret note'), findsNothing);
    expect(find.text('Open capsule'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shared links wait for access and open as a personal memory', (
    tester,
  ) async {
    final world = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-share-ui');
      final vault = await Vault.open(
        databaseFactoryFfi,
        root.path,
        SecretKey(newKey()),
      );
      final world = World(vault);
      await world.initialize(tick: false);
      await world.localSpace('Ari', 'June', DateTime(2024));
      return world;
    }))!;
    final inbox = IncomingContent();
    const channel = MethodChannel('miyori/share_in');
    final messenger = tester.binding.defaultBinaryMessenger;
    final navigator = GlobalKey<NavigatorState>();
    final calls = <String>[];
    var canReview = false;
    var pending = true;
    Object? finishedBatch;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'finish') {
        finishedBatch = call.arguments;
        pending = false;
      }
      return call.method == 'take' && pending
          ? {
              'batch': 'share-1',
              'files': [],
              'text': 'https://example.com/memory',
            }
          : null;
    });
    addTearDown(() async {
      inbox.dispose();
      messenger.setMockMethodCallHandler(channel, null);
      world.dispose();
      final root = world.vault.mediaRoot.parent;
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          navigatorKey: navigator,
          theme: miyoriTheme(Brightness.light),
          home: const Scaffold(body: Text('Private space')),
        ),
      ),
    );
    inbox.listen(navigator, canReview: () => canReview);
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    canReview = true;
    inbox.review();
    await tester.pumpAndSettle();
    expect(find.text('New memory'), findsOneWidget);
    expect(find.text('example.com'), findsOneWidget);
    expect(find.text('https://example.com/memory'), findsOneWidget);
    expect(calls, ['take']);
    final save = find.text('Save');
    await tester.scrollUntilVisible(
      save,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(save);
      for (var i = 0; i < 30 && pending; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();
    expect(world.list('memory').single.isPrivate, isTrue);
    expect(
      world.list('memory').single.data['url'],
      'https://example.com/memory',
    );
    expect(calls.take(2), ['take', 'finish']);
    expect(pending, isFalse);
    expect(finishedBatch, 'share-1');
    pending = true;
    finishedBatch = null;
    inbox.review();
    await tester.pumpAndSettle();
    expect(world.list('memory'), hasLength(1));
    expect(find.text('New memory'), findsNothing);
    expect(finishedBatch, 'share-1');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('completed goal opens its linked tree history', (tester) async {
    final (world, goal) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-goal-links');
      final vault = await Vault.open(
        databaseFactoryFfi,
        root.path,
        SecretKey(newKey()),
      );
      final world = World(vault);
      await world.initialize(tick: false);
      await world.localSpace('Ari', 'June', DateTime.now());
      await world.setting('momentApproval', 'automatic');
      final goal = await world.save('goal', {
        'title': 'Picnic by the lake',
        'done': true,
        'completed': dayKey(DateTime.now()),
      });
      return (world, goal);
    }))!;
    final premium = Premium();
    addTearDown(() async {
      premium.dispose();
      world.dispose();
      final root = world.vault.mediaRoot.parent;
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: PremiumScope(
          premium: premium,
          child: MaterialApp(
            theme: miyoriTheme(Brightness.dark),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: GoalDetail(goal.id),
          ),
        ),
      ),
    );
    // Galaxy is gone from the app, so a goal has no star button.
    expect(find.text('View star'), findsNothing);
    await tester.tap(find.text('View tree growth'));
    await tester.pumpAndSettle();
    expect(find.text('Sprout').first, findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Picnic by the lake'),
      140,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Picnic by the lake'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

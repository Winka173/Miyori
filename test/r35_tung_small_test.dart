import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/backup.dart';
import 'package:miyori/core/cloud_plans.dart';
import 'package:miyori/core/coupons.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/voice.dart';
import 'package:miyori/ui/coupons.dart';
import 'package:miyori/ui/date_planner.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/forms.dart';
import 'package:miyori/ui/photo_picker.dart';
import 'package:miyori/ui/plans.dart';
import 'package:miyori/ui/strings.dart';
import 'package:miyori/ui/voice.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/screen.dart';

const _password = 'orchid lantern summer 534';

Future<World> _world(Directory root, String name) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/$name',
    SecretKey(newKey()),
  );
  final world = World(vault);
  addTearDown(() async {
    world.dispose();
    await vault.db.close();
  });
  await world.initialize(tick: false);
  return world;
}

Future<Directory> _root() async {
  final root = await Directory.systemTemp.createTemp('miyori-small-');
  addTearDown(() => root.delete(recursive: true));
  return root;
}

Future<Entry> _coupon(World world, {String expiry = ''}) =>
    world.save(couponKind, {
      'title': 'Bữa tối',
      'body': 'Linh chọn món',
      'expiry': expiry,
      'status': 'draft',
    }, personal: true);

Future<Entry> _move(World world, String id, CouponStatus to) {
  final item = world.entry(id)!;
  return world.save(
    couponKind,
    {'status': to.name},
    id: id,
    merge: true,
    personal: item.isPrivate && to == CouponStatus.available ? false : null,
    expectedOperation: item.operation,
  );
}

Future<ImportResult> _send(
  Directory root,
  World from,
  World to,
  Entry entry,
) async {
  final file = await writePackage(
    vault: from.vault,
    working: await root.createTemp('export-'),
    password: _password,
    purpose: PackagePurpose.transfer,
    spaceId: from.space!.id,
    author: from.me,
    recipient: from.exchangePeer,
    entries: [entry],
  );
  final pack = await readPackage(file.path, root, password: _password);
  try {
    return await to.importPackage(pack);
  } finally {
    await pack.dispose();
  }
}

/// Lets the database answer, then the screen come to rest.
Future<void> _work(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  // Not settling: a busy page keeps its progress line running.
  await tester.pump(const Duration(seconds: 1));
}

void _phone(WidgetTester tester, [Size size = const Size(390, 844)]) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}

void main() {
  sqfliteFfiInit();
  setUpAll(loadAppFonts);

  group('TUNG35-miyori-04 archived coupons', () {
    test('come back as they were, a used one stays used', () async {
      final world = await _world(await _root(), 'a');
      await world.localSpace('Tùng', 'Linh', DateTime(2024));
      final draft = await _coupon(world);
      await _move(world, draft.id, CouponStatus.archived);
      var back = await world.bringBackCoupon(world.entry(draft.id)!);
      expect(back.data['status'], 'draft');
      expect(back.isPrivate, isTrue);

      await _move(world, draft.id, CouponStatus.available);
      await _move(world, draft.id, CouponStatus.archived);
      back = await world.bringBackCoupon(world.entry(draft.id)!);
      expect(back.data['status'], 'available');
      expect(world.preferences.containsKey('couponBefore/${draft.id}'), false);

      // Used by both, archived: never a fresh coupon again.
      final used = await _coupon(world);
      await world.vault.commit(
        entries: [
          Entry.fromJson({
            ...used.toJson(),
            'scope': 'shared',
            'data': {...used.data, 'status': 'redeemed'},
          }),
        ],
      );
      await world.initialize(tick: false);
      await _move(world, used.id, CouponStatus.archived);
      back = await world.bringBackCoupon(world.entry(used.id)!);
      expect(back.data['status'], 'redeemed');
    });

    test('are emptied when deleted, and a backup still restores', () async {
      final root = await _root();
      final world = await _world(root, 'a');
      await world.localSpace('Tùng', 'Linh', DateTime(2024));
      final item = await _coupon(world);
      await expectLater(world.deleteCoupon(item), throwsFormatException);
      await _move(world, item.id, CouponStatus.archived);
      await world.deleteCoupon(world.entry(item.id)!);
      expect(world.list(couponKind), isEmpty);
      final gone = world.list(couponKind, trash: true).single;
      expect(gone.data, {'purged': true});
      expect(canTransfer(gone), isFalse);
      final file = await writePackage(
        vault: world.vault,
        working: await root.createTemp('export-'),
        password: _password,
        purpose: PackagePurpose.backup,
        spaceId: world.space!.id,
        author: world.me,
        recipient: null,
        entries: [world.space!, gone],
      );
      final pack = await readPackage(file.path, root, password: _password);
      expect(pack.entries, hasLength(2));
      await pack.dispose();
    });

    test('reach the partner again and stay theirs to hide', () async {
      final root = await _root();
      final me = await _world(root, 'me'), her = await _world(root, 'her');
      await me.localSpace('Tùng', 'Linh', DateTime(2024));
      await her.localSpace('Linh', 'Tùng', DateTime(2024));
      final item = await _coupon(me);
      await _send(
        root,
        me,
        her,
        await _move(me, item.id, CouponStatus.available),
      );
      // She missed the archiving and hears only that it is back.
      await _move(me, item.id, CouponStatus.archived);
      var back = await me.bringBackCoupon(me.entry(item.id)!);
      expect((await _send(root, me, her, back)).applied, 1);
      // She saw it archived, put it away, and then it came back.
      await _send(
        root,
        me,
        her,
        await _move(me, item.id, CouponStatus.archived),
      );
      final hers = her.entry(item.id)!;
      expect(hers.data['status'], 'archived');
      await expectLater(her.bringBackCoupon(hers), throwsFormatException);
      await her.deleteCoupon(hers);
      expect(her.couponShown(her.entry(item.id)!), isFalse);
      back = await me.bringBackCoupon(me.entry(item.id)!);
      expect((await _send(root, me, her, back)).applied, 1);
      expect(her.entry(item.id)!.data['status'], 'available');
      expect(her.couponShown(her.entry(item.id)!), isTrue);
    });

    test('in Cloud space keep the partner copy archived', () async {
      final world = await _world(await _root(), 'a');
      await world.localSpace('Tùng', 'Linh', DateTime(2024));
      final item = await _coupon(world, expiry: '2024-01-01');
      final ledger = _ledger(world);
      await ledger.stage(item._shared, {
        ...item.data,
        'status': 'archived',
      }, deleted: false);
      world.showCloudPlans(ledger);
      final synced = world.entry(item.id)!;
      final before = ledger.row(item.id)!.queue.length;
      await expectLater(
        world.save(
          couponKind,
          {'status': 'available'},
          id: item.id,
          merge: true,
          expectedOperation: synced.operation,
        ),
        throwsFormatException,
      );
      final draft = await world.bringBackCoupon(synced);
      expect(draft.id, isNot(item.id));
      expect(draft.isPrivate, isTrue);
      expect(draft.title, 'Bữa tối');
      expect(draft.data['expiry'], '');
      // Nothing is sent that the server would refuse.
      expect(ledger.row(item.id)!.queue, hasLength(before));
      expect(world.entry(item.id)!.data['status'], 'archived');
      expect(world.couponShown(world.entry(item.id)!), isFalse);
      await world.deleteCoupon(world.entry(item.id)!);
      expect(ledger.row(item.id)!.queue, hasLength(before));
    });

    testWidgets('offer both, and deleting asks first', (tester) async {
      _phone(tester);
      final (world, id) = (await tester.runAsync(() async {
        final world = await _world(await _root(), 'a');
        await world.localSpace('Tùng', 'Linh', DateTime(2024));
        final item = await _coupon(world);
        await _move(world, item.id, CouponStatus.available);
        await _move(world, item.id, CouponStatus.archived);
        return (world, item.id);
      }))!;
      Future<void> tap(String label) async {
        await tester.ensureVisible(find.text(label).last);
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text(label).last);
        await _work(tester);
      }

      await tester.pumpWidget(
        WorldScope(world: world, child: themed(const LoveCoupons())),
      );
      await tester.pumpAndSettle();
      await tap('Đã lưu trữ');
      await tap('Bữa tối');
      await shot(tester, 'coupon-archived');
      await tap('Đưa trở lại');
      expect(world.entry(id)!.data['status'], 'available');
      await tap('Lưu trữ phiếu');
      expect(
        find.text(
          'Bạn có thể đưa phiếu trở lại hoặc xóa trong mục Đã lưu trữ.',
        ),
        findsOneWidget,
      );
      await tap('Lưu trữ phiếu');
      expect(world.entry(id)!.data['status'], 'archived');
      await tap('Xóa phiếu');
      expect(find.text('Xóa phiếu này?'), findsOneWidget);
      await shot(tester, 'coupon-delete');
      await tap('Hủy');
      expect(world.entry(id)!.deleted, isFalse);
      await tap('Xóa phiếu');
      await tap('Xóa phiếu');
      expect(world.entry(id)!.deleted, isTrue);
      expect(find.text('Chưa có phiếu lưu trữ'), findsOneWidget);
    });
  });

  // TUNG35-miyori-05
  testWidgets('a date that costs nothing is "Miễn phí", a free day "Rảnh"', (
    tester,
  ) async {
    _phone(tester, const Size(390, 3000));
    final world = (await tester.runAsync(() async {
      final world = await _world(await _root(), 'a');
      await world.localSpace('Tùng', 'Linh', DateTime(2024));
      return world;
    }))!;
    await tester.pumpWidget(
      WorldScope(world: world, child: themed(const DatePlannerPage())),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Rảnh'), findsNothing);
    expect(find.textContaining('Miễn phí'), findsWidgets);
    await tester.pumpWidget(
      WorldScope(world: world, child: themed(const CalendarView())),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Rảnh'), findsOneWidget);
    const vi = MiyoriStrings('vi');
    expect(vi.availability('Free'), 'Rảnh');
    expect(vi.availability('Busy'), 'Bận');
    expect(const MiyoriStrings('en').availability('Free'), 'Free');
  });

  // TUNG35-miyori-06
  testWidgets('a note without a name has a Vietnamese one', (tester) async {
    _phone(tester);
    final world = (await tester.runAsync(() async {
      final world = await _world(await _root(), 'a');
      await world.localSpace('Tùng', 'Linh', DateTime(2024));
      await world.save(
        voiceNoteKind,
        voiceNoteData(
          media: '00000000-0000-4000-8000-000000000000$voiceExtension',
          durationMs: 3000,
          waveform: List.filled(48, 20),
        ),
      );
      return world;
    }))!;
    expect(world.list(voiceNoteKind).single.title, voiceNoteTitle);
    await tester.pumpWidget(
      WorldScope(world: world, child: themed(const VoiceOfLovePage())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Voice of Love'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Lời thương'), findsOneWidget);
  });

  test('no Vietnamese text calls the room Widget Studio', () {
    expect(
      File('lib/ui/vi_labels.dart').readAsStringSync(),
      isNot(contains('trong Widget Studio')),
    );
  });

  // TUNG35-miyori-07
  test('photos and videos come from the Android photo picker', () {
    final before = ImagePickerPlatform.instance;
    addTearDown(() => ImagePickerPlatform.instance = before);
    final android = ImagePickerAndroid();
    ImagePickerPlatform.instance = android;
    photoPicker();
    expect(android.useAndroidPhotoPicker, isTrue);
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || file.path.endsWith('photo_picker.dart')) continue;
      if (!file.path.endsWith('.dart')) continue;
      expect(
        file.readAsStringSync(),
        isNot(matches(RegExp(r'\bImagePicker\('))),
        reason: file.path,
      );
    }
  });

  // TUNG35-miyori-09
  testWidgets('a date field has a name for a screen reader', (tester) async {
    _phone(tester);
    final handle = tester.ensureSemantics();
    final world = (await tester.runAsync(() async {
      final world = await _world(await _root(), 'a');
      await world.localSpace('Tùng', 'Linh', DateTime(2024));
      return world;
    }))!;
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: themed(
          const EntryEditor(
            title: 'New coupon',
            kind: couponKind,
            fields: [
              Field('title', 'Coupon title', required: true),
              Field('expiry', 'Expires on', date: true, clearable: true),
            ],
          ),
        ),
      ),
    );
    await _work(tester);
    final date = find.bySemanticsLabel('Hạn dùng');
    expect(
      tester.getSemantics(date),
      isSemantics(
        label: 'Hạn dùng',
        isButton: true,
        isTextField: false,
        hasTapAction: true,
      ),
    );
    tester.semantics.tap(find.semantics.byLabel('Hạn dùng'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await _work(tester);
    expect(tester.getSemantics(date).value, isNotEmpty);
    tester.semantics.tap(find.semantics.byLabel('Xóa hạn dùng'));
    await _work(tester);
    expect(tester.getSemantics(date).value, isEmpty);
    handle.dispose();
  });
}

const _account = '11111111-1111-4111-8111-111111111111';
const _couple = '33333333-3333-4333-8333-333333333333';

CloudPlans _ledger(World world) => CloudPlans(
  vault: world.vault,
  account: _account,
  couple: _couple,
  localOwner: world.me,
  onChanged: () {},
);

extension on Entry {
  Entry get _shared => Entry.fromJson({...toJson(), 'scope': 'shared'});
}

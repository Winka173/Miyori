import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  for (final language in ['en', 'vi']) {
    testWidgets('Settings and the profile editor use $language', (
      tester,
    ) async {
      final world = (await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('miyori-profile');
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
        final profile = world.profile!;
        await world.save('profile', {
          ...profile.data,
          'birthday': '2000-01-01',
        }, id: profile.id);
        await world.setting('language', language);
        return world;
      }))!;
      await tester.pumpWidget(Miyori(world: world, platform: false));
      await tester.pumpAndSettle();
      final vi = language == 'vi';
      await tester.tap(find.byTooltip(vi ? 'Cài đặt' : 'Settings'));
      await tester.pumpAndSettle();
      final title = vi ? 'Chỉnh sửa hồ sơ' : 'Edit profile';
      await tester.tap(find.byTooltip(title));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.text(vi ? 'Tên hiển thị' : 'Display name'), findsOneWidget);
      expect(find.text(vi ? 'Tên người ấy' : 'Partner’s name'), findsOneWidget);
      expect(
        find.byTooltip(
          vi ? 'Xóa ngày sinh (không bắt buộc)' : 'Clear birthday (optional)',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

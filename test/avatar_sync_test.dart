import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/cloud_avatar.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/avatar_art.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/wardrobe.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _peer = '20000000-0000-4000-8000-000000000002';

Future<World> _world() async {
  final dir = await Directory.systemTemp.createTemp('miyori-avatar');
  final vault = await Vault.open(
    databaseFactoryFfi,
    dir.path,
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  addTearDown(() async {
    world.dispose();
    await vault.db.close();
    await dir.delete(recursive: true);
  });
  return world;
}

List<String> _sqlArray(String sql, String field) {
  final match = RegExp(
    "when '$field' then label = any\\(array\\[([^\\]]*)\\]\\)",
  ).firstMatch(sql)!;
  return RegExp("'([a-z0-9]+)'")
      .allMatches(match.group(1)!)
      .map((m) => m.group(1)!)
      .toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('one avatar config', () {
    test('older portrait keys are carried into the wardrobe once', () {
      final legacy = {
        'skin': 3,
        'hair': 4,
        'clothes': 1,
        'face': 2,
        'eyes': 1,
        'headwear': 1,
        'glasses': 3,
        'accessory': 2,
        'expression': 1,
      };
      expect(normalizeAvatar(legacy), {
        'hair': 4,
        'skin': 3,
        'clothes': 1,
        'wearHead': 'beanie',
        'wearFace': 'retroshades',
        'wearNeck': 'scarf',
      });
      // A chosen accessory wins over the legacy one.
      expect(
        normalizeAvatar({...legacy, 'wearHead': 'crown'})['wearHead'],
        'crown',
      );
      // Once migrated, an emptied slot stays empty.
      expect(
        normalizeAvatar({...legacy, avatarMigratedKey: avatarMigratedVersion})
            .containsKey('wearHead'),
        isFalse,
      );
      // Unknown and out-of-range values are dropped, not guessed.
      expect(
        normalizeAvatar({
          'skin': 9,
          'clothes': 1.5,
          'costume': 'spacesuit',
          'pattern': 'none',
          'patternInk': 3,
          'wearFace': 'crown',
        }),
        isEmpty,
      );
      expect(normalizeAvatar(null), isEmpty);
    });

    test('the validator accepts only known wardrobe ids and colours', () {
      final full = {
        'title': avatarTitle,
        'hair': 2,
        'skin': 5,
        'clothes': outfitColors.length - 1,
        'pattern': 'hearts',
        'patternInk': patternInks.length - 1,
        'costume': costumes.last.id,
        'wearHead': 'crown',
        'wearFace': 'roundglasses',
        'wearNeck': 'scarf',
      };
      expect(validAvatar(full), isTrue);
      expect(validAvatar({'title': avatarTitle}), isTrue);
      for (final bad in <Json>[
        {...full, 'title': 'Profile'},
        {...full, 'clothes': outfitColors.length},
        {...full, 'skin': '2'},
        {...full, 'hair': 1.5},
        {...full, 'costume': 'spacesuit'},
        {...full, 'wearHead': 'roundglasses'},
        {...full, 'pattern': 'none'},
        {...full, 'face': 1},
        {...full, 'photo': 'x.jpg'},
      ]) {
        expect(validAvatar(bad), isFalse, reason: '$bad');
      }
      expect(avatarCloudPayload(full), full);
    });

    test('the SQL validator lists the same wardrobe as the app', () {
      final sql = File(
        'supabase/migrations/202612110032_miyori_v3_avatar_sky.sql',
      ).readAsStringSync();
      expect(_sqlArray(sql, 'costume'), [for (final c in costumes) c.id]);
      expect(_sqlArray(sql, 'pattern'), [
        for (final p in chibiPatterns)
          if (p.$1 != 'none') p.$1,
      ]);
      for (final slot in WearSlot.values) {
        expect(_sqlArray(sql, slot.key), [
          for (final w in wears)
            if (w.slot == slot) w.id,
        ], reason: slot.key);
      }
      expect(
        sql,
        contains(
          "when 'clothes' then ${outfitColors.length} else ${patternInks.length} end",
        ),
      );
      expect(sql, contains("when 'hair' then $avatarHairCount"));
      expect(sql, contains("when 'skin' then $avatarSkinCount"));
    });

    test(
      'saving writes the avatar entry and keeps the older profile map',
      () async {
        final world = await _world();
        await world.localSpace(
          'An',
          'Minh',
          DateTime(2025, 2, 1),
          avatar: {'skin': 1, 'headwear': 2, 'eyes': 3},
        );
        // Before any save the older profile map is read through the migration.
        expect(myAvatar(world), {
          ...defaultAvatar('An'),
          'skin': 1,
          'wearHead': 'crown',
        });
        await saveMyAvatar(world, {'skin': 4, 'costume': 'hoodie'});
        final entry = myAvatarEntry(world)!;
        expect(entry.kind, avatarKind);
        expect(entry.isPrivate, isFalse);
        expect(entry.data, {
          'title': avatarTitle,
          'skin': 4,
          'costume': 'hoodie',
        });
        expect(myAvatar(world), {
          ...defaultAvatar('An'),
          'skin': 4,
          'costume': 'hoodie',
        });
        final profile = world.profile!.data['avatar'] as Map;
        expect(profile['eyes'], 3, reason: 'older keys are not lost');
        expect(profile['headwear'], 2);
        expect(profile['costume'], 'hoodie');
        expect(profile[avatarMigratedKey], avatarMigratedVersion);
        // Readers of the older map see the same look (no crown comes back).
        expect({
          ...defaultAvatar('An'),
          ...normalizeAvatar(profile),
        }, myAvatar(world));
        // A second save updates the same entry.
        await saveMyAvatar(world, {'skin': 0});
        expect(world.list(avatarKind), hasLength(1));
        expect(myAvatar(world), {...defaultAvatar('An'), 'skin': 0});
      },
    );

    test('a sparse onboarding profile keeps its preview defaults', () async {
      final world = await _world();
      await world.localSpace(
        'Alex',
        'Sam',
        DateTime(2025),
        avatar: {'skin': 4},
      );
      expect(myAvatar(world), {'hair': 0, 'skin': 4, 'clothes': 3});
      expect(onboardingAvatar({'hair': 2}), {
        'hair': 2,
        'skin': 2,
        'clothes': 4,
      });
    });

    test('the partner look comes from their shared avatar entry', () async {
      final world = await _world();
      await world.localSpace('An', 'Minh', DateTime(2025, 2, 1));
      // Nothing shared yet: the look picked from the partner's name.
      expect(partnerAvatar(world), defaultAvatar(world.partnerName));
      await world.vault.commit(
        entries: [
          Entry(
            id: uuid.v4(),
            kind: avatarKind,
            owner: _peer,
            data: {'title': avatarTitle, 'hair': 2, 'wearNeck': 'lei'},
            updated: DateTime.utc(2026, 12, 1),
            operation: uuid.v4(),
          ),
        ],
      );
      final reopened = World(world.vault);
      await reopened.initialize(tick: false);
      addTearDown(reopened.dispose);
      expect(partnerAvatar(reopened), {
        ...defaultAvatar(reopened.partnerName),
        'hair': 2,
        'wearNeck': 'lei',
      });
      expect(myAvatar(reopened), isNot(contains('wearNeck')));
    });

    test('an avatar shared in parts is completed on its next sync', () async {
      final world = await _world();
      await world.localSpace('An', 'Minh', DateTime(2025, 2, 1));
      Entry shared(Json data) => Entry(
        id: uuid.v4(),
        kind: avatarKind,
        owner: world.me,
        data: {'title': avatarTitle, ...data},
        updated: DateTime.utc(2026, 12, 1),
        operation: uuid.v4(),
      );
      expect(wholeAvatar(shared({'costume': 'x'})), isFalse);
      expect(wholeAvatar(shared({'hair': 0, 'skin': 2})), isFalse);
      // What auto-share stores from then on is whole, whatever was chosen.
      final saved = await saveMyAvatar(world, myAvatar(world)!);
      expect(wholeAvatar(saved), isTrue);
    });
  });

  group('one renderer', () {
    testWidgets('couple portraits draw two painted chibis in every pose', (
      tester,
    ) async {
      for (final pose in avatarPoses) {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                width: 240,
                height: 200,
                child: AvatarArt(
                  config: const {'skin': 3, 'wearHead': 'crown'},
                  other: const {'hair': 2},
                  pose: pose,
                ),
              ),
            ),
          ),
        );
        final chibis = tester.widgetList<Chibi>(find.byType(Chibi)).toList();
        expect(chibis, hasLength(2), reason: pose);
        expect(chibis.first.config['wearHead'], 'crown');
        expect(chibis.last.longHair, isTrue);
        final pair = find.byType(Chibi);
        expect(
          tester.getCenter(pair.first).dy,
          tester.getCenter(pair.last).dy,
          reason: pose,
        );
        for (final box in tester.renderObjectList<RenderBox>(pair)) {
          expect(box.getTransformTo(null).entry(0, 1), 0, reason: pose);
        }
        if (pose == 'Winter') {
          expect(chibis.map((c) => c.costume?.id), everyElement('winter'));
        }
      }
      await tester.pumpWidget(
        const MaterialApp(
          home: SizedBox(
            width: 80,
            height: 80,
            child: AvatarArt(config: {'headwear': 1}),
          ),
        ),
      );
      final single = tester.widget<Chibi>(find.byType(Chibi));
      expect(single.config['wearHead'], 'beanie');
    });

    testWidgets('the exported portrait uses the same sprites', (tester) async {
      await tester.runAsync(() async {
        final image = await renderAvatarImage(
          {
            'skin': 4,
            'clothes': 7,
            'pattern': 'dots',
            'wearFace': 'roundglasses',
          },
          {'hair': 2, 'costume': 'hoodie'},
          'Hugging',
          size: 160,
        );
        expect(image.width, 160);
        final bytes = await image.toByteData();
        image.dispose();
        var painted = 0;
        for (var i = 3; i < bytes!.lengthInBytes; i += 4) {
          if (bytes.getUint8(i) > 0) painted++;
        }
        expect(painted, greaterThan(160 * 160 ~/ 10));
      });
    });
  });
}

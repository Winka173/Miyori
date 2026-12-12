import 'dart:async';

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/cloud_account.dart';
import 'package:miyori/core/cloud_photos.dart';
import 'package:miyori/ui/cloud_photo_gallery.dart';

const _photoId = '10000000-0000-4000-8000-000000000001';

void main() {
  for (final reduceMotion in [false, true]) {
    testWidgets(
      'gallery and viewer share a Hero with Reduce Motion $reduceMotion',
      (tester) async {
        final photos = _GalleryPhotos();
        addTearDown(photos.dispose);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(disableAnimations: reduceMotion),
              child: child!,
            ),
            home: CloudPhotoGallery(_GalleryAccount(photos)),
          ),
        );
        await tester.pumpAndSettle();

        final hero = find.byWidgetPredicate(
          (widget) => widget is Hero && widget.tag == galleryHeroTag(_photoId),
        );
        void expectHero() {
          expect(hero, findsOneWidget);
          final mode = find.ancestor(of: hero, matching: find.byType(HeroMode));
          expect(tester.widget<HeroMode>(mode.first).enabled, !reduceMotion);
        }

        expectHero();
        expect(
          tester.widgetList<Hero>(find.byType(Hero)).map((hero) => hero.tag),
          unorderedEquals(
            photos.gallery.map((photo) => galleryHeroTag(photo.id)),
          ),
        );
        await tester.tap(hero);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        final preview = find.byWidgetPredicate(
          (widget) => widget is Image && widget.semanticLabel == 'Shared photo',
        );
        expect(preview, findsOneWidget);
        expect(
          find.descendant(of: hero, matching: preview),
          reduceMotion ? findsOneWidget : findsNothing,
        );
        await tester.pumpAndSettle();

        expectHero();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        expect(find.byTooltip('Save photo copy'), findsNothing);

        photos.full.complete(im.encodePng(im.Image(width: 20, height: 20)));
        await tester.pumpAndSettle();
        expectHero();
        expect(find.byTooltip('Save photo copy'), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expectHero();
        expect(find.byType(InteractiveViewer), findsNothing);
      },
    );
  }
}

class _GalleryAccount extends Fake implements CloudAccount {
  _GalleryAccount(this.photos);

  @override
  final CloudPhotos photos;

  @override
  Future<void> refresh() async {}
}

class _GalleryPhotos extends Fake with ChangeNotifier implements CloudPhotos {
  final full = Completer<Uint8List>();
  final _thumbnail = im.encodePng(im.Image(width: 10, height: 10));

  @override
  final gallery = [
    for (final id in [_photoId, '10000000-0000-4000-8000-000000000002'])
      CloudPhoto({
        'id': id,
        'caption': '',
        'published_at': '2026-12-11T00:00:00Z',
        'size_bytes': 100,
      }),
  ];

  @override
  int viewers = 0;
  @override
  int? get used => null;
  @override
  int? get limit => null;
  @override
  bool get available => true;
  @override
  bool get loading => false;
  @override
  bool get hasOlder => false;
  @override
  String? get problem => null;
  @override
  Iterable<PhotoUpload> get queue => const [];

  @override
  Future<Uint8List> image(CloudPhoto photo, {bool thumbnail = false}) async =>
      thumbnail ? _thumbnail : full.future;
}

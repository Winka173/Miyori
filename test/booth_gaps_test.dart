import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/composition.dart';
import 'package:miyori/core/destination.dart';
import 'package:miyori/core/print_layers.dart';
import 'package:miyori/ui/booth.dart';
import 'package:miyori/ui/print_layers_editor.dart';

const _session = '11223344-1122-1122-1122-000000000002';

/// The pre-doodle reader, kept verbatim to prove older builds skip doodles.
List<String> _legacyRead(Object? value) => [
  if (value is List)
    for (final item in value.whereType<Map>().take(maxPrintLayers))
      if (item['text'] case final String text when text.trim().isNotEmpty) text,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('doodle print layers', () {
    const doodle = PrintLayer.doodle([
      PrintStroke(
        [Offset(.2, .5), Offset(.5, .5), Offset(.8, .5)],
        color: Color(0xff112233),
        width: .05,
      ),
    ]);

    test('round-trip as JSON and stay invisible to older readers', () {
      final stored = [
        const PrintLayer('Hello').toJson(),
        doodle.toJson(),
        {'type': 'hologram', 'text': 'from a newer app'},
      ];
      expect(stored[1].containsKey('text'), isFalse);
      final layers = PrintLayer.read(stored);
      expect(layers, hasLength(2));
      expect(layers.first.text, 'Hello');
      expect(layers.last.doodle, isTrue);
      final stroke = layers.last.strokes.single;
      expect(stroke.points, hasLength(3));
      expect(stroke.color, const Color(0xff112233));
      expect(stroke.width, maxDoodleWidth);
      expect(_legacyRead(stored), ['Hello', 'from a newer app']);
      expect(_legacyRead([doodle.toJson()]), isEmpty);
    });

    test('reject malformed strokes and cap their size', () {
      final layers = PrintLayer.read([
        {'type': 'doodle', 'strokes': 'nope'},
        {
          'type': 'doodle',
          'strokes': [
            {
              'points': [.1, 'x'],
            },
          ],
        },
        {
          'type': 'doodle',
          'scale': 99,
          'strokes': [
            for (var s = 0; s < maxDoodleStrokes + 5; s++)
              {
                'points': [for (var i = 0; i < 1000; i++) i / 1000],
                'width': -4,
              },
          ],
        },
      ]);
      expect(layers, hasLength(1));
      final layer = layers.single;
      expect(layer.scale, .23);
      expect(layer.strokes.length, lessThanOrEqualTo(maxDoodleStrokes));
      expect(
        layer.strokes.every((s) => s.points.length <= maxStrokePoints),
        isTrue,
      );
      expect(
        layer.strokes.fold(0, (n, s) => n + s.points.length),
        lessThanOrEqualTo(maxDoodlePoints),
      );
      expect(layer.strokes.first.width, minDoodleWidth);
    });

    test('paint, hit-test and map points back into stroke space', () async {
      const size = Size(200, 300);
      final recorder = ui.PictureRecorder();
      paintPrintLayers(Canvas(recorder), size, [doodle]);
      final image = await recorder.endRecording().toImage(200, 300);
      final bytes = (await image.toByteData())!;
      int alpha(int x, int y) => bytes.getUint8((y * 200 + x) * 4 + 3);
      expect(alpha(100, 150), greaterThan(200));
      expect(alpha(100, 30), 0);
      image.dispose();

      expect(hitPrintLayer(const Offset(100, 150), size, [doodle]), 0);
      expect(hitPrintLayer(const Offset(100, 20), size, [doodle]), isNull);

      final moved = doodle.copyWith(x: .6, scale: .13);
      expect(moved.doodle, isTrue);
      final local = doodlePoint(moved, const Offset(120, 150), size);
      expect(local.dx, closeTo(.5, 1e-9));
      expect(local.dy, closeTo(.5, 1e-9));
    });

    testWidgets('draw mode adds a doodle layer from a finger stroke', (
      tester,
    ) async {
      final backdrop = Uint8List.fromList(
        im.encodePng(im.Image(width: 4, height: 6)),
      );
      List<PrintLayer>? latest;
      await tester.pumpWidget(
        MaterialApp(
          home: PrintLayersEditor(
            backdrop: backdrop,
            printSize: const Size(400, 600),
            layers: const [],
            onChange: (layers, _) => latest = layers,
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Doodle').last);
      await tester.pumpAndSettle();
      expect(find.text('Done drawing'), findsOneWidget);
      await tester.timedDrag(
        find.byKey(const ValueKey('print-layer-canvas')),
        const Offset(80, 40),
        const Duration(milliseconds: 300),
      );
      await tester.pump();
      expect(latest, hasLength(1));
      expect(latest!.single.doodle, isTrue);
      expect(latest!.single.strokes.single.points.length, greaterThan(2));
      await tester.tap(find.text('Undo last stroke'));
      await tester.pump();
      expect(latest, isEmpty);
    });
  });

  group('anniversary edition', () {
    final anniversary = templates.firstWhere(
      (t) => t.name == anniversaryTemplate,
    );
    final otherPlus = templates.firstWhere(
      (t) => t.plus && t.name != anniversaryTemplate,
    );

    test('is free within three days of the yearly anniversary', () {
      expect(nearAnniversary('2024-12-12', DateTime(2026, 12, 10)), isTrue);
      expect(nearAnniversary('2024-12-12', DateTime(2026, 12, 15)), isTrue);
      expect(nearAnniversary('2024-12-12', DateTime(2026, 12, 16)), isFalse);
      expect(nearAnniversary('2020-01-01', DateTime(2026, 12, 30)), isTrue);
      expect(nearAnniversary('2020-02-29', DateTime(2027, 2, 26)), isTrue);
      // The start day itself is not an anniversary.
      expect(nearAnniversary('2026-12-10', DateTime(2026, 12, 11)), isFalse);
      expect(nearAnniversary('', DateTime(2026, 12, 11)), isFalse);

      final near = DateTime(2026, 12, 10);
      final far = DateTime(2026, 6, 1);
      bool open(PrintTemplate t, DateTime now, {bool premium = false}) =>
          templateUnlocked(t, premium: premium, start: '2024-12-12', now: now);
      expect(open(anniversary, near), isTrue);
      expect(open(anniversary, far), isFalse);
      expect(open(anniversary, far, premium: true), isTrue);
      expect(open(otherPlus, near), isFalse);
      expect(open(templates.first, far), isTrue);
    });
  });

  group('camera and capture', () {
    test('classifies camera failures', () {
      expect(
        cameraIssueFor(CameraException('CameraAccessDenied', null)),
        CameraIssue.denied,
      );
      expect(
        cameraIssueFor(
          CameraException('CameraAccessDenied', null),
          rationale: false,
        ),
        CameraIssue.blocked,
      );
      expect(
        cameraIssueFor(CameraException('CameraAccessDeniedWithoutPrompt', '')),
        CameraIssue.blocked,
      );
      expect(
        cameraIssueFor(CameraException('CameraAccessRestricted', '')),
        CameraIssue.restricted,
      );
      expect(cameraIssueFor(MissingPluginException()), CameraIssue.unavailable);
      expect(cameraIssueFor(StateError('x')), CameraIssue.failed);
      expect({
        for (final issue in CameraIssue.values) cameraIssueMessage(issue),
      }, hasLength(CameraIssue.values.length));
    });

    test('offers 3, 5 and 10 second countdowns or none', () {
      expect(boothTimers, [3, 5, 10, 0]);
      expect(boothTimers.map(boothTimerLabel).toSet(), hasLength(4));
      expect(guidePoseFor('Make a heart with your hands'), GuidePose.heart);
      expect(guidePoseFor('Hold hands across the frame'), GuidePose.hands);
      expect(guidePoseFor('Matching smiles'), GuidePose.portrait);
    });

    test('the resend link opens the shared shoot', () {
      final link = const AppDestination(
        Destination.cloudBooth,
        target: _session,
      ).link;
      expect(AppDestination.parse(link)?.kind, Destination.cloudBooth);
      expect(AppDestination.parse(link)?.target, _session);
    });

    testWidgets('a blocked camera offers Settings and a photo instead', (
      tester,
    ) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final booth = <String>[];
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/camera'),
        (call) async => switch (call.method) {
          'availableCameras' => [
            {'name': '1', 'lensFacing': 'front', 'sensorOrientation': 270},
          ],
          'create' => throw PlatformException(code: 'CameraAccessDenied'),
          _ => null,
        },
      );
      messenger.setMockMethodCallHandler(const MethodChannel('miyori/booth'), (
        call,
      ) async {
        booth.add(call.method);
        return call.method == 'cameraRationale' ? false : true;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/camera'),
          null,
        );
        messenger.setMockMethodCallHandler(
          const MethodChannel('miyori/booth'),
          null,
        );
      });
      await tester.pumpWidget(
        const MaterialApp(
          home: CameraFrame(
            instruction: 'Make a heart',
            partnerSide: PartnerSide.right,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(cameraIssueMessage(CameraIssue.blocked)),
        findsOneWidget,
      );
      expect(find.text('Use a photo instead'), findsOneWidget);
      expect(find.text('Take photo'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.ancestor(
                of: find.text('Take photo'),
                matching: find.byWidgetPredicate((w) => w is FilledButton),
              ),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Open settings'));
      await tester.pump();
      expect(booth, ['cameraRationale', 'openSettings']);
    });

    testWidgets('a device without cameras explains it', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/camera'),
        (call) async => call.method == 'availableCameras' ? [] : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/camera'),
          null,
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(home: CameraFrame(instruction: 'Smile')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(cameraIssueMessage(CameraIssue.unavailable)),
        findsOneWidget,
      );
      expect(find.text('Open settings'), findsNothing);
      expect(find.text('Use a photo instead'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('booth-timer')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is CheckedPopupMenuItem<int> && w.value == 10,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('10-second timer'), findsOneWidget);
    });
  });
}

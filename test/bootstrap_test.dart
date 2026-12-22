import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/main.dart';

void main() {
  testWidgets('A slow vault shows splash progress after three seconds', (
    tester,
  ) async {
    const storage = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    final blocked = Completer<void>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(storage, (
      call,
    ) async {
      // The legacy key is deleted beside the first read, not before it.
      expect(call.method, anyOf('delete', 'read'));
      await blocked.future;
      throw PlatformException(code: 'test-vault-error');
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        storage,
        null,
      );
    });

    await tester.pumpWidget(const Bootstrap());
    expect(find.text('Miyori'), findsOneWidget);
    final progress = find.byType(CircularProgressIndicator);
    await tester.pump(const Duration(milliseconds: 2999));
    expect(progress, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(progress, findsOneWidget);

    blocked.complete();
    await tester.pumpAndSettle();
    expect(progress, findsNothing);
    expect(find.text('Try again'), findsOneWidget);
  });
}

import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/cloud_account.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/cloud_account_deletion.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show OAuthProvider;

void main() {
  sqfliteFfiInit();

  test(
    'clearing an account removes only its downloaded cloud data and queues',
    () async {
      final directory = await Directory.systemTemp.createTemp('miyori-delete-');
      final vault = await Vault.open(
        databaseFactoryFfi,
        directory.path,
        SecretKey(newKey()),
      );
      addTearDown(() async {
        await vault.db.close();
        await directory.delete(recursive: true);
      });
      await vault.commit(
        settings: const {
          'v3-cloud/owner/room/row/a': 'download',
          'v3-photos/owner/room/jobs/a': 'upload',
          'v3-booth/owner/room/bytes/a': 'photo',
          'v3-love/owner/room/a': 'ping',
          'v3-questions/owner/room/a': 'answer',
          'v3-push/owner': true,
          'v3-booth/owner-other/room/a': 'unrelated account',
          'v3-push/partner': true,
          'theme': 'Light',
        },
      );

      await vault.clearCloudAccount('owner');
      await vault.clearCloudAccount('owner');
      expect(await vault.settingsWithPrefix('v3-booth/'), {
        'v3-booth/owner-other/room/a': 'unrelated account',
      });
      expect(await vault.settingsWithPrefix('v3-push/'), {
        'v3-push/partner': true,
      });
      for (final module in ['cloud', 'photos', 'love', 'questions']) {
        expect(await vault.settingsWithPrefix('v3-$module/owner/'), isEmpty);
      }
      expect(await vault.setting('theme', ''), 'Light');
    },
  );

  testWidgets('Google accounts are prompted to confirm with Google', (
    tester,
  ) async {
    await _pumpDeletion(tester, _FakeCloudAccount(OAuthProvider.google));

    expect(
      find.widgetWithText(FilledButton, 'Confirm with Google'),
      findsOneWidget,
    );
    expect(
      find.text('Sign in with Google again to confirm it is you.'),
      findsOneWidget,
    );
    expect(find.text('Send email code'), findsNothing);
  });

  testWidgets('Google confirmation is localized in Vietnamese', (tester) async {
    await _pumpDeletion(
      tester,
      _FakeCloudAccount(OAuthProvider.google),
      locale: const Locale('vi'),
    );

    expect(
      find.widgetWithText(FilledButton, 'Xác nhận bằng Google'),
      findsOneWidget,
    );
    expect(
      find.text('Đăng nhập lại bằng Google để xác nhận đó là bạn.'),
      findsOneWidget,
    );
  });

  testWidgets('a failed Google deletion request shows a neutral error', (
    tester,
  ) async {
    final account = _FakeCloudAccount(OAuthProvider.google);
    await _pumpDeletion(tester, account);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm with Google'));
    await tester.pumpAndSettle();
    expect(account.reauthenticatedWith, OAuthProvider.google);

    await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
    await tester.pumpAndSettle();
    expect(
      find.text('Permanently delete your Miyori account?'),
      findsOneWidget,
    );
    final confirm = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Delete account'),
    );
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'The request could not be confirmed. Check its status or confirm again.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a second account on the phone is really deleted', (
    tester,
  ) async {
    final account = _FakeCloudAccount(OAuthProvider.google)
      ..oldReceipt = 'the-first-account'
      ..sent = [];
    await _pumpDeletion(tester, account);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm with Google'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Delete account'),
      ),
    );
    await tester.pumpAndSettle();
    expect(account.sent, hasLength(1));
    expect(account.sent, isNot(contains('the-first-account')));
  });

  testWidgets('email accounts request and verify an email code', (
    tester,
  ) async {
    final account = _FakeCloudAccount(null);
    await _pumpDeletion(tester, account);

    expect(find.text('Confirm with Google'), findsNothing);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Send email code'));
    await tester.pumpAndSettle();

    final codeField = find.widgetWithText(TextField, 'Email verification code');
    expect(codeField, findsOneWidget);
    await tester.enterText(codeField, '123456');
    await tester.pumpAndSettle();
    final verify = find.widgetWithText(FilledButton, 'Verify email code');
    await tester.ensureVisible(verify);
    await tester.tap(verify);
    await tester.pumpAndSettle();

    expect(account.verifiedCode, '123456');
    expect(find.widgetWithText(FilledButton, 'Delete account'), findsOneWidget);
  });
}

Future<void> _pumpDeletion(
  WidgetTester tester,
  _FakeCloudAccount account, {
  Locale locale = const Locale('en'),
}) async {
  addTearDown(account.dispose);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('vi')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: CloudAccountDeletion(account),
    ),
  );
  await tester.pumpAndSettle();
}

class _FakeCloudAccount extends ChangeNotifier implements CloudAccount {
  _FakeCloudAccount(this.oauthProvider);

  @override
  final OAuthProvider? oauthProvider;

  OAuthProvider? reauthenticatedWith;
  String? verifiedCode;

  @override
  String get email => 'miyori@example.com';

  @override
  bool get signedIn => true;

  @override
  bool get needsFactor => false;

  /// What an earlier account's deletion left on this phone.
  String? oldReceipt;

  /// The receipts sent, once requests succeed.
  List<String>? sent;

  @override
  Future<String?> deletionReceipt() async => oldReceipt;

  @override
  Future<bool> signInWith(OAuthProvider provider) async {
    reauthenticatedWith = provider;
    return true;
  }

  @override
  Future<String> deleteAccount(String receipt) async {
    final sent = this.sent;
    if (sent == null) throw StateError('Deletion request failed');
    sent.add(receipt);
    return 'queued';
  }

  @override
  Future<void> requestDeletionCode() async {}

  @override
  Future<void> verifyDeletionCode(String code) async {
    verifiedCode = code;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

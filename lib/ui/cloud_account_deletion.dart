import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show OAuthProvider;

import '../core/cloud_account.dart';
import '../core/domain.dart';
import 'cloud_security.dart';
import 'design.dart';
import 'forms.dart';
import 'strings.dart';

class CloudAccountDeletion extends StatefulWidget {
  const CloudAccountDeletion(this.account, {super.key});

  final CloudAccount account;

  @override
  State<CloudAccountDeletion> createState() => _CloudAccountDeletionState();
}

class _CloudAccountDeletionState extends State<CloudAccountDeletion> {
  final _code = TextEditingController();
  bool _working = true;
  bool _sent = false;
  bool _verified = false;
  String? _receipt;
  String? _status;
  String? _message;

  CloudAccount get _account => widget.account;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    // The stored receipt is an earlier account's: this phone is signed in
    // again, and a request ends the sign-in. Sending it once more would be
    // answered with that old deletion, and this account would stay.
    if (!_account.signedIn) {
      _receipt = await _account.deletionReceipt().catchError(
        (Object _) => null,
      );
    }
    if (!mounted) return;
    setState(() => _working = false);
    if (_receipt != null) await _refreshStatus();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() operation, String error) async {
    if (_working) return;
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      await operation();
    } catch (_) {
      if (mounted) setState(() => _message = error);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _refreshStatus() => _run(() async {
    final receipt = _receipt;
    if (receipt == null) return;
    _status = await _account.deletionStatus(receipt);
  }, 'Deletion status could not be checked. Try again.');

  Future<void> _sendCode() => _run(() async {
    await _account.requestDeletionCode();
    if (!mounted) return;
    _code.clear();
    _sent = true;
  }, 'The email code could not be sent. Wait a moment and try again.');

  // Google and Apple accounts confirm with a fresh provider sign-in. The
  // server accepts it for 10 minutes; the browser returns to the app.
  Future<void> _reauthenticate(OAuthProvider provider) => _run(() async {
    if (!await _account.signInWith(provider)) {
      throw const FormatException('Could not open the sign-in page.');
    }
    if (mounted) _verified = true;
  }, 'Could not open the sign-in page.');

  Future<void> _verifyEmail() => _run(() async {
    await _account.verifyDeletionCode(_code.text.trim());
    if (!mounted) return;
    _code.clear();
    _verified = true;
  }, 'The email code is incorrect or has expired.');

  Future<void> _delete() async {
    if (!await confirm(
      context,
      'Permanently delete your Miyori account?',
      'Your cloud spaces and shared cloud content will be deleted. Your partner will lose access to those spaces.',
      'Delete account',
    )) {
      return;
    }
    if (!mounted) return;
    await _run(
      () async {
        final receipt = _receipt ??= uuid.v4();
        _status = await _account.deleteAccount(receipt);
      },
      _account.oauthProvider == null
          ? 'The request could not be confirmed. Check its status or request a new email code.'
          : 'The request could not be confirmed. Check its status or confirm again.',
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _account,
    builder: (context, _) {
      final hasRequest = _status == 'queued' || _status == 'completed';
      final error = Theme.of(context).colorScheme.error;
      return Frame(
        title: 'Delete account',
        localizeTitle: true,
        children: [
          if (hasRequest) ...[
            Icon(
              _status == 'completed'
                  ? Icons.check_circle_outline
                  : Icons.schedule,
              size: 38,
            ),
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: LocalizedText(
                _status == 'completed' ? 'Account deletion completed.' : 'Account deletion is in progress. Cloud access has ended.',
              ),
            ),
          ] else ...[
            const LocalizedText(
              'Deleting your Miyori account removes your cloud spaces, shared content, notifications and profile.',
            ),
            const SizedBox(height: 12),
            const LocalizedText(
              'Entries saved on this device and copies already exported can remain. Device data can be erased in Settings.',
            ),
            const SizedBox(height: 12),
            const LocalizedText(
              'Manage any active subscription in your app store.',
            ),
          ],
          if (_working)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(
                semanticsLabel: context.miyoriLabel('Working…'),
              ),
            ),
          if (_message case final message?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Semantics(liveRegion: true, child: LocalizedText(message)),
            ),
          if (!hasRequest && _account.signedIn)
            if (_account.oauthProvider case final provider?) ...[
              const SizedBox(height: 20),
              if (_account.email case final email?) Text(email),
              const SizedBox(height: 8),
              LocalizedText(
                provider == OAuthProvider.apple
                    ? 'Sign in with Apple again to confirm it is you.'
                    : 'Sign in with Google again to confirm it is you.',
              ),
              const SizedBox(height: 8),
              if (!_verified)
                FilledButton(
                  onPressed: _working ? null : () => _reauthenticate(provider),
                  child: LocalizedText(
                    provider == OAuthProvider.apple
                        ? 'Confirm with Apple'
                        : 'Confirm with Google',
                  ),
                )
              else if (_account.needsFactor)
                FilledButton(
                  onPressed: _working
                      ? null
                      : () => _run(
                          () => verifyCloudFactor(context, _account),
                          'Authenticator verification failed. Try again.',
                        ),
                  child: const LocalizedText('Verify with your authenticator'),
                )
              else ...[
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: error),
                  onPressed: _working ? null : _delete,
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: const LocalizedText('Delete account'),
                ),
                TextButton(
                  onPressed: _working ? null : () => _reauthenticate(provider),
                  child: LocalizedText(
                    provider == OAuthProvider.apple
                        ? 'Confirm with Apple again'
                        : 'Confirm with Google again',
                  ),
                ),
              ],
            ] else if (_account.email != null) ...[
              const SizedBox(height: 20),
              if (!_verified) ...[
                Text(_account.email!),
                if (_sent) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _code,
                    enabled: !_working,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: context.miyoriLabel('Email verification code'),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) {
                      if (_code.text.length == 6) _verifyEmail();
                    },
                  ),
                  FilledButton(
                    onPressed: _working || _code.text.length != 6
                        ? null
                        : _verifyEmail,
                    child: const LocalizedText('Verify email code'),
                  ),
                ],
                OutlinedButton(
                  onPressed: _working ? null : _sendCode,
                  child: LocalizedText(
                    _sent ? 'Resend code' : 'Send email code',
                  ),
                ),
              ] else if (_account.needsFactor)
                FilledButton(
                  onPressed: _working
                      ? null
                      : () => _run(
                          () => verifyCloudFactor(context, _account),
                          'Authenticator verification failed. Try again.',
                        ),
                  child: const LocalizedText('Verify with your authenticator'),
                )
              else ...[
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: error),
                  onPressed: _working ? null : _delete,
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: const LocalizedText('Delete account'),
                ),
                TextButton(
                  onPressed: _working
                      ? null
                      : () {
                          setState(() => _verified = false);
                          _sendCode();
                        },
                  child: const LocalizedText('Send a new email code'),
                ),
              ],
            ],
          if (_status == 'unknown')
            const LocalizedText(
              'No deletion request was found for this receipt.',
            ),
          if (_receipt != null && _status != 'completed')
            TextButton(
              onPressed: _working ? null : _refreshStatus,
              child: const LocalizedText('Check deletion status'),
            ),
        ],
      );
    },
  );
}

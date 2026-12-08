import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Factor;

import '../core/cloud_account.dart';
import 'design.dart';
import 'forms.dart';
import 'strings.dart';

class CloudSecurity extends StatefulWidget {
  const CloudSecurity(this.account, {super.key});
  final CloudAccount account;

  @override
  State<CloudSecurity> createState() => _CloudSecurityState();
}

class CloudDevices extends StatefulWidget {
  const CloudDevices(this.account, {super.key});
  final CloudAccount account;

  @override
  State<CloudDevices> createState() => _CloudDevicesState();
}

class _CloudDevicesState extends State<CloudDevices> {
  late Future<List<CloudDeviceSession>> _sessions = widget.account
      .deviceSessions();
  bool _busy = false;

  Future<void> _revoke() async {
    if (_busy) return;
    if (!await confirm(
          context,
          'Sign out other devices?',
          'The other devices will need to sign in again to open your cloud space.',
          'Sign out other devices',
        ) ||
        !mounted ||
        _busy) {
      return;
    }
    setState(() => _busy = true);
    await protect(context, () async {
      final sessions = await widget.account.signOutOtherDevices();
      if (!mounted) return;
      setState(() => _sessions = Future.value(sessions));
      if (sessions.length == 1) note(context, 'Other devices signed out.');
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Frame(
    title: 'Signed-in devices',
    localizeTitle: true,
    children: [
      FutureBuilder<List<CloudDeviceSession>>(
        future: _sessions,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return OutlinedButton(
              onPressed: () =>
                  setState(() => _sessions = widget.account.deviceSessions()),
              child: const LocalizedText('Try again'),
            );
          }
          final sessions = snapshot.data;
          if (sessions == null) return const LinearProgressIndicator();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in sessions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    item.current ? Icons.smartphone : Icons.devices,
                  ),
                  title: LocalizedText(
                    item.current
                        ? 'This device'
                        : switch (item.device) {
                            'android' => 'Android device',
                            'ios' => 'Apple device',
                            'browser' => 'Browser',
                            _ => 'Other device',
                          },
                  ),
                  subtitle: Text(
                    '${context.miyoriLabel('Signed in')} · ${displayLocalMoment(context, item.signedIn)}\n'
                    '${context.miyoriLabel('Last active')} · ${displayLocalMoment(context, item.lastActive)}',
                  ),
                ),
              if (sessions.length > 1)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _revoke,
                  icon: const Icon(Icons.logout),
                  label: const LocalizedText('Sign out other devices'),
                ),
            ],
          );
        },
      ),
    ],
  );
}

class _CloudSecurityState extends State<CloudSecurity> {
  late Future<List<Factor>> _factors = widget.account.factorList();
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await protect(context, action);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _enroll() async {
    final enrollment = await widget.account.enrollFactor();
    final totp = enrollment.totp;
    if (!mounted || totp == null) return;
    final code = await _factorCode(context, secret: totp.secret, uri: totp.uri);
    if (!mounted) return;
    if (code == null) {
      await widget.account.removeFactor(enrollment.id);
      return;
    }
    await widget.account.verifyFactor(enrollment.id, code);
    if (mounted) setState(() => _factors = widget.account.factorList());
  }

  @override
  Widget build(BuildContext context) => Frame(
    title: 'Two-step verification',
    localizeTitle: true,
    children: [
      const LocalizedText(
        'Protect your cloud space with a code from an authenticator app.',
      ),
      const SizedBox(height: 8),
      const LocalizedText(
        'Add a second authenticator on another device for recovery. Keep access to at least one authenticator.',
      ),
      FutureBuilder<List<Factor>>(
        future: _factors,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return TextButton(
              onPressed: () =>
                  setState(() => _factors = widget.account.factorList()),
              child: const LocalizedText('Try again'),
            );
          }
          final factors = snapshot.data;
          if (factors == null) return const LinearProgressIndicator();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, factor) in factors.indexed)
                ListTile(
                  title: Text(
                    '${context.miyoriLabel('Authenticator')} ${index + 1}',
                  ),
                  trailing: TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            if (!await confirm(
                              context,
                              'Remove this authenticator?',
                              'This device will no longer work for two-step verification.',
                              'Remove',
                            )) {
                              return;
                            }
                            await widget.account.removeFactor(factor.id);
                            if (mounted) {
                              setState(
                                () => _factors = widget.account.factorList(),
                              );
                            }
                          }),
                    child: const LocalizedText('Remove'),
                  ),
                ),
              FilledButton.icon(
                onPressed: _busy ? null : () => _run(_enroll),
                icon: const Icon(Icons.add),
                label: const LocalizedText('Add authenticator'),
              ),
            ],
          );
        },
      ),
    ],
  );
}

Future<void> verifyCloudFactor(
  BuildContext context,
  CloudAccount account,
) async {
  final factors = await account.factorList();
  if (!context.mounted) return;
  if (factors.isEmpty) {
    throw const FormatException(
      'No authenticator is available for this account.',
    );
  }
  final factor = factors.length == 1
      ? factors.single
      : await showDialog<Factor>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const LocalizedText('Choose an authenticator'),
            children: [
              for (final (index, factor) in factors.indexed)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, factor),
                  child: Text(
                    '${context.miyoriLabel('Authenticator')} ${index + 1}',
                  ),
                ),
            ],
          ),
        );
  if (factor == null || !context.mounted) return;
  final code = await _factorCode(context);
  if (code != null) await account.verifyFactor(factor.id, code);
}

Future<String?> _factorCode(
  BuildContext context, {
  String? secret,
  String? uri,
}) => showDialog<String>(
  context: context,
  barrierDismissible: false,
  builder: (context) => _AuthenticatorDialog(secret, uri),
);

class _AuthenticatorDialog extends StatefulWidget {
  const _AuthenticatorDialog(this.secret, this.uri);
  final String? secret, uri;
  @override
  State<_AuthenticatorDialog> createState() => _AuthenticatorDialogState();
}

class _AuthenticatorDialogState extends State<_AuthenticatorDialog> {
  final _controller = TextEditingController();
  bool _reveal = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: LocalizedText(
      widget.uri == null
          ? 'Verify with your authenticator'
          : 'Set up an authenticator',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.uri case final uri?) ...[
            const LocalizedText(
              'Scan this QR code with your authenticator app, or enter the setup key.',
            ),
            QrImageView(
              data: uri,
              backgroundColor: Colors.white,
              size: 185,
              semanticsLabel: context.miyoriLabel(
                'Authenticator setup QR code',
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _reveal = !_reveal),
              child: LocalizedText(
                _reveal ? 'Hide setup key' : 'Show setup key',
              ),
            ),
            if (_reveal && widget.secret != null)
              SelectableText(widget.secret!),
          ],
          TextField(
            controller: _controller,
            autofocus: widget.uri == null,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: context.miyoriLabel('Authenticator code'),
              counterText: '',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const LocalizedText('Cancel'),
      ),
      FilledButton(
        onPressed: _controller.text.length == 6
            ? () => Navigator.pop(context, _controller.text)
            : null,
        child: const LocalizedText('Verify code'),
      ),
    ],
  );
}

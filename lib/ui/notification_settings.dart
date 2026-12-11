import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/cloud_alerts.dart';
import '../core/notification_prefs.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'strings.dart';

/// Notification categories, lock-screen previews and quiet hours. Guests keep
/// them on this device; a signed-in account syncs them to every device and
/// the push dispatcher applies them when it sends.
class NotificationSettings extends StatefulWidget {
  const NotificationSettings({super.key, this.alerts});

  /// Overrides the signed-in account's alerts, for tests.
  final CloudAlerts? alerts;

  @override
  State<NotificationSettings> createState() => _NotificationSettingsState();
}

class _NotificationSettingsState extends State<NotificationSettings> {
  bool _busy = false;
  bool _loaded = false;

  CloudAlerts? get _alerts {
    final alerts = widget.alerts ?? CloudScope.maybeOf(context)?.alerts;
    return alerts != null && alerts.signedIn ? alerts : null;
  }

  static String _zone() {
    try {
      return tz.local.name;
    } catch (_) {
      return 'UTC';
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final alerts = _alerts;
    if (alerts == null) return;
    // Server values win when the account has saved settings before.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _run(() => alerts.loadSettings(zone: _zone()));
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    await protect(context, action);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save(NotificationPrefs next) => _run(() async {
    final world = WorldScope.of(context);
    final alerts = _alerts;
    if (alerts != null) {
      await alerts.saveSettings(next, _zone());
    } else {
      for (final entry in next.toSettings().entries) {
        await world.setting(entry.key, entry.value);
      }
    }
  });

  Future<int?> _time(String help, int initial) async {
    final picked = await showTimePicker(
      context: context,
      helpText: context.miyoriLabel(help),
      initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
    );
    return picked == null ? null : picked.hour * 60 + picked.minute;
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final alerts = _alerts;
    final prefs = NotificationPrefs.fromSettings(world.preferences);
    final scheme = Theme.of(context).colorScheme;
    String clock(int minutes) =>
        TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context);
    final stored = world.preferences;
    final start = prefs.quietStart ?? (stored['quietStart'] as int? ?? 1320);
    final end = prefs.quietEnd ?? (stored['quietEnd'] as int? ?? 480);
    return Frame(
      title: 'Notifications',
      localizeTitle: true,
      children: [
        Panel(
          child: Row(
            children: [
              Icon(
                alerts == null ? Icons.phone_android : Icons.cloud_done,
                color: scheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LocalizedText(
                  alerts == null
                      ? 'Saved on this device. Sign in to use the same choices on every device.'
                      : 'Synced with your account. Partner notifications follow these choices on every device.',
                ),
              ),
              if (_busy)
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ),
        const Section('What can notify you', localize: true),
        for (final category in noticeCategories)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: LocalizedText(noticeCategoryLabel(category)),
            subtitle: LocalizedText(noticeCategoryHint(category)),
            value: prefs.allows(category),
            onChanged: category == securityCategory || _busy
                ? null
                : (on) => _save(
                    prefs.copyWith(
                      muted: on
                          ? ({...prefs.muted}..remove(category))
                          : {...prefs.muted, category},
                    ),
                  ),
          ),
        const Section('Lock-screen previews', localize: true),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: LocalizedText('Generic')),
            ButtonSegment(value: true, label: LocalizedText('Safe preview')),
          ],
          selected: {prefs.safePreview},
          onSelectionChanged: _busy
              ? null
              : (choice) => _save(prefs.copyWith(safePreview: choice.single)),
        ),
        const SizedBox(height: 8),
        LocalizedText(
          prefs.safePreview
              ? 'Names the kind of update, such as a Love Ping. Never shows messages, answers, moods, places or private entries.'
              : 'Shows only that your shared space has an update.',
        ),
        const Section('Quiet hours', localize: true),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const LocalizedText('Pause notifications at night'),
          subtitle: const LocalizedText(
            'Uses this phone’s time zone. Notifications wait until quiet hours end. Security notices still arrive.',
          ),
          value: prefs.quiet,
          onChanged: _busy
              ? null
              : (on) => _save(
                  on
                      ? prefs.copyWith(quietHours: (start, end))
                      : prefs.copyWith(clearQuiet: true),
                ),
        ),
        if (prefs.quiet) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('Quiet hours start'),
            trailing: Text(clock(prefs.quietStart!)),
            onTap: _busy
                ? null
                : () async {
                    final value = await _time(
                      'Quiet hours start',
                      prefs.quietStart!,
                    );
                    if (value == null || !context.mounted) return;
                    if (value == prefs.quietEnd) {
                      note(context, 'Choose different start and end times.');
                      return;
                    }
                    await _save(
                      prefs.copyWith(quietHours: (value, prefs.quietEnd!)),
                    );
                  },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('Quiet hours end'),
            trailing: Text(clock(prefs.quietEnd!)),
            onTap: _busy
                ? null
                : () async {
                    final value = await _time(
                      'Quiet hours end',
                      prefs.quietEnd!,
                    );
                    if (value == null || !context.mounted) return;
                    if (value == prefs.quietStart) {
                      note(context, 'Choose different start and end times.');
                      return;
                    }
                    await _save(
                      prefs.copyWith(quietHours: (prefs.quietStart!, value)),
                    );
                  },
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}

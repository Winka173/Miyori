import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/checkin_streak.dart';
import '../core/diagnostics.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'haptics.dart';
import 'paywall.dart' show PremiumScope;
import 'strings.dart';

const helpTopics = <(String, IconData, String)>[
  (
    'Pairing',
    Icons.favorite_border,
    'Without an account, you and your partner exchange encrypted .miyori files in Backup & transfer. With Our cloud space, one of you creates an invite code and the other enters it. A space pairs with one partner at a time.',
  ),
  (
    'Sync',
    Icons.sync,
    'Your space lives on this device first. Imports merge edits by their history, not by clock time, and edits that clash are shown for you to choose. Cloud space only syncs the items you choose to share there.',
  ),
  (
    'Permissions',
    Icons.verified_user_outlined,
    'Miyori asks for photos, camera, notifications or location only when you use a feature that needs them. You can change these at any time in your device settings.',
  ),
  (
    'Scheduled items and the device clock',
    Icons.schedule,
    'Reminders, sealed letters and time capsules on this device follow its clock and time zone. Reminders are saved on each device, so your partner sets their own. If the device clock is wrong, items can remind or open at the wrong time.',
  ),
  (
    'Purchases',
    Icons.auto_awesome_outlined,
    'Miyori Plus is a one-time Lifetime purchase through your app store. Use Restore purchases on a new device. Plus stays unlocked offline based on the last purchase this device verified.',
  ),
  (
    'Export and deletion',
    Icons.folder_copy_outlined,
    'Backup & transfer saves encrypted copies that you control. Erase device data removes your space from this device. If you use Cloud space, you can delete your account from Our cloud space. Files you exported stay wherever you saved them.',
  ),
  (
    'Platform limits',
    Icons.phone_android_outlined,
    'Android is fully supported. On iPhone, widgets and sharing into Miyori are still being tested. Widgets hide details while app lock is on, and some devices delay reminders to save battery.',
  ),
];

/// Builds the diagnostic report. Holds no names, entries or media.
String diagnosticReport(BuildContext context) {
  final world = WorldScope.of(context);
  final cloud = CloudScope.maybeOf(context);
  final premium = context
      .getInheritedWidgetOfExactType<PremiumScope>()
      ?.notifier;
  final prefs = world.preferences;
  return Diagnostics.report(
    platform: Platform.isAndroid || Platform.isIOS
        ? '${Platform.operatingSystem} ${Platform.operatingSystemVersion}'
              .split('\n')
              .first
        : Platform.operatingSystem,
    locale: Localizations.localeOf(context).toLanguageTag(),
    flags: {
      'language': prefs['language'] ?? 'system',
      'cloudConfigured': cloud != null,
      'cloudSignedIn': cloud?.signedIn == true,
      'cloudPaired': cloud?.paired == true,
      'storeConfigured': premium?.configured == true,
      'plusActive': premium?.active == true,
      'reminders': prefs['notifications'] == true,
      'appLock': prefs['appLock'] == true,
      'haptics': prefs[hapticsSetting] != false,
      'sounds': prefs[soundsSetting] != false,
      'checkinStreak': prefs[checkinStreakSetting] == true,
      'reduceMotion': KeoBong.still(context),
    },
  );
}

class HelpAbout extends StatelessWidget {
  const HelpAbout({super.key});

  @override
  Widget build(BuildContext context) {
    return Frame(
      localizeTitle: true,
      title: 'Help & About',
      children: [
        for (final (title, icon, body) in helpTopics)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(child: Icon(icon)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LocalizedText(
                          title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        LocalizedText(body),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const Section('About Miyori', localize: true),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.info_outline),
          title: const LocalizedText('Version'),
          subtitle: const Text(appVersion),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.content_copy_outlined),
          title: const LocalizedText('Copy diagnostic info'),
          subtitle: const LocalizedText(
            'App version, device type, language and feature switches. No names, messages or photos.',
          ),
          onTap: () => protect(context, () async {
            await Clipboard.setData(
              ClipboardData(text: diagnosticReport(context)),
            );
            if (context.mounted) note(context, 'Diagnostic info copied.');
          }),
        ),
      ],
    );
  }
}

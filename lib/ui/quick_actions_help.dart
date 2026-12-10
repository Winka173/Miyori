import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'strings.dart';

/// The launcher quick actions Miyori publishes, in the order main.dart
/// registers them. Launchers show as many as they allow, from the top.
const quickActionGuide = <(IconData, String)>[
  (Icons.check_circle_outline, 'Daily check-in'),
  (Icons.favorite_border, 'Love Ping'),
  (Icons.photo_outlined, 'Memories'),
  (Icons.event_outlined, 'Calendar'),
  (Icons.photo_camera_outlined, 'Photobooth'),
  (Icons.flag_outlined, 'Bucket list'),
];

/// A short explainer for the app-icon shortcuts (platform spec §5.1).
class QuickActionsHelp extends StatelessWidget {
  const QuickActionsHelp({super.key});

  @override
  Widget build(BuildContext context) => Frame(
    title: 'Quick actions',
    localizeTitle: true,
    children: [
      const Panel(
        child: LocalizedText(
          'Touch and hold the Miyori app icon to jump straight to a favourite place. You can also drag a shortcut onto your home screen.',
        ),
      ),
      const Section('Shortcuts', localize: true),
      for (final (icon, label) in quickActionGuide)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: LocalizedText(label),
        ),
      const SizedBox(height: 12),
      const LocalizedText(
        'Shortcuts appear after your space is set up. Some launchers show only the first few. If app lock is on, Miyori asks you to unlock before anything opens.',
      ),
    ],
  );
}

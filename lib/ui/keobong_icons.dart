import 'package:material_ui/material_ui.dart';

import 'keobong.dart';

/// The features' names, keyed by the glyph that stands for each. Both the
/// rounded and the outlined variant map to the same one.
final featureArt = <IconData, String>{
  Icons.camera_alt_rounded: 'camera',
  Icons.camera_alt_outlined: 'camera',
  Icons.camera_outlined: 'camera',
  Icons.photo_album_rounded: 'album',
  Icons.photo_album_outlined: 'album',
  Icons.menu_book_rounded: 'journal',
  Icons.auto_awesome_rounded: 'galaxy',
  Icons.auto_awesome_outlined: 'galaxy',
  Icons.park_rounded: 'tree',
  Icons.park_outlined: 'tree',
  Icons.inventory_2_rounded: 'capsule',
  Icons.inventory_2_outlined: 'capsule',
  Icons.mail_rounded: 'letter',
  Icons.flag_rounded: 'wish',
  Icons.flag_outlined: 'wish',
  Icons.event_rounded: 'calendar',
  Icons.event_outlined: 'calendar',
  Icons.event_available_outlined: 'calendar',
  Icons.spa_rounded: 'checkin',
  Icons.spa_outlined: 'checkin',
  Icons.chat_bubble_rounded: 'question',
  Icons.favorite_rounded: 'ping',
  Icons.place_rounded: 'distance',
  Icons.widgets_rounded: 'widgets',
  Icons.widgets_outlined: 'widgets',
  Icons.face_rounded: 'avatars',
  Icons.timeline_rounded: 'timeline',
  Icons.timeline_outlined: 'timeline',
  Icons.settings_rounded: 'settings',
  Icons.local_cafe_rounded: 'date',
  Icons.card_giftcard_rounded: 'wishlist',
  Icons.sticky_note_2_rounded: 'notes',
  Icons.sticky_note_2_outlined: 'notes',
  Icons.receipt_long_rounded: 'expense',
  Icons.receipt_long_outlined: 'expense',
  Icons.draw_rounded: 'doodle',
  Icons.mic_rounded: 'voice',
  Icons.touch_app_rounded: 'thumbkiss',
  Icons.auto_stories_rounded: 'bookmark',
  Icons.wallpaper_rounded: 'wallpaper',
  Icons.collections_rounded: 'scrapbook',
  Icons.celebration_rounded: 'wrapped',
  Icons.local_activity_rounded: 'coupon',
  Icons.redeem_rounded: 'gift',
  Icons.volunteer_activism_rounded: 'lovelang',
  Icons.bakery_dining_rounded: 'fortune',
  Icons.local_post_office_rounded: 'passport',
  Icons.local_post_office_outlined: 'passport',
  Icons.collections_bookmark_rounded: 'firsts',
  Icons.library_music_rounded: 'playlist',
  Icons.music_note_outlined: 'playlist',
  Icons.cloud_off_outlined: 'offline',
  Icons.link_off: 'unlinked',
  Icons.folder_open_outlined: 'folder',
  Icons.bookmark_outline: 'bookmark',
  Icons.notifications_none: 'bell',
  Icons.markunread_mailbox_outlined: 'mailbox',
  Icons.history: 'history',
  Icons.explore_outlined: 'compass',
};

/// The clean colours of the feature glyphs, by the tone of what they stand on.
Color candyInk(BuildContext context, CandyTone tone) {
  final scheme = Theme.of(context).colorScheme;
  if (tone == CandyTone.primary) return scheme.primary;
  if (scheme.brightness == Brightness.dark) return tone.accent;
  return switch (tone) {
    CandyTone.mint => const Color(0xff2b8254),
    CandyTone.butter => const Color(0xffa66400),
    CandyTone.sky => const Color(0xff2470b3),
    CandyTone.lavender => const Color(0xff7049cf),
    _ => const Color(0xffcf2c64),
  };
}

CandyTone _toneOf(String? name) => switch (name) {
  'checkin' || 'tree' || 'compass' || 'notes' => CandyTone.mint,
  'album' ||
  'date' ||
  'coupon' ||
  'fortune' ||
  'scrapbook' ||
  'firsts' ||
  'folder' ||
  'expense' ||
  'bell' => CandyTone.butter,
  'doodle' ||
  'distance' ||
  'widgets' ||
  'passport' ||
  'capsule' ||
  'wallpaper' ||
  'offline' ||
  'avatars' => CandyTone.sky,
  'question' ||
  'voice' ||
  'playlist' ||
  'galaxy' ||
  'wrapped' ||
  'history' => CandyTone.lavender,
  _ => CandyTone.rose,
};

/// A feature's mark: one flat rounded glyph in a clear colour, the same on
/// tiles, titles and in the welcome film. Decorative: the tile or button
/// around it carries the label.
class CandyIcon extends StatelessWidget {
  const CandyIcon(this.icon, {super.key, this.size = 40, this.color});
  final IconData icon;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: Center(
        child: Icon(
          icon,
          size: size * .74,
          color: color ?? candyInk(context, _toneOf(featureArt[icon])),
        ),
      ),
    ),
  );
}

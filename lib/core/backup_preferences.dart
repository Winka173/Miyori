import 'backup.dart' show isRecordId;
import 'domain.dart';
import 'event_reminders.dart';
import 'tree_growth.dart';
import 'wallpaper.dart';
import 'widget_presets.dart';
import 'widget_snapshot.dart' show WidgetSurface;

/// Photos chosen for the frames of Our room: media names, or null for "the
/// newest". They can be files no entry refers to.
const roomFramesKey = 'roomFrames';

typedef _Valid = bool Function(Object? value);

bool _flag(Object? value) => value is bool;
bool _text(Object? value) => value is String && value.length <= 512;
bool _count(Object? value) => value is int && value >= 0;
bool _minute(Object? value) => value is int && value >= 0 && value < 1440;
bool _list(Object? value) => value is List;
bool _texts(Object? value) => value is List && value.every((e) => e is String);
bool _map(Object? value) => value is Map;
bool _any(Object? value) => value != null;

bool _mood(Object? value) =>
    value is Map &&
    value['day'] is String &&
    (value['mood'] == null || value['mood'] is String);

/// Preferences a backup brings back. A new preference belongs here, in
/// [_restoredFamilies] or in [deviceOnlyPreferences]; a test checks that.
final _restored = <String, _Valid>{
  // How the app looks and feels.
  'theme': _text,
  'palette': _text,
  'language': _text,
  'counter': _text,
  'dashboardOrder': _list,
  'dashboardHidden': _texts,
  'dressUp': _flag,
  'pet': _flag,
  'partnerWeather': _flag,
  'haptics': _flag,
  'sounds': _flag,
  'effects': _text,
  'showTogether': _flag,
  'heartHintSeen': _flag,
  // Today's mood when there is no cloud space.
  'todayMood': _mood,
  // Choices and favourites.
  'partnerLook': _map,
  // An opt-out has to survive a new phone.
  'avatarShareOff': _flag,
  'journalFilter': _map,
  'dailyQuestions': _map,
  'memoryAlbumOrder': _list,
  'homeFavorites': _any,
  'dateJar': _list,
  'favoriteDateIdeas': _list,
  'lastFortune': _any,
  'fortuneOpened': _text,
  'fortuneFavourites': _list,
  'printFavorites': _texts,
  roomFramesKey: _list,
  wallpaperDesignKey: validWallpaperDesign,
  'pings': _list,
  'miles': _flag,
  'distanceHistory': _list,
  'inboxHidden': _texts,
  'inboxRead': _texts,
  'galaxySeen': _count,
  'treeSeen': _count,
  // When reminders come; whether they may is asked again on a new phone.
  'reminderCategories': _texts,
  'notificationMuted': _texts,
  'notificationPreview': _text,
  'notificationSound': _flag,
  'notificationVibrate': _flag,
  'launcherActivityBadge': _flag,
  'anniversaryLead': _count,
  'checkinMinute': _minute,
  'quietHours': _flag,
  'quietStart': _minute,
  'quietEnd': _minute,
  // Widget designs and what they were set to.
  widgetPresetsKey: _list,
  'widgetAvatarPose': _text,
  'widgetMemoryAlbum': _text,
  'widgetMemoryRotate': _flag,
  'widgetCoupon': _text,
  'widgetFirstMoment': _text,
  // Packages passed between two phones without a cloud space.
  'exchangePeer': _text,
  'blockedExchanges': _texts,
};

/// `<family>/<id>` preferences a backup brings back.
final _restoredFamilies = <String, _Valid>{
  'favorite': _flag,
  'hideResurface': _flag,
  'archive': _flag,
  'trashHidden': _flag,
  'couponReminder': _flag,
  'couponBefore': _text,
  'milestoneLead': _count,
  'eventReminders': (value) =>
      value is List && value.every(eventReminderLeadOptions.contains),
  'voiceSent': _text,
};

/// What stays on the phone on purpose: the lock, permissions and consent
/// given on this phone, and what belongs to the signed-in account.
const deviceOnlyPreferences = {
  'appLock',
  'notifications',
  'widget',
  'widgetDetail',
  'widgetVisuals',
  'widgetDistance',
  'moodShareOk',
  'partnerMood',
  'skySync',
  'remoteAnniversary',
  'pairingMoment',
  'legacyLocalUpgrade',
};

/// The preferences in [settings] a backup keeps and brings back; anything
/// unknown or malformed is left out.
Json restorablePreferences(Json settings) => {
  for (final MapEntry(:key, :value) in settings.entries)
    if (_restores(key, value)) key: value,
  if (settings['treeGrowth'] != null)
    'treeGrowth': encodeGrowth(readGrowth(settings['treeGrowth'])),
  if (settings[momentApprovalKey] == 'automatic')
    momentApprovalKey: 'automatic',
  if (settings[momentDismissedKey] is List)
    momentDismissedKey: dismissedMoments(settings).toList(),
  if (settings[momentReviewSinceKey] is String &&
      momentReviewSince(settings) != null)
    momentReviewSinceKey: settings[momentReviewSinceKey],
};

bool _restores(String key, Object? value) {
  final exact = _restored[key];
  if (exact != null) return exact(value);
  final slash = key.indexOf('/');
  if (slash < 0) return false;
  final family = key.substring(0, slash), rest = key.substring(slash + 1);
  return switch (family) {
    'widgetStyle' =>
      WidgetSurface.values.any((item) => item.name == rest) &&
          validWidgetStyle(value),
    'celebrated' =>
      value == true && RegExp(r'^(days|anniversary)-\d{1,5}$').hasMatch(rest),
    _ => isRecordId(rest) && (_restoredFamilies[family]?.call(value) ?? false),
  };
}

/// Whether a backup knows what to do with preference [key] (for tests).
bool preferenceIsClassified(String key) {
  final family = key.split('/').first;
  return _restored.containsKey(key) ||
      deviceOnlyPreferences.contains(family) ||
      const {
        'treeGrowth',
        momentApprovalKey,
        momentDismissedKey,
        momentReviewSinceKey,
      }.contains(key) ||
      key.contains('/') &&
          (_restoredFamilies.containsKey(family) ||
              const {'widgetStyle', 'celebrated'}.contains(family));
}

final _draftKey = RegExp(r'^draft/[A-Za-z0-9_\-]+(/[A-Za-z0-9_\-]+){1,2}$');

/// Unfinished work of the editors, keyed like in the vault. The first-run
/// draft is not one: a backup always has a space.
bool validDrafts(Map<Object?, Object?> drafts) => drafts.entries.every((e) {
  final key = e.key, value = e.value;
  return key is String &&
      _draftKey.hasMatch(key) &&
      value is Map &&
      (value['media'] == null || _texts(value['media']));
});

/// Attachments no entry refers to: photos in the room's frames and in drafts.
Set<String> looseMedia(Json preferences, Json drafts) => {
  if (preferences[roomFramesKey] case final List names)
    ...names.whereType<String>(),
  for (final draft in drafts.values)
    if (draft case {'media': final List names}) ...names.whereType<String>(),
};

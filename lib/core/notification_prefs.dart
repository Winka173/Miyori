import 'domain.dart';
import 'reminders.dart';

/// Notification categories shared by local reminders and remote push. The
/// ids match `miyori_cloud.notice_categories` (migration 0030).
const noticeCategories = [
  'love',
  'shared',
  'questions',
  'gifts',
  'photobooth',
  'plans',
  'anniversaries',
  'reminders',
  'security',
];

/// Security notices cannot be turned off.
const securityCategory = 'security';

/// Preference keys stored on the device (guest mode and the local mirror of
/// the account settings). Quiet hours and the preview switch reuse the keys
/// the Reminders screen already writes.
const mutedCategoriesKey = 'notificationMuted';
const remoteAnniversaryKey = 'remoteAnniversary';

String noticeCategoryLabel(String category) => switch (category) {
  'love' => 'Love, pings & moods',
  'shared' => 'Journal, memories & reactions',
  'questions' => 'Shared questions',
  'gifts' => 'Letters, capsules, gifts & coupons',
  'photobooth' => 'Photobooth',
  'plans' => 'Plans & calendar',
  'anniversaries' => 'Anniversaries & birthdays',
  'reminders' => 'Reminders',
  _ => 'Security',
};

String noticeCategoryHint(String category) => switch (category) {
  'love' => 'Love Pings, Live Love, shared moods and making up.',
  'shared' => 'Shared memories, comments, reactions and first moments.',
  'questions' => 'Your partner answered a question. Answers stay in the app.',
  'gifts' => 'Letters and capsules ready to open, gifts and coupons.',
  'photobooth' => 'Invitations, progress and finished prints.',
  'plans' => 'Calendar, bucket list, date ideas and shared lists.',
  'anniversaries' => 'Your relationship anniversary.',
  'reminders' => 'Mood and On This Day reminders on this device.',
  _ => 'Sign-ins and changes to your shared space. Always on.',
};

/// Category of a server notice. [recordKind] is the shared record kind for
/// plan_added, plan_changed and plan_removed.
String noticeCategoryOf(String kind, [String? recordKind]) {
  if (kind.startsWith('plan_')) {
    return switch (recordKind) {
      'first_moment' || 'passport' || 'memory' || 'album' => 'shared',
      'coupon' || 'virtual_gift' => 'gifts',
      _ => 'plans',
    };
  }
  return switch (kind) {
    'partner_joined' ||
    'security_sign_in' ||
    'security_couple_closed' => securityCategory,
    'question_answered' => 'questions',
    'love_ping' || 'mood_shared' || 'mood_soothed' || 'mood_answered' => 'love',
    'content_released' => 'gifts',
    'anniversary' => 'anniversaries',
    _ when kind.startsWith('booth_') => 'photobooth',
    _ => 'shared',
  };
}

/// Category of a local device reminder.
String reminderNoticeCategory(ReminderCategory category) => switch (category) {
  ReminderCategory.anniversary || ReminderCategory.milestone => 'anniversaries',
  ReminderCategory.calendar || ReminderCategory.goal => 'plans',
  ReminderCategory.letter ||
  ReminderCategory.capsule ||
  ReminderCategory.coupon => 'gifts',
  ReminderCategory.checkin || ReminderCategory.memories => 'reminders',
};

/// Inbox title for a server notice. Titles never include record content.
String noticeTitle(
  String kind, {
  String? recordKind,
  bool relationshipDate = false,
}) {
  if ((kind == 'plan_added' || kind == 'plan_changed') && relationshipDate) {
    return 'Your partner updated your relationship date';
  }
  if (kind == 'plan_removed') return 'Your partner removed a plan';
  if (kind == 'plan_added' || kind == 'plan_changed') {
    return switch (recordKind) {
      'virtual_gift' => 'Your partner sent you a gift',
      'coupon' => 'Your partner updated a love coupon',
      'date_idea' => 'Your partner added a date idea',
      'date_jar' => 'Your partner updated the Date Jar',
      'memory' when kind == 'plan_added' => 'Your partner shared a memory',
      'memory' => 'Your partner updated a memory',
      'album' => 'Your partner updated an album',
      'avatar' => 'Your partner has a new look',
      'event' => 'Your partner updated the calendar',
      'first_moment' => 'Your partner saved a first moment',
      'passport' => 'Your partner added a passport stamp',
      'goal' || 'wishlist' => 'Your partner updated the bucket list',
      _ when kind == 'plan_added' => 'Your partner shared a plan',
      _ => 'Your partner updated a plan',
    };
  }
  return switch (kind) {
    'love_ping' when recordKind == 'heartbeat' =>
      'Your partner sent you a heartbeat',
    'love_ping' when recordKind == 'thumbkiss' =>
      'Your partner is waiting in Thumb kiss',
    'mood_shared' when recordKind == 'angry' => 'Your partner is upset today',
    'mood_shared' => 'Your partner shared today’s mood',
    'mood_soothed' => 'Your partner is making it up to you',
    'mood_answered' when recordKind == 'forgive' => 'You are forgiven!',
    'mood_answered' when recordKind == 'notyet' =>
      'Not yet… try something bigger',
    'mood_answered' => 'Your partner says thank you',
    'partner_joined' => 'Your partner joined your space',
    'question_answered' => 'Your partner answered a question',
    'love_ping' => 'Your partner sent a Love Ping',
    'booth_invited' => 'Your partner invited you to Photobooth',
    'booth_review' => 'Your Photobooth print is ready to review',
    'booth_progress' => 'Your partner is ready in Photobooth',
    'booth_completed' => 'Your Photobooth print is finished',
    'memory_comment' => 'Your partner commented on a memory',
    'memory_reaction' => 'Your partner reacted to a memory',
    'content_released' when recordKind == 'capsule' =>
      'A time capsule unlocked',
    'content_released' when recordKind == 'letter' =>
      'A letter is ready to open',
    'content_released' => 'Something is ready to open',
    'anniversary' => 'Happy anniversary!',
    'security_sign_in' => 'New sign-in to your account',
    'security_couple_closed' => 'Your shared space was closed',
    _ => 'Your partner updated your space',
  };
}

final _clock = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)(:[0-5]\d)?$');

int? _minutes(Object? value) {
  if (value is! String) return null;
  final match = _clock.firstMatch(value);
  if (match == null) return null;
  return int.parse(match[1]!) * 60 + int.parse(match[2]!);
}

String _clockOf(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';

/// Notification preferences: muted categories, lock-screen preview and quiet
/// hours. Stored on the device and, when signed in, on the account.
class NotificationPrefs {
  NotificationPrefs({
    Set<String> muted = const {},
    this.safePreview = false,
    this.quietStart,
    this.quietEnd,
  }) : muted = {
         for (final category in muted)
           if (noticeCategories.contains(category) &&
               category != securityCategory)
             category,
       } {
    if ((quietStart == null) != (quietEnd == null) ||
        (quietStart != null && quietStart == quietEnd) ||
        (quietStart != null && (quietStart! < 0 || quietStart! > 1439)) ||
        (quietEnd != null && (quietEnd! < 0 || quietEnd! > 1439))) {
      throw const FormatException('Choose different start and end times.');
    }
  }

  final Set<String> muted;
  final bool safePreview;

  /// Minutes after local midnight, both null when quiet hours are off.
  final int? quietStart, quietEnd;

  bool get quiet => quietStart != null;

  bool allows(String category) =>
      category == securityCategory || !muted.contains(category);

  NotificationPrefs copyWith({
    Set<String>? muted,
    bool? safePreview,
    (int, int)? quietHours,
    bool clearQuiet = false,
  }) => NotificationPrefs(
    muted: muted ?? this.muted,
    safePreview: safePreview ?? this.safePreview,
    quietStart: clearQuiet ? null : quietHours?.$1 ?? quietStart,
    quietEnd: clearQuiet ? null : quietHours?.$2 ?? quietEnd,
  );

  /// Reads the device copy. The preview default follows the Reminders screen,
  /// which shows the category unless 'generic' was chosen.
  factory NotificationPrefs.fromSettings(Json values) {
    final quiet = values['quietHours'] == true;
    final start = values['quietStart'];
    final end = values['quietEnd'];
    final valid =
        quiet &&
        start is int &&
        end is int &&
        start != end &&
        start >= 0 &&
        start < 1440 &&
        end >= 0 &&
        end < 1440;
    return NotificationPrefs(
      muted: Set<String>.from(
        (values[mutedCategoriesKey] as List? ?? const []).whereType<String>(),
      ),
      safePreview: values['notificationPreview'] != 'generic',
      quietStart: valid ? start : null,
      quietEnd: valid ? end : null,
    );
  }

  /// Values for `World.setting`. Quiet hours keep their last times when off.
  Map<String, Object> toSettings() => {
    mutedCategoriesKey: (muted.toList()..sort()),
    'notificationPreview': safePreview ? 'category' : 'generic',
    'quietHours': quiet,
    if (quiet) 'quietStart': quietStart!,
    if (quiet) 'quietEnd': quietEnd!,
  };

  /// Reads `miyori_v3_notification_settings`. Unknown categories are ignored.
  factory NotificationPrefs.fromServer(Json values) {
    final start = _minutes(values['quiet_start']);
    final end = _minutes(values['quiet_end']);
    final valid = start != null && end != null && start != end;
    return NotificationPrefs(
      muted: Set<String>.from(
        (values['muted'] as List? ?? const []).whereType<String>(),
      ),
      safePreview: values['preview'] == 'safe',
      quietStart: valid ? start : null,
      quietEnd: valid ? end : null,
    );
  }

  /// Parameters for `miyori_v3_set_notification_settings`.
  Json toServer(String zone) => {
    'muted_categories': (muted.toList()..sort()),
    'preview_mode': safePreview ? 'safe' : 'generic',
    'start_at': quiet ? _clockOf(quietStart!) : null,
    'end_at': quiet ? _clockOf(quietEnd!) : null,
    'zone': zone,
  };

  @override
  bool operator ==(Object other) =>
      other is NotificationPrefs &&
      other.safePreview == safePreview &&
      other.quietStart == quietStart &&
      other.quietEnd == quietEnd &&
      other.muted.length == muted.length &&
      other.muted.containsAll(muted);

  @override
  int get hashCode => Object.hash(
    safePreview,
    quietStart,
    quietEnd,
    Object.hashAllUnordered(muted),
  );
}

/// Unread count for the badge: every remote unread notice plus local unread
/// items whose operation is not already one of the remote event keys.
int combinedUnread({
  required Iterable<String> localUnread,
  int remoteCount = 0,
  Set<String> remoteEvents = const {},
}) =>
    remoteCount +
    localUnread.toSet().where((key) => !remoteEvents.contains(key)).length;

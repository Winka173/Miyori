import 'backup.dart';
import 'calendar.dart';

const linkHost = String.fromEnvironment('MIYORI_LINK_HOST');

enum Destination {
  world,
  counter,
  checkin,
  ping,
  thumbKiss,
  booth,
  cloudBooth,
  memories,
  memory,
  letter,
  letters,
  calendar,
  event,
  goals,
  goal,
  capsules,
  capsule,
  tree,
  avatar,
  milestone,
  transfer,
  activity,
  onThisDay,
  journal,
  journalEntry,
  together,
  questions,
  dates,
  widgets,
  us,
  wishlistItem,
  playlist,
  firsts,
  firstMoment,
  coupons,
  coupon,
  partnerCare,
  careDetails,
  passport,
  passportEntry,
  gifts,
  gift,
  wrapped,
  challenges,
  challenge,
  relationshipBook,
  voiceNotes,
  scrapbook,
  wallpapers,
}

const _targetKinds = {
  Destination.challenge: 'challenge',
  Destination.journalEntry: 'journal',
  Destination.memory: 'memory',
  Destination.letter: 'letter',
  Destination.event: 'event',
  Destination.goal: 'goal',
  Destination.capsule: 'capsule',
  Destination.milestone: 'milestone',
  Destination.wishlistItem: 'wishlist',
  Destination.playlist: 'playlist',
  Destination.firstMoment: 'first_moment',
  Destination.coupon: 'coupon',
  Destination.careDetails: 'partner_care',
  Destination.passportEntry: 'passport',
  Destination.gift: 'virtual_gift',
};

/// Pages the app no longer has. Their old links, reminders and shortcuts
/// open Home.
const _retired = {
  'galaxy',
  'star',
  'checkinEntry',
  'sharedNote',
  'expense',
  'fortune',
};
const _boothKinds = {'booth', 'booth_local'};

/// The Love Ping widget's heart: opens Miyori and sends a heartbeat.
const heartbeatLink = 'miyori://ping/heartbeat';

class AppDestination {
  const AppDestination(
    this.kind, {
    this.target,
    this.space,
    this.occurrence,
    this.heartbeat = false,
  });
  final Destination kind;
  final String? target, space, occurrence;

  /// Opened from the widget's heart: send a heartbeat right away.
  final bool heartbeat;

  Set<String> get recordKinds => kind == Destination.booth && target != null
      ? _boothKinds
      : _targetKinds.containsKey(kind)
      ? {_targetKinds[kind]!}
      : const {};

  String get link => heartbeat
      ? heartbeatLink
      : Uri(
          scheme: 'miyori',
          host: 'open',
          pathSegments: ['v1', kind.name, ?target],
          queryParameters: space == null && occurrence == null
              ? null
              : {'space': ?space, 'date': ?occurrence},
        ).toString();

  static AppDestination? parse(String value, {String allowedHost = linkHost}) {
    if (value.length > 240) return null;
    // Previously scheduled local reminders and the original widget used these.
    final legacy = switch (value) {
      'home' => Destination.counter,
      'miyori://ping' || 'ping' => Destination.ping,
      'checkin' => Destination.checkin,
      'booth' => Destination.booth,
      'calendar' => Destination.calendar,
      'goals' => Destination.goals,
      'capsules' => Destination.capsules,
      _ => null,
    };
    if (legacy != null) return AppDestination(legacy);
    if (value == heartbeatLink) {
      return const AppDestination(Destination.ping, heartbeat: true);
    }
    if (value == 'letters') return const AppDestination(Destination.letters);

    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasFragment) {
      return null;
    }
    final privateScheme = uri.scheme == 'miyori' && uri.host == 'open';
    final webScheme =
        allowedHost.isNotEmpty &&
        uri.scheme == 'https' &&
        uri.host == allowedHost;
    if (!privateScheme && !webScheme) {
      if (uri.scheme == 'miyori' &&
          uri.host == 'invite' &&
          uri.pathSegments.length == 1 &&
          RegExp(r'^[0-9a-fA-F]{20}$').hasMatch(uri.pathSegments.single) &&
          !uri.hasQuery) {
        return const AppDestination(Destination.transfer);
      }
      return null;
    }
    final path = uri.pathSegments;
    if (path.length < 2 || path.length > 3 || path[0] != 'v1') return null;
    if (_retired.contains(path[1])) {
      return const AppDestination(Destination.world);
    }
    final kind = Destination.values.where((e) => e.name == path[1]).firstOrNull;
    if (kind == null) return null;
    final target = path.length == 3 ? path[2] : null;
    final scope = uri.queryParametersAll;
    if (scope.keys.any((key) => key != 'space' && key != 'date') ||
        scope.values.any((values) => values.length != 1)) {
      return null;
    }
    final space = scope['space']?.singleOrNull;
    final occurrence = scope['date']?.singleOrNull;
    if (occurrence != null &&
        (kind != Destination.event || parseCalendarDay(occurrence) == null)) {
      return null;
    }
    if (space != null && !isRecordId(space)) return null;
    if (target != null && !isRecordId(target) ||
        target == null && _targetKinds.containsKey(kind) ||
        target == null && kind == Destination.cloudBooth ||
        target != null &&
            !_targetKinds.containsKey(kind) &&
            kind != Destination.booth &&
            kind != Destination.cloudBooth) {
      return null;
    }
    return AppDestination(
      kind,
      target: target,
      space: space,
      occurrence: occurrence,
    );
  }
}

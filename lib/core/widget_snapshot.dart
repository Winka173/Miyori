import 'galaxy.dart';
import 'calendar.dart';
import 'coupons.dart';
import 'domain.dart';
import 'destination.dart';
import 'firsts.dart';
import 'model.dart';
import 'tree_growth.dart';
import 'widget_presets.dart';

enum WidgetSurface {
  counter('Love Counter', Destination.counter),
  checkin('Today’s mood', Destination.checkin),
  calendar('Calendar', Destination.calendar),
  ping('Love Ping', Destination.ping),
  memories('Memories', Destination.memories),
  goals('Bucket list', Destination.goals),
  tree('Relationship Tree', Destination.tree),
  avatar('Couple avatars', Destination.avatar),
  calendarAge('Years, months and days', Destination.counter, androidOnly: true),
  anniversary('Anniversary countdown', Destination.counter, androidOnly: true),
  question('Question of the day', Destination.questions, androidOnly: true),
  galaxy('Our Galaxy', Destination.galaxy, androidOnly: true),
  firsts('Our Firsts', Destination.firsts, androidOnly: true),
  coupon('Love Coupons', Destination.coupons, androidOnly: true),
  couponExpiry('Coupon expiry', Destination.coupons, androidOnly: true);

  const WidgetSurface(this.title, this.destination, {this.androidOnly = false});
  final String title;
  final Destination destination;
  final bool androidOnly;
}

const memoryWidgetRotationLimit = 6;
final _rotationEpoch = DateTime.utc(2026, 1, 1);

List<Entry> widgetMemories(World world) {
  final memories = world.list('memory').where((entry) => !entry.isPrivate);
  final albumId = world.preferences['widgetMemoryAlbum'];
  if (albumId is! String || albumId.isEmpty) return memories.toList();
  final album = world.entry(albumId);
  if (album == null ||
      album.deleted ||
      album.isPrivate ||
      album.kind != 'album') {
    return [];
  }
  final values = album.data['members'];
  if (values is! List) return [];
  final members = values.whereType<String>().toSet();
  return memories.where((entry) => members.contains(entry.id)).toList();
}

Entry? widgetMemory(World world, DateTime now) => _highlight(
  widgetMemories(world),
  world.preferences['widgetMemoryRotate'] == true,
  now,
);

List<Entry> widgetMemoryRotation(List<Entry> memories) {
  final pictured = memories
      .where((entry) => entry.media.isNotEmpty)
      .take(memoryWidgetRotationLimit)
      .toList();
  return pictured.isEmpty
      ? memories.take(memoryWidgetRotationLimit).toList()
      : pictured;
}

Entry? _highlight(List<Entry> memories, bool rotate, DateTime now) {
  if (memories.isEmpty || !rotate) return memories.firstOrNull;
  final rotation = widgetMemoryRotation(memories);
  final day = civil(now).difference(_rotationEpoch).inDays;
  return rotation[day % rotation.length];
}

/// How long saved places stay fresh enough to show a distance on a widget.
const widgetDistanceFreshness = Duration(days: 14);

/// The straight-line distance between the two saved places, rounded to 10 in
/// the person's chosen unit, or null when a place is missing or stale.
/// A value of 0 means "within 10".
Json? widgetDistance(World world, DateTime now) {
  final places = world.list('location');
  final mine = places
      .where((e) => e.owner == world.me && e.data['slot'] != 'partner')
      .firstOrNull;
  final theirs = places.where((e) => e.data['slot'] == 'partner').firstOrNull;
  if (mine == null || theirs == null) return null;
  for (final place in [mine, theirs]) {
    if (place.data['lat'] is! num || place.data['lon'] is! num) return null;
    if (now.toUtc().difference(place.updated.toUtc()) >
        widgetDistanceFreshness) {
      return null;
    }
  }
  final miles = world.preferences['miles'] == true;
  final km = distanceKm(
    (mine.data['lat'] as num).toDouble(),
    (mine.data['lon'] as num).toDouble(),
    (theirs.data['lat'] as num).toDouble(),
    (theirs.data['lon'] as num).toDouble(),
  );
  final value = km * (miles ? .621371 : 1);
  return {
    'value': value < 10 ? 0 : (value / 10).round() * 10,
    'unit': miles ? 'mi' : 'km',
  };
}

/// Shared state from the paired cloud space that the local entries do not
/// hold (V3 §13): the partner's chosen status, the last Love Ping they sent,
/// the shared distance and today's cloud question. Built by
/// `cloudWidgetFeed` (cloud_widget_feed.dart) after a sync. It carries no
/// message text: ping notes and answers never reach a widget.
class CloudWidgetFeed {
  const CloudWidgetFeed({
    this.synced,
    this.partnerStatus,
    this.partnerPing,
    this.partnerPingAt,
    this.distanceKm,
    this.distanceStale = false,
    this.questionDay,
    this.questionAnswered = false,
    this.partnerAnswered = false,
  });

  /// Last successful cloud sync, so a widget can show how fresh it is.
  final DateTime? synced;

  /// `PartnerStatus.name` the partner chose (Presence opt-in only).
  final String? partnerStatus;

  /// `LoveSignal.name` and instant of the newest ping from the partner.
  final String? partnerPing;
  final DateTime? partnerPingAt;

  /// Straight-line distance between the two shared samples.
  final double? distanceKm;
  final bool distanceStale;

  /// Civil day of the cloud question and who answered it.
  final String? questionDay;
  final bool questionAnswered, partnerAnswered;
}

bool widgetVisualsAllowed(World world) =>
    world.exists &&
    world.preferences['widget'] == true &&
    world.preferences['widgetVisuals'] == true &&
    world.preferences['appLock'] != true;

Json widgetSnapshot(
  World world,
  DateTime now, {
  Map<String, String> pictures = const {},
  CloudWidgetFeed? cloud,
}) {
  if (world.preferences['widget'] != true || !world.exists) return {};
  final exposeDetails =
      world.preferences['widgetDetail'] == true &&
      world.preferences['appLock'] != true;
  final space = world.space!;
  final date = dayKey(now);
  // The shared start date wins when the couple set one in the cloud.
  final start =
      DateTime.tryParse(world.relationshipStart) ??
      DateTime.tryParse(space.date);
  final memories = widgetMemories(world);
  final rotate = world.preferences['widgetMemoryRotate'] == true;
  final memory = _highlight(memories, rotate, now);
  final visuals = widgetVisualsAllowed(world);
  final cloudKm = cloud?.distanceKm;
  final distance = exposeDetails && world.preferences['widgetDistance'] == true
      ? widgetDistance(world, now) ??
            (cloudKm == null
                ? null
                : () {
                    final miles = world.preferences['miles'] == true;
                    final value = cloudKm * (miles ? .621371 : 1);
                    return {
                      'value': value < 10 ? 0 : (value / 10).round() * 10,
                      'unit': miles ? 'mi' : 'km',
                      if (cloud!.distanceStale) 'stale': true,
                    };
                  }())
      : null;
  final avatarImage = visuals ? pictures['avatar'] : null;
  final avatarHug = visuals ? pictures['avatarHug'] : null;
  final goals = world
      .list('goal')
      .where((e) => !e.isPrivate && GoalStatus.of(e).canPlan)
      .toList();
  final highlightedGoal =
      goals
          .where((e) => world.preferences['favorite/${e.id}'] == true)
          .firstOrNull ??
      goals.firstOrNull;
  final events = calendarOccurrences(
    world.list('event').where((e) => !e.isPrivate),
    now,
    civil(now).add(const Duration(days: 366)),
  ).take(4).toList();
  final event = events.firstOrNull;
  final checkins = world.list('checkin').where((e) => e.date == date);
  // Today's mood replaced the daily check-in; the app mirrors both moods
  // of the day into preferences (lib/core/today_mood.dart).
  bool moodToday(String key) {
    final saved = world.preferences[key];
    return saved is Map && saved['day'] == date;
  }

  final checked =
      checkins.any((e) => e.owner == world.me) || moodToday('todayMood');
  // Same civil day as the Question of the day page (device midnight).
  final questionDay = dayKey(now.toLocal());
  final waiting = {for (final m in pendingMoments(world, now)) m.key};
  final cloudQuestion = cloud?.questionDay == questionDay ? cloud : null;
  final answered =
      world
          .list('daily_answer')
          .any((e) => e.owner == world.me && e.date == questionDay) ||
      cloudQuestion?.questionAnswered == true;
  final firstId = world.preferences['widgetFirstMoment'];
  final first = exposeDetails && firstId is String
      ? world.entry(firstId)
      : null;
  final sourceId = first?.data['source'];
  final source = sourceId is String ? world.entry(sourceId) : null;
  final visibleFirst =
      first != null &&
      first.kind == firstMomentKind &&
      !first.deleted &&
      !first.isPrivate &&
      (sourceId == null ||
          (source != null && !source.deleted && !source.isPrivate));
  final couponId = world.preferences['widgetCoupon'];
  final coupon = exposeDetails && couponId is String
      ? world.entry(couponId)
      : null;
  final visibleCoupon =
      coupon != null &&
      coupon.kind == couponKind &&
      !coupon.deleted &&
      !coupon.isPrivate &&
      validCoupon(coupon.data);
  String link(Destination kind, [Entry? item]) =>
      AppDestination(kind, target: item?.id, space: space.id).link;
  String eventLink(CalendarOccurrence item) => AppDestination(
    Destination.event,
    target: item.event.id,
    space: space.id,
    occurrence: item.key,
  ).link;
  Json memoryRow(Entry? entry) {
    final image = visuals && entry != null
        ? pictures['memory/${entry.id}'] ??
              (entry.id == memory?.id ? pictures['memories'] : null)
        : null;
    return {
      if (exposeDetails && entry != null) 'text': entry.title,
      'picture': ?image,
      'link': (exposeDetails || image != null) && entry != null
          ? link(Destination.memory, entry)
          : link(Destination.memories),
    };
  }

  final couponRow = {
    if (visibleCoupon) 'text': coupon.title,
    if (visibleCoupon) 'status': coupon.data['status'],
    if (visibleCoupon && coupon.data['expiry'] != '')
      'date': coupon.data['expiry'],
    'link': visibleCoupon
        ? link(Destination.coupon, coupon)
        : link(Destination.coupons),
  };
  final snapshot = <String, dynamic>{
    'version': 1,
    'day': date,
    if (cloud?.synced case final DateTime synced)
      'cloudSynced': synced.toUtc().toIso8601String(),
    'language': ?world.language,
    'counter': {
      if (start != null) 'start': dayKey(start),
      if (start != null)
        'anniversary': dayKey(Together(start, now).anniversary),
      'distance': ?distance,
      'link': link(Destination.counter),
    },
    'checkin': {
      'checked': checked,
      if (exposeDetails && world.exchangePeer != null)
        'partnerChecked':
            checkins.any((e) => e.owner != world.me && !e.isPrivate) ||
            moodToday('partnerMood'),
      'link': link(Destination.checkin),
    },
    'calendar': {
      if (event != null) 'date': dayKey(event.day),
      if (exposeDetails && event != null) 'text': event.title,
      'link': exposeDetails && event != null
          ? eventLink(event)
          : link(Destination.calendar),
      'upcoming': [
        for (final item in events)
          {
            'date': dayKey(item.day),
            if (exposeDetails) 'text': item.title,
            'link': exposeDetails
                ? eventLink(item)
                : link(Destination.calendar),
          },
      ],
    },
    'ping': {
      if (exposeDetails && cloud?.partnerPing != null) ...{
        'signal': cloud!.partnerPing,
        if (cloud.partnerPingAt case final DateTime at)
          'at': at.toUtc().toIso8601String(),
      },
      'link': link(Destination.ping),
    },
    'memories': {
      'count': memories.length,
      ...memoryRow(memory),
      if (rotate && (exposeDetails || visuals) && memories.length > 1)
        'rotation': [
          for (final entry in widgetMemoryRotation(memories)) memoryRow(entry),
        ],
    },
    'goals': {
      'count': goals.length,
      if (exposeDetails && highlightedGoal != null)
        'text': highlightedGoal.title,
      'link': exposeDetails && highlightedGoal != null
          ? link(Destination.goal, highlightedGoal)
          : link(Destination.goals),
    },
    'tree': {
      'count': readGrowth(world.preferences['treeGrowth']).length,
      'link': link(Destination.tree),
    },
    'avatar': {
      if (exposeDetails) 'text': '${world.myName} & ${world.partnerName}',
      if (exposeDetails && cloud?.partnerStatus != null)
        'status': cloud!.partnerStatus,
      'picture': ?avatarImage,
      // Shown for a moment when the picture is tapped.
      'pictureHug': ?avatarHug,
      'link': link(Destination.avatar),
    },
    'calendarAge': {
      if (start != null) 'start': dayKey(start),
      'link': link(Destination.counter),
    },
    'anniversary': {
      if (start != null) 'start': dayKey(start),
      'link': link(Destination.counter),
    },
    'question': {
      if (exposeDetails) 'checked': answered,
      if (exposeDetails && cloudQuestion != null)
        'partnerChecked': cloudQuestion.partnerAnswered,
      'date': questionDay,
      'link': link(Destination.questions),
    },
    'firsts': {
      if (visibleFirst) 'text': first.title,
      if (visibleFirst) 'date': first.date,
      'link': visibleFirst
          ? link(Destination.firstMoment, first)
          : link(Destination.firsts),
    },
    'coupon': couponRow,
    'couponExpiry': couponRow,
    'galaxy': {
      // Moments still waiting in the New moments tray are not stars yet.
      'count':
          skySources(world, now).where((e) => !waiting.contains(e.id)).length +
          world
              .list('star')
              .where(
                (entry) => !entry.isPrivate && entry.data['source'] == null,
              )
              .length,
      'link': link(Destination.galaxy),
    },
  };
  // Optional Widget Studio styles. Older layouts ignore the `style` key; a
  // style holds only design tokens and privacy switches, never content.
  for (final surface in WidgetSurface.values) {
    final style = widgetStyleFor(world.preferences, surface);
    final row = snapshot[surface.name];
    if (style != null && row is Map) {
      snapshot[surface.name] = {
        ...style.private ? redactedWidgetRow(surface, Json.from(row)) : row,
        'style': style.toJson(),
      };
    }
  }
  return snapshot;
}

/// The row a private widget may show: counts, check states and dates only,
/// with no titles, names, pictures, distance or item links. Mirrors
/// `MiyoriWidget.redacted` on Android.
Json redactedWidgetRow(WidgetSurface surface, Json row) {
  if (const {
    WidgetSurface.firsts,
    WidgetSurface.coupon,
    WidgetSurface.couponExpiry,
  }.contains(surface)) {
    return {};
  }
  final keep = surface == WidgetSurface.question
      ? const {'date'}
      : const {'count', 'checked', 'start', 'date'};
  return {
    for (final key in keep)
      if (row.containsKey(key)) key: row[key],
    if (surface == WidgetSurface.calendar && row['upcoming'] is List)
      'upcoming': [
        for (final item in (row['upcoming'] as List).whereType<Map>())
          {if (item['date'] is String) 'date': item['date']},
      ],
  };
}

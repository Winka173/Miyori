import 'package:material_ui/material_ui.dart';

import '../core/destination.dart';
import '../core/domain.dart';
import '../core/inbox.dart';
import '../core/model.dart';
import '../core/notification_prefs.dart';
import '../core/tree_growth.dart';
import 'cloud_space.dart';
import 'daily_question.dart' show sharedQuestion;
import 'thumb_kiss.dart';
import 'design.dart';
import 'strings.dart';
import 'forms.dart';
import 'notification_settings.dart';

typedef ActivityItem = ({
  AppDestination destination,
  String title,
  String? author,
  DateTime time,
});

List<ActivityItem> recentActivity(World world) {
  if (!world.exists) return [];
  final results = <ActivityItem>[];
  final space = world.space!.id;
  const kinds = {
    'memory': Destination.memory,
    'goal': Destination.goal,
    'event': Destination.event,
    'milestone': Destination.milestone,
    'checkin': Destination.checkinEntry,
    'letter': Destination.letter,
    'star': Destination.star,
    'notes': Destination.sharedNote,
    'wishlist': Destination.wishlistItem,
    'playlist': Destination.playlist,
    'expense': Destination.expense,
  };
  for (final group in kinds.entries) {
    for (final entry in world.list(group.key)) {
      if (entry.isPrivate || entry.data['sealed'] == true) continue;
      final title = switch (entry.kind) {
        'memory' => 'A shared memory was saved',
        'goal' when GoalStatus.of(entry) == GoalStatus.completed =>
          'An adventure was completed',
        'goal' => 'A shared adventure was planned',
        'event' when entry.revision > 1 => 'A calendar event was updated',
        'event' => 'A calendar event was created',
        'milestone' => 'A milestone was saved',
        'checkin' => 'A check-in was shared',
        'letter' => 'A letter was saved',
        'notes' => 'A shared note was saved',
        'wishlist' => 'A wish was added',
        'playlist' => 'A playlist was shared',
        'expense' => 'A shared expense was added',
        _ => 'A star was named',
      };
      results.add((
        destination: AppDestination(
          group.value,
          target: entry.id,
          space: space,
        ),
        title: title,
        author: entry.owner,
        time: entry.updated,
      ));
    }
  }
  for (final opened in world.list('opened')) {
    final parent = opened.data['parent'];
    final letter = parent is String ? world.entry(parent) : null;
    if (letter == null ||
        letter.deleted ||
        letter.isPrivate ||
        letter.kind != 'letter') {
      continue;
    }
    results.add((
      destination: AppDestination(
        Destination.letter,
        target: letter.id,
        space: space,
      ),
      title: 'A letter was opened on this device',
      author: opened.owner,
      time: opened.updated,
    ));
  }
  for (final mark in readGrowth(world.preferences['treeGrowth'])) {
    if (mark.kind != 'anniversary') continue;
    final day = DateTime.tryParse(mark.day);
    if (day == null) continue;
    results.add((
      destination: AppDestination(Destination.tree, space: space),
      title: 'An anniversary grew your tree',
      author: null,
      time: day,
    ));
  }
  results.sort((a, b) => b.time.compareTo(a.time));
  return results.take(120).toList();
}

/// 'Today' or 'Yesterday' for a civil day relative to [now], otherwise null.
String? inboxDayLabel(String day, DateTime now) {
  if (day == dayKey(now)) return 'Today';
  if (day == dayKey(DateTime(now.year, now.month, now.day - 1))) {
    return 'Yesterday';
  }
  return null;
}

/// Splits [items] into runs that share a local civil day, keeping order.
List<(String, List<T>)> groupByDay<T>(
  Iterable<T> items,
  DateTime Function(T) time,
) {
  final groups = <(String, List<T>)>[];
  for (final item in items) {
    final day = dayKey(time(item).toLocal());
    if (groups.isNotEmpty && groups.last.$1 == day) {
      groups.last.$2.add(item);
    } else {
      groups.add((day, [item]));
    }
  }
  return groups;
}

class InboxDayHeader extends StatelessWidget {
  const InboxDayHeader(this.day, {super.key});
  final String day;

  @override
  Widget build(BuildContext context) {
    final label = inboxDayLabel(day, DateTime.now());
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 2),
      child: Semantics(
        header: true,
        child: Text(
          label == null
              ? displayDate(context, day)
              : context.miyoriLabel(label),
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
    );
  }
}

class RecentActivityTile extends StatelessWidget {
  const RecentActivityTile(this.item, {super.key, required this.open});
  final ActivityItem item;
  final void Function(String) open;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final local = item.time.toLocal();
    final material = MaterialLocalizations.of(context);
    return ListTile(
      leading: const Icon(Icons.history),
      title: Text(context.miyoriLabel(item.title)),
      subtitle: Text(
        [
          if (item.author != null)
            item.author == world.me ? world.myName : world.partnerName,
          material.formatMediumDate(local),
          if (item.author != null)
            material.formatTimeOfDay(TimeOfDay.fromDateTime(local)),
        ].join(' · '),
      ),
      onTap: () => open(item.destination.link),
    );
  }
}

class Inbox extends StatefulWidget {
  const Inbox({super.key, required this.open, this.showImported = false});
  final void Function(String) open;
  final bool showImported;

  @override
  State<Inbox> createState() => _InboxState();
}

class _InboxState extends State<Inbox> {
  int limit = 20;
  late bool imports = widget.showImported;
  String author = 'Everyone';
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final items = importedUpdates(world);
    final cloud = CloudScope.maybeOf(context);
    final alerts = cloud?.alerts;
    final read = inboxKeys(world, 'inboxRead');
    final visible = recentActivity(world)
        .where(
          (entry) => switch (author) {
            'Mine' => entry.author == world.me,
            'Partner' => entry.author != null && entry.author != world.me,
            _ => true,
          },
        )
        .toList();
    Future<void> readItems(Iterable<String> operations, {bool hide = false}) {
      final key = hide ? 'inboxHidden' : 'inboxRead';
      return world.setting(
        key,
        {...operations, ...inboxKeys(world, key)}.take(240).toList(),
      );
    }

    final unreadImports =
        imports && items.any((e) => !read.contains(e.entry.operation));
    final unreadNotices = alerts != null && alerts.unread > 0;
    return Frame(
      title: context.miyoriLabel('Activity'),
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('Notification settings'),
          icon: const Icon(Icons.tune),
          onPressed: () => page(context, const NotificationSettings()),
        ),
        if (unreadImports || unreadNotices)
          IconButton(
            tooltip: context.miyoriLabel('Mark all as read'),
            icon: const Icon(Icons.done_all),
            onPressed: () => protect(context, () async {
              if (unreadImports) {
                await readItems(items.map((item) => item.entry.operation));
              }
              if (unreadNotices) await alerts.readAll();
            }),
          ),
      ],
      children: [
        if (alerts != null && alerts.notices.isNotEmpty) ...[
          const Section('From your partner', localize: true),
          for (final (day, group) in groupByDay(
            alerts.notices,
            (notice) => notice.created,
          )) ...[
            InboxDayHeader(day),
            for (final notice in group)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: notice.read
                    ? Icon(
                        notice.security
                            ? Icons.shield_outlined
                            : Icons.notifications_none,
                      )
                    : IconHop(
                        style: 4,
                        child: Icon(
                          notice.security
                              ? Icons.shield
                              : Icons.notifications_active_outlined,
                        ),
                      ),
                title: LocalizedText(
                  noticeTitle(
                    notice.kind,
                    recordKind: notice.recordKind,
                    relationshipDate:
                        notice.record != null &&
                        notice.record == cloud?.plans?.couple,
                  ),
                ),
                subtitle: Text(
                  [
                    context.miyoriLabel(noticeCategoryLabel(notice.category)),
                    displayDate(context, dayKey(notice.created.toLocal())),
                  ].join(' · '),
                ),
                onTap: () => protect(context, () async {
                  await alerts.read(notice);
                  if (!context.mounted || notice.security) return;
                  final simple = switch (notice.kind) {
                    'content_released' when notice.recordKind == 'capsule' =>
                      Destination.capsules,
                    'content_released' => Destination.letters,
                    'anniversary' => Destination.counter,
                    'memory_comment' ||
                    'memory_reaction' => Destination.memories,
                    'mood_shared' ||
                    'mood_soothed' ||
                    'mood_answered' => Destination.checkin,
                    _ => null,
                  };
                  if (simple != null) {
                    widget.open(AppDestination(simple).link);
                    return;
                  }
                  if (notice.kind == 'love_ping' &&
                      notice.recordKind == 'thumbkiss' &&
                      cloud?.paired == true) {
                    await page(context, const ThumbKissPage());
                    return;
                  }
                  if (notice.kind == 'love_ping' && cloud?.paired == true) {
                    widget.open(const AppDestination(Destination.ping).link);
                    return;
                  }
                  if (notice.kind == 'question_answered' &&
                      cloud?.paired == true) {
                    await page(context, sharedQuestion(cloud!));
                    return;
                  }
                  final id = notice.record;
                  if (id != null && notice.kind.startsWith('booth_')) {
                    widget.open(
                      AppDestination(Destination.cloudBooth, target: id).link,
                    );
                    return;
                  }
                  final record = id == null
                      ? null
                      : cloud?.plans?.row(id)?.entry;
                  final destination = switch (record?.kind) {
                    'event' => Destination.event,
                    'goal' => Destination.goal,
                    'milestone' => Destination.milestone,
                    'counter' => Destination.counter,
                    'wishlist' => Destination.wishlistItem,
                    'notes' => Destination.sharedNote,
                    'playlist' => Destination.playlist,
                    'expense' => Destination.expense,
                    'first_moment' => Destination.firstMoment,
                    'coupon' => Destination.coupon,
                    'partner_care' => Destination.careDetails,
                    'passport' => Destination.passportEntry,
                    'virtual_gift' => Destination.gift,
                    'date_idea' || 'date_jar' => Destination.dates,
                    _ => null,
                  };
                  if (destination != null &&
                      record != null &&
                      !record.deleted) {
                    widget.open(
                      AppDestination(
                        destination,
                        target: destination == Destination.counter ? null : id,
                      ).link,
                    );
                  }
                }),
              ),
          ],
          if (alerts.hasOlder)
            TextButton(
              onPressed: () => protect(context, alerts.older),
              child: const LocalizedText('Show older updates'),
            ),
          const Divider(),
        ],
        Center(
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: LocalizedText('Recent')),
              ButtonSegment(value: true, label: LocalizedText('Imported')),
            ],
            selected: {imports},
            onSelectionChanged: (choice) => setState(() {
              imports = choice.single;
              limit = 20;
            }),
          ),
        ),
        const SizedBox(height: Content.blockSpacing),
        if (!imports) ...[
          Wrap(
            spacing: 8,
            children: [
              for (final filter in ['Everyone', 'Mine', 'Partner'])
                ChoiceChip(
                  label: Text(context.miyoriLabel(filter)),
                  selected: author == filter,
                  onSelected: (_) => setState(() {
                    author = filter;
                    limit = 20;
                  }),
                ),
            ],
          ),
          if (visible.isEmpty)
            const Empty(
              'No shared activity yet',
              'Shared plans and moments appear here.',
              Icons.history,
              localize: true,
            ),
          for (final (day, group) in groupByDay(
            visible.take(limit),
            (item) => item.time,
          )) ...[
            InboxDayHeader(day),
            for (final item in group)
              RecentActivityTile(item, open: widget.open),
          ],
          if (visible.length > limit)
            TextButton(
              onPressed: () => setState(() => limit += 20),
              child: const LocalizedText('Show older activity'),
            ),
        ] else ...[
          const LocalizedText(
            'Updates found in packages you imported on this device.',
          ),
          if (items.isEmpty)
            const Empty(
              'No imported updates',
              'Open a shared package to see its activity here.',
              Icons.notifications_none,
              art: 'offline',
              localize: true,
            ),
          for (final (day, group) in groupByDay(
            items.take(limit),
            (row) => row.entry.updated,
          )) ...[
            InboxDayHeader(day),
            for (final row in group)
              ListTile(
                leading: read.contains(row.entry.operation)
                    ? const Icon(Icons.notifications_none)
                    : const IconHop(
                        style: 4,
                        child: Icon(Icons.notifications_active_outlined),
                      ),
                title: LocalizedText(row.title),
                subtitle: Text(
                  displayDate(context, dayKey(row.entry.updated.toLocal())),
                ),
                onTap: () => protect(context, () async {
                  await readItems([row.entry.operation]);
                  if (!context.mounted) return;
                  widget.open(
                    AppDestination(
                      row.destination,
                      target: row.destination == Destination.ping
                          ? null
                          : row.entry.id,
                      space: world.space?.id,
                    ).link,
                  );
                }),
                trailing: IconButton(
                  tooltip: context.miyoriLabel('Hide this update'),
                  icon: const Icon(Icons.close),
                  onPressed: () => protect(
                    context,
                    () => readItems([row.entry.operation], hide: true),
                  ),
                ),
              ),
          ],
          if (items.length > limit)
            TextButton(
              onPressed: () => setState(() => limit += 20),
              child: const LocalizedText('Show older updates'),
            ),
        ],
      ],
    );
  }
}

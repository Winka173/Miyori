import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import '../core/model.dart';
import 'couple_journal.dart';
import 'daily_question.dart';
import '../core/cloud_avatar.dart' show partnerAvatar;
import 'cloud_space.dart' show CloudScope;
import 'love_gestures.dart' show PulsingHeart;
import 'design.dart';
import 'journal.dart';
import 'post.dart';
import 'strings.dart';

/// Days on which [me] did at least one daily ritual.
Set<String> ritualDays(World world) => {
  for (final kind in const ['checkin', 'daily_answer', 'ping'])
    for (final entry in world.list(kind))
      if (entry.owner == world.me) entry.date,
};

/// The current streak, forgiving: one missed day keeps it alive, two in a
/// row end it. Missed days never count. Nothing is ever taken away.
int ritualStreak(Set<String> days, DateTime now) {
  var streak = 0, missed = 0;
  var day = DateTime(now.year, now.month, now.day);
  // Today not done yet does not break anything.
  if (!days.contains(dayKey(day))) day = day.subtract(const Duration(days: 1));
  while (missed < 2) {
    if (days.contains(dayKey(day))) {
      streak++;
      missed = 0;
    } else {
      missed++;
    }
    day = day.subtract(const Duration(days: 1));
    if (streak > 3650) break;
  }
  return streak;
}

/// "Today for the two of us": the three small rituals, who has done each,
/// a gentle streak, and a little burst when your part is done.
class TodayTogether extends StatefulWidget {
  const TodayTogether({super.key});
  @override
  State<TodayTogether> createState() => _TodayTogetherState();
}

class _TodayTogetherState extends State<TodayTogether> {
  bool _fetched = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Love Pings are fetched only while someone looks at them; fetch once so
    // today's pings from both of you count here.
    final cloud = CloudScope.maybeOf(context);
    if (_fetched || cloud == null || !cloud.paired) return;
    _fetched = true;
    final love = cloud.love;
    love.viewers++;
    unawaited(love.refresh().whenComplete(() => love.viewers--));
  }

  @override
  Widget build(BuildContext context) {
    final love = CloudScope.maybeOf(context)?.love;
    return love == null
        ? const _TodayCard()
        : ListenableBuilder(
            listenable: love,
            builder: (context, _) => const _TodayCard(),
          );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard();

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final now = DateTime.now();
    final today = dayKey(now);
    final questionDay = localQuestionDay(now);
    bool did(String kind, String day, {required bool mine}) => world
        .list(kind)
        .any((e) => e.date == day && (e.owner == world.me) == mine);
    // With a paired cloud, pings and the shared question live there.
    final cloud = CloudScope.maybeOf(context);
    final paired = cloud?.paired == true;
    bool pinged({required bool mine}) =>
        did('ping', today, mine: mine) ||
        paired &&
            cloud!.love.recent.any(
              (p) => p.mine == mine && dayKey(p.instant.toLocal()) == today,
            );
    final shared = paired && cloud!.questions.available
        ? cloud.questions.today
        : null;
    bool answered({required bool mine}) =>
        did('daily_answer', questionDay, mine: mine) ||
        shared != null &&
            (mine ? shared.mine != null : shared.partnerSubmitted);
    final rows = [
      (
        'Check in',
        Icons.spa_rounded,
        did('checkin', today, mine: true),
        did('checkin', today, mine: false),
        const Checkins() as Widget,
      ),
      (
        'Question of the day',
        Icons.chat_bubble_rounded,
        answered(mine: true),
        answered(mine: false),
        const DailyQuestion() as Widget,
      ),
      (
        'Love Ping',
        Icons.favorite_rounded,
        pinged(mine: true),
        pinged(mine: false),
        const LovePing() as Widget,
      ),
    ];
    final allMine = rows.every((row) => row.$3);
    final allBoth = allMine && rows.every((row) => row.$4);
    final streak = ritualStreak(ritualDays(world), now);
    final theme = Theme.of(context);
    return Panel(
      tone: CandyTone.rose,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.miyoriLabel(
                    allBoth
                        ? 'You both showed up today'
                        : allMine
                        ? 'All done for today'
                        : 'Today for the two of us',
                  ),
                  style: theme.textTheme.titleLarge,
                ),
              ),
              if (streak > 1)
                Sticker('${context.miyoriLabel('Streak')} $streak'),
            ],
          ),
          const SizedBox(height: 6),
          for (final (label, icon, mine, partner, screen) in rows)
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => page(context, screen),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    CandyIcon(icon, size: 34),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        context.miyoriLabel(label),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    _Done(world.myName, mine),
                    const SizedBox(width: 6),
                    _Done(world.partnerName, partner),
                  ],
                ),
              ),
            ),
          if (allBoth)
            _BothDone(key: ValueKey('both-$today'))
          else if (allMine)
            Burst(
              key: ValueKey('done-$today'),
              playOnMount: true,
              count: 9,
              radius: 60,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: LocalizedText(
                  'Your part is done. A little love goes a long way.',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A name chip that fills with a tick once that person has done it.
class _Done extends StatelessWidget {
  const _Done(this.name, this.done);
  final String name;
  final bool done;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final short = name.characters.take(1).toString().toUpperCase();
    return Semantics(
      label:
          '$name: ${context.miyoriLabel(done ? 'done today' : 'not yet today')}',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: KeoBong.still(context)
            ? Duration.zero
            : const Duration(milliseconds: 320),
        curve: Curves.easeOutBack,
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: done ? KeoBong.strawberry : scheme.surface,
          border: Border.all(
            color: done ? KeoBong.strawberry : scheme.outlineVariant,
            width: 2,
          ),
        ),
        child: done
            ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
            : Text(
                short,
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: scheme.onSurfaceVariant,
                ),
              ),
      ),
    );
  }
}

/// Memories and journal entries from this day in earlier years, newest
/// year first.
List<Entry> onThisDay(World world, DateTime now) {
  final md = dayKey(now).substring(4);
  final year = now.year.toString();
  return [
    for (final kind in const ['memory', 'journal'])
      for (final entry in world.list(kind))
        if (entry.date.length >= 10 &&
            entry.date.substring(4) == md &&
            entry.date.substring(0, 4).compareTo(year) < 0 &&
            entry.data['sealed'] != true)
          entry,
  ]..sort((a, b) => b.date.compareTo(a.date));
}

/// "On this day": a card with a memory from a year (or more) ago.
class OnThisDay extends StatelessWidget {
  const OnThisDay({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final now = DateTime.now();
    final found = onThisDay(world, now);
    if (found.isEmpty) return const SizedBox.shrink();
    final item = found.first;
    final years = now.year - int.parse(item.date.substring(0, 4));
    return Panel(
      tone: CandyTone.lavender,
      onTap: () => page(
        context,
        item.kind == 'memory'
            ? MemoryDetail(item.id)
            : JournalEntryView(item.id),
      ),
      child: Row(
        children: [
          const CandyIcon(Icons.history, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  years == 1
                      ? context.miyoriLabel('On this day, a year ago')
                      : '${context.miyoriLabel('On this day')} · $years ${context.miyoriLabel('years ago')}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

/// Shown when both partners have done all of today's little things: the two
/// chibis lean in under a heart, with a confetti burst the first time.
class _BothDone extends StatelessWidget {
  const _BothDone({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    return Burst(
      playOnMount: true,
      count: 14,
      radius: 90,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Chibi.of(
              world.profile?.data['avatar'] as Json?,
              mood: ChibiMood.love,
              pose: ChibiPose.heart,
              full: true,
              size: 64,
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 30),
              child: PulsingHeart(size: 26),
            ),
            Chibi.of(
              partnerAvatar(world),
              partner: true,
              mood: ChibiMood.love,
              pose: ChibiPose.heart,
              full: true,
              size: 64,
            ),
          ],
        ),
      ),
    );
  }
}

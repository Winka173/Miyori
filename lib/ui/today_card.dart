import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/cloud_questions.dart' show CloudQuestions;
import '../core/domain.dart';
import '../core/model.dart';
import 'couple_journal.dart';
import 'daily_question.dart';
import 'cloud_space.dart' show CloudScope;
import 'chibi_moments.dart';
import 'design.dart';
import 'journal.dart';
import 'post.dart';
import 'strings.dart';
import 'today_mood.dart';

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
  CloudQuestions? _questions;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watchQuestions();
    // Love Pings are fetched only while someone looks at them; fetch once so
    // today's pings from both of you count here.
    final cloud = CloudScope.maybeOf(context);
    if (_fetched || cloud == null || !cloud.paired) return;
    _fetched = true;
    final love = cloud.love;
    love.viewers++;
    unawaited(love.refresh().whenComplete(() => love.viewers--));
  }

  /// The shared question is fetched while someone looks at it, and this card
  /// says who has answered, so it counts as looking.
  void _watchQuestions() {
    final cloud = CloudScope.maybeOf(context);
    final next = cloud?.paired == true ? cloud!.questions : null;
    if (identical(next, _questions)) return;
    _questions?.viewers--;
    _questions = next;
    if (next == null) return;
    next.viewers++;
    unawaited(next.refresh());
  }

  @override
  void dispose() {
    _questions?.viewers--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final love = CloudScope.maybeOf(context)?.love;
    final moods = todayMoodsOf(context);
    return love == null
        ? const _TodayCard()
        : ListenableBuilder(
            listenable: Listenable.merge([love, ?_questions, ?moods]),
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
    final moods = todayMoodsOf(context);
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
        'Today’s mood',
        Icons.mood_rounded,
        moods == null ? localMood(world) != null : moods.mine != null,
        moods?.partner != null,
        const MoodPage() as Widget,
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
          // One clear next step: the first ritual you have not done yet.
          if (rows.where((row) => !row.$3).firstOrNull case (
            final label,
            final icon,
            _,
            _,
            final screen,
          ))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: CandyButton(
                compact: true,
                icon: Icon(icon),
                label: Text(
                  '${context.miyoriLabel('Next')}: ${context.miyoriLabel(label)}',
                ),
                onPressed: () => page(context, screen),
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
                  context.miyoriTitle(item.title),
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
/// chibis smile together.
class _BothDone extends StatelessWidget {
  const _BothDone({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: 8),
    child: AnsweredTogether(),
  );
}

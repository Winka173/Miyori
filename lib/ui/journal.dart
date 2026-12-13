import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show myAvatar;

import '../core/checkin_streak.dart';
import '../core/domain.dart';
import 'cloud_mood_card.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'icon_motion.dart' show MoodMotion;
import 'strings.dart';
import 'forms.dart';
import 'memory_library.dart';
import 'trash.dart';
import 'couple_journal.dart' show journalFromSource;

export 'memory_library.dart';

const moods = [
  'Happy',
  'Loved',
  'Excited',
  'Relaxed',
  'Tired',
  'Stressed',
  'Sad',
  'Lonely',
  'Missing you',
  'Grateful',
  'Angry',
  'Calm',
  'Anxious',
  'Overwhelmed',
  'Not sure',
  'Custom',
];
const moodIcons = [
  Icons.wb_sunny_outlined,
  Icons.favorite_border,
  Icons.celebration_outlined,
  Icons.spa_outlined,
  Icons.bedtime_outlined,
  Icons.air,
  Icons.water_drop_outlined,
  Icons.nightlight_outlined,
  Icons.mail_outline,
  Icons.local_florist_outlined,
  Icons.bolt_outlined,
  Icons.waves_outlined,
  Icons.cloud_outlined,
  Icons.waves,
  Icons.help_outline,
  Icons.edit_outlined,
];

const _checkinPrompts = [
  'What made you smile today?',
  'What would make tomorrow easier?',
  'What are you grateful for today?',
  'What is one thing you want to tell me?',
  'What do you need from me right now?',
  'What helped you rest today?',
  'What small moment do you want to remember?',
  'How can we make a little more time for each other?',
  'Where did you find some calm today?',
  'What do you want to leave behind today?',
  'What felt good to finish today?',
  'What would you like us to do together soon?',
  'What would feel like a small act of care tonight?',
  'What made your day feel lighter?',
];

const _checkinStickers = {
  'Sparkle': '✦',
  'Flower': '✿',
  'Moon': '☾',
  'Heart': '♡',
};

String _checkinTitle(BuildContext context, Entry entry) {
  final title = entry.title == 'Custom'
      ? entry.data['custom'] as String? ?? ''
      : entry.title;
  if (title.trim().isEmpty) return context.miyoriLabel('Check-in');
  return entry.title == 'Custom' ? title : context.miyoriLabel(title);
}

// Parameterised copy kept here until it moves to MiyoriStrings.
class Checkins extends StatefulWidget {
  const Checkins({super.key});
  @override
  State<Checkins> createState() => _CheckinsState();
}

ChibiMood chibiMoodFor(String mood) => switch (mood) {
  'Happy' || 'Excited' || 'Grateful' => ChibiMood.happy,
  'Loved' => ChibiMood.love,
  'Missing you' => ChibiMood.smile,
  'Relaxed' || 'Calm' => ChibiMood.smile,
  'Tired' => ChibiMood.sleep,
  'Sad' ||
  'Lonely' ||
  'Stressed' ||
  'Anxious' ||
  'Overwhelmed' ||
  'Angry' => ChibiMood.cry,
  _ => ChibiMood.wink,
};

class _CheckinsState extends State<Checkins> {
  String? picked;
  String mode = 'Today';
  String author = 'Both';
  String? selectedDay;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final cloud = CloudScope.maybeOf(context);
    final ledger = cloud?.plans;
    final now = DateTime.now();
    final today = dayKey(now);
    final entries = world.list('checkin');
    final mine = entries
        .where((e) => e.date == today && e.owner == world.me)
        .firstOrNull;
    final partner = entries.where((e) => e.owner != world.me).firstOrNull;
    final prompt =
        _checkinPrompts[civil(now)
                .difference(DateTime.utc(2026, 12, 1))
                .inDays %
            _checkinPrompts.length];
    void edit(String mood) => page(
      context,
      EntryEditor(
        title: 'Today’s check-in',
        kind: 'checkin',
        id: mine?.id ?? world.singleton('checkin', '${world.me}/$today'),
        existing: mine,
        media: true,
        visibility: true,
        initial: {'title': mood, 'date': today, 'prompt': prompt},
        fields: [
          const Field('title', 'Mood', choices: ['No mood', ...moods]),
          const Field('custom', 'Your own word'),
          const Field(
            'energy',
            'Energy',
            choices: ['Very low', 'Low', 'Steady', 'High', 'Very high'],
          ),
          const Field('body', 'What happened today?', lines: 3),
          Field(
            'promptResponse',
            (mine?.data['prompt'] as String? ?? prompt),
            lines: 2,
          ),
          const Field('better', 'What would help?', lines: 2),
          const Field(
            'need',
            'What do you need?',
            choices: ['Attention', 'Encouragement', 'Space', 'Just sharing'],
          ),
          Field(
            'sticker',
            'Sticker',
            choices: ['None', ..._checkinStickers.keys],
          ),
        ],
        normalize: (data) {
          final next = {...data};
          if (next['title'] == 'No mood') next['title'] = '';
          if (next['sticker'] == 'None') next['sticker'] = '';
          const details = [
            'title',
            'energy',
            'body',
            'promptResponse',
            'better',
            'need',
            'sticker',
          ];
          if (!details.any(
                (key) => (next[key] as String? ?? '').trim().isNotEmpty,
              ) &&
              (next['media'] as List? ?? const []).isEmpty) {
            throw const FormatException(
              'Add a mood, a note or another detail to save your check-in.',
            );
          }
          if (next['title'] == 'Custom' &&
              (next['custom'] as String? ?? '').trim().isEmpty) {
            throw const FormatException(
              'Enter your own word for the custom mood.',
            );
          }
          return next;
        },
      ),
    );
    final byAuthor = entries.where(
      (entry) => switch (author) {
        'Mine' => entry.owner == world.me,
        'Partner' => entry.owner != world.me,
        _ => true,
      },
    );
    final monthCounts = <String, int>{};
    if (mode == 'This month') {
      final month = today.substring(0, 7);
      for (final entry in byAuthor) {
        if (entry.date.startsWith(month)) {
          monthCounts.update(
            entry.date,
            (count) => count + 1,
            ifAbsent: () => 1,
          );
        }
      }
    }
    final visible = byAuthor
        .where(
          (e) => selectedDay != null
              ? e.date == selectedDay
              : switch (mode) {
                  'Today' => e.date == today,
                  'This week' =>
                    e.date.compareTo(
                              dayKey(
                                civil(now).subtract(const Duration(days: 6)),
                              ),
                            ) >=
                            0 &&
                        e.date.compareTo(today) <= 0,
                  _ => e.date.startsWith(today.substring(0, 7)),
                },
        )
        .toList();

    final streak = world.preferences[checkinStreakSetting] == true
        ? checkinStreak(entries, world.me, now)
        : null;
    return Frame(
      title: context.miyoriLabel('Check-in'),
      actions: const [TrashButton(kind: 'checkin', title: 'Check-in trash')],
      children: [
        const Section(
          'How is your heart today?',
          subtitle: 'Share as much as feels right.',
        ),
        if (streak != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Panel(
              tone: CandyTone.mint,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  const ExcludeSemantics(
                    child: Icon(Icons.local_fire_department_outlined),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      MiyoriStrings.of(context).checkinStreak(streak),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Center(
          child: Column(
            children: [
              if ((picked ?? mine?.title ?? '').isNotEmpty)
                Stamp(
                  key: ValueKey('sticker-${picked ?? mine?.title}'),
                  angle: -.06,
                  child: Sticker(context.miyoriLabel(picked ?? mine!.title)),
                ),
              LivelyChibi(
                Chibi.of(
                  myAvatar(world),
                  mood: chibiMoodFor(picked ?? mine?.title ?? ''),
                  size: 104,
                ),
                key: ValueKey('chibi-${picked ?? mine?.title}'),
                hop: true,
              ),
            ],
          ),
        ),
        if (mine == null)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              // Mood faces: big, bouncy and easy to hit with a thumb.
              _MoodGrid(
                picked: picked,
                onPick: (mood) async {
                  setState(() => picked = mood);
                  if (!KeoBong.still(context)) {
                    await Future<void>.delayed(
                      const Duration(milliseconds: 450),
                    );
                  }
                  if (context.mounted) edit(mood);
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.edit_note, size: 18),
                label: const LocalizedText('Write a note'),
                onPressed: () => edit('No mood'),
              ),
            ],
          )
        else
          OutlinedButton(
            onPressed: () => edit(mine.title),
            child: const LocalizedText('Edit today’s check-in'),
          ),
        if (ledger != null) ...[
          const SizedBox(height: 12),
          CloudMoodCard(cloud!, ledger, mine: mine, key: ObjectKey(ledger)),
        ],
        const SizedBox(height: 12),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.person_outline),
          title: Text(world.partnerName),
          subtitle: Text(
            partner == null
                ? 'No shared check-in on this device yet.'
                : '${_checkinTitle(context, partner)} · ${displayDate(context, partner.date)}',
          ),
          onTap: partner == null
              ? null
              : () => page(context, CheckinDetail(partner.id)),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          children: ['Today', 'This week', 'This month']
              .map(
                (filter) => FilterChip(
                  label: Text(context.miyoriLabel(filter)),
                  selected: selectedDay == null && mode == filter,
                  onSelected: (_) => setState(() {
                    mode = filter;
                    selectedDay = null;
                  }),
                ),
              )
              .toList(),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final filter in ['Both', 'Mine', 'Partner'])
              ChoiceChip(
                label: Text(context.miyoriLabel(filter)),
                selected: author == filter,
                onSelected: (_) => setState(() => author = filter),
              ),
            TextButton.icon(
              icon: const Icon(Icons.calendar_today_outlined, size: 18),
              label: Text(
                selectedDay == null
                    ? context.miyoriLabel('Choose date')
                    : displayDate(context, selectedDay!),
              ),
              onPressed: () async {
                final day = await selectDate(
                  context,
                  initial: DateTime.tryParse(selectedDay ?? today),
                  past: true,
                );
                if (day != null && mounted) {
                  setState(() => selectedDay = dayKey(day));
                }
              },
            ),
          ],
        ),
        if (mode == 'This month')
          MonthGrid(
            month: now,
            selected: selectedDay,
            onDay: (day) => setState(() => selectedDay = dayKey(day)),
            counts: monthCounts,
          ),
        if (visible.isEmpty)
          const Empty(
            'A little room for today',
            'Check-ins show up here once you share them.',
            Icons.spa_outlined,
            art: 'journal',
          ),
        for (final item in visible)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Panel(
              onTap: () => page(context, CheckinDetail(item.id)),
              child: Row(
                children: [
                  CircleAvatar(
                    child: Icon(
                      item.title.isEmpty
                          ? Icons.edit_note
                          : moodIcons[max(0, moods.indexOf(item.title))],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _checkinTitle(context, item),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          '${item.owner == world.me ? world.myName : world.partnerName} · ${displayDate(context, item.date)}',
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class CheckinDetail extends StatelessWidget {
  const CheckinDetail(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(id);
    if (item == null || item.deleted) {
      return const Frame(
        title: 'Check-in',
        children: [LocalizedText('This check-in is unavailable.')],
      );
    }
    final linked = [
      ...world.list('memory'),
      ...world.list('memory', trash: true),
    ].where((memory) => memory.data['checkinSource'] == id).firstOrNull;
    final answer = item.data['promptResponse'] as String? ?? '';
    final sticker = _checkinStickers[item.data['sticker']];
    return Frame(
      title: _checkinTitle(context, item),
      actions: [
        if (item.owner == world.me)
          IconButton(
            tooltip: context.miyoriLabel('Delete check-in'),
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final approved = await confirm(
                context,
                'Delete this check-in?',
                'This moves the check-in to Trash. You can restore it from Check-in.',
                'Delete check-in',
              );
              if (!approved || !context.mounted) return;
              final removed = await moveToTrash(
                context,
                item,
                'Check-in moved to trash.',
              );
              if (removed != null && context.mounted) Navigator.pop(context);
            },
          ),
      ],
      children: [
        Text(displayDate(context, item.date)),
        if (item.isPrivate) const LocalizedText('Only for me'),
        if (sticker != null)
          Text(sticker, style: Theme.of(context).textTheme.headlineMedium),
        for (final key in ['energy', 'body', 'better', 'need'])
          if ((item.data[key] as String? ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                key == 'energy' || key == 'need'
                    ? context.miyoriLabel(item.data[key] as String)
                    : item.data[key] as String,
              ),
            ),
        if (answer.isNotEmpty) ...[
          Section(
            context.miyoriLabel(
              item.data['prompt'] as String? ?? 'Today’s thought',
            ),
          ),
          Text(answer),
        ],
        for (final image in item.media)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: AspectRatio(aspectRatio: 1.4, child: MediaTile(item, image)),
          ),
        if (linked != null ||
            item.media.isNotEmpty ||
            item.body.isNotEmpty ||
            answer.isNotEmpty)
          OutlinedButton(
            onPressed: () => page(
              context,
              linked == null
                  ? memoryEditor(
                      id: world.singleton('checkin-memory', id),
                      personal: item.isPrivate,
                      initial: {
                        'title':
                            'A moment from ${displayDate(context, item.date)}',
                        'media': item.media,
                        'date': item.date,
                        'body': [
                          item.body,
                          answer,
                        ].where((text) => text.isNotEmpty).join('\n\n'),
                        'checkinSource': id,
                      },
                    )
                  : MemoryDetail(linked.id, trash: linked.deleted),
            ),
            child: Text(
              linked == null ? 'Keep in Memories' : 'Open saved memory',
            ),
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.edit_note),
          label: const LocalizedText('Reflect in Journal'),
          onPressed: () => journalFromSource(context, item),
        ),
        if (item.owner != world.me)
          FilledButton.tonalIcon(
            icon: const Icon(Icons.send_outlined),
            onPressed: () => protect(context, () async {
              await world.save('ping', {
                'title': 'Thinking of you',
                'body': 'I’m here with you.',
                'symbol': '✦',
              });
              if (context.mounted) {
                note(context, 'Saved here. Share this ping from your history.');
              }
            }),
            label: const LocalizedText('Send encouragement'),
          ),
        Thread(item),
      ],
    );
  }
}

class MonthGrid extends StatelessWidget {
  const MonthGrid({
    super.key,
    required this.month,
    required this.counts,
    this.selected,
    this.onDay,
  });
  final DateTime month;
  final Map<String, int> counts;
  final String? selected;
  final ValueChanged<DateTime>? onDay;
  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month, 1);
    final count = DateTime(month.year, month.month + 1, 0).day;
    final cells = List<DateTime?>.generate(
      ((first.weekday - 1 + count) / 7).ceil() * 7,
      (index) {
        final day = index - first.weekday + 2;
        return day < 1 || day > count
            ? null
            : DateTime(month.year, month.month, day);
      },
    );
    return Panel(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              MaterialLocalizations.of(context).formatMonthYear(month),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Row(
            children: [
              for (final text in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(child: Center(child: Text(text))),
            ],
          ),
          for (var row = 0; row < cells.length; row += 7)
            Row(
              children: [
                for (final date in cells.skip(row).take(7))
                  Expanded(
                    child: date == null
                        ? const SizedBox(height: 48)
                        : Semantics(
                            button: onDay != null,
                            selected: dayKey(date) == selected,
                            label:
                                '${displayDate(context, dayKey(date))}, ${counts[dayKey(date)] ?? 0} entries',
                            excludeSemantics: true,
                            child: InkWell(
                              onTap: onDay == null ? null : () => onDay!(date),
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                height: 48,
                                decoration: BoxDecoration(
                                  color: dayKey(date) == selected
                                      ? Theme.of(context)
                                            .colorScheme
                                            .primaryContainer
                                      : null,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text('${date.day}'),
                                    if ((counts[dayKey(date)] ?? 0) > 0)
                                      Icon(
                                        Icons.circle,
                                        size: 6,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Image for a mood face, or null for "Custom".
String? moodFace(String mood) => switch (mood) {
  'Missing you' => 'assets/illustrations/keobong/moods/mood-missing.webp',
  'Not sure' => 'assets/illustrations/keobong/moods/mood-unsure.webp',
  'Custom' => null,
  _ => 'assets/illustrations/keobong/moods/mood-${mood.toLowerCase()}.webp',
};

class _MoodGrid extends StatelessWidget {
  const _MoodGrid({required this.picked, required this.onPick});
  final String? picked;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth > 560 ? 6 : 4;
      final width = (box.maxWidth - 8 * (columns - 1)) / columns;
      return Wrap(
        spacing: 8,
        runSpacing: 10,
        children: [
          for (final (i, mood) in moods.indexed)
            SizedBox(
              width: width,
              child: StaggerIn(
                index: i % 12,
                child: Semantics(
                  button: true,
                  selected: picked == mood,
                  label: context.miyoriLabel(mood),
                  excludeSemantics: true,
                  child: InkResponse(
                    radius: width / 2,
                    onTap: () => onPick(mood),
                    child: Column(
                      children: [
                        AnimatedScale(
                          scale: picked == mood ? 1.22 : 1,
                          duration: KeoBong.still(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 320),
                          curve: Curves.elasticOut,
                          child: switch (moodFace(mood)) {
                            // The face acts out its mood once when picked.
                            final face? => MoodMotion(
                              mood: mood,
                              active: picked == mood,
                              child: Image.asset(
                                face,
                                width: 54,
                                height: 54,
                                errorBuilder: (_, _, _) =>
                                    Icon(moodIcons[i], size: 40),
                              ),
                            ),
                            null => SizedBox.square(
                              dimension: 54,
                              child: Icon(moodIcons[i], size: 34),
                            ),
                          },
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.miyoriLabel(mood),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

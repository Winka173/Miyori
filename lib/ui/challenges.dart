import 'package:material_ui/material_ui.dart';

import '../core/challenges.dart';
import '../core/domain.dart';
import '../core/model.dart';
import 'couple_journal.dart';
import 'daily_question.dart';
import 'design.dart';
import 'forms.dart';
import 'plans.dart';
import 'strings.dart';
import 'trash.dart';

/// Parameterized Challenge strings. The lead may move these into
/// [MiyoriStrings].
extension ChallengeStrings on MiyoriStrings {
  String challengeLength(int steps, {required bool journey}) => vi
      ? '$steps ${journey ? 'bước' : 'ngày'}'
      : journey
      ? '$steps ${steps == 1 ? 'step' : 'steps'}'
      : '$steps ${steps == 1 ? 'day' : 'days'}';
  String challengeProgress(int done, int total) =>
      vi ? 'Đã xong $done/$total bước' : '$done of $total steps done';
  String challengeStreak(int days) => vi
      ? '$days ngày liên tiếp'
      : '$days ${days == 1 ? 'day' : 'days'} in a row';
  String challengeBest(int days) => vi
      ? 'Chuỗi dài nhất: $days ngày'
      : 'Longest run: $days ${days == 1 ? 'day' : 'days'}';
  String challengeStarted(String date) =>
      vi ? 'Bắt đầu $date' : 'Started $date';
  String challengeFinished(String date) =>
      vi ? 'Hoàn thành $date' : 'Finished $date';
}

typedef _Run = ({Entry entry, ChallengeProgress progress});

List<_Run> _runs(World world) => [
  for (final entry in world.list(challengeKind))
    if (ChallengeProgress.of(entry.data) case final progress?)
      (entry: entry, progress: progress),
];

const _statusLabels = {
  ChallengeStatus.active: 'In progress',
  ChallengeStatus.paused: 'Paused',
  ChallengeStatus.completed: 'Finished',
  ChallengeStatus.abandoned: 'Set aside',
};

/// Challenges and Guided Journeys directory.
class Challenges extends StatelessWidget {
  const Challenges({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final strings = MiyoriStrings.of(context);
    final runs = _runs(world);
    final open = runs
        .where(
          (run) =>
              run.progress.status == ChallengeStatus.active ||
              run.progress.status == ChallengeStatus.paused,
        )
        .toList();
    final closed = runs.where((run) => !open.contains(run)).toList();
    final busy = {for (final run in open) run.progress.template.id};
    Widget template(ChallengeTemplate item) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CandyCard(
        tone: item.journey ? CandyTone.lavender : CandyTone.butter,
        onTap: () => page(context, ChallengePreview(item.id)),
        child: Row(
          children: [
            CandyIcon(
              item.journey ? Icons.explore_outlined : Icons.flag_rounded,
              size: 44,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title(strings.vi),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(item.summary(strings.vi)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Chip(
              label: Text(
                strings.challengeLength(item.length, journey: item.journey),
              ),
            ),
          ],
        ),
      ),
    );
    return Frame(
      title: 'Challenges and Journeys',
      localizeTitle: true,
      actions: const [
        TrashButton(kind: challengeKind, title: 'Challenge trash'),
      ],
      children: [
        const Panel(
          tone: CandyTone.mint,
          stitched: true,
          child: LocalizedText(
            'Optional little activities to try together. Skip a day, pause or set one aside whenever you like. There are no points and nothing to lose.',
          ),
        ),
        if (open.isNotEmpty) ...[
          const Section('In progress', localize: true),
          for (final run in open) _RunTile(run),
        ],
        const Section('Challenges', localize: true),
        for (final item in challengeCatalog)
          if (!item.journey && !busy.contains(item.id)) template(item),
        const Section(
          'Guided Journeys',
          subtitle: 'Reflection prompts to take at your own pace.',
          localize: true,
        ),
        for (final item in challengeCatalog)
          if (item.journey && !busy.contains(item.id)) template(item),
        if (closed.isNotEmpty) ...[
          const Section('Finished and set aside', localize: true),
          for (final run in closed) _RunTile(run),
        ],
        const SizedBox(height: 8),
        const LocalizedText(
          'These activities are for fun and connection. They are not professional advice or therapy.',
        ),
      ],
    );
  }
}

class _RunTile extends StatelessWidget {
  const _RunTile(this.run);
  final _Run run;
  @override
  Widget build(BuildContext context) {
    final strings = MiyoriStrings.of(context);
    final progress = run.progress;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CandyCard(
        tone: progress.status == ChallengeStatus.completed
            ? CandyTone.mint
            : CandyTone.sky,
        onTap: () => page(context, ChallengeDetail(run.entry.id)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    progress.template.title(strings.vi),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                LocalizedText(_statusLabels[progress.status]!),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: progress.fraction,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              semanticsLabel: strings.challengeProgress(
                progress.doneCount,
                progress.template.length,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              strings.challengeProgress(
                progress.doneCount,
                progress.template.length,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _openLink(BuildContext context, ChallengeLink link) =>
    switch (link) {
      ChallengeLink.journal => page(context, const CoupleJournal()),
      ChallengeLink.question => page(context, const DailyQuestion()),
      ChallengeLink.calendar => page(context, const CalendarView()),
      ChallengeLink.none => Future.value(),
    };

const _linkLabels = {
  ChallengeLink.journal: 'Open Journal',
  ChallengeLink.question: 'Open today’s question',
  ChallengeLink.calendar: 'Open Calendar',
};

/// A catalog template with its steps and a start button.
class ChallengePreview extends StatelessWidget {
  const ChallengePreview(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final strings = MiyoriStrings.of(context);
    final template = challengeTemplate(id);
    if (template == null) {
      return const Frame(
        title: 'Challenges and Journeys',
        localizeTitle: true,
        children: [
          Empty(
            'This activity is not available',
            'It may come from a newer version of Miyori.',
            Icons.flag_rounded,
            localize: true,
          ),
        ],
      );
    }
    final previous = _runs(world)
        .where((run) => run.progress.template.id == id)
        .firstOrNull;
    Future<void> start() => protect(context, () async {
      final today = DateTime.now();
      final saved = previous == null
          ? await world.save(challengeKind, startChallenge(template, today))
          : await world.save(
              challengeKind,
              restartChallenge(previous.entry.data, today),
              id: previous.entry.id,
              expectedOperation: previous.entry.operation,
            );
      if (context.mounted) {
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => ChallengeDetail(saved.id)),
        );
      }
    });
    final open =
        previous != null &&
        (previous.progress.status == ChallengeStatus.active ||
            previous.progress.status == ChallengeStatus.paused);
    return Frame(
      title: template.title(strings.vi),
      children: [
        Panel(
          tone: template.journey ? CandyTone.lavender : CandyTone.butter,
          stitched: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                template.summary(strings.vi),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 8),
              Text(
                strings.challengeLength(
                  template.length,
                  journey: template.journey,
                ),
              ),
              const SizedBox(height: 12),
              CandyButton(
                icon: const Icon(Icons.play_arrow_rounded),
                label: LocalizedText(
                  open
                      ? 'Continue'
                      : previous == null
                      ? 'Start together'
                      : 'Start again',
                ),
                onPressed: open
                    ? () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute(
                          builder: (_) => ChallengeDetail(previous.entry.id),
                        ),
                      )
                    : start,
              ),
            ],
          ),
        ),
        const Section('Steps', localize: true),
        for (var i = 0; i < template.length; i++)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(radius: 14, child: Text('${i + 1}')),
            title: Text(template.steps[i].text(strings.vi)),
          ),
      ],
    );
  }
}

/// One started challenge or journey: today's step, progress and controls.
class ChallengeDetail extends StatefulWidget {
  const ChallengeDetail(this.id, {super.key});
  final String id;
  @override
  State<ChallengeDetail> createState() => _ChallengeDetailState();
}

class _ChallengeDetailState extends State<ChallengeDetail> {
  bool _busy = false;

  Future<void> _change(
    Entry entry,
    Json Function(Json data) next, {
    bool celebrateDone = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    final world = WorldScope.of(context);
    await protect(context, () async {
      final saved = await world.save(
        challengeKind,
        next(entry.data),
        id: entry.id,
        expectedOperation: entry.operation,
      );
      final wasDone =
          ChallengeProgress.of(entry.data)?.status == ChallengeStatus.completed;
      final done =
          ChallengeProgress.of(saved.data)?.status == ChallengeStatus.completed;
      if (celebrateDone && done && !wasDone && mounted) {
        celebrate(context, text: 'Challenge complete!');
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final strings = MiyoriStrings.of(context);
    final entry = world.entry(widget.id);
    final progress = entry == null || entry.kind != challengeKind
        ? null
        : ChallengeProgress.of(entry.data);
    if (entry == null || entry.deleted || progress == null) {
      return const Frame(
        title: 'Challenges and Journeys',
        localizeTitle: true,
        children: [
          Empty(
            'This challenge is no longer here',
            'It may have been moved to Trash.',
            Icons.flag_rounded,
            localize: true,
          ),
        ],
      );
    }
    final template = progress.template;
    final now = DateTime.now();
    final status = progress.status;
    final active = status == ChallengeStatus.active && !_busy;
    final next = progress.nextStep;
    final streak = progress.streak(now);
    final best = progress.bestStreak;
    Future<void> apply(Json Function(Json data) change, {bool done = false}) =>
        _change(entry, change, celebrateDone: done);

    Widget stepRow(int i) {
      final step = template.steps[i];
      final day = progress.done[i];
      final skipped = progress.isSkipped(i);
      return ListTile(
        key: ValueKey('challenge-step-$i'),
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          day != null
              ? Icons.check_circle_rounded
              : skipped
              ? Icons.redo_rounded
              : Icons.radio_button_unchecked,
          color: day != null ? Theme.of(context).colorScheme.primary : null,
          semanticLabel: context.miyoriLabel(
            day != null
                ? 'Done'
                : skipped
                ? 'Skipped'
                : 'Not done yet',
          ),
        ),
        title: Text(step.text(strings.vi)),
        subtitle: day == null ? null : Text(displayDate(context, day)),
        onTap: !active
            ? null
            : () => apply(
                (data) => day != null || skipped
                    ? clearStep(data, i)
                    : tickStep(data, i, DateTime.now()),
                done: true,
              ),
      );
    }

    return Frame(
      title: template.title(strings.vi),
      actions: [
        PopupMenuButton<String>(
          tooltip: context.miyoriLabel('More options'),
          onSelected: (value) async {
            switch (value) {
              case 'restart':
                final ok = await confirm(
                  context,
                  'Start again from step one?',
                  'Ticked steps are cleared. Your Journal and answers stay.',
                  'Start again',
                );
                if (ok && context.mounted) {
                  await apply((data) => restartChallenge(data, DateTime.now()));
                }
              case 'abandon':
                final ok = await confirm(
                  context,
                  'Set this one aside?',
                  'It moves to Finished and set aside. You can start it again later.',
                  'Set aside',
                );
                if (ok && context.mounted) await apply(abandonChallenge);
              case 'delete':
                final ok = await confirm(
                  context,
                  'Move to Trash?',
                  'You can restore it from Trash.',
                  'Move to Trash',
                );
                if (!ok || !context.mounted) return;
                await protect(context, () async {
                  final gone = await world.save(
                    challengeKind,
                    entry.data,
                    id: entry.id,
                    deleted: true,
                    expectedOperation: entry.operation,
                  );
                  if (!context.mounted) return;
                  offerUndo(context, 'Removed.', before: entry, after: gone);
                  Navigator.pop(context);
                });
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'restart',
              child: LocalizedText('Start again'),
            ),
            if (status != ChallengeStatus.completed &&
                status != ChallengeStatus.abandoned)
              PopupMenuItem(
                value: 'abandon',
                child: LocalizedText('Set aside'),
              ),
            PopupMenuItem(
              value: 'delete',
              child: LocalizedText('Move to Trash'),
            ),
          ],
        ),
      ],
      children: [
        Panel(
          tone: status == ChallengeStatus.completed
              ? CandyTone.mint
              : template.journey
              ? CandyTone.lavender
              : CandyTone.butter,
          stitched: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(template.summary(strings.vi))),
                  Sticker(
                    context.miyoriLabel(_statusLabels[status]!),
                    angle: .05,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: progress.fraction,
                minHeight: 10,
                borderRadius: BorderRadius.circular(5),
                semanticsLabel: strings.challengeProgress(
                  progress.doneCount,
                  template.length,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                strings.challengeProgress(progress.doneCount, template.length),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                progress.completedOn != null
                    ? strings.challengeFinished(
                        displayDate(context, progress.completedOn!),
                      )
                    : strings.challengeStarted(
                        displayDate(context, progress.started),
                      ),
              ),
              if (streak > 0 || best > 1) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (streak > 0) ...[
                      PopNumber('$streak', size: 34),
                      const SizedBox(width: 8),
                      Expanded(child: Text(strings.challengeStreak(streak))),
                    ] else
                      Expanded(child: Text(strings.challengeBest(best))),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (status == ChallengeStatus.active && next != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: CandyCard(
              tone: CandyTone.rose,
              stitched: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.stepOf(next + 1, template.length),
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    template.steps[next].text(strings.vi),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      CandyButton(
                        compact: true,
                        icon: const Icon(Icons.check_rounded),
                        label: const LocalizedText('Mark as done'),
                        onPressed: !active
                            ? null
                            : () => apply(
                                (data) => tickStep(data, next, DateTime.now()),
                                done: true,
                              ),
                      ),
                      TextButton(
                        onPressed: !active
                            ? null
                            : () => apply(
                                (data) => skipStep(data, next, DateTime.now()),
                                done: true,
                              ),
                        child: const LocalizedText('Skip this one'),
                      ),
                      if (_linkLabels[template.steps[next].link]
                          case final label?)
                        TextButton.icon(
                          icon: const Icon(Icons.open_in_new_rounded),
                          label: LocalizedText(label),
                          onPressed: () =>
                              _openLink(context, template.steps[next].link),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (status == ChallengeStatus.completed)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Center(
              child: Stamp(
                child: Sticker(context.miyoriLabel('Challenge complete!')),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (status == ChallengeStatus.active)
              OutlinedButton.icon(
                icon: const Icon(Icons.pause_rounded),
                label: const LocalizedText('Pause'),
                onPressed: _busy ? null : () => apply(pauseChallenge),
              ),
            if (status == ChallengeStatus.paused)
              CandyButton(
                compact: true,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const LocalizedText('Resume'),
                onPressed: _busy ? null : () => apply(resumeChallenge),
              ),
            if (status == ChallengeStatus.abandoned ||
                status == ChallengeStatus.completed)
              CandyButton(
                compact: true,
                icon: const Icon(Icons.replay_rounded),
                label: const LocalizedText('Start again'),
                onPressed: _busy
                    ? null
                    : () => apply(
                        (data) => restartChallenge(data, DateTime.now()),
                      ),
              ),
          ],
        ),
        if (status == ChallengeStatus.paused)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LocalizedText('Paused. Resume whenever it suits you both.'),
          ),
        const Section('Steps', localize: true),
        for (var i = 0; i < template.length; i++) stepRow(i),
      ],
    );
  }
}

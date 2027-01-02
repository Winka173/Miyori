import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/review_prompt.dart';
import '../core/cloud_account.dart';
import '../core/cloud_questions.dart';
import '../core/question_bank.dart';
import 'chibi_moments.dart';
import 'daily_question.dart' show QuestionLibrary;
import 'design.dart';
import 'field_dialog.dart';
import 'forms.dart';
import 'moments.dart';
import 'plans.dart' show pickCalendarZone;
import 'strings.dart';

class CloudQuestionPage extends StatefulWidget {
  const CloudQuestionPage(this.account, {super.key});
  final CloudAccount account;

  @override
  State<CloudQuestionPage> createState() => _CloudQuestionPageState();
}

class _CloudQuestionPageState extends State<CloudQuestionPage> {
  CloudQuestions get questions => widget.account.questions;
  String? _selected;
  bool _changingZone = false;

  @override
  void initState() {
    super.initState();
    questions.viewers++;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.account.refresh());
    });
  }

  @override
  void dispose() {
    questions.viewers--;
    super.dispose();
  }

  Future<void> _edit(String day) async {
    final couple = questions.coupleId;
    if (couple == null) return;
    final choice = await showDialog<({String answer, bool submit})>(
      context: context,
      builder: (_) => QuestionAnswerDialog(questions.draft(day)?.body ?? ''),
    );
    if (choice == null || !mounted || questions.coupleId != couple) return;
    final vault = WorldScope.of(context).vault;
    await protect(context, () async {
      await questions.save(day, choice.answer, submit: choice.submit);
      if (choice.submit) {
        if (mounted) letterMoment(context);
        unawaited(ReviewPrompt.moment(vault));
      }
    });
  }

  Future<void> _changeZone() async {
    final couple = questions.coupleId;
    if (couple == null) return;
    setState(() => _changingZone = true);
    await protect(context, () async {
      final chosen = await pickCalendarZone(
        context,
        questions.timezone ?? 'UTC',
        allowDeviceTime: false,
      );
      if (chosen == null ||
          !mounted ||
          questions.coupleId != couple ||
          chosen == questions.timezone) {
        return;
      }
      await questions.changeTimezone(chosen);
    });
    if (mounted) setState(() => _changingZone = false);
  }

  /// The day's prompt in the app language. A day the cloud has not assigned
  /// yet shows the catalog 2 prompt the server will pick for it.
  String _prompt(BuildContext context, String date, CloudQuestionDay? day) {
    final question = day == null
        ? questionById(cloudPromptForDay(date))
        : day.question;
    return question?.text(MiyoriStrings.of(context).vi) ??
        context.miyoriLabel('Shared question');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: questions,
    builder: (context, _) {
      final world = WorldScope.of(context);
      final today = questions.today;
      final date = _selected ?? today?.date;
      final day = date == today?.date
          ? today
          : questions.history
                .where((question) => question.date == date)
                .firstOrNull;
      final draft = date == null ? null : questions.draft(date);
      final history =
          <String>{
              ...questions.history.map((question) => question.date),
              ...questions.draftDays,
            }.where((item) => item != today?.date).toList()
            ..sort((a, b) => b.compareTo(a));
      final sending = date != null && date == questions.sending;
      return Frame(
        title: 'Answer together',
        localizeTitle: true,
        actions: [
          IconButton(
            tooltip: context.miyoriLabel('Question library'),
            onPressed: () => page(context, const QuestionLibrary()),
            icon: const Icon(Icons.menu_book_outlined),
          ),
          IconButton(
            tooltip: context.miyoriLabel('Sync shared questions'),
            onPressed: questions.available ? widget.account.refresh : null,
            icon: const Icon(Icons.refresh),
          ),
          if (questions.available && questions.timezone != null)
            IconButton(
              tooltip: context.miyoriLabel('Question time zone'),
              onPressed: _changingZone ? null : _changeZone,
              icon: const Icon(Icons.schedule_outlined),
            ),
        ],
        children: [
          if (!questions.available)
            const Empty(
              'Shared questions are unavailable',
              'Pair with your partner to answer together.',
              Icons.cloud_off_outlined,
              localize: true,
              art: 'nopartner',
            )
          else ...[
            if (questions.loading) const LinearProgressIndicator(),
            if (questions.problem case final problem?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Semantics(
                  liveRegion: true,
                  child: LocalizedText(problem),
                ),
              ),
            if (date != null) ...[
              Scene(
                height: 190,
                artwork: SceneArtwork.night,
                pair: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayDate(context, date),
                      style: const TextStyle(color: petal),
                    ),
                    const SizedBox(height: 10),
                    TypeText(
                      _prompt(context, date, day),
                      style: Theme.of(context).textTheme.headlineMedium!
                          .copyWith(color: paper),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (date == today?.date) ...[
                AnswerPair(
                  mine: day?.mine != null,
                  partner:
                      day?.partnerSubmitted == true || day?.partner != null,
                ),
                const SizedBox(height: 10),
              ],
              if (day?.mine case final answer?) ...[
                Section(world.myName, localize: false),
                Panel(child: Text(answer)),
                Section(world.partnerName, localize: false),
                FlipCard(
                  flipped: day?.partner != null,
                  back: Panel(
                    tone: CandyTone.lavender,
                    child: Text(day?.partner ?? ''),
                  ),
                  front: Panel(
                    stitched: true,
                    child: Row(
                      children: [
                        const Icon(Icons.hourglass_bottom_rounded),
                        const SizedBox(width: 12),
                        Expanded(
                          child: LocalizedText(
                            'Answer sent. Waiting for your partner.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else ...[
                if (day?.partnerSubmitted == true)
                  const LocalizedText(
                    'Your partner answered. Send yours to open both answers.',
                  ),
                if (draft?.queued == true)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Semantics(
                      liveRegion: true,
                      child: LocalizedText(
                        sending
                            ? 'Sending your answer…'
                            : 'Your answer is queued to send.',
                      ),
                    ),
                  ),
                if (draft == null || !draft.queued)
                  FilledButton(
                    onPressed: sending ? null : () => _edit(date),
                    child: LocalizedText(
                      draft == null ? 'Write my answer' : 'Open my draft',
                    ),
                  ),
              ],
              if (draft != null) ...[
                if (draft.problem case final problem?)
                  Semantics(liveRegion: true, child: LocalizedText(problem)),
                if (day?.mine != null || draft.queued)
                  Panel(child: Text(draft.body)),
                if (!sending)
                  TextButton(
                    onPressed: () => protect(context, () async {
                      if (await confirm(
                        context,
                        'Discard your draft?',
                        'This clears the draft saved on this device.',
                        'Discard draft',
                      )) {
                        await questions.discard(date);
                      }
                    }),
                    child: const LocalizedText('Discard draft'),
                  ),
              ],
            ],
            if (_selected != null)
              TextButton(
                onPressed: () => setState(() => _selected = null),
                child: const LocalizedText('Back to today'),
              ),
            if (history.isNotEmpty) ...[
              const Section('Past questions', localize: true),
              for (final day in history)
                ListTile(
                  leading: const Icon(Icons.history),
                  title: Text(displayDate(context, day)),
                  onTap: () => setState(() => _selected = day),
                ),
            ],
            if (questions.hasOlder)
              TextButton(
                onPressed: questions.loading ? null : questions.older,
                child: const LocalizedText('Older answers'),
              ),
          ],
        ],
      );
    },
  );
}

class QuestionAnswerDialog extends StatefulWidget {
  const QuestionAnswerDialog(this.initial, {super.key});
  final String initial;

  @override
  State<QuestionAnswerDialog> createState() => _QuestionAnswerDialogState();
}

class _QuestionAnswerDialogState extends State<QuestionAnswerDialog> {
  late final _answer = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  void _finish(bool submit) =>
      Navigator.pop(context, (answer: _answer.text.trim(), submit: submit));

  @override
  Widget build(BuildContext context) {
    final empty = _answer.text.trim().isEmpty;
    return FieldDialog(
      title: 'Your answer',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LocalizedText(
            'You can edit a draft. Sent answers open after both of you reply.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _answer,
            minLines: 3,
            maxLines: 6,
            maxLength: 1200,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: context.miyoriLabel('Your answer'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const LocalizedText('Cancel'),
        ),
        TextButton(
          onPressed: empty ? null : () => _finish(false),
          child: const LocalizedText('Save draft'),
        ),
        FilledButton(
          onPressed: empty ? null : () => _finish(true),
          child: const LocalizedText('Send answer'),
        ),
      ],
    );
  }
}

import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/review_prompt.dart';
import '../core/cloud_account.dart';
import '../core/cloud_avatar.dart' show myAvatar, partnerAvatar;
import '../core/domain.dart';
import '../core/model.dart';
import '../core/question_bank.dart';
import 'chibi_moments.dart' show AnsweredTogether;
import 'cloud_question_page.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'strings.dart';
import 'forms.dart';
import 'moments.dart';

/// The civil UTC day. Kept for older callers; the local page uses
/// [localQuestionDay] so the question changes at the device's midnight.
String questionDay(DateTime time) => dayKey(time.toUtc());

/// The civil day on this device's clock, in the shared `YYYY-MM-DD` format.
String localQuestionDay(DateTime time) => dayKey(time.toLocal());

/// The English daily question for [date] with no filters applied.
String questionFor(String date) => dailyQuestion(date).en;

Widget sharedQuestion(CloudAccount account) => CloudQuestionPage(account);

const _prefsKey = 'dailyQuestions';

QuestionPrefs questionPrefs(World world) =>
    QuestionPrefs.read(world.preferences[_prefsKey]);

Future<void> saveQuestionPrefs(World world, QuestionPrefs prefs) =>
    world.setting(_prefsKey, prefs.encode());

class DailyQuestion extends StatefulWidget {
  const DailyQuestion({super.key});
  @override
  State<DailyQuestion> createState() => _DailyQuestionState();
}

class _DailyQuestionState extends State<DailyQuestion> {
  String? selected;

  Future<void> _write(World world, String day, String title, int? id) async {
    final answer = await askText(context, 'A thought for today', 'Your answer');
    if (answer == null || !mounted) return;
    if (answer.isEmpty) {
      note(context, 'Write something first, or cancel.');
      return;
    }
    await protect(context, () async {
      await world.save('daily_answer', {
        'title': title,
        'questionId': ?id,
        'date': day,
        'body': answer,
      }, id: world.singleton('daily_answer', '${world.me}/$day'));
      if (mounted) letterMoment(context);
      unawaited(ReviewPrompt.moment(world.vault));
    });
  }

  Future<void> _together(World world, String day, Question question) async {
    final vi = MiyoriStrings.of(context).vi;
    final answers = await page<({String mine, String partner})>(
      context,
      _SameDeviceAnswers(question: question.text(vi)),
    );
    if (answers == null || !mounted) return;
    await protect(context, () async {
      await world.save('daily_answer', {
        'title': question.text(vi),
        'questionId': question.id,
        'date': day,
        'body': answers.mine,
        'partnerBody': answers.partner,
        'sameDevice': true,
      }, id: world.singleton('daily_answer', '${world.me}/$day'));
      if (mounted) letterMoment(context, letters: 2);
      unawaited(ReviewPrompt.moment(world.vault));
    });
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final cloud = CloudScope.maybeOf(context);
    // Paired in the cloud, today's question is the shared one: each answers
    // on their own phone and both see who has answered.
    if (selected == null &&
        cloud != null &&
        cloud.paired &&
        cloud.questions.available) {
      return sharedQuestion(cloud);
    }
    final vi = MiyoriStrings.of(context).vi;
    final prefs = questionPrefs(world);
    final today = localQuestionDay(DateTime.now());
    final day = selected ?? today;
    final entries = world.list('daily_answer');
    final answers = entries.where((entry) => entry.date == day);
    final mine = answers.where((entry) => entry.owner == world.me).firstOrNull;
    final other = answers.where((entry) => entry.owner != world.me).firstOrNull;
    final history = entries
        .map((entry) => entry.date)
        .where((date) => date != today)
        .toSet();
    final pick = dailyQuestion(day, prefs);
    final stored = mine ?? other;
    final storedId = stored?.data['questionId'];
    final current = stored == null
        ? pick
        : storedId is int
        ? questionById(storedId)
        : null;
    // An answered day keeps the exact question text that was answered.
    final question = stored == null
        ? pick.text(vi)
        : context.miyoriLabel(stored.title);
    final partnerHere = mine?.data['partnerBody'] as String?;
    final unanswered = mine == null && other == null;
    final favorite = current != null && prefs.favorites.contains(current.id);

    return Frame(
      localizeTitle: true,
      title: 'Question of the day',
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('Question library'),
          onPressed: () => page(context, const QuestionLibrary()),
          icon: const Icon(Icons.menu_book_outlined),
        ),
        IconButton(
          tooltip: context.miyoriLabel('Question settings'),
          onPressed: () => showQuestionSettings(context),
          icon: const Icon(Icons.tune_rounded),
        ),
      ],
      children: [
        Scene(
          height: 180,
          artwork: SceneArtwork.night,
          pair: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                displayDate(context, day),
                style: const TextStyle(color: petal),
              ),
              const SizedBox(height: 10),
              TypeText(
                question,
                key: ValueKey(question),
                style: Theme.of(context).textTheme.headlineMedium!
                    .copyWith(color: paper),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (current != null)
              Chip(
                avatar: const Icon(Icons.label_outline, size: 18),
                label: LocalizedText(current.category.label),
              ),
            if (current != null)
              IconButton(
                tooltip: context.miyoriLabel(
                  favorite ? 'Remove from favorites' : 'Add to favorites',
                ),
                isSelected: favorite,
                onPressed: () => protect(
                  context,
                  () => saveQuestionPrefs(
                    world,
                    prefs.toggleFavorite(current.id),
                  ),
                ),
                icon: Icon(
                  favorite ? Icons.star_rounded : Icons.star_outline_rounded,
                ),
              ),
            if (day == today && unanswered)
              TextButton.icon(
                onPressed: () => protect(
                  context,
                  () => saveQuestionPrefs(world, prefs.skip(pick.id)),
                ),
                icon: const Icon(Icons.skip_next_rounded),
                label: const LocalizedText('Skip this question'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (cloud?.paired == true)
          OutlinedButton.icon(
            onPressed: () => page(context, sharedQuestion(cloud!)),
            icon: const Icon(Icons.people_outline),
            label: const LocalizedText('Each answer on your own phone'),
          ),
        if (mine == null)
          FilledButton(
            onPressed: () => _write(
              world,
              day,
              stored?.title ?? pick.text(vi),
              stored == null ? pick.id : current?.id,
            ),
            child: const LocalizedText('Write my answer'),
          ),
        if (unanswered)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
              onPressed: () => _together(world, day, pick),
              icon: const Icon(Icons.phonelink_ring_outlined),
              label: const LocalizedText('Answer side by side on this phone'),
            ),
          ),
        if (mine != null) ...[
          Section(world.myName, localize: false),
          Panel(child: Text(mine.body)),
        ],
        if (partnerHere != null) ...[
          Section(world.partnerName, localize: false),
          Panel(tone: CandyTone.lavender, child: Text(partnerHere)),
        ],
        if (other != null) ...[
          Section(world.partnerName, localize: false),
          FlipCard(
            flipped: mine != null && other.data['sealed'] != true,
            back: Panel(tone: CandyTone.lavender, child: Text(other.body)),
            front: Panel(
              stitched: true,
              child: Row(
                children: [
                  const Icon(Icons.lock_rounded),
                  const SizedBox(width: 12),
                  Expanded(
                    child: LocalizedText(
                      mine == null
                          ? 'Write your answer first. Both answers open when you’ve both replied.'
                          : 'You can open the imported answer after yours is saved.',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ] else if (mine != null && partnerHere == null)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LocalizedText(
              'Saved here. Use Backup & transfer to exchange answers.',
            ),
          ),
        if (day != today)
          TextButton(
            onPressed: () => setState(() => selected = null),
            child: const LocalizedText('Back to today'),
          ),
        if (history.isNotEmpty) ...[
          const Section('Past questions', localize: true),
          for (final previous in history)
            ListTile(
              title: Text(displayDate(context, previous)),
              leading: const Icon(Icons.history),
              onTap: () => setState(() => selected = previous),
            ),
        ],
      ],
    );
  }
}

/// Categories and the deepest sensitivity the daily question may use.
Future<void> showQuestionSettings(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _QuestionSettings(),
    );

class _QuestionSettings extends StatelessWidget {
  const _QuestionSettings();

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final prefs = questionPrefs(world);
    final on = QuestionCategory.values.length - prefs.off.length;
    void save(QuestionPrefs next) =>
        protect(context, () => saveQuestionPrefs(world, next));
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .8,
      maxChildSize: .95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          const Section('Question settings', localize: true),
          const LocalizedText(
            'Choose how deep questions can go and which topics to include.',
          ),
          const SizedBox(height: 16),
          SegmentedButton<Sensitivity>(
            segments: [
              for (final level in Sensitivity.values)
                ButtonSegment(value: level, label: LocalizedText(level.label)),
            ],
            selected: {prefs.max},
            onSelectionChanged: (value) =>
                save(prefs.copyWith(max: value.single)),
          ),
          const SizedBox(height: 12),
          for (final category in QuestionCategory.values)
            SwitchListTile(
              title: LocalizedText(category.label),
              value: !prefs.off.contains(category),
              // Keep at least one topic switched on.
              onChanged: !prefs.off.contains(category) && on == 1
                  ? null
                  : (value) => save(
                      prefs.copyWith(
                        off: value
                            ? ({...prefs.off}..remove(category))
                            : {...prefs.off, category},
                      ),
                    ),
            ),
          if (prefs.skipped.isNotEmpty)
            TextButton(
              onPressed: () => save(prefs.copyWith(skipped: {})),
              child: const LocalizedText('Bring back skipped questions'),
            ),
        ],
      ),
    );
  }
}

/// Browse the whole bank by category, search it and star favorites.
class QuestionLibrary extends StatefulWidget {
  const QuestionLibrary({super.key});
  @override
  State<QuestionLibrary> createState() => _QuestionLibraryState();
}

class _QuestionLibraryState extends State<QuestionLibrary> {
  final _search = TextEditingController();
  QuestionCategory? _category;
  bool _favorites = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final prefs = questionPrefs(world);
    final vi = MiyoriStrings.of(context).vi;
    final results = searchQuestions(
      _search.text,
      category: _category,
      only: _favorites ? prefs.favorites : null,
    );
    Widget chip(String label, bool chosen, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: LocalizedText(label),
        selected: chosen,
        onSelected: (_) => setState(onTap),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: KineticText(
          context.miyoriLabel('Question library'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                labelText: context.miyoriLabel('Search questions'),
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                chip('All', _category == null && !_favorites, () {
                  _category = null;
                  _favorites = false;
                }),
                chip('Favorites', _favorites, () => _favorites = !_favorites),
                for (final category in QuestionCategory.values)
                  chip(
                    category.label,
                    _category == category,
                    () => _category = _category == category ? null : category,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                MiyoriStrings.of(context).questionCount(results.length),
              ),
            ),
          ),
          Expanded(
            child: results.isEmpty
                ? const Empty(
                    'No questions found',
                    'Try another word or topic.',
                    Icons.search_off_rounded,
                    localize: true,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
                    itemCount: results.length,
                    itemBuilder: (context, index) {
                      final question = results[index];
                      final starred = prefs.favorites.contains(question.id);
                      return ListTile(
                        title: Text(question.text(vi)),
                        subtitle: Text(
                          '${context.miyoriLabel(question.category.label)} · ${context.miyoriLabel(question.sensitivity.label)}',
                        ),
                        trailing: IconButton(
                          tooltip: context.miyoriLabel(
                            starred
                                ? 'Remove from favorites'
                                : 'Add to favorites',
                          ),
                          isSelected: starred,
                          onPressed: () => protect(
                            context,
                            () => saveQuestionPrefs(
                              world,
                              prefs.toggleFavorite(question.id),
                            ),
                          ),
                          icon: Icon(
                            starred
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Pass-the-phone answers: each partner writes privately, then both reveal.
class _SameDeviceAnswers extends StatefulWidget {
  const _SameDeviceAnswers({required this.question});
  final String question;
  @override
  State<_SameDeviceAnswers> createState() => _SameDeviceAnswersState();
}

class _SameDeviceAnswersState extends State<_SameDeviceAnswers> {
  final _answer = TextEditingController();
  int _step =
      0; // 0 intro, 1 me, 2 hand over, 3 partner, 4 reveal ready, 5 shown
  String _mine = '', _partner = '';
  bool _opening = false;

  static const _pink = Color(0xffffd3dc), _lilac = Color(0xffe6dcff);

  void _reveal() {
    if (KeoBong.still(context)) return _next();
    setState(() => _opening = true);
  }

  /// A person's sealed answer, with their chibi peeping over it.
  Widget _sealed(
    World world, {
    required bool partner,
    VoidCallback? onOpened,
  }) => Expanded(
    child: StaggerIn(
      index: partner ? 4 : 0,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = min(190.0, box.maxWidth - 8);
          return Column(
            children: [
              LivelyChibi(
                Chibi.of(
                  partner ? partnerAvatar(world) : myAvatar(world),
                  partner: partner,
                  mood: _opening ? ChibiMood.happy : ChibiMood.smile,
                  size: w * .62,
                ),
                delay: Duration(milliseconds: partner ? 1200 : 0),
              ),
              // Room for the letter to rise without hiding the smile.
              SizedBox(height: w * .1),
              Envelope(
                width: w,
                color: partner ? _lilac : _pink,
                opening: _opening,
                onOpened: onOpened,
              ),
              const SizedBox(height: 6),
              Text(
                partner ? world.partnerName : world.myName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ],
          );
        },
      ),
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The envelopes are there the moment an answer is hidden.
    for (final part in const ['env-back', 'env-pocket', 'env-flap', 'seal']) {
      precacheImage(
        AssetImage('assets/illustrations/keobong/treasure/$part.webp'),
        context,
        onError: (_, _) {},
      );
    }
  }

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  void _next() => setState(() {
    _opening = false;
    if (_step == 1) {
      _mine = _answer.text.trim();
      _answer.clear();
    } else if (_step == 3) {
      _partner = _answer.text.trim();
      _answer.clear();
    }
    _step++;
  });

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final writing = _step == 1 || _step == 3;
    final empty = _answer.text.trim().isEmpty;
    return Frame(
      title: 'Answer together on this phone',
      localizeTitle: true,
      children: [
        Panel(
          tone: CandyTone.sky,
          child: Text(
            widget.question,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: 16),
        if (_step == 0) ...[
          const LocalizedText(
            'Take turns on this phone. Each answer is hidden once it is saved, and both open together at the end.',
          ),
          const SizedBox(height: 8),
          const LocalizedText(
            'Hidden answers are a courtesy, not a lock: anyone holding the unlocked phone could still look.',
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _next, child: const LocalizedText('Start')),
        ],
        if (writing) ...[
          Section(
            _step == 1 ? world.myName : world.partnerName,
            localize: false,
          ),
          const LocalizedText('Write privately, then pass the phone.'),
          const SizedBox(height: 8),
          TextField(
            key: ValueKey(_step),
            controller: _answer,
            minLines: 3,
            maxLines: 6,
            maxLength: 1200,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: context.miyoriLabel('Your answer'),
            ),
          ),
          FilledButton(
            onPressed: empty ? null : _next,
            child: const LocalizedText('Hide my answer'),
          ),
        ],
        if (_step == 2) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [_sealed(world, partner: false)],
          ),
          const SizedBox(height: 8),
          const LocalizedText('Answer hidden. Pass the phone to your partner.'),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _next,
            child: const LocalizedText('I have the phone'),
          ),
        ],
        if (_step == 4) ...[
          ChibiCouple(
            child: Row(
              children: [
                _sealed(world, partner: false),
                _sealed(world, partner: true, onOpened: _next),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const LocalizedText('Both answers are in. Reveal them together?'),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _opening ? null : _reveal,
            child: const LocalizedText('Reveal both answers'),
          ),
        ],
        if (_step == 5) ...[
          const AnsweredTogether(),
          for (final (i, (name, text, tone)) in [
            (world.myName, _mine, CandyTone.rose),
            (world.partnerName, _partner, CandyTone.lavender),
          ].indexed)
            StaggerIn(
              index: 1 + i * 7,
              flip: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Section(name, localize: false),
                  Panel(tone: tone, child: Text(text)),
                ],
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, (mine: _mine, partner: _partner)),
            child: const LocalizedText('Save our answers'),
          ),
        ],
      ],
    );
  }
}

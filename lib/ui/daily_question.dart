import 'package:material_ui/material_ui.dart';

import '../core/cloud_account.dart';
import '../core/domain.dart';
import 'cloud_question_page.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'strings.dart';
import 'forms.dart';

const _questions = [
  'What small thing made you think of us today?',
  'If we could keep one sound from our time together, what would it be?',
  'What is an ordinary moment with me that you never get tired of?',
  'What place feels a little more like home when we are there together?',
  'How would you set up a slow Sunday for the two of us?',
  'What would you send me if you could mail a smell?',
  'When did you last feel especially understood by me?',
  'What is something you would like to get better at together?',
  'If we made a postcard from this week, what would be on the front?',
  'What snack belongs in our emergency bag for long trips?',
  'What is a small favor from me that stayed with you?',
  'What is one thing we can make more time for this month?',
  'What would we put on the first track of a playlist for this season?',
  'Which picture have we never taken that you want to take together?',
  'What detail about our first few conversations do you remember?',
  'What is an easy way I could make your next busy day better?',
  'If our future selves left us a note tonight, what would it say?',
  'Which of our inside jokes still makes you laugh at the wrong time?',
  'What is a place nearby you would like to see with me?',
  'What little habit have we picked up from each other?',
  'What would you like to celebrate that we almost overlooked?',
  'What would the two of us make for someone coming over for dinner?',
  'What small part of your day would you like to share with me more often?',
  'Which moment from the last year would you put in a tiny frame?',
  'What is a question you would like us to ask each other again next year?',
  'What would be a lovely surprise on a day with no plans?',
  'What do you notice about me that I probably do not notice about myself?',
  'What is one thing we could make together this weekend?',
  'What are you looking forward to in our next conversation?',
  'If we could bring something from a past trip into our home, what would it be?',
  'What do you like about the way we say goodbye?',
];

String questionDay(DateTime time) => dayKey(time.toUtc());

String questionFor(String date) {
  final days = civil(DateTime.parse(date))
      .difference(DateTime.utc(2026, 12, 1))
      .inDays;
  return _questions[days % _questions.length];
}

Widget sharedQuestion(CloudAccount account) => CloudQuestionPage(
  account,
  promptForId: (id) =>
      id >= 0 && id < _questions.length ? _questions[id] : 'Shared question',
  promptForDay: questionFor,
);

class DailyQuestion extends StatefulWidget {
  const DailyQuestion({super.key});
  @override
  State<DailyQuestion> createState() => _DailyQuestionState();
}

class _DailyQuestionState extends State<DailyQuestion> {
  String? selected;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final cloud = CloudScope.maybeOf(context);
    final today = questionDay(DateTime.now());
    final day = selected ?? today;
    final entries = world.list('daily_answer');
    final answers = entries.where((entry) => entry.date == day);
    final mine = answers.where((entry) => entry.owner == world.me).firstOrNull;
    final other = answers.where((entry) => entry.owner != world.me).firstOrNull;
    final history = entries
        .map((entry) => entry.date)
        .where((date) => date != today)
        .toSet();
    final question = mine?.title ?? other?.title ?? questionFor(day);

    return Frame(
      localizeTitle: true,
      title: 'Question of the day',
      children: [
        Scene(
          height: 180,
          artwork: SceneArtwork.galaxy,
          pair: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                displayDate(context, day),
                style: const TextStyle(color: petal),
              ),
              const SizedBox(height: 10),
              Text(
                context.miyoriLabel(question),
                style: Theme.of(context).textTheme.headlineMedium!
                    .copyWith(color: paper),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (cloud?.paired == true)
          OutlinedButton.icon(
            onPressed: () => page(context, sharedQuestion(cloud!)),
            icon: const Icon(Icons.people_outline),
            label: const LocalizedText('Answer together'),
          ),
        if (mine == null)
          FilledButton(
            onPressed: () async {
              final answer = await askText(
                context,
                'A thought for today',
                'Your answer',
              );
              if (answer == null || answer.isEmpty || !context.mounted) return;
              await protect(context, () async {
                await world.save('daily_answer', {
                  'title': question,
                  'date': day,
                  'body': answer,
                }, id: world.singleton('daily_answer', '${world.me}/$day'));
              });
            },
            child: const LocalizedText('Write my answer'),
          ),
        if (mine != null) ...[
          Section(world.myName),
          Panel(child: Text(mine.body)),
        ],
        if (other != null) ...[
          Section(world.partnerName),
          if (mine != null && other.data['sealed'] != true)
            Panel(child: Text(other.body))
          else
            Panel(
              child: LocalizedText(
                mine == null
                    ? 'Write your answer first. Both answers open when you’ve both replied.'
                    : 'You can open the imported answer after yours is saved.',
              ),
            ),
        ] else if (mine != null)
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

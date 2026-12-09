import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import 'daily_question.dart';
import 'coupons.dart';
import 'design.dart';
import 'doodle.dart';
import 'expenses.dart';
import 'firsts.dart';
import 'fortune_cookie.dart';
import 'forms.dart';
import 'journal.dart';
import 'partner_care.dart';
import 'passport.dart';
import 'plans.dart';
import 'playlist.dart';
import 'post.dart';
import 'shared_notes.dart';
import 'strings.dart';
import 'virtual_gifts.dart';
import 'wishlist.dart';

class TogetherDirectory extends StatelessWidget {
  const TogetherDirectory({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Frame(
      title: 'Together',
      localizeTitle: true,
      children: [
        Panel(
          color: Color.alphaBlend(
            SweetheartPop.grape.withValues(alpha: .17),
            colors.surface,
          ),
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LocalizedText(
                'Question of the day',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              const LocalizedText(
                'Make a little time to listen to each other.',
              ),
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.chat_bubble_outline),
                label: const LocalizedText('Open today’s question'),
                onPressed: () => page(context, const DailyQuestion()),
              ),
            ],
          ),
        ),
        const Section('Plan together', localize: true),
        for (final (title, icon, screen) in <(String, IconData, Widget)>[
          ('Date Planner', Icons.local_cafe_outlined, const DatePlanner()),
          ('Bucket list', Icons.flag_outlined, const Goals()),
          ('Love Wishlist', Icons.card_giftcard_outlined, const WishlistView()),
          ('Shared notes', Icons.sticky_note_2_outlined, const SharedNotes()),
          ('Calendar', Icons.event_outlined, const CalendarView()),
          (
            'Couple Expenses',
            Icons.receipt_long_outlined,
            const CoupleExpenses(),
          ),
        ])
          _TogetherLink(title, icon, screen),
        const Section('Stay close', localize: true),
        for (final (title, icon, screen) in <(String, IconData, Widget)>[
          ('Daily check-in', Icons.spa_outlined, const Checkins()),
          ('Love Ping', Icons.send_outlined, const LovePing()),
          ('Love Doodle', Icons.draw_outlined, const DoodleEditor()),
          ('Love Coupons', Icons.local_activity_outlined, const LoveCoupons()),
          ('Virtual Gifts', Icons.redeem_outlined, const VirtualGifts()),
          (
            'Love Languages and Profile',
            Icons.volunteer_activism_outlined,
            const PartnerCare(),
          ),
          (
            'Love Fortune Cookie',
            Icons.bakery_dining_outlined,
            const LoveFortuneCookie(),
          ),
          (
            'Couple Passport',
            Icons.local_post_office_outlined,
            const CouplePassport(),
          ),
          (
            'Our Firsts',
            Icons.collections_bookmark_outlined,
            const OurFirsts(),
          ),
          (
            'Couple Playlist',
            Icons.library_music_outlined,
            const CouplePlaylists(),
          ),
          ('Love letters', Icons.mail_outline, const Letters()),
        ])
          _TogetherLink(title, icon, screen),
      ],
    );
  }
}

class _TogetherLink extends StatelessWidget {
  const _TogetherLink(this.title, this.icon, this.screen);
  final String title;
  final IconData icon;
  final Widget screen;
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
    title: LocalizedText(title),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => page(context, screen),
  );
}

typedef _Idea = ({
  String id,
  String title,
  String notes,
  String setting,
  String budget,
  String duration,
  String interest,
  String weather,
  String cost,
  Entry? record,
});

const _settings = ['At home', 'Outdoors', 'Indoors', 'Long distance'];
const _budgets = ['Free', 'Small budget', 'Flexible budget'];
const _durations = ['Under an hour', 'One to two hours', 'Half a day'];
const _interests = ['Food', 'Creative', 'Explore', 'Rest', 'Conversation'];
const _weather = ['Any weather', 'Dry weather', 'Rainy day'];

const _catalog =
    <(String, String, String, String, String, String, int, int, int, int, int)>[
      (
        'herbs',
        'An herb garden for two',
        'Pick one herb each and reuse two jars as planters. Take a photo today so you can compare your leaves later.',
        'Vườn rau thơm của hai ta',
        'Mỗi người chọn một loại rau thơm rồi dùng lại hai lọ cũ làm chậu. Chụp một tấm hôm nay để sau này xem cây lớn đến đâu.',
        '0–60.000 ₫',
        0,
        1,
        1,
        1,
        0,
      ),
      (
        'pho',
        'A phở toppings taste test',
        'Set out three toppings and take turns building one bowl for the other person.',
        'Hai tô phở, ba món thêm',
        'Bày ba món ăn kèm rồi lần lượt làm một tô phở cho người ấy.',
        '80.000–160.000 ₫',
        0,
        1,
        0,
        0,
        2,
      ),
      (
        'bookshop',
        'A bookshop dedication',
        'Choose a book the other person might like and write a short dedication on a separate bookmark.',
        'Lời đề tặng trong hiệu sách',
        'Chọn một cuốn sách người ấy có thể thích và viết một lời đề tặng lên thẻ đánh dấu trang.',
        '60.000–250.000 ₫',
        2,
        1,
        1,
        1,
        2,
      ),
      (
        'river',
        'A riverside photo walk',
        'Pick a walkable stretch of river and take one close-up and one wide shot each. End with your favorite view.',
        'Đi dọc bờ sông chụp ảnh',
        'Chọn một đoạn bờ sông dễ đi bộ. Mỗi người chụp một ảnh cận cảnh và một ảnh toàn cảnh rồi cùng chọn góc yêu thích.',
        '',
        1,
        0,
        1,
        2,
        1,
      ),
      (
        'market',
        'Market fruit picnic',
        'Pick a fruit neither of you has tried, ask how to cut it, and bring it to a park with tea.',
        'Dã ngoại với trái cây chợ',
        'Chọn một loại quả cả hai chưa từng ăn, hỏi cách gọt rồi đem ra công viên cùng một bình trà.',
        '40.000–120.000 ₫',
        1,
        1,
        1,
        0,
        1,
      ),
      (
        'postcard',
        'Write a postcard from today',
        'Write three lines about the day and a tiny drawing in the corner. Read your notes to each other on a call.',
        'Bưu thiếp từ hôm nay',
        'Viết ba dòng về ngày hôm nay, vẽ một hình nhỏ ở góc rồi gọi điện đọc cho nhau nghe.',
        '',
        3,
        0,
        0,
        1,
        0,
      ),
      (
        'quiet',
        'An unhurried breakfast',
        'Pick a breakfast together the evening before. Put phones away while you eat and ask what would make this week easier.',
        'Bữa sáng thong thả',
        'Chọn món từ tối hôm trước. Cất điện thoại trong lúc ăn và hỏi điều gì sẽ làm tuần này nhẹ nhàng hơn.',
        '40.000–100.000 ₫',
        0,
        1,
        0,
        3,
        0,
      ),
      (
        'dishes',
        'Cook from your childhood',
        'Choose one childhood dish and tell the other person where you used to eat it while it cooks.',
        'Nấu một món tuổi thơ',
        'Chọn một món hồi nhỏ và kể cho người ấy nghe bạn thường ăn món đó ở đâu trong lúc cả hai nấu.',
        '100.000–220.000 ₫',
        0,
        1,
        1,
        0,
        2,
      ),
      (
        'museum',
        'A slow museum afternoon',
        'Pick one room at a local museum. Take turns choosing an object and telling the other person what caught your eye.',
        'Chiều chậm trong bảo tàng',
        'Chọn một phòng ở bảo tàng gần nhà. Lần lượt chọn một hiện vật và kể vì sao nó khiến bạn dừng chân.',
        '',
        2,
        2,
        2,
        2,
        2,
      ),
      (
        'skyline',
        'Follow the evening light',
        'Take a short walk around your neighborhood at dusk. Each person chooses a place to stop and notice the light.',
        'Đi dạo theo ánh chiều',
        'Đi bộ quanh khu mình ở lúc chạng vạng. Mỗi người chọn một chỗ dừng lại ngắm ánh sáng.',
        '',
        1,
        0,
        0,
        3,
        1,
      ),
      (
        'playlist',
        'Three songs and a story',
        'Choose three tracks, listen separately, then call to share one memory each song brings back.',
        'Ba bài nhạc, ba câu chuyện',
        'Chọn ba bài, nghe ở nơi mình đang ở rồi gọi cho nhau kể một kỷ niệm gắn với mỗi bài.',
        '',
        3,
        0,
        1,
        4,
        0,
      ),
      (
        'hands',
        'Make a frame by hand',
        'Use leftover card or paper for two small frames. Pick one photo to keep in each frame.',
        'Tự tay làm khung ảnh',
        'Dùng giấy cứng còn thừa làm hai khung ảnh nhỏ. Cùng chọn một tấm ảnh cho mỗi khung.',
        '0–50.000 ₫',
        0,
        1,
        1,
        1,
        2,
      ),
      (
        'break',
        'A no-rush café visit',
        'Order a favorite drink and take a notebook. Write down places you have shared and choose one you would like to revisit.',
        'Ngồi cà phê không vội',
        'Gọi món mình thích và mang một cuốn sổ. Ghi lại những nơi hai ta từng đến rồi chọn một nơi muốn quay lại.',
        '70.000–180.000 ₫',
        2,
        1,
        1,
        4,
        2,
      ),
      (
        'recipe',
        'Make the same meal from afar',
        'Choose a simple recipe, agree on a time and eat the finished meals together over a call.',
        'Cùng nấu một món khi ở xa',
        'Chọn một công thức đơn giản, hẹn giờ rồi gọi cho nhau khi cả hai đã nấu xong.',
        '',
        3,
        1,
        1,
        0,
        0,
      ),
    ];

class DatePlanner extends StatefulWidget {
  const DatePlanner({super.key});
  @override
  State<DatePlanner> createState() => _DatePlannerState();
}

class _DatePlannerState extends State<DatePlanner> {
  String tab = 'Explore ideas';
  String? setting, budget, duration, interest, weather, drawn;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final strings = MiyoriStrings.of(context);
    final saved = (world.preferences['dateJar'] as List? ?? const [])
        .whereType<String>()
        .toSet();
    final starred =
        (world.preferences['favoriteDateIdeas'] as List? ?? const [])
            .whereType<String>()
            .toSet();
    final all = <_Idea>[
      for (final (
            id,
            en,
            enNotes,
            vi,
            viNotes,
            cost,
            audience,
            spending,
            timing,
            theme,
            conditions,
          )
          in _catalog)
        (
          id: id,
          title: strings.vi ? vi : en,
          notes: strings.vi ? viNotes : enNotes,
          setting: _settings[audience],
          budget: _budgets[spending],
          duration: _durations[timing],
          interest: _interests[theme],
          weather: _weather[conditions],
          cost: strings.vi ? cost : '',
          record: null,
        ),
      for (final item in world.list('date_idea'))
        (
          id: item.id,
          title: item.title,
          notes: item.body,
          setting: item.data['setting'] as String? ?? 'At home',
          budget: item.data['budget'] as String? ?? 'Free',
          duration: item.data['duration'] as String? ?? 'Under an hour',
          interest: item.data['interest'] as String? ?? 'Conversation',
          weather: item.data['weather'] as String? ?? 'Any weather',
          cost: item.data['cost'] as String? ?? '',
          record: item,
        ),
    ];
    bool matches(_Idea item) =>
        (setting == null || setting == item.setting) &&
        (budget == null || budget == item.budget) &&
        (duration == null || duration == item.duration) &&
        (interest == null || interest == item.interest) &&
        (weather == null ||
            item.weather == 'Any weather' ||
            weather == item.weather);
    final items = all
        .where(
          (item) =>
              matches(item) &&
              switch (tab) {
                'Date Jar' => saved.contains(item.id),
                'Favorites' => starred.contains(item.id),
                _ => true,
              },
        )
        .toList();
    void store(
      String key,
      Set<String> values,
      String id, {
      required bool enabled,
    }) {
      protect(
        context,
        () => world.setting(
          key,
          {...values.where((value) => value != id), if (enabled) id}.toList(),
        ),
      );
    }

    Future<void> open(_Idea item) async {
      final id = 'date-idea/${item.id}';
      final existingGoal = world
          .list('goal')
          .where((goal) => goal.data['dateIdeaSource'] == id)
          .firstOrNull;
      final existingEvent = world
          .list('event')
          .where((event) => event.data['dateIdeaSource'] == id)
          .firstOrNull;
      await page(
        context,
        Frame(
          title: item.title,
          children: [
            Text(item.notes, style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (final label in [
                  item.setting,
                  item.budget,
                  item.duration,
                  item.interest,
                  item.weather,
                ])
                  Chip(label: LocalizedText(label)),
                if (item.cost.isNotEmpty) Chip(label: Text(item.cost)),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: Icon(
                    saved.contains(item.id)
                        ? Icons.remove_circle_outline
                        : Icons.add_circle_outline,
                  ),
                  label: LocalizedText(
                    saved.contains(item.id)
                        ? 'Remove from Date Jar'
                        : 'Save to Date Jar',
                  ),
                  onPressed: () {
                    store(
                      'dateJar',
                      saved,
                      item.id,
                      enabled: !saved.contains(item.id),
                    );
                    Navigator.pop(context);
                  },
                ),
                OutlinedButton.icon(
                  icon: Icon(
                    starred.contains(item.id)
                        ? Icons.bookmark_remove_outlined
                        : Icons.bookmark_add_outlined,
                  ),
                  label: LocalizedText(
                    starred.contains(item.id)
                        ? 'Remove favorite'
                        : 'Add to favorites',
                  ),
                  onPressed: () {
                    store(
                      'favoriteDateIdeas',
                      starred,
                      item.id,
                      enabled: !starred.contains(item.id),
                    );
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
            if (item.id == 'playlist')
              FilledButton.tonalIcon(
                label: const LocalizedText('Open Couple Playlist'),
                icon: const Icon(Icons.library_music_outlined),
                onPressed: () => page(context, const CouplePlaylists()),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_outlined),
              label: LocalizedText(
                existingEvent == null
                    ? 'Add to Calendar'
                    : 'Open related event',
              ),
              onPressed: () => page(
                context,
                existingEvent == null
                    ? eventEditor(
                        id: world.singleton('date-idea-event', item.id),
                        initial: {
                          'title': item.title,
                          'body': item.notes,
                          'category': 'Date',
                          'dateIdeaSource': id,
                        },
                      )
                    : EventDetail(existingEvent.id, existingEvent.date),
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.flag_outlined),
              label: LocalizedText(
                existingGoal == null ? 'Add to Bucket list' : 'Open adventure',
              ),
              onPressed: () => page(
                context,
                existingGoal == null
                    ? goalEditor(
                        id: world.singleton('date-idea-goal', item.id),
                        initial: {
                          'title': item.title,
                          'body': item.notes,
                          'budget': item.cost,
                          'dateIdeaSource': id,
                        },
                      )
                    : GoalDetail(existingGoal.id),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.receipt_long_outlined),
              label: const LocalizedText('Log an expense'),
              onPressed: () =>
                  page(context, expenseEditor(context, title: item.title)),
            ),
            if (item.record != null)
              TextButton.icon(
                icon: const Icon(Icons.edit_outlined),
                label: const LocalizedText('Edit date idea'),
                onPressed: () async {
                  await page(context, _ideaEditor(item.record));
                  if (context.mounted) Navigator.pop(context);
                },
              ),
            if (item.record case final record?)
              TextButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: const LocalizedText('Delete date idea'),
                onPressed: () async {
                  final ok = await confirm(
                    context,
                    'Delete this date idea?',
                    'Saved Calendar events and adventures stay in your space.',
                    'Delete',
                  );
                  if (!ok || !context.mounted) return;
                  await protect(context, () async {
                    await world.save(
                      record.kind,
                      record.data,
                      id: record.id,
                      deleted: true,
                      expectedOperation: record.operation,
                    );
                    if (context.mounted) Navigator.pop(context);
                  });
                },
              ),
          ],
        ),
      );
    }

    return Frame(
      title: 'Date Planner',
      localizeTitle: true,
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('New date idea'),
          icon: const Icon(Icons.add),
          onPressed: () => page(context, _ideaEditor()),
        ),
      ],
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final label in ['Explore ideas', 'Date Jar', 'Favorites'])
              ChoiceChip(
                label: LocalizedText(label),
                selected: tab == label,
                onSelected: (_) => setState(() => tab = label),
              ),
          ],
        ),
        for (final (label, current, options, change)
            in <(String, String?, List<String>, ValueChanged<String?>)>[
              ('Setting', setting, _settings, (value) => setting = value),
              ('Budget', budget, _budgets, (value) => budget = value),
              ('Duration', duration, _durations, (value) => duration = value),
              ('Interest', interest, _interests, (value) => interest = value),
              (
                'Suitable weather',
                weather,
                _weather,
                (value) => weather = value,
              ),
            ])
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: DropdownButtonFormField<String>(
              key: ValueKey((label, current)),
              initialValue: current ?? '',
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.miyoriLabel(label),
              ),
              items: [
                const DropdownMenuItem(value: '', child: LocalizedText('All')),
                for (final option in options)
                  DropdownMenuItem(value: option, child: LocalizedText(option)),
              ],
              onChanged: (value) =>
                  setState(() => change(value?.isEmpty == true ? null : value)),
            ),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.shuffle),
              label: const LocalizedText('Draw a date idea'),
              onPressed: items.isEmpty
                  ? null
                  : () {
                      final choices = items.length < 2
                          ? items
                          : items.where((item) => item.id != drawn).toList();
                      final idea = choices[Random().nextInt(choices.length)];
                      drawn = idea.id;
                      open(idea);
                    },
            ),
            TextButton(
              onPressed: () => setState(
                () => setting = budget = duration = interest = weather = null,
              ),
              child: const LocalizedText('Reset filters'),
            ),
          ],
        ),
        if (items.isEmpty)
          Empty(
            tab == 'Date Jar'
                ? 'Your Date Jar is empty'
                : 'No matching date ideas',
            'Save an idea, change your filters, or add one of your own.',
            Icons.local_cafe_outlined,
            localize: true,
          ),
        for (final item in items)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.local_cafe_outlined),
            title: Text(item.title),
            subtitle: Text(
              '${context.miyoriLabel(item.setting)} · ${context.miyoriLabel(item.duration)}',
            ),
            trailing: Icon(
              saved.contains(item.id) ? Icons.bookmark : Icons.chevron_right,
            ),
            onTap: () => open(item),
          ),
      ],
    );
  }
}

Widget _ideaEditor([Entry? entry]) => EntryEditor(
  kind: 'date_idea',
  title: entry == null ? 'New date idea' : 'Edit date idea',
  existing: entry,
  personal: true,
  initial: const {
    'setting': 'At home',
    'budget': 'Free',
    'duration': 'Under an hour',
    'interest': 'Conversation',
    'weather': 'Any weather',
  },
  fields: const [
    Field('title', 'Title', required: true),
    Field('body', 'Notes', lines: 4),
    Field('setting', 'Setting', choices: _settings),
    Field('budget', 'Budget', choices: _budgets),
    Field('cost', 'Amount and currency'),
    Field('duration', 'Duration', choices: _durations),
    Field('interest', 'Interest', choices: _interests),
    Field('weather', 'Suitable weather', choices: _weather),
  ],
);

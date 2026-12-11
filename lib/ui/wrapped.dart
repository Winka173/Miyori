import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/domain.dart';
import '../core/model.dart';
import '../core/wrapped.dart';
import 'design.dart';
import 'strings.dart';
import '../core/cloud_avatar.dart';

/// Parameterized Love Wrapped strings. The lead may move these into
/// [MiyoriStrings].
extension WrappedStrings on MiyoriStrings {
  String wrappedHeading(String period) {
    if (!vi) return '$period, wrapped';
    final text = '$period của hai ta';
    return text[0].toUpperCase() + text.substring(1);
  }

  String wrappedDays(int days, {required bool yearly}) => vi
      ? 'ngày bên nhau trong ${yearly ? 'năm' : 'tháng'} này'
      : '${days == 1 ? 'day' : 'days'} together this ${yearly ? 'year' : 'month'}';

  String wrappedActive(int days, int total) => vi
      ? '$days trên $total ngày có một câu chuyện nhỏ'
      : '$days of $total days hold a little story';

  String wrappedMood(String mood, int times) => vi
      ? 'Tâm trạng hay gặp nhất: $mood ($times lần)'
      : 'Most often you felt $mood ($times ${times == 1 ? 'time' : 'times'})';

  /// "3 memories" / "3 kỷ niệm" for the recap units.
  String wrappedUnit(String unit, int n) {
    final (one, many, vn) = switch (unit) {
      'memory' => ('memory', 'memories', 'kỷ niệm'),
      'photo' => ('photo', 'photos', 'bức ảnh'),
      'journal' => ('journal entry', 'journal entries', 'trang nhật ký'),
      'checkin' => ('check-in', 'check-ins', 'lần check-in'),
      'goal' => ('goal completed', 'goals completed', 'mục tiêu đã xong'),
      'date' => ('date', 'dates', 'buổi hẹn'),
      'plan' => ('plan', 'plans', 'kế hoạch'),
      'question' => (
        'question answered',
        'questions answered',
        'câu hỏi đã trả lời',
      ),
      'first' => ('first', 'firsts', 'lần đầu tiên'),
      'visit' => (
        'passport visit',
        'passport visits',
        'chuyến đi trong hộ chiếu',
      ),
      'sent' => ('gift sent', 'gifts sent', 'món quà đã gửi'),
      'received' => ('gift received', 'gifts received', 'món quà đã nhận'),
      'step' => ('challenge step', 'challenge steps', 'bước thử thách'),
      'challenge' => (
        'challenge finished',
        'challenges finished',
        'thử thách đã hoàn thành',
      ),
      _ => (unit, unit, unit),
    };
    return vi ? '$n $vn' : '$n ${n == 1 ? one : many}';
  }
}

String wrappedPeriodLabel(BuildContext context, WrappedPeriod period) =>
    period.yearly
    ? '${period.year}'
    : MaterialLocalizations.of(context).formatMonthYear(period.first);

/// Love Wrapped: swipeable recap cards for a month or a year.
class LoveWrapped extends StatefulWidget {
  const LoveWrapped({super.key, this.initial});
  final WrappedPeriod? initial;
  @override
  State<LoveWrapped> createState() => _LoveWrappedState();
}

class _LoveWrappedState extends State<LoveWrapped> {
  late WrappedPeriod _period =
      widget.initial ?? WrappedPeriod.containing(DateTime.now());
  final _pages = PageController();
  final _keys = <int, GlobalKey>{};
  int _index = 0;
  bool _hideDetails = false, _busy = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _show(WrappedPeriod period) {
    setState(() {
      _period = period;
      _index = 0;
      _keys.clear();
    });
    if (_pages.hasClients) _pages.jumpToPage(0);
  }

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    await protect(context, () async {
      final boundary =
          _keys[_index]?.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final size = boundary.size;
      final ratio = min(3.0, 2400 / max(size.width, size.height));
      final image = await boundary.toImage(pixelRatio: ratio);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) {
        throw const FormatException('Could not export this card.');
      }
      final temp = await getTemporaryDirectory();
      final file = await File(
        '${temp.path}/miyori-wrapped-${_period.prefix}-${_index + 1}.png',
      ).writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      if (mounted) await shareFile(context, file.path);
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final now = DateTime.now();
    final entries = [for (final kind in wrappedKinds) ...world.list(kind)];
    final start = world.relationshipStart;
    final periods = wrappedPeriods(
      entries,
      today: now,
      yearly: _period.yearly,
      start: start,
    );
    final recap = buildWrapped(
      entries,
      me: world.me,
      period: _period,
      today: now,
      start: start,
    );
    final cards = _cards(context, world, recap);
    final label = wrappedPeriodLabel(context, _period);
    final current = WrappedPeriod.containing(now, yearly: _period.yearly);
    return Scaffold(
      appBar: AppBar(
        title: LocalizedText('Love Wrapped'),
        actions: [
          if (!recap.isEmpty)
            IconButton(
              tooltip: context.miyoriLabel('Share image'),
              icon: const Icon(Icons.ios_share),
              onPressed: _busy ? null : _export,
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: false,
                        label: LocalizedText('Month'),
                      ),
                      ButtonSegment(value: true, label: LocalizedText('Year')),
                    ],
                    selected: {_period.yearly},
                    onSelectionChanged: (value) => _show(
                      WrappedPeriod.containing(
                        _period.yearly && !value.first
                            ? DateTime(
                                _period.year,
                                _period.year == now.year ? now.month : 12,
                              )
                            : _period.first,
                        yearly: value.first,
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: context.miyoriLabel('Earlier'),
                        icon: const Icon(Icons.chevron_left),
                        onPressed:
                            periods.lastOrNull == null ||
                                _period.compareTo(periods.last) <= 0
                            ? null
                            : () => _show(_period.previous),
                      ),
                      DropdownButton<WrappedPeriod>(
                        value: periods.contains(_period) ? _period : null,
                        hint: Text(label),
                        underline: const SizedBox.shrink(),
                        items: [
                          for (final item in periods)
                            DropdownMenuItem(
                              value: item,
                              child: Text(wrappedPeriodLabel(context, item)),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) _show(value);
                        },
                      ),
                      IconButton(
                        tooltip: context.miyoriLabel('Later'),
                        icon: const Icon(Icons.chevron_right),
                        onPressed: _period.compareTo(current) >= 0
                            ? null
                            : () => _show(_period.next),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (recap.isEmpty)
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Empty(
                      _period.yearly
                          ? 'A quiet year so far'
                          : 'A quiet month so far',
                      'Save memories, check-ins or plans and your recap will grow here. Nothing is made up.',
                      Icons.auto_awesome_rounded,
                      localize: true,
                    ),
                  ],
                ),
              )
            else ...[
              Expanded(
                child: PageView.builder(
                  key: ValueKey(_period),
                  controller: _pages,
                  itemCount: cards.length,
                  onPageChanged: (value) => setState(() => _index = value),
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                    child: Center(
                      child: SingleChildScrollView(
                        child: RepaintBoundary(
                          key: _keys.putIfAbsent(index, GlobalKey.new),
                          child: _StoryCard(
                            data: cards[index],
                            period: label,
                            index: index,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Semantics(
                label: MiyoriStrings.of(context)
                    .stepOf(min(_index + 1, cards.length), cards.length),
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < cards.length; i++)
                        AnimatedContainer(
                          duration: KeoBong.still(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          margin: const EdgeInsets.all(3),
                          width: i == _index ? 18 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: i == _index
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.outlineVariant,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                dense: true,
                title: LocalizedText('Hide titles and places on the cards'),
                subtitle: LocalizedText(
                  'Use this before sharing an image. Only the numbers stay.',
                ),
                value: _hideDetails,
                onChanged: (value) => setState(() => _hideDetails = value),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<_CardData> _cards(BuildContext context, World world, WrappedRecap r) {
    final strings = MiyoriStrings.of(context);
    final avatar = world.profile?.data['avatar'] as Json?;
    final partnerLook = partnerAvatar(world);
    String unit(String key, int n) => strings.wrappedUnit(key, n);
    final hide = _hideDetails;
    return [
      _CardData(
        tone: CandyTone.rose,
        ribbon: strings.wrappedHeading(wrappedPeriodLabel(context, r.period)),
        number: '${r.daysTogether}',
        rolling: true,
        caption: strings.wrappedDays(r.daysTogether, yearly: r.period.yearly),
        lines: [strings.wrappedActive(r.activeDays, r.period.days)],
        chibi: (avatar, ChibiMood.love, ChibiPose.heart),
        partner: (partnerLook, ChibiMood.happy, ChibiPose.wave),
      ),
      if (r.memories + r.photos + r.journal > 0)
        _CardData(
          tone: CandyTone.butter,
          ribbon: context.miyoriLabel('Moments you kept'),
          number: '${r.memories + r.journal}',
          caption: context.miyoriLabel('memories and journal pages'),
          lines: [
            unit('memory', r.memories),
            unit('journal', r.journal),
            unit('photo', r.photos),
            if (!hide && r.featuredMemory != null)
              '“${r.featuredMemory!.title}”',
          ],
          chibi: (avatar, ChibiMood.happy, ChibiPose.camera),
        ),
      if (r.checkins > 0)
        _CardData(
          tone: CandyTone.mint,
          ribbon: context.miyoriLabel('How the days felt'),
          number: '${r.checkins}',
          caption: context.miyoriLabel('check-ins'),
          lines: [
            if (r.moods.firstOrNull case (final mood, final times))
              strings.wrappedMood(context.miyoriLabel(mood), times),
            for (final (mood, times) in r.moods.skip(1).take(3))
              '${context.miyoriLabel(mood)} · $times',
          ],
          chibi: (avatar, ChibiMood.smile, ChibiPose.none),
        ),
      if (r.plans + r.goalsCompleted > 0)
        _CardData(
          tone: CandyTone.sky,
          ribbon: context.miyoriLabel('Plans and dreams'),
          number: '${r.dates}',
          caption: context.miyoriLabel('dates on the calendar'),
          lines: [unit('plan', r.plans), unit('goal', r.goalsCompleted)],
          chibi: (avatar, ChibiMood.happy, ChibiPose.cheer),
        ),
      if (r.questions + r.challengeSteps > 0)
        _CardData(
          tone: CandyTone.lavender,
          ribbon: context.miyoriLabel('Talking and growing'),
          number: '${r.questions}',
          caption: context.miyoriLabel('questions answered'),
          lines: [
            unit('step', r.challengeSteps),
            if (r.challengesCompleted > 0)
              unit('challenge', r.challengesCompleted),
          ],
          chibi: (avatar, ChibiMood.wink, ChibiPose.none),
        ),
      if (r.firsts.isNotEmpty || r.passport.isNotEmpty)
        _CardData(
          tone: CandyTone.primary,
          ribbon: context.miyoriLabel('Firsts and places'),
          number: '${r.firsts.length + r.passport.length}',
          caption: context.miyoriLabel('firsts and passport stamps'),
          lines: [
            unit('first', r.firsts.length),
            unit('visit', r.passport.length),
            if (!hide) ...[
              for (final item in r.firsts.take(3)) item.title,
              for (final place in r.places.take(3)) place,
            ],
          ],
          chibi: (avatar, ChibiMood.happy, ChibiPose.wave),
        ),
      if (r.gifts > 0)
        _CardData(
          tone: CandyTone.rose,
          ribbon: context.miyoriLabel('Little gifts'),
          number: '${r.gifts}',
          caption: context.miyoriLabel('virtual gifts'),
          lines: [unit('sent', r.giftsSent), unit('received', r.giftsReceived)],
          chibi: (avatar, ChibiMood.love, ChibiPose.heart),
        ),
      _CardData(
        tone: CandyTone.butter,
        ribbon: context.miyoriLabel('Thank you for every little moment'),
        number: '${r.activeDays}',
        rolling: true,
        caption: context.miyoriLabel('days with a story'),
        lines: [context.miyoriLabel('Here is to the next chapter.')],
        chibi: (avatar, ChibiMood.love, ChibiPose.heart),
        partner: (partnerLook, ChibiMood.love, ChibiPose.heart),
      ),
    ];
  }
}

typedef _ChibiLook = (Json?, ChibiMood, ChibiPose);

class _CardData {
  const _CardData({
    required this.tone,
    required this.ribbon,
    required this.number,
    required this.caption,
    required this.lines,
    required this.chibi,
    this.partner,
    this.rolling = false,
  });
  final CandyTone tone;
  final String ribbon, number, caption;
  final List<String> lines;
  final _ChibiLook chibi;
  final _ChibiLook? partner;
  final bool rolling;
}

class _StoryCard extends StatelessWidget {
  const _StoryCard({
    required this.data,
    required this.period,
    required this.index,
  });
  final _CardData data;
  final String period;
  final int index;

  @override
  Widget build(BuildContext context) {
    final colors = CandyColors.of(context, tone: data.tone);
    final text = Theme.of(context).textTheme;
    Widget chibi(_ChibiLook look, {bool partner = false}) => Chibi.of(
      look.$1,
      partner: partner,
      mood: look.$2,
      pose: look.$3,
      size: 96,
    );
    return CandyCard(
      tone: data.tone,
      stitched: true,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Ribbon(data.ribbon, tone: data.tone),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              chibi(data.chibi),
              if (data.partner case final look?) ...[
                const SizedBox(width: 6),
                chibi(look, partner: true),
              ],
            ],
          ),
          const SizedBox(height: 8),
          if (data.rolling)
            RollingNumber(data.number, size: 64)
          else
            PopNumber(data.number, size: 64),
          const SizedBox(height: 4),
          Text(
            data.caption,
            textAlign: TextAlign.center,
            style: text.titleMedium?.copyWith(color: colors.onTone),
          ),
          const SizedBox(height: 12),
          for (final line in data.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(
                line,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.bodyLarge?.copyWith(color: colors.onTone),
              ),
            ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: Sticker(
              'Miyori · $period',
              angle: index.isEven ? .06 : -.06,
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:math' show min;
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show myAvatar, partnerAvatar;
import '../core/domain.dart';
import '../core/model.dart' show World;
import '../core/today_mood.dart';
import 'chibi_moments.dart' show Huff, MoodBubble;
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import '../core/pet.dart';
import 'duo_scene.dart';
import 'forms.dart' show confirm;
import 'journal.dart' show moodFace;
import 'pet.dart';
import 'stage_motion.dart';
import 'strings.dart';

/// Preference holding today's mood when there is no cloud space:
/// `{'day': 'yyyy-mm-dd', 'mood': preset}`.
const localMoodKey = 'todayMood';

/// Preference set once the person agreed to share moods with the partner.
const moodShareOkKey = 'moodShareOk';

String? moodFaceOf(String? mood) =>
    mood == null ? null : moodFace(moodLabel(mood));

/// Bust face for a mood on Home.
ChibiMood? chibiMoodOf(String? mood) => switch (mood) {
  'angry' => ChibiMood.angry,
  'tired' => ChibiMood.tired,
  'sad' || 'lonely' || 'stressed' => ChibiMood.cry,
  'loved' => ChibiMood.love,
  'happy' || 'excited' => ChibiMood.happy,
  _ => null,
};

String actLabel(String act) => switch (act) {
  'sorry' => 'Bow and say sorry',
  'sign' => 'Hold up a sorry sign',
  'flowers' => 'Bring flowers',
  'boba' => 'Bring bubble tea',
  'gift' => 'Kneel with a gift',
  'hug' => 'Send a hug',
  'tea' => 'Make a warm drink',
  _ => 'Come over',
};

ChibiPose _actPose(String act) => switch (act) {
  'sorry' => ChibiPose.sorry,
  'sign' => ChibiPose.sign,
  'flowers' => ChibiPose.flowers,
  'boba' || 'tea' => ChibiPose.boba,
  'gift' => ChibiPose.gift,
  'hug' => ChibiPose.hug,
  _ => ChibiPose.wave,
};

ChibiPose _moodPose(String? mood) => switch (mood) {
  'angry' => ChibiPose.sulk,
  'sad' || 'lonely' || 'stressed' => ChibiPose.sad,
  'tired' => ChibiPose.tired,
  'happy' => ChibiPose.dance,
  'excited' => ChibiPose.cheer,
  'loved' => ChibiPose.heart,
  'missing' => ChibiPose.sit,
  _ => ChibiPose.none,
};

/// Today's moods for this space: the cloud hub when paired, else null.
TodayMoods? todayMoodsOf(BuildContext context) {
  final account = CloudScope.maybeOf(context);
  return account == null ? null : TodayMoods.of(account);
}

/// Your mood today kept on this device (no cloud space).
String? localMood(World world) {
  final saved = world.preferences[localMoodKey];
  return saved is Map && saved['day'] == dayKey(DateTime.now())
      ? saved['mood'] as String?
      : null;
}

/// Today's mood on Home and its page: pick yours, see your partner's and,
/// when one of you is upset, the little make-up scene.
class TodayMoodCard extends StatefulWidget {
  const TodayMoodCard({super.key, this.stage = false});

  /// Always show the two full chibis (the page), not only when upset.
  final bool stage;

  @override
  State<TodayMoodCard> createState() => _TodayMoodCardState();
}

class _TodayMoodCardState extends State<TodayMoodCard> {
  String? _lastAnswer;

  Future<void> _pick(World world, TodayMoods? hub, String mood) async {
    if (hub == null) {
      await world.setting(localMoodKey, {
        'day': dayKey(DateTime.now()),
        'mood': mood,
      });
      return;
    }
    if (world.preferences[moodShareOkKey] != true) {
      final ok = await confirm(
        context,
        'Share today’s mood?',
        'Your partner sees your mood and its chibi on both phones. Change it any time today.',
        'Share mood',
      );
      if (!ok || !mounted) return;
      await world.setting(moodShareOkKey, true);
    }
    if (mounted) await protect(context, () => hub.share(mood));
  }

  Future<void> _soothe(TodayMoods hub, MoodShare partner, String name) async {
    final act = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                context.miyoriLabel(
                  partner.angry ? 'Make it up to them' : 'Cheer them up',
                ),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            for (final act in partner.acts)
              ListTile(
                leading: SizedBox(
                  width: 44,
                  child: Chibi.of(
                    myAvatar(WorldScope.of(context)),
                    pose: _actPose(act),
                    full: true,
                    size: 40,
                  ),
                ),
                title: LocalizedText(actLabel(act)),
                onTap: () => Navigator.pop(context, act),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (act != null && mounted) await protect(context, () => hub.soothe(act));
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final hub = todayMoodsOf(context);
    if (hub == null) return _body(context, world, null);
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) => _body(context, world, hub),
    );
  }

  Widget _body(BuildContext context, World world, TodayMoods? hub) {
    final colors = Theme.of(context).colorScheme;
    final mine = hub?.mine;
    final partner = hub?.partner;
    final myMood = hub == null ? localMood(world) : mine?.mood;
    final name = world.partnerName;
    // Hearts when a sorry is accepted, on both phones.
    final answer = mine?.answer ?? partner?.answer;
    if (answer != _lastAnswer) {
      final first = _lastAnswer == null && answer != null;
      _lastAnswer = answer;
      if (!first && answer == 'forgive') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) flyHearts(context, count: 9);
        });
      }
    }
    // Mochi keeps the little stage up every day.
    final pet = world.preferences[petSetting] != false;
    final scene =
        widget.stage ||
        pet ||
        (mine?.upset ?? false) ||
        (partner?.upset ?? false) ||
        lastAnswered(mine, partner)?.answer == 'forgive';
    var (line, actions) = _story(context, hub, mine, partner, name);
    if (line == null && pet && myMood == null && partner == null) {
      line = context.miyoriLabel(
        'Mochi is hungry. Share how you feel to feed it.',
      );
    }
    return Panel(
      tone: CandyTone.lavender,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (scene) ...[
            _MoodStage(
              me: myAvatar(world),
              partner: partnerAvatar(world),
              mine: mine,
              theirs: partner,
              myMood: myMood,
              pet: pet,
            ),
            const SizedBox(height: 10),
          ],
          if (line != null)
            Text(
              line,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          ],
          const SizedBox(height: 12),
          Text(
            context.miyoriLabel(
              myMood == null ? 'How do you feel today?' : 'Your mood today',
            ),
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 6),
          _MoodRow(
            picked: myMood,
            busy: hub?.busy ?? false,
            onPick: (mood) => _pick(world, hub, mood),
          ),
          if (hub?.problem ?? false)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                context.miyoriLabel('Moods could not be refreshed.'),
                style: TextStyle(color: colors.error, fontSize: 12.5),
              ),
            ),
        ],
      ),
    );
  }

  /// The sentence and buttons for what is happening between the two of you.
  (String?, List<Widget>) _story(
    BuildContext context,
    TodayMoods? hub,
    MoodShare? mine,
    MoodShare? theirs,
    String name,
  ) {
    String label(String english) => context.miyoriLabel(english);
    final busy = hub?.busy ?? true;
    // You are upset and your partner did something about it.
    if (mine != null && mine.upset && mine.pending && mine.act != null) {
      final did = label(actLabel(mine.act!));
      return (
        '$name: $did',
        mine.angry
            ? [
                CandyButton(
                  compact: true,
                  icon: const Icon(Icons.favorite_rounded),
                  label: LocalizedText('Forgive'),
                  onPressed: busy ? null : () => hub!.answer('forgive'),
                ),
                if (!mine.lastChance)
                  OutlinedButton(
                    onPressed: busy ? null : () => hub!.answer('notyet'),
                    child: const LocalizedText('Not yet!'),
                  ),
              ]
            : [
                CandyButton(
                  compact: true,
                  icon: const Icon(Icons.favorite_rounded),
                  label: LocalizedText('Thank you'),
                  onPressed: busy ? null : () => hub!.answer('thanks'),
                ),
              ],
      );
    }
    if (mine != null && mine.upset) {
      return (
        label(
          mine.answer == 'notyet'
              ? 'You said not yet. Your chibi is waiting for a bigger sorry.'
              : 'Your chibi shows how you feel on both phones.',
        ),
        const [],
      );
    }
    if (theirs != null && theirs.upset) {
      if (theirs.pending) return ('${label('Waiting for')} $name…', const []);
      final again = theirs.answer == 'notyet';
      final text = theirs.angry
          ? again
                ? '$name: ${label('Not yet… try something bigger')}'
                : '$name ${label('is upset today')}'
          : '$name ${label('feels')} ${label(moodLabel(theirs.mood)).toLowerCase()}';
      return (
        text,
        [
          if (theirs.acts.isNotEmpty)
            CandyButton(
              compact: true,
              icon: Icon(
                theirs.angry ? Icons.volunteer_activism : Icons.favorite,
              ),
              label: LocalizedText(
                theirs.angry
                    ? (again ? 'Make it up again' : 'Make it up')
                    : 'Cheer them up',
              ),
              onPressed: busy ? null : () => _soothe(hub!, theirs, name),
            ),
        ],
      );
    }
    // The latest answer tells the day's ending (nobody is upset now).
    final last = lastAnswered(mine, theirs);
    if (last?.answer == 'forgive') {
      return (label('Made up! Both chibis are hugging.'), const []);
    }
    if (last != null && last.answer == 'thanks' && !last.mine) {
      return ('$name ${label('feels better, thanks to you')}', const []);
    }
    return (null, const []);
  }
}

/// A row of today's mood faces; the picked one grows.
class _MoodRow extends StatelessWidget {
  const _MoodRow({
    required this.picked,
    required this.busy,
    required this.onPick,
  });
  final String? picked;
  final bool busy;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final still = KeoBong.still(context);
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 6.0;
        final columns =
            ((box.maxWidth + gap) /
                    (MediaQuery.textScalerOf(context).scale(40) + gap))
                .floor()
                .clamp(2, 8);
        final width = (box.maxWidth - (columns - 1) * gap) / columns;
        final size = width.clamp(30.0, 52.0);
        return Wrap(
          spacing: gap,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (final mood in todayMoods)
              Semantics(
                button: true,
                selected: picked == mood,
                child: InkResponse(
                  radius: size / 2 + 4,
                  onTap: busy || picked == mood ? null : () => onPick(mood),
                  child: SizedBox(
                    width: width,
                    child: Column(
                      children: [
                        AnimatedScale(
                          scale: picked == mood ? 1.18 : 1,
                          duration: still
                              ? Duration.zero
                              : const Duration(milliseconds: 320),
                          curve: Curves.elasticOut,
                          child: AnimatedOpacity(
                            opacity: picked == null || picked == mood ? 1 : .55,
                            duration: const Duration(milliseconds: 200),
                            child: Image.asset(
                              moodFaceOf(mood)!,
                              width: size,
                              height: size,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        // Shrinks to fit rather than breaking inside a word.
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            context.miyoriLabel(moodLabel(mood)),
                            maxLines: 1,
                            softWrap: false,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The two full chibis acting out today's moods: a sulk with a grey cloud,
/// a sorry act walking in, a hug once forgiven.
class _MoodStage extends StatelessWidget {
  const _MoodStage({
    required this.me,
    required this.partner,
    required this.mine,
    required this.theirs,
    required this.myMood,
    this.pet = false,
  });
  final Json? me, partner;
  final MoodShare? mine, theirs;
  final String? myMood;

  /// Whether Mochi sits beside the two.
  final bool pet;

  static const _size = 92.0;

  @override
  Widget build(BuildContext context) {
    final still = KeoBong.still(context);
    final upset = (mine?.upset ?? false) || (theirs?.upset ?? false);
    final forgiven = !upset && lastAnswered(mine, theirs)?.answer == 'forgive';
    // What each chibi does: an act it sent waits beside the upset one.
    ChibiPose poseFor(MoodShare? own, MoodShare? other, String? mood) {
      if (forgiven) return ChibiPose.hug;
      if (other != null && other.pending && other.act != null) {
        return _actPose(other.act!);
      }
      // A soothed low mood is over: the chibi stands easy again.
      if (own != null && own.low && own.settled) return ChibiPose.none;
      return _moodPose(mood);
    }

    // The hug (and its burst) plays once per forgiveness.
    final hugToken = forgiven
        ? 'hug/${lastAnswered(mine, theirs)?.answeredAt}'
        : null;
    // Nothing going on between the two: they lean in now and then.
    final calm =
        !upset &&
        !forgiven &&
        !(mine?.pending ?? false) &&
        !(theirs?.pending ?? false);
    final myPose = poseFor(mine, theirs, myMood);
    final theirPose = poseFor(theirs, mine, theirs?.mood);
    final sulkMe = !forgiven && (mine?.angry ?? false) && mine!.upset;
    final sulkThem = !forgiven && (theirs?.angry ?? false) && theirs!.upset;
    // An act or a hug brings the two close; a sulk keeps them apart.
    final close =
        forgiven || (mine?.pending ?? false) || (theirs?.pending ?? false);
    // A hug overlaps the two open-armed chibis.
    final gap = forgiven
        ? -_size * .28
        : close
        ? 4.0
        : (sulkMe || sulkThem ? 56.0 : 28.0);
    // One picture of the two together, when the drawn pair can stand for
    // them: the hug when they make up, today's scene on an easy day.
    final duoSide = duoFlip(me, partner);
    final easy =
        calm &&
        !((mine?.low ?? false) && !mine!.settled) &&
        !((theirs?.low ?? false) && !theirs!.settled);
    final duo = duoSide == null
        ? null
        : forgiven
        ? duoScenes.first
        : easy
        ? duoOfDay(DateTime.now())
        : null;
    Widget duoStage(String scene) {
      final left = moodFaceOf(
        (mine?.low ?? false) && mine!.settled ? null : myMood,
      );
      final right = moodFaceOf(
        (theirs?.low ?? false) && theirs!.settled ? null : theirs?.mood,
      );
      return Stack(
        clipBehavior: Clip.none,
        children: [
          PoseSwap(
            token: scene,
            child: DuoScene(scene, height: _size * 850 / 600, flip: duoSide!),
          ),
          if (left != null && !forgiven)
            Positioned(top: -10, left: -6, child: MoodBubble(left, size: 22)),
          if (right != null && !forgiven)
            Positioned(top: -10, right: -6, child: MoodBubble(right, size: 22)),
        ],
      );
    }

    Widget actor({
      required Json? avatar,
      required ChibiPose pose,
      required bool sulk,
      required bool left,
      required String? mood,
      required int step,
      required Object? entrance,
    }) {
      final face = moodFaceOf(mood);
      final chibi = Chibi.of(
        avatar,
        pose: pose,
        full: true,
        size: _size,
        mood: pose == ChibiPose.hug ? ChibiMood.happy : ChibiMood.smile,
      );
      return Stack(
        clipBehavior: Clip.none,
        children: [
          // Facing each other; a sulk turns its back.
          // Hold to pick it up; an act arrives in hops; a new pose puffs.
          Grabbable(
            child: HopIn(
              token: entrance,
              from: left ? -70 : 70,
              turn: true,
              child: PoseSwap(
                token: pose,
                child: Transform.flip(
                  // Poses are drawn facing left: the right chibi turns to
                  // its partner, and a sulking left one keeps its back to it.
                  flipX: !left,
                  child: LivelyChibi(chibi, acts: !sulk),
                ),
              ),
            ),
          ),
          // The placard's blank inside (tool/chibi/parts/sign-box.json, on
          // the 600x850 canvas).
          if (pose == ChibiPose.sign)
            Positioned(
              left: _size * (chibi.longHair ? 166 : 164) / 600 + 4,
              top: _size * (chibi.longHair ? 477 : 504) / 600 + 3,
              width: _size * (chibi.longHair ? 269 : 276) / 600 - 8,
              height: _size * (chibi.longHair ? 133 : 127) / 600 - 6,
              child: FittedBox(
                child: Text(
                  context.miyoriLabel('Sorry!'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    color: Color(0xffd94368),
                  ),
                ),
              ),
            ),
          if (sulk) ...[
            // It drizzles, and storms after a second "not yet".
            Positioned(
              top: -22 - 4.0 * step,
              left: _size * .18,
              child: IgnorePointer(
                child: RainCloud(size: 38 + 6.0 * step, storm: step >= 2),
              ),
            ),
            Positioned(
              top: _size * .5,
              left: left ? null : -20,
              right: left ? -20 : null,
              child: Huff(toRight: left),
            ),
          ] else if (face != null && !forgiven)
            Positioned(
              // On the outer side, so two close chibis keep both faces.
              top: -10,
              left: left ? -10 : null,
              right: left ? null : -10,
              child: MoodBubble(face, size: 22),
            ),
        ],
      );
    }

    return SizedBox(
      height: _size * 170 / 120 + 24,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 24),
              // The gap eases open for a sulk and closes, past touching, for
              // a hug; the hug hops together three times.
              child: HopIn(
                token: hugToken,
                from: 0,
                child: duo != null
                    ? duoStage(duo)
                    : TweenAnimationBuilder<double>(
                        tween: Tween(end: gap),
                        duration: still
                            ? Duration.zero
                            : const Duration(milliseconds: 700),
                        curve: Curves.easeOutBack,
                        builder: (context, space, _) => Duet(
                          active: calm && !still,
                          builder: (context, lean, heart) {
                            final pull = space < 0 ? -space / 2 : 0.0;
                            Widget leaning(Widget child, double sign) =>
                                Transform.rotate(
                                  alignment: Alignment.bottomCenter,
                                  angle: sign * .1 * lean,
                                  child: child,
                                );
                            return Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.topCenter,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Transform.translate(
                                      offset: Offset(pull, 0),
                                      child: leaning(
                                        actor(
                                          avatar: me,
                                          pose: myPose,
                                          sulk: sulkMe,
                                          left: true,
                                          mood:
                                              (mine?.low ?? false) &&
                                                  mine!.settled
                                              ? null
                                              : myMood,
                                          step: mine?.step ?? 0,
                                          entrance: theirs?.pending ?? false
                                              ? 'act/${theirs!.step}'
                                              : null,
                                        ),
                                        1,
                                      ),
                                    ),
                                    SizedBox(width: space > 0 ? space : 0),
                                    Transform.translate(
                                      offset: Offset(-pull, 0),
                                      child: leaning(
                                        actor(
                                          avatar: partner,
                                          pose: theirPose,
                                          sulk: sulkThem,
                                          left: false,
                                          mood:
                                              (theirs?.low ?? false) &&
                                                  theirs!.settled
                                              ? null
                                              : theirs?.mood,
                                          step: theirs?.step ?? 0,
                                          entrance: mine?.pending ?? false
                                              ? 'act/${mine!.step}'
                                              : null,
                                        ),
                                        -1,
                                      ),
                                    ),
                                  ],
                                ),
                                // A little heart hops between the two.
                                if (heart)
                                  Positioned(
                                    top: _size * .25 - 14 * lean,
                                    child: Opacity(
                                      opacity: lean.clamp(0, 1),
                                      child: const Icon(
                                        Icons.favorite_rounded,
                                        size: 18,
                                        color: Color(0xfff0607a),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
              ),
            ),
            if (pet)
              Positioned(
                // Just beside the two, never past the card's edge.
                left: min(
                  box.maxWidth / 2 + (duo != null ? _size * .78 : _size + 18),
                  box.maxWidth - 62,
                ),
                bottom: 0,
                child: PetMochi(
                  size: 62,
                  pose: petPose(
                    fed: myMood != null || theirs != null,
                    upset: upset,
                    low:
                        ((mine?.low ?? false) && !mine!.settled) ||
                        ((theirs?.low ?? false) && !theirs!.settled),
                    forgiven: forgiven,
                    hour: DateTime.now().hour,
                  ),
                ),
              ),
            Positioned.fill(child: MakeUpBurst(token: hugToken)),
          ],
        ),
      ),
    );
  }
}

/// Today's mood page (Together, widgets and old check-in links).
class MoodPage extends StatelessWidget {
  const MoodPage({super.key});

  @override
  Widget build(BuildContext context) {
    final hub = todayMoodsOf(context);
    return Frame(
      title: 'Today’s mood',
      localizeTitle: true,
      children: [
        const TodayMoodCard(stage: true),
        if (hub != null)
          ListenableBuilder(
            listenable: hub,
            builder: (context, _) => _History(hub.days, hub.today),
          ),
      ],
    );
  }
}

class _History extends StatelessWidget {
  const _History(this.days, this.today);
  final List<Json> days;
  final String? today;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final past = days.where((d) => d['day'] != today).toList();
    if (past.isEmpty) return const SizedBox.shrink();
    final format = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Section('Earlier', localize: true),
        for (final day in past)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              format.formatMediumDate(
                DateTime.tryParse(day['day'] as String) ?? DateTime.now(),
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final m in day['moods'] as List)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Tooltip(
                      message:
                          '${(m as Map)['mine'] == true ? world.myName : world.partnerName}: ${context.miyoriLabel(moodLabel(m['mood'] as String))}',
                      child: Image.asset(
                        moodFaceOf(m['mood'] as String) ?? moodFaceOf('happy')!,
                        width: 30,
                        height: 30,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Keeps a hub alive while the app shows it (lint: unawaited futures).
void refreshMoods(BuildContext context) =>
    unawaited(todayMoodsOf(context)?.refresh());

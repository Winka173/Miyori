import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';

import '../core/cloud_avatar.dart';
import '../core/cloud_sky.dart';
import '../core/desk.dart';
import '../core/domain.dart';
import '../core/galaxy.dart';
import '../core/model.dart' show World;
import '../core/tree_growth.dart';
import 'avatar_art.dart';
import 'cloud_distance_card.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'love_tree.dart';
import 'strings.dart';
import 'forms.dart';
import 'home.dart' show MilestoneDetail;
import 'journal.dart';
import 'paywall.dart';
import 'plans.dart';
import 'transfer.dart' show TransferView;
import 'wardrobe_editor.dart';

export 'avatar_art.dart' show AvatarArt;

String _momentLabel(String kind) => switch (kind) {
  'anniversary' => 'Anniversary',
  'goal' => 'Completed adventure',
  'milestone' => 'Shared milestone',
  'capsule' => 'Time capsule',
  _ => 'Shared memory',
};

/// A moment waiting for approval, opened from a deep link or the tray.
class _MomentDetail extends StatelessWidget {
  const _MomentDetail(this.moment);
  final Moment moment;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final entry = moment.entry;
    return Frame(
      title: entry?.title.isNotEmpty == true
          ? entry!.title
          : context.miyoriLabel(_momentLabel(moment.kind)),
      children: [
        LocalizedText(_momentLabel(moment.kind)),
        Text(displayDate(context, moment.day)),
        if (entry != null && entry.body.isNotEmpty) Text(entry.body),
        const SizedBox(height: 12),
        const LocalizedText('This moment is waiting in New moments.'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            CandyButton(
              label: const LocalizedText('Add to our tree'),
              icon: const Icon(Icons.auto_awesome),
              onPressed: () => protect(context, () async {
                await acceptMoments(world, [moment]);
                if (context.mounted) Navigator.pop(context);
              }),
            ),
            TextButton(
              onPressed: () => protect(context, () async {
                await dismissMomentKeys(world, [moment.key]);
                if (context.mounted) Navigator.pop(context);
              }),
              child: const LocalizedText('Dismiss'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Opt-in for a tree that grows on both phones. Shown only in a paired cloud
/// space. Sharing mirrors approved moments both ways; stopping keeps
/// everything on this device.
class SharedSkyCard extends StatelessWidget {
  const SharedSkyCard({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final cloud = CloudScope.maybeOf(context);
    final plans = cloud?.plans;
    if (plans == null || plans.closed) return const SizedBox.shrink();
    final sharing = shareSky(world, plans);
    final partnerShares = plans.rows.any(
      (row) =>
          row.entry.owner != world.me &&
          const {
            galaxyCloudKind,
            skyMomentKind,
            skyStarKind,
          }.contains(row.entry.kind),
    );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LocalizedText(
            sharing ? 'Our tree is shared' : 'Share our tree',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          LocalizedText(
            sharing
                ? 'The moments you both approve grow the tree on both phones.'
                : partnerShares
                ? 'Your partner shares their tree. Join in and it grows on both phones.'
                : 'Let the moments you both approve grow the tree on both phones.',
          ),
          const SizedBox(height: 8),
          if (sharing)
            TextButton(
              onPressed: () =>
                  protect(context, () => world.setting(skySyncKey, '')),
              child: const LocalizedText('Stop syncing'),
            )
          else
            FilledButton.icon(
              icon: const Icon(Icons.park_outlined),
              label: const LocalizedText('Share our tree'),
              onPressed: () => protect(context, () async {
                await world.setting(skySyncKey, plans.couple);
                await reconcileSky(world, plans, sealed: cloud?.sealed);
              }),
            ),
        ],
      ),
    );
  }
}

/// New moments wait here until they are accepted, unless Automatic is chosen.
class MomentsTray extends StatelessWidget {
  const MomentsTray({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final now = DateTime.now();
    final automatic = automaticMoments(world.preferences);
    final pending = pendingMoments(world, now);
    final dismissed = dismissedMomentList(world, now);
    Widget tile(Moment moment, List<Widget> actions) {
      final entry = moment.entry;
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          moment.kind == 'anniversary'
              ? Icons.celebration_outlined
              : Icons.auto_awesome_outlined,
        ),
        title: Text(
          entry != null && entry.title.isNotEmpty
              ? entry.title
              : context.miyoriLabel(_momentLabel(moment.kind)),
        ),
        subtitle: Text(
          '${context.miyoriLabel(_momentLabel(moment.kind))} · '
          '${displayDate(context, moment.day)}',
        ),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: actions),
        onTap: () => page(context, _MomentDetail(moment)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pending.isNotEmpty) ...[
          Section(
            'New moments',
            localize: true,
            subtitle: 'Choose which moments grow your tree.',
            action: TextButton(
              onPressed: () =>
                  protect(context, () => acceptMoments(world, pending)),
              child: const LocalizedText('Add all'),
            ),
          ),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              children: [
                for (final moment in pending.take(20))
                  tile(moment, [
                    IconButton(
                      tooltip: context.miyoriLabel('Add to our tree'),
                      icon: const Icon(Icons.check_circle_outline),
                      onPressed: () => protect(
                        context,
                        () => acceptMoments(world, [moment]),
                      ),
                    ),
                    IconButton(
                      tooltip: context.miyoriLabel('Dismiss'),
                      icon: const Icon(Icons.close),
                      onPressed: () => protect(
                        context,
                        () => dismissMomentKeys(world, [moment.key]),
                      ),
                    ),
                  ]),
              ],
            ),
          ),
        ],
        if (dismissed.isNotEmpty)
          ExpansionTile(
            leading: const Icon(Icons.inbox_outlined),
            title: const LocalizedText('Dismissed moments'),
            children: [
              for (final moment in dismissed.take(40))
                tile(moment, [
                  TextButton(
                    onPressed: () => protect(
                      context,
                      () => restoreMomentKeys(world, [moment.key]),
                    ),
                    child: const LocalizedText('Bring back'),
                  ),
                ]),
            ],
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.how_to_reg_outlined),
          title: const LocalizedText('Add new moments'),
          trailing: const HelpButton(
            'Ask lets you choose each moment. Automatic adds them as they happen.',
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (label, value) in const [
              ('Ask', false),
              ('Automatic', true),
            ])
              ChoiceChip(
                label: LocalizedText(label),
                selected: automatic == value,
                onSelected: (_) =>
                    protect(context, () => setMomentApproval(world, value)),
              ),
          ],
        ),
      ],
    );
  }
}

class TreeView extends StatelessWidget {
  const TreeView({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final premium = PremiumScope.of(context);
    final ledger = readGrowth(world.preferences['treeGrowth']);
    final count = ledger.length;
    final stage = growthThresholds.lastIndexWhere((limit) => count >= limit);
    final next = stage + 1 < growthThresholds.length
        ? growthThresholds[stage + 1]
        : null;
    final item = world.list('tree').firstOrNull;
    final data = item?.data ?? {};
    return Frame(
      title: 'Relationship tree',
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('How your tree grows'),
          icon: const Icon(Icons.help_outline),
          onPressed: () => showGrowthRules(context, stage),
        ),
        IconButton(
          tooltip: context.miyoriLabel('Customize garden'),
          icon: const Icon(Icons.tune),
          onPressed: () => page(
            context,
            EntryEditor(
              title: 'Your garden',
              kind: 'tree',
              existing: item,
              id: world.singleton('tree'),
              fields: [
                Field(
                  'species',
                  'Tree species',
                  choices: [
                    'Orchard',
                    'Willow',
                    if (premium.active) ...['Cherry blossom', 'Golden maple'],
                  ],
                ),
                const Field(
                  'season',
                  'Season',
                  choices: ['Spring', 'Summer', 'Autumn', 'Winter'],
                ),
                const Field(
                  'weather',
                  'Weather',
                  choices: ['Clear', 'Rain', 'Snow'],
                ),
                const Field(
                  'yard',
                  'Environment',
                  choices: ['Meadow', 'Hills', 'Lakeside'],
                ),
                const Field(
                  'decor',
                  'Decoration',
                  choices: ['None', 'Lanterns', 'Ribbon', 'Birdhouse'],
                ),
              ],
            ),
          ),
        ),
      ],
      children: [
        Section(
          growthStages[stage],
          localize: true,
          subtitle: growthStageNotes[stage],
        ),
        Text(MiyoriStrings.of(context).gardenGrown(count)),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: SizedBox(
            height: 320,
            child: LoveTree(count: count, data: data),
          ),
        ),
        if (next != null) ...[
          const SizedBox(height: 12),
          Text(
            MiyoriStrings.of(context).growthProgress(
              count,
              next,
              context.miyoriLabel(growthStages[stage + 1]),
            ),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value:
                (count - growthThresholds[stage]) /
                (next - growthThresholds[stage]),
            semanticsLabel: MiyoriStrings.of(context)
                .progressTo(context.miyoriLabel(growthStages[stage + 1])),
          ),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => showGrowthRules(context, stage),
            icon: const Icon(Icons.eco_outlined),
            label: const LocalizedText('How your tree grows'),
          ),
        ),
        if (!premium.active)
          TextButton(
            onPressed: () => page(context, const Paywall()),
            child: const LocalizedText('Explore more tree species'),
          ),
        const MomentsTray(),
        const SharedSkyCard(),
        if (stage > 0) const Section('Stages reached', localize: true),
        for (var level = stage; level > 0; level--)
          ListTile(
            leading: SizedBox(
              width: 44,
              child: Center(child: TreeArt(level, data: data, height: 40)),
            ),
            title: LocalizedText(growthStages[level]),
            subtitle: Text(
              '${context.miyoriLabel(growthStageNotes[level])}\n'
              '${displayDate(context, ledger[growthThresholds[level] - 1].day)}',
            ),
          ),
        const Section('Growth history', localize: true),
        if (ledger.isEmpty)
          const LocalizedText(
            'Your tree will sprout when the first moment is added.',
          ),
        for (final mark in ledger.reversed.take(30)) _GrowthTile(mark),
      ],
    );
  }
}

/// "How your tree grows": the growth rules and what every stage needs.
Future<void> showGrowthRules(
  BuildContext context,
  int current,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      children: [
        const Section('How your tree grows', localize: true),
        for (final rule in const [
          'Each shared memory, milestone, completed adventure and reached anniversary adds one moment.',
          'Private entries never count.',
          'A memory made from an adventure shares that adventure’s moment.',
          'A moment stays counted even if you rename, reopen or delete it later.',
          'In Ask mode, new moments wait in New moments until you add them.',
        ])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.favorite_outline),
            title: LocalizedText(rule),
          ),
        const Section('Stages', localize: true),
        for (var level = 0; level < growthStages.length; level++)
          ListTile(
            contentPadding: EdgeInsets.zero,
            selected: level == current,
            leading: SizedBox(
              width: 48,
              child: Center(
                child: TreeArt(level, height: level == 0 ? 26 : 44),
              ),
            ),
            trailing: Text(
              '${growthThresholds[level]}',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
            title: LocalizedText(growthStages[level]),
            subtitle: LocalizedText(growthStageNotes[level]),
          ),
      ],
    ),
  ),
);

class _GrowthTile extends StatelessWidget {
  const _GrowthTile(this.mark);
  final GrowthMark mark;

  @override
  Widget build(BuildContext context) {
    final entry = WorldScope.of(context).entry(mark.source);
    final shared = entry != null && !entry.isPrivate && !entry.deleted;
    final title = context.miyoriLabel(_momentLabel(mark.kind));
    final target = shared
        ? switch (entry.kind) {
            'goal' => GoalDetail(entry.id),
            'memory' => MemoryDetail(entry.id),
            'milestone' => MilestoneDetail(entry.id),
            _ => null,
          }
        : null;
    return ListTile(
      leading: Icon(
        mark.kind == 'anniversary'
            ? Icons.celebration_outlined
            : Icons.eco_outlined,
      ),
      title: Text(shared && entry.title.isNotEmpty ? entry.title : title),
      subtitle: Text(displayDate(context, mark.day)),
      trailing: target == null ? null : const Icon(Icons.chevron_right),
      onTap: target == null ? null : () => page(context, target),
    );
  }
}

class Avatars extends StatefulWidget {
  const Avatars({super.key});
  @override
  State<Avatars> createState() => _AvatarsState();
}

class _AvatarsState extends State<Avatars> {
  Json? pending;
  bool exporting = false;
  String pose = 'Side by side';
  Future<void> exportStickers(
    Json mine,
    Json theirs, {
    required bool pack,
  }) async {
    final selectedPose = pose;
    setState(() => exporting = true);
    try {
      await protect(context, () async {
        final root = await getTemporaryDirectory();
        final archive = Archive();
        File? exported;
        for (final variant in pack ? avatarPoses : [selectedPose]) {
          final portrait = await renderAvatarImage(mine, theirs, variant);
          try {
            final png = await portrait.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (png == null) throw StateError('Sticker encoding failed.');
            final suffix = variant.toLowerCase().replaceAll(' ', '-');
            if (pack) {
              archive.addFile(
                ArchiveFile(
                  'miyori-$suffix.png',
                  png.lengthInBytes,
                  png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
                ),
              );
            } else {
              exported =
                  await File('${root.path}/miyori-$suffix-${uuid.v4()}.png')
                      .writeAsBytes(
                        png.buffer.asUint8List(
                          png.offsetInBytes,
                          png.lengthInBytes,
                        ),
                        flush: true,
                      );
            }
          } finally {
            portrait.dispose();
          }
        }
        if (pack) {
          exported = await File('${root.path}/miyori-stickers-${uuid.v4()}.zip')
              .writeAsBytes(ZipEncoder().encode(archive), flush: true);
        }
        if (mounted && exported != null) {
          await shareFile(context, exported.path);
        }
      });
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Future<void> _save(World world, Json config) async {
    final account = CloudScope.maybeOf(context);
    final saved = await saveMyAvatar(world, config);
    // Paired in the cloud, a saved look goes to your partner too, unless
    // you chose to stop sharing it.
    final plans = account?.plans;
    if (account != null &&
        plans != null &&
        account.paired &&
        plans.row(saved.id) == null &&
        world.preferences[avatarShareOffKey] != true) {
      await account.publish(saved.id, saved.operation);
    }
    if (mounted) note(context, 'Avatar saved.');
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final profile = world.profile;
    final premium = PremiumScope.of(context);
    final account = CloudScope.maybeOf(context);
    final plans = account?.plans;
    final config = pending ??= Json.from(avatarOf(world) ?? const {});
    final other =
        avatarOf(world, partner: true) ??
        const {'skin': 2, 'clothes': 1, 'hair': 2};
    final own = myAvatarEntry(world);
    final onCloud = own != null && plans?.row(own.id) != null;
    final partnerShared = partnerAvatarEntry(world) != null;
    return Frame(
      title: 'Couple avatars',
      pinned: true,
      beside: [
        WardrobeEditor(
          config: config,
          premium: premium.active,
          onLocked: () => page(context, const Paywall()),
          onChange: (key, value) => setState(() {
            if (value == null) {
              config.remove(key);
            } else {
              config[key] = value;
            }
          }),
        ),
        const Section('Share with your partner', localize: true),
        LocalizedText(
          partnerShared ? 'Your partner’s chibi shows the look they shared.' : 'Your partner’s chibi uses a default look until they share theirs.',
        ),
        const SizedBox(height: 6),
        LocalizedText(
          onCloud
              ? 'Your avatar is shared in your cloud space. Saving updates it for your partner.'
              : 'Only your look is shared: hair, skin tone, outfit and accessories. Nothing else from your profile.',
        ),
        Wrap(
          spacing: 8,
          children: [
            if (plans != null && !onCloud)
              OutlinedButton.icon(
                icon: const Icon(Icons.cloud_upload_outlined),
                label: const LocalizedText('Share in cloud space'),
                onPressed: profile == null
                    ? null
                    : () => protect(context, () async {
                        final saved = await saveMyAvatar(world, config);
                        await account!.publish(saved.id, saved.operation);
                        await world.setting(avatarShareOffKey, false);
                        if (context.mounted) note(context, 'Avatar shared.');
                      }),
              ),
            if (onCloud)
              TextButton(
                onPressed: () => protect(context, () async {
                  if (await confirm(
                    context,
                    'Stop sharing your avatar?',
                    'Your partner will see the default look. Copies already sent in a package stay with them.',
                    'Stop sharing',
                  )) {
                    await world.save(
                      avatarKind,
                      own.data,
                      id: own.id,
                      deleted: true,
                      expectedOperation: own.operation,
                    );
                    await world.setting(avatarShareOffKey, true);
                  }
                }),
                child: const LocalizedText('Stop sharing'),
              ),
            if (own != null && !onCloud)
              OutlinedButton.icon(
                icon: const Icon(Icons.ios_share),
                label: const LocalizedText('Send in a package'),
                onPressed: () => page(context, TransferView(selection: [own])),
              ),
          ],
        ),
        const Section('Sticker portrait', localize: true),
        Panel(
          child: SizedBox(
            height: 198,
            child: AvatarArt(config: config, other: other, pose: pose),
          ),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField(
          initialValue: pose,
          decoration: InputDecoration(
            labelText: context.miyoriLabel('Portrait pose'),
          ),
          items: avatarPoses
              .map(
                (value) =>
                    DropdownMenuItem(value: value, child: LocalizedText(value)),
              )
              .toList(),
          onChanged: (value) => setState(() => pose = value ?? pose),
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.ios_share),
              label: const LocalizedText('Share portrait'),
              onPressed: () => page(
                context,
                Keepsake(
                  title: '${world.myName} & ${world.partnerName}',
                  subtitle: context.miyoriLabel(pose),
                  art: AvatarArt(config: config, other: other, pose: pose),
                ),
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: exporting
                  ? null
                  : () => exportStickers(Json.from(config), other, pack: false),
              icon: const Icon(Icons.image_outlined),
              label: const LocalizedText('Share PNG sticker'),
            ),
            OutlinedButton.icon(
              onPressed: exporting
                  ? null
                  : () => exportStickers(Json.from(config), other, pack: true),
              icon: const Icon(Icons.archive_outlined),
              label: const LocalizedText('Export sticker pack'),
            ),
          ],
        ),
        if (exporting) const LinearProgressIndicator(),
      ],
      children: [
        Panel(
          child: SizedBox(
            height: 236,
            child: LayoutBuilder(
              builder: (context, box) {
                // Side by side on a 360 dp phone, too.
                final size = min(150.0, box.maxWidth / 2);
                return ChibiCouple(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      LivelyChibi(Chibi.of(config, full: true, size: size)),
                      LivelyChibi(
                        Chibi.of(other, partner: true, full: true, size: size),
                        delay: const Duration(milliseconds: 900),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: profile == null
                  ? null
                  : () => protect(context, () => _save(world, config)),
              child: const LocalizedText('Save avatar'),
            ),
          ],
        ),
      ],
    );
  }
}

const knownCities = <String, (double, double)>{
  'Bangkok, Thailand': (13.76, 100.50),
  'Hanoi, Vietnam': (21.03, 105.85),
  'Ho Chi Minh City, Vietnam': (10.82, 106.63),
  'London, United Kingdom': (51.51, -.13),
  'New York, United States': (40.71, -74.01),
  'Paris, France': (48.86, 2.35),
  'Seoul, South Korea': (37.57, 126.98),
  'Singapore, Singapore': (1.35, 103.82),
  'Sydney, Australia': (-33.87, 151.21),
  'Tokyo, Japan': (35.68, 139.69),
  'Toronto, Canada': (43.65, -79.38),
  'Mexico City, Mexico': (19.43, -99.13),
  'Berlin, Germany': (52.52, 13.41),
  'Manila, Philippines': (14.60, 120.98),
  'Mumbai, India': (19.08, 72.88),
};

/// Explains that the device's location services (GPS) are off, which is a
/// different fix from a denied permission, and offers the system setting.
Future<void> locationServicesOff(BuildContext context) async {
  final open = await confirm(
    context,
    'Location services are off',
    'Turn on location in your device settings, or choose a city manually.',
    'Open location settings',
  );
  if (open) await Geolocator.openLocationSettings();
}

/// Checks location services first, then permission. Returns true when a
/// position can be requested.
Future<bool> locationReady(BuildContext context) async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    if (context.mounted) await locationServicesOff(context);
    return false;
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.deniedForever) {
    if (context.mounted &&
        await confirm(
          context,
          'Location permission is off',
          'Allow location for Miyori in app settings, or choose a city manually.',
          'Open app settings',
        )) {
      await Geolocator.openAppSettings();
    }
    return false;
  }
  if (permission == LocationPermission.denied) {
    if (context.mounted) {
      note(context, 'Location permission is off. Choose a city manually.');
    }
    return false;
  }
  return true;
}

class DistanceView extends StatelessWidget {
  const DistanceView({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final cloud = CloudScope.maybeOf(context);
    final places = world.list('location');
    final mine = places
        .where((e) => e.owner == world.me && e.data['slot'] != 'partner')
        .firstOrNull;
    final theirs = places.where((e) => e.data['slot'] == 'partner').firstOrNull;
    final miles = world.preferences['miles'] == true;
    final distance = mine == null || theirs == null
        ? null
        : distanceKm(
                (mine.data['lat'] as num).toDouble(),
                (mine.data['lon'] as num).toDouble(),
                (theirs.data['lat'] as num).toDouble(),
                (theirs.data['lon'] as num).toDouble(),
              ) *
              (miles ? .621371 : 1);
    Future<void> save(
      String title,
      double lat,
      double lon, {
      bool partner = false,
      int? accuracyKm,
    }) async {
      await world.save(
        'location',
        {
          'title': title,
          'lat': (lat * 10).round() / 10,
          'lon': (lon * 10).round() / 10,
          'slot': partner ? 'partner' : 'me',
          'accuracyKm': ?accuracyKm,
        },
        id: world.singleton('location', partner ? 'partner' : world.me),
        personal: true,
      );
      final history = List<Json>.from(
        (world.preferences['distanceHistory'] as List? ?? []).map(
          (e) => Json.from(e as Map),
        ),
      );
      final other = partner ? mine : theirs;
      if (other != null) {
        final value = distanceKm(
          (lat * 10).round() / 10,
          (lon * 10).round() / 10,
          (other.data['lat'] as num).toDouble(),
          (other.data['lon'] as num).toDouble(),
        );
        await world.setting('distanceHistory', [
          {'date': dayKey(DateTime.now()), 'km': (value / 10).round() * 10},
          ...history.take(19),
        ]);
      }
    }

    return Frame(
      title: 'Distance',
      children: [
        Scene(
          artwork: SceneArtwork.distance,
          height: 190,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                distance == null
                    ? context.miyoriLabel('Across the map')
                    : MiyoriStrings.of(context)
                          .distanceAbout(distance, miles: miles),
                style: Theme.of(context).textTheme.headlineLarge!
                    .copyWith(color: paper),
              ),
              LocalizedText(
                distance == null
                    ? 'Both places are needed.'
                    : 'Straight-line distance',
                style: const TextStyle(color: paper),
              ),
            ],
          ),
        ),
        SwitchListTile(
          value: miles,
          onChanged: (value) => world.setting('miles', value),
          title: const LocalizedText('Show miles'),
        ),
        if (!onPc)
          SwitchListTile(
            value: world.preferences['widgetDistance'] == true,
            onChanged: (value) => world.setting('widgetDistance', value),
            title: const LocalizedText(
              'Show distance on the Love Counter widget',
            ),
            secondary: const HelpButton(
              'Only when widget details are on, app lock is off and both places were updated in the last 14 days.',
            ),
          ),
        if (cloud?.paired == true)
          CloudDistanceCard(cloud!.distance, localPlace: mine, miles: miles),
        ListTile(
          leading: const Icon(Icons.place_outlined),
          title: Text(world.myName),
          subtitle: LocalizedText(mine?.title ?? 'No place selected'),
        ),
        ListTile(
          leading: const Icon(Icons.place_outlined),
          title: Text(world.partnerName),
          subtitle: LocalizedText(theirs?.title ?? 'No place entered'),
        ),
        const Section(
          'Set two places',
          subtitle: 'Agree on both places together.',
          localize: true,
        ),
        OutlinedButton(
          onPressed: () => page(
            context,
            Frame(
              title: 'Partner’s city',
              localizeTitle: true,
              children: [
                for (final city in knownCities.entries)
                  ListTile(
                    title: LocalizedText(city.key),
                    onTap: () => protect(context, () async {
                      await save(
                        city.key,
                        city.value.$1,
                        city.value.$2,
                        partner: true,
                      );
                      if (context.mounted) Navigator.pop(context);
                    }),
                  ),
              ],
            ),
          ),
          child: const LocalizedText('Set partner’s city'),
        ),
        OutlinedButton(
          onPressed: () => page(
            context,
            Frame(
              title: 'Choose a city',
              localizeTitle: true,
              children: [
                for (final city in knownCities.entries)
                  ListTile(
                    title: LocalizedText(city.key),
                    onTap: () => protect(context, () async {
                      await save(city.key, city.value.$1, city.value.$2);
                      if (context.mounted) Navigator.pop(context);
                    }),
                  ),
              ],
            ),
          ),
          child: const LocalizedText('Set my city'),
        ),
        OutlinedButton(
          onPressed: () => page(
            context,
            EntryEditor(
              title: 'Set my coordinates',
              kind: 'location',
              fields: const [
                Field('title', 'City and country', required: true),
                Field('lat', 'Latitude', required: true, number: true),
                Field('lon', 'Longitude', required: true, number: true),
              ],
              onSave: (data, _, _) async {
                final lat = double.parse(data['lat'] as String),
                    lon = double.parse(data['lon'] as String);
                if (!lat.isFinite ||
                    !lon.isFinite ||
                    lat.abs() > 90 ||
                    lon.abs() > 180) {
                  throw const FormatException('Invalid coordinates.');
                }
                await save(data['title'] as String, lat, lon);
                return world.entry(world.singleton('location', world.me))!;
              },
            ),
          ),
          child: const LocalizedText('Set my coordinates'),
        ),
        OutlinedButton(
          onPressed: () => protect(context, () async {
            if (!await confirm(
              context,
              'Use this device’s location?',
              'Miyori rounds the coordinates before saving them locally.',
              'Continue',
            )) {
              return;
            }
            if (!context.mounted) return;
            if (!await locationReady(context)) return;
            final Position position;
            try {
              position = await Geolocator.getCurrentPosition(
                locationSettings: const LocationSettings(
                  accuracy: LocationAccuracy.low,
                  timeLimit: Duration(seconds: 15),
                ),
              );
            } on LocationServiceDisabledException {
              if (context.mounted) await locationServicesOff(context);
              return;
            }
            await save(
              'Approximate device location',
              position.latitude,
              position.longitude,
              accuracyKm: (position.accuracy / 1000).ceil().clamp(11, 2000),
            );
          }),
          child: const LocalizedText('Use approximate device location'),
        ),
        if (mine != null || theirs != null)
          TextButton(
            onPressed: () => protect(context, () async {
              for (final place in [?mine, ?theirs]) {
                await world.save(
                  'location',
                  {'title': 'Location removed'},
                  id: place.id,
                  deleted: true,
                );
              }
              await world.setting('distanceHistory', <Json>[]);
            }),
            child: const LocalizedText('Clear places and distance history'),
          ),
        if ((world.preferences['distanceHistory'] as List? ?? [])
            .isNotEmpty) ...[
          const Section('Distance history', localize: true),
          for (final value in world.preferences['distanceHistory'] as List)
            ListTile(
              title: Text(displayDate(context, value['date'] as String)),
              trailing: Text(
                MiyoriStrings.of(context).distanceAbout(
                  (value['km'] as num) * (miles ? .621371 : 1),
                  miles: miles,
                ),
              ),
            ),
          TextButton(
            onPressed: () => world.setting('distanceHistory', <Json>[]),
            child: const LocalizedText('Clear history'),
          ),
        ],
      ],
    );
  }
}

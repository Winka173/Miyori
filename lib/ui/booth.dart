import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/composition.dart';
import '../core/desk.dart';
import '../core/domain.dart';
import 'camera_chibis.dart';
import 'design.dart';
import 'moments.dart';
import 'cloud_booth_page.dart';
import 'cloud_space.dart' show CloudScope;
import 'field_dialog.dart';
import 'photo_picker.dart';
import 'strings.dart';
import 'forms.dart';
import 'journal.dart';
import 'print_editor.dart';
import 'transfer.dart';

class Booth extends StatefulWidget {
  const Booth({super.key});
  @override
  State<Booth> createState() => _BoothState();
}

class _BoothState extends State<Booth> {
  String mode = 'Matching Pose';
  final custom = TextEditingController();
  DateTime? moment;
  int frameCount = 8;
  String? _inviteOperation;
  Object? _inviteSettings;
  bool _inviting = false;
  @override
  void dispose() {
    custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final booth = CloudScope.maybeOf(context)?.booth;
    final now = DateTime.now();
    final strings = MiyoriStrings.of(context);
    final daily = strings.label(
      photoChallenges[fingerprintDay(now) % photoChallenges.length],
    );
    final weekly = strings.label(
      photoChallenges[(fingerprintDay(now) ~/ 7) % photoChallenges.length],
    );
    final sessions = [...world.list('booth'), ...world.list('booth_local')];
    Future<void> create({required bool remote}) async {
      const phase = SessionPhase.firstCapturing;
      await protect(context, () async {
        final session = await world.save(remote ? 'booth' : 'booth_local', {
          'title': mode,
          'instruction': custom.text,
          if (mode == 'Same Moment' && moment != null)
            'moment': moment!.toUtc().toIso8601String(),
          'phase': phase.name,
          'frames': frameCount,
          'expires': now.toUtc().add(const Duration(days: 7)).toIso8601String(),
          'first': <String>[],
          'second': <String>[],
        }, personal: !remote);
        if (context.mounted) await page(context, BoothSession(session.id));
      });
    }

    return Frame(
      title: 'Photobooth',
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('Photobooth timeline'),
          icon: const Icon(Icons.photo_library_outlined),
          onPressed: () =>
              page(context, const Memories(initialCategory: 'Photobooth')),
        ),
      ],
      beside: [
        const Section(
          'Pose ideas',
          subtitle: 'Try one today, or plan a shoot for later.',
          localize: true,
        ),
        ListTile(
          leading: const Icon(Icons.wb_sunny_outlined),
          title: Text(daily),
          subtitle: const LocalizedText('Daily challenge'),
          onTap: () => setState(() {
            mode = 'Custom Pose';
            custom.text = daily;
          }),
        ),
        ListTile(
          leading: const Icon(Icons.date_range_outlined),
          title: Text(weekly),
          subtitle: const LocalizedText('Weekly challenge'),
          onTap: () => setState(() {
            mode = 'Custom Pose';
            custom.text = weekly;
          }),
        ),
        ListTile(
          leading: const Icon(Icons.casino_outlined),
          title: const LocalizedText('Surprise me with a pose'),
          onTap: () => setState(() {
            mode = 'Custom Pose';
            custom.text = strings.label(
              photoChallenges[Random().nextInt(photoChallenges.length)],
            );
          }),
        ),
        ListTile(
          leading: const Icon(Icons.theaters_outlined),
          title: const LocalizedText('Anniversary photobooth'),
          onTap: () => setState(() {
            mode = 'Custom Pose';
            custom.text = strings.label(
              'Recreate a pose from the year you met.',
            );
          }),
        ),
        ListTile(
          leading: const Icon(Icons.collections_outlined),
          title: const LocalizedText('Pose collections'),
          onTap: () => page(
            context,
            Frame(
              title: 'Pose collections',
              localizeTitle: true,
              children: [
                for (final collection in boothModes.entries)
                  ExpansionTile(
                    title: LocalizedText(collection.key),
                    children: collection.value
                        .map(
                          (pose) => ListTile(
                            title: LocalizedText(pose),
                            onTap: () {
                              setState(() {
                                mode = 'Custom Pose';
                                custom.text = strings.label(pose);
                              });
                              Navigator.pop(context);
                            },
                          ),
                        )
                        .toList(),
                  ),
              ],
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.history_outlined),
          title: const LocalizedText('Recreate an old photo'),
          onTap: () => page(
            context,
            Frame(
              title: 'Find a reference photo',
              localizeTitle: true,
              children: [
                for (final memory
                    in world.list('memory').where((e) => e.media.isNotEmpty))
                  ListTile(
                    title: Text(memory.title),
                    onTap: () =>
                        page(context, Recreate(memory, memory.media.first)),
                  ),
              ],
            ),
          ),
        ),
        const Section('Your sessions', localize: true),
        if (sessions.isEmpty)
          const Empty(
            'The booth is ready',
            'Take the first frame whenever you’re ready.',
            Icons.camera_outlined,
            localize: true,
          ),
        for (final item in sessions)
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: LocalizedText(item.title),
            subtitle: LocalizedText(
              phaseLabel(
                SessionPhase.values.byName(item.data['phase'] as String),
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => page(context, BoothSession(item.id)),
          ),
      ],
      children: [
        Scene(
          height: 170,
          artwork: SceneArtwork.photobooth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LocalizedText(
                'Two frames of mind',
                style: Theme.of(context).textTheme.headlineLarge!
                    .copyWith(color: paper),
              ),
              const LocalizedText(
                'Shoot together or exchange frames across devices.',
                style: TextStyle(color: paper),
              ),
            ],
          ),
        ),
        const Section('Set up the booth', localize: true),
        DropdownButtonFormField(
          key: ValueKey(mode),
          initialValue: mode,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: context.miyoriLabel('Shooting mode'),
          ),
          items: boothModes.keys
              .map(
                (value) =>
                    DropdownMenuItem(value: value, child: LocalizedText(value)),
              )
              .toList(),
          onChanged: (value) => setState(() => mode = value ?? mode),
        ),
        if (mode == 'Custom Pose')
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextField(
              controller: custom,
              decoration: InputDecoration(
                labelText: context.miyoriLabel('Pose instruction'),
              ),
              maxLength: 150,
            ),
          ),
        if (mode == 'Same Moment')
          OutlinedButton.icon(
            icon: const Icon(Icons.schedule),
            label: Text(
              moment == null
                  ? strings.label('Agree on a shoot time')
                  : strings.shootAt(
                      TimeOfDay.fromDateTime(moment!).format(context),
                      displayDate(context, dayKey(moment!)),
                    ),
            ),
            onPressed: () async {
              final day = await selectDate(
                context,
                future: true,
                initial: moment,
              );
              if (day == null || !context.mounted) return;
              final time = await showTimePicker(
                context: context,
                builder: pickerRoom,
                initialTime: TimeOfDay.fromDateTime(moment ?? now),
              );
              if (time != null && mounted) {
                setState(
                  () => moment = DateTime(
                    day.year,
                    day.month,
                    day.day,
                    time.hour,
                    time.minute,
                  ),
                );
              }
            },
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final n in [2, 4, 6, 8])
              ChoiceChip(
                label: Text(strings.frameCount(n)),
                selected: n == frameCount,
                onSelected: (_) => setState(() => frameCount = n),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            if (booth?.available == true)
              FilledButton.icon(
                icon: const Icon(Icons.group_add_outlined),
                label: const LocalizedText('Invite partner to Photobooth'),
                onPressed: _inviting
                    ? null
                    : () async {
                        final scope = booth!.generation;
                        final template = await pickCloudBoothTemplate(context);
                        if (template == null ||
                            !context.mounted ||
                            booth.generation != scope ||
                            _inviting) {
                          return;
                        }
                        final frames = frameCount;
                        final shootingMode = mode;
                        final instruction = shootingMode == 'Custom Pose'
                            ? custom.text.trim()
                            : '';
                        final shootTime = shootingMode == 'Same Moment'
                            ? moment
                            : null;
                        final settings = (
                          scope,
                          frames,
                          template,
                          shootingMode,
                          instruction,
                          shootTime,
                        );
                        if (_inviteSettings != settings) {
                          _inviteSettings = settings;
                          _inviteOperation = uuid.v4();
                        }
                        setState(() => _inviting = true);
                        await protect(context, () async {
                          if (shootingMode == 'Custom Pose' &&
                              instruction.isEmpty) {
                            throw const FormatException(
                              'Add a custom pose instruction.',
                            );
                          }
                          final id = await booth.invite(
                            operation: _inviteOperation!,
                            frames: frames,
                            template: template,
                            mode: shootingMode,
                            pose: instruction,
                            moment: shootTime,
                          );
                          _inviteSettings = null;
                          if (context.mounted) {
                            await page(context, CloudBoothPage(booth, id));
                          }
                        });
                        if (mounted) setState(() => _inviting = false);
                      },
              ),
            if (booth?.available == true)
              OutlinedButton.icon(
                icon: const Icon(Icons.cloud_outlined),
                label: const LocalizedText('Shared Photobooth sessions'),
                onPressed: () => page(context, const CloudBoothList()),
              ),
            if (booth?.available != true)
              FilledButton.icon(
                icon: const Icon(Icons.group_outlined),
                label: const LocalizedText('Exchange a shoot package'),
                onPressed: () => create(remote: true),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.camera_alt_outlined),
              label: const LocalizedText('Shoot on this device'),
              onPressed: () => create(remote: false),
            ),
          ],
        ),
        // Paired through the cloud, shoots sync on their own; the file route
        // stays one tap away for times without the cloud.
        if (booth?.available == true)
          OfflineRoute(
            children: [
              TextButton.icon(
                icon: const Icon(Icons.group_outlined),
                label: const LocalizedText('Exchange a shoot package'),
                onPressed: () => create(remote: true),
              ),
              TextButton.icon(
                onPressed: () => importBackup(context),
                icon: const Icon(Icons.file_open_outlined),
                label: const LocalizedText('Open a shoot package'),
              ),
            ],
          )
        else ...[
          const LocalizedText(
            'Shoot your frames, then send the package to your partner.',
          ),
          TextButton.icon(
            onPressed: () => importBackup(context),
            icon: const Icon(Icons.file_open_outlined),
            label: const LocalizedText('Open a shoot package'),
          ),
        ],
      ],
    );
  }
}

int fingerprintDay(DateTime date) =>
    civil(date).difference(DateTime.utc(2020)).inDays;

String phaseLabel(SessionPhase phase) => switch (phase) {
  SessionPhase.created => 'Created',
  SessionPhase.waiting => 'Waiting for partner',
  SessionPhase.joined => 'Partner joined',
  SessionPhase.firstCapturing => 'First partner shooting',
  SessionPhase.firstSubmitted => 'First frames ready',
  SessionPhase.secondCapturing => 'Second partner shooting',
  SessionPhase.bothCompleted => 'All frames ready',
  SessionPhase.processing => 'Editing the print',
  SessionPhase.completed => 'Print ready',
  SessionPhase.expired => 'Expired',
  SessionPhase.cancelled => 'Cancelled',
};

class BoothSession extends StatefulWidget {
  const BoothSession(this.id, {super.key});
  final String id;
  @override
  State<BoothSession> createState() => _BoothSessionState();
}

class _BoothSessionState extends State<BoothSession> {
  bool working = false;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(widget.id);
    if (item == null || item.deleted) {
      return const Frame(
        title: 'Photobooth session',
        localizeTitle: true,
        children: [],
      );
    }
    final local = item.kind == 'booth_local';
    final host = item.owner == world.me;
    final phase = SessionPhase.values.byName(item.data['phase'] as String);
    final first = List<String>.from(item.data['first'] as List? ?? []);
    final second = List<String>.from(item.data['second'] as List? ?? []);
    final total = item.data['frames'] as int;
    final limit = local ? total : total ~/ 2;
    final shooting =
        local && phase == SessionPhase.firstCapturing ||
        phase == SessionPhase.firstCapturing && host ||
        phase == SessionPhase.secondCapturing && !host;
    final isSecond = phase == SessionPhase.secondCapturing;
    final frames = isSecond ? second : first;
    final timeout =
        DateTime.parse(item.data['expires'] as String)
            .isBefore(DateTime.now()) &&
        !phase.terminal &&
        !local;
    final awaiting = working;
    final poses = boothModes[item.title] ?? boothModes['Free Style']!;
    final result = item.data['result'];
    final linked = result is String
        ? [...world.list('memory'), ...world.list('memory', trash: true)]
              .where(
                (memory) =>
                    memory.data['booth'] == item.id ||
                    (memory.data['category'] == 'Photobooth' &&
                        memory.media.contains(result)),
              )
              .firstOrNull
        : null;

    Future<void> step(SessionPhase next) async {
      if (!local && !phase.allows(next, isHost: host)) return;
      await protect(context, () async {
        await world.update(item, {'phase': next.name});
      });
    }

    Future<void> take(int index, {bool gallery = false}) async {
      if (working) return;
      setState(() => working = true);
      await protect(context, () async {
        final reference = isSecond && index < first.length
            ? first[index]
            : null;
        if (reference != null) await world.getMedia(item, reference);
        if (!context.mounted) return;
        final photo = gallery
            ? await pickMedia(context, compress: true)
            : await page<String>(
                context,
                CameraFrame(
                  instruction: item.title == 'Custom Pose'
                      ? (item.data['instruction'] as String? ?? poses.first)
                      : poses[index % poses.length],
                  reference: reference == null
                      ? null
                      : world.vault.file(reference),
                  mirror: item.title == 'Mirror Pose',
                  // The first partner's frames sit left of the second's.
                  partnerSide: local
                      ? null
                      : isSecond
                      ? PartnerSide.left
                      : PartnerSide.right,
                ),
              );
        if (photo == null) return;
        final latest = world.entry(widget.id);
        if (latest == null || latest.data['phase'] != phase.name) return;
        final nextFrames = [...frames];
        if (index < nextFrames.length) {
          nextFrames[index] = photo;
        } else {
          nextFrames.add(photo);
        }
        if (context.mounted) photoMoment(context, world.vault.file(photo));
        await world.update(latest, {
          isSecond ? 'second' : 'first': nextFrames,
          'media': isSecond
              ? [...first, ...nextFrames]
              : [...nextFrames, ...second],
        });
      });
      if (mounted) setState(() => working = false);
    }

    final next = switch (phase) {
      SessionPhase.created when host => SessionPhase.waiting,
      SessionPhase.waiting when !host => SessionPhase.joined,
      SessionPhase.joined when host => SessionPhase.firstCapturing,
      SessionPhase.firstCapturing when shooting && frames.length == limit =>
        local ? SessionPhase.bothCompleted : SessionPhase.firstSubmitted,
      SessionPhase.firstSubmitted when !host => SessionPhase.secondCapturing,
      SessionPhase.secondCapturing when shooting && frames.length == limit =>
        SessionPhase.bothCompleted,
      SessionPhase.bothCompleted => SessionPhase.processing,
      _ => null,
    };
    return Frame(
      title: item.title,
      localizeTitle: true,
      children: [
        Section(
          timeout ? 'Expired' : phaseLabel(phase),
          subtitle: local ? 'On this device' : 'Shared by package',
          localize: true,
        ),
        if (DateTime.tryParse(item.data['moment'] as String? ?? '')
            case final DateTime planned)
          Text(
            '${context.miyoriLabel('Agreed time in your timezone')}: ${displayDate(context, dayKey(planned.toLocal()))} · ${TimeOfDay.fromDateTime(planned.toLocal()).format(context)}',
          ),
        if (!timeout && shooting) ...[
          for (var i = 0; i < frames.length; i++)
            Panel(
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 62,
                    child: Develop(
                      key: ValueKey(frames[i]),
                      child: MediaTile(item, frames[i]),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(MiyoriStrings.of(context).printFrame(i + 1)),
                  ),
                  IconButton(
                    tooltip: MiyoriStrings.of(context).retakeFrame(i + 1),
                    onPressed: working ? null : () => take(i),
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: MiyoriStrings.of(context).replaceFrame(i + 1),
                    onPressed: working ? null : () => take(i, gallery: true),
                    icon: const Icon(Icons.photo_library_outlined),
                  ),
                ],
              ),
            ),
          if (frames.length < limit) ...[
            if (isSecond && frames.length < first.length)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: AspectRatio(
                  aspectRatio: 1.5,
                  child: MediaTile(
                    item,
                    first[frames.length],
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: working ? null : () => take(frames.length),
              icon: const Icon(Icons.camera_alt_outlined),
              label: Text(
                MiyoriStrings.of(context)
                    .captureFrame(frames.length + 1, limit),
              ),
            ),
            OutlinedButton.icon(
              onPressed: working
                  ? null
                  : () => take(frames.length, gallery: true),
              icon: const Icon(Icons.photo_library_outlined),
              label: const LocalizedText('Use an existing photo'),
            ),
          ],
          if (frames.isNotEmpty)
            TextButton(
              onPressed: working
                  ? null
                  : () => protect(context, () async {
                      await world.update(item, {
                        isSecond ? 'second' : 'first': <String>[],
                        'media': isSecond ? first : second,
                      });
                    }),
              child: const LocalizedText('Retake this set'),
            ),
        ],
        if (!timeout && next != null)
          FilledButton.tonal(
            onPressed: awaiting ? null : () => step(next),
            child: LocalizedText(switch (next) {
              SessionPhase.joined => 'Join this session',
              SessionPhase.firstCapturing => 'Start shooting',
              SessionPhase.firstSubmitted => 'Submit first set',
              SessionPhase.secondCapturing => 'Shoot matching frames',
              SessionPhase.bothCompleted => 'Confirm frames',
              SessionPhase.processing => 'Open print editor',
              _ => phaseLabel(next),
            }),
          ),
        if (phase == SessionPhase.processing && !timeout)
          FilledButton.icon(
            icon: const Icon(Icons.tune),
            label: const LocalizedText('Edit and export the print'),
            onPressed: awaiting ? null : () => page(context, PrintEditor(item)),
          ),
        if (phase == SessionPhase.completed &&
            item.data['result'] is String) ...[
          AspectRatio(
            aspectRatio: .8,
            child: Develop(
              child: MediaTile(
                item,
                item.data['result'] as String,
                fit: BoxFit.contain,
                full: true,
              ),
            ),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.photo_album_outlined),
            label: LocalizedText(
              linked == null ? 'Keep in Memories' : 'Open saved memory',
            ),
            onPressed: () => page(
              context,
              linked != null
                  ? MemoryDetail(linked.id, trash: linked.deleted)
                  : memoryEditor(
                      id: world.singleton('booth-memory', item.id),
                      personal: item.isPrivate,
                      initial: {
                        'title': context.miyoriLabel(item.title),
                        'category': 'Photobooth',
                        'media': [item.data['result']],
                        'booth': item.id,
                      },
                    ),
            ),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.tune),
            label: const LocalizedText('Reopen print studio'),
            onPressed: () => page(context, PrintEditor(item)),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share print'),
            onPressed: () => protect(context, () async {
              final name = item.data['result'] as String;
              await world.getMedia(item, name);
              if (context.mounted) {
                await shareFile(context, world.vault.file(name).path);
              }
            }),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.download_outlined),
            label: const LocalizedText('Save to gallery'),
            onPressed: () => protect(context, () async {
              final name = item.data['result'] as String;
              await world.getMedia(item, name);
              if (context.mounted) {
                await savePrintToGallery(context, world.vault.file(name).path);
              }
            }),
          ),
        ],
        if (timeout)
          TextButton(
            onPressed: awaiting ? null : () => step(SessionPhase.expired),
            child: const LocalizedText('Mark expired'),
          ),
        if (host && !phase.terminal && !timeout)
          TextButton(
            onPressed: awaiting
                ? null
                : () async {
                    if (await confirm(
                      context,
                      'Cancel this session?',
                      'The submitted frames remain in the session history.',
                      'Cancel session',
                    )) {
                      await step(SessionPhase.cancelled);
                    }
                  },
            child: const LocalizedText('Cancel session'),
          ),
        if (!local &&
            [
              SessionPhase.firstSubmitted,
              SessionPhase.bothCompleted,
              SessionPhase.processing,
              SessionPhase.completed,
            ].contains(phase))
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            onPressed: () => page(context, TransferView(selection: [item])),
            label: const LocalizedText('Share this shoot package'),
          ),
      ],
    );
  }
}

const _boothChannel = MethodChannel('miyori/booth');

/// Countdown choices in seconds; 0 turns the timer off. 3 is the default.
const boothTimers = [3, 5, 10, 0];

String boothTimerLabel(int seconds) => switch (seconds) {
  0 => 'Timer off',
  5 => '5-second timer',
  10 => '10-second timer',
  _ => '3-second timer',
};

/// Why the viewfinder has no live preview.
enum CameraIssue { denied, blocked, restricted, unavailable, failed }

/// Classifies a camera start-up failure. [rationale] is Android's
/// "should show permission rationale" answer after a denial: `false` means
/// the system will not ask again, so only Settings can grant access.
CameraIssue cameraIssueFor(Object error, {bool? rationale}) {
  if (error is CameraException) {
    switch (error.code) {
      case 'CameraAccessDenied':
        return rationale == false ? CameraIssue.blocked : CameraIssue.denied;
      case 'CameraAccessDeniedWithoutPrompt':
        return CameraIssue.blocked;
      case 'CameraAccessRestricted':
        return CameraIssue.restricted;
      case 'cameraNotFound' || 'CameraNotFound' || 'noCamerasAvailable':
        return CameraIssue.unavailable;
    }
  }
  if (error is MissingPluginException) return CameraIssue.unavailable;
  return CameraIssue.failed;
}

String cameraIssueMessage(CameraIssue issue) => switch (issue) {
  CameraIssue.denied => 'Miyori needs the camera to take your booth photos. Allow camera access to continue, or use a photo instead.',
  CameraIssue.blocked => 'Camera access is turned off for Miyori. Turn it on in Settings, or use a photo instead.',
  CameraIssue.restricted =>
    'Camera access is restricted on this device. You can use a photo instead.',
  CameraIssue.unavailable =>
    'No camera is available on this device. You can use a photo instead.',
  CameraIssue.failed =>
    'The camera could not start. Try again, or use a photo instead.',
};

/// Opens this app's system settings page (Android app details, iOS
/// Settings). Returns false when the platform cannot open it.
Future<bool> openAppSettings() async {
  if (onPc) return launchUrl(Uri.parse('ms-settings:privacy-webcam'));
  try {
    return await _boothChannel.invokeMethod<bool>('openSettings') == true;
  } on MissingPluginException {
    try {
      return await launchUrl(Uri.parse('app-settings:'));
    } catch (_) {
      return false;
    }
  } on PlatformException {
    return false;
  }
}

Future<bool?> _cameraRationale() async {
  try {
    return await _boothChannel.invokeMethod<bool>('cameraRationale');
  } catch (_) {
    return null;
  }
}

/// Saves a finished print to the photo gallery (Android: Pictures/Miyori).
/// Where that is unavailable (iOS, Android 9 and older) it opens the share
/// sheet, which offers "Save image" instead. A PC keeps it in Pictures.
Future<void> savePrintToGallery(BuildContext context, String path) async {
  if (onPc) {
    await saveToPictures(path);
    if (context.mounted) {
      note(context, 'Saved to your gallery in Pictures/Miyori.');
    }
    return;
  }
  bool saved;
  try {
    saved =
        await _boothChannel.invokeMethod<bool>('saveToGallery', {
          'path': path,
        }) ==
        true;
  } on MissingPluginException {
    saved = false;
  }
  if (!context.mounted) return;
  if (saved) {
    note(context, 'Saved to your gallery in Pictures/Miyori.');
  } else {
    await shareFile(context, path);
  }
}

/// Where the partner's half of the print sits, for the framing hint.
enum PartnerSide { left, right }

/// Overlay variations for the pose guide.
enum GuidePose { portrait, heart, hands }

GuidePose guidePoseFor(String instruction) {
  final text = instruction.toLowerCase();
  if (text.contains('heart')) return GuidePose.heart;
  if (text.contains('hand') || text.contains('pinky')) return GuidePose.hands;
  return GuidePose.portrait;
}

class CameraFrame extends StatefulWidget {
  const CameraFrame({
    super.key,
    required this.instruction,
    this.reference,
    this.mirror = false,
    this.returnTemporary = false,
    this.partnerSide,
  });
  final String instruction;
  final File? reference;
  final bool mirror;
  final bool returnTemporary;

  /// Where the partner appears in the print; null when both shoot together.
  final PartnerSide? partnerSide;
  @override
  State<CameraFrame> createState() => _CameraFrameState();
}

/// Shades what a print leaves out while the chibis are being placed.
class _PrintEdges extends StatelessWidget {
  const _PrintEdges(this.aspect);
  final double aspect;
  @override
  Widget build(BuildContext context) {
    final cut = (1 - CameraChibiPlacement.printed(aspect)) / 2;
    return IgnorePointer(
      child: Column(
        children: [
          for (final top in [true, false]) ...[
            if (!top)
              Spacer(flex: ((1 - 2 * cut) * 1000).round().clamp(1, 1000)),
            if (cut > 0)
              Expanded(
                flex: (cut * 1000).round().clamp(1, 1000),
                child: const ColoredBox(
                  color: Color(0x52161122),
                  child: SizedBox.expand(),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _CameraFrameState extends State<CameraFrame> with WidgetsBindingObserver {
  CameraController? camera;
  List<CameraDescription> cameras = [];
  int current = 0, timer = 3, remaining = 0;
  bool ghost = true, grid = true, flash = false, busy = false;
  bool mirrorPreview = false;

  /// The two chibis standing in the shot, or null when they are off.
  CameraChibiPlacement? chibis;
  String? error;
  CameraIssue? issue;
  int initialization = 0;
  Future<void>? suspendedCamera;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(initialize());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    initialization++;
    camera?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final previous = camera;
    // On a PC another window in front does not take the camera away.
    if (onPc && state == AppLifecycleState.inactive) return;
    if ((state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused) &&
        previous != null) {
      initialization++;
      camera = null;
      suspendedCamera = previous.dispose();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed &&
        (suspendedCamera != null || issue == CameraIssue.blocked)) {
      // Back from Settings: try again in case access was granted there.
      unawaited(initialize());
    }
  }

  Future<void> initialize({bool advance = false}) async {
    final attempt = ++initialization;
    try {
      final previous = camera;
      final suspended = suspendedCamera;
      suspendedCamera = null;
      camera = null;
      await suspended;
      await previous?.dispose();
      if (cameras.isEmpty) {
        cameras = await availableCameras();
        final front = cameras.indexWhere(
          (choice) => choice.lensDirection == CameraLensDirection.front,
        );
        current = max(0, front);
      } else if (advance) {
        current = (current + 1) % cameras.length;
      }
      if (cameras.isEmpty) {
        if (mounted && attempt == initialization) {
          setState(() => issue = CameraIssue.unavailable);
        }
        return;
      }
      if (!mounted || attempt != initialization) return;
      final candidate = CameraController(
        cameras[current],
        ResolutionPreset.high,
        enableAudio: false,
      );
      setState(() {
        error = null;
        issue = null;
        flash = false;
      });
      try {
        await candidate.initialize();
        if (!mounted || attempt != initialization) {
          await candidate.dispose();
          return;
        }
        setState(() => camera = candidate);
      } catch (_) {
        await candidate.dispose();
        rethrow;
      }
    } catch (failure) {
      final rationale =
          failure is CameraException && failure.code == 'CameraAccessDenied'
          ? await _cameraRationale()
          : null;
      if (mounted && attempt == initialization) {
        setState(() => issue = cameraIssueFor(failure, rationale: rationale));
      }
    }
  }

  Future<void> usePhoto() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      String? chosen;
      if (widget.returnTemporary) {
        chosen = (await photoPicker().pickImage(
          source: ImageSource.gallery,
          requestFullMetadata: false,
        ))?.path;
      } else {
        chosen = await pickMedia(context, compress: true);
      }
      if (chosen != null && mounted) Navigator.pop(context, chosen);
    } catch (_) {
      if (mounted) note(context, 'Could not open that photo. Try another one.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _issuePanel(CameraIssue issue) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: CandyCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              issue == CameraIssue.unavailable
                  ? Icons.no_photography_outlined
                  : Icons.videocam_off_outlined,
              size: 40,
            ),
            const SizedBox(height: 10),
            LocalizedText(
              cameraIssueMessage(issue),
              key: const ValueKey('camera-issue'),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (issue == CameraIssue.blocked)
                  FilledButton.icon(
                    icon: const Icon(Icons.settings_outlined),
                    label: const LocalizedText('Open settings'),
                    onPressed: () async {
                      if (!await openAppSettings() && mounted) {
                        note(
                          context,
                          'Open your device settings and allow camera access for Miyori.',
                        );
                      }
                    },
                  ),
                if (issue == CameraIssue.denied || issue == CameraIssue.failed)
                  FilledButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: const LocalizedText('Try again'),
                    onPressed: busy ? null : () => initialize(),
                  ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const LocalizedText('Use a photo instead'),
                  onPressed: busy ? null : usePhoto,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  /// Width to height of the photo as it is held now.
  double get _photoAspect {
    final wide = camera?.value.aspectRatio ?? 16 / 9;
    return MediaQuery.orientationOf(context) == Orientation.portrait
        ? 1 / wide
        : wide;
  }

  Future<void> shoot() async {
    final world = WorldScope.of(context);
    final controller = camera;
    if (busy || controller == null) return;
    setState(() => busy = true);
    try {
      for (var value = timer; value > 0; value--) {
        if (!mounted || camera != controller) return;
        setState(() => remaining = value);
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!mounted || camera != controller) return;
      setState(() => remaining = 0);
      cameraFlash(context);
      var capture = await controller.takePicture();
      if (onPc) {
        // Windows' camera writes into Pictures; the raw shot is not a photo
        // the person asked to keep there.
        final raw = File(capture.path);
        final own = await raw.copy(
          p.join((await getTemporaryDirectory()).path, '${uuid.v4()}.jpg'),
        );
        await raw.delete();
        capture = XFile(own.path);
      }
      final standing = chibis;
      if (standing != null) {
        // The couple joins the photo where they stood in the viewfinder.
        final stamped = await stampChibis(File(capture.path), world, standing);
        await File(capture.path)
            .delete()
            .catchError((Object _) => File(capture.path));
        capture = XFile(stamped.path);
      }
      if (widget.returnTemporary) {
        if (mounted) {
          Navigator.pop(context, capture.path);
        } else {
          await File(capture.path)
              .delete()
              .catchError((Object _) => File(capture.path));
        }
        return;
      }
      final image = await world.vault.importFile(capture.path, compress: true);
      if (onPc) {
        unawaited(File(capture.path).delete().then((_) {}, onError: (_) {}));
      }
      if (mounted) Navigator.pop(context, image);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not take the photo. Try again.');
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          remaining = 0;
        });
      }
    }
  }

  // The viewfinder is dark in either theme, so everything on it, the status
  // bar included, takes the dark theme's inks.
  @override
  Widget build(BuildContext context) => Theme(
    data: miyoriTheme(
      Brightness.dark,
      palette: MiyoriPalette.parse(
        context
            .dependOnInheritedWidgetOfExactType<WorldScope>()
            ?.notifier
            ?.preferences['palette'],
      ),
    ),
    child: Builder(builder: _viewfinder),
  );

  Widget _viewfinder(BuildContext context) {
    final controller = camera;
    final front =
        controller?.description.lensDirection == CameraLensDirection.front;
    final problem = issue;
    return Scaffold(
      backgroundColor: const Color(0xff161122),
      appBar: AppBar(
        title: const LocalizedText('Viewfinder'),
        actions: [
          IconButton(
            tooltip: context.miyoriLabel(
              chibis == null ? 'Add our chibis' : 'Remove our chibis',
            ),
            isSelected: chibis != null,
            icon: const Icon(Icons.emoji_people_outlined),
            selectedIcon: const Icon(Icons.emoji_people),
            onPressed: busy
                ? null
                : () => setState(
                    () => chibis = chibis != null
                        ? null
                        : widget.returnTemporary || controller == null
                        ? const CameraChibiPlacement()
                        // Inside the part of the photo the print shows.
                        : CameraChibiPlacement.forPrint(_photoAspect),
                  ),
          ),
          IconButton(
            tooltip: context.miyoriLabel('Switch camera'),
            onPressed: cameras.length < 2 || busy
                ? null
                : () => initialize(advance: true),
            icon: const Icon(Icons.cameraswitch_outlined),
          ),
          if (controller != null &&
              controller.description.lensDirection == CameraLensDirection.back)
            IconButton(
              tooltip: context.miyoriLabel(
                flash ? 'Turn flash off' : 'Turn flash on',
              ),
              icon: Icon(flash ? Icons.flash_on : Icons.flash_off),
              onPressed: busy
                  ? null
                  : () async {
                      try {
                        await controller.setFlashMode(
                          flash ? FlashMode.off : FlashMode.always,
                        );
                        if (mounted) setState(() => flash = !flash);
                      } catch (_) {
                        if (context.mounted) {
                          note(context, 'Flash is unavailable on this camera.');
                        }
                      }
                    },
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                fit: StackFit.expand,
                children: [
                  if (controller != null && controller.value.isInitialized)
                    Center(
                      child: Transform.flip(
                        flipX: mirrorPreview && front,
                        // The chibis sit inside the preview, so where they
                        // stand matches the photo.
                        child: CameraPreview(
                          controller,
                          child: chibis == null
                              ? null
                              : Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (!widget.returnTemporary)
                                      _PrintEdges(_photoAspect),
                                    CameraChibis(
                                      placement: chibis!,
                                      onChanged: (p) =>
                                          setState(() => chibis = p),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    )
                  else if (error == null && issue == null)
                    const Skeleton(radius: 0),
                  if (ghost &&
                      widget.reference != null &&
                      widget.reference!.existsSync())
                    Opacity(
                      opacity: .30,
                      child: Transform.flip(
                        flipX: widget.mirror,
                        child: Image.file(
                          widget.reference!,
                          fit: BoxFit.contain,
                          cacheWidth: 720,
                        ),
                      ),
                    ),
                  if (grid && controller != null)
                    IgnorePointer(
                      child: CustomPaint(
                        painter: GuidePainter(
                          partner: widget.partnerSide,
                          pose: guidePoseFor(widget.instruction),
                          mirrored: mirrorPreview && front,
                        ),
                      ),
                    ),
                  if (grid && controller != null && widget.partnerSide != null)
                    Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Sticker(
                          angle: 0,
                          context.miyoriLabel(
                            widget.partnerSide == PartnerSide.right
                                ? 'Leave space on your right for your partner'
                                : 'Leave space on your left for your partner',
                          ),
                        ),
                      ),
                    ),
                  if (remaining > 0)
                    Center(
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey(remaining),
                        tween: Tween(begin: .3, end: 1),
                        duration: KeoBong.still(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 420),
                        curve: Curves.easeOutBack,
                        builder: (context, scale, child) =>
                            Transform.scale(scale: scale, child: child),
                        child: PopNumber('$remaining', size: 110),
                      ),
                    ),
                  if (problem != null && controller == null)
                    _issuePanel(problem)
                  else if (error != null)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          context.miyoriLabel(error!),
                          style: const TextStyle(color: Colors.white),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                context.miyoriLabel(widget.instruction),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                PopupMenuButton<int>(
                  key: const ValueKey('booth-timer'),
                  tooltip: context.miyoriLabel('Countdown'),
                  enabled: !busy,
                  initialValue: timer,
                  onSelected: (value) => setState(() => timer = value),
                  itemBuilder: (context) => [
                    for (final seconds in boothTimers)
                      CheckedPopupMenuItem(
                        value: seconds,
                        checked: seconds == timer,
                        child: LocalizedText(boothTimerLabel(seconds)),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          timer == 0 ? Icons.timer_off_outlined : Icons.timer,
                          color: Colors.white,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        LocalizedText(
                          boothTimerLabel(timer),
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
                if (front)
                  TextButton(
                    onPressed: () =>
                        setState(() => mirrorPreview = !mirrorPreview),
                    child: LocalizedText(
                      mirrorPreview
                          ? 'Mirror preview on'
                          : 'Mirror preview off',
                    ),
                  ),
                TextButton(
                  onPressed: () => setState(() => grid = !grid),
                  child: LocalizedText(grid ? 'Guides on' : 'Guides off'),
                ),
                if (widget.reference != null)
                  TextButton(
                    onPressed: () => setState(() => ghost = !ghost),
                    child: LocalizedText(ghost ? 'Overlay on' : 'Overlay off'),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: FilledButton.icon(
                onPressed: busy || controller == null ? null : shoot,
                icon: const Icon(Icons.camera),
                label: const LocalizedText('Take photo'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Static framing overlay (no pose detection). With a [partner] side the
/// silhouette moves away from it so the two halves meet in the print; the
/// [pose] adds a half heart or a hand mark on the partner's edge.
class GuidePainter extends CustomPainter {
  const GuidePainter({
    this.partner,
    this.pose = GuidePose.portrait,
    this.mirrored = false,
  });
  final PartnerSide? partner;
  final GuidePose pose;
  final bool mirrored;

  static Path heart(Offset c, double s) => Path()
    ..moveTo(c.dx, c.dy + s * .45)
    ..cubicTo(
      c.dx - s * 1.1,
      c.dy - s * .2,
      c.dx - s * .45,
      c.dy - s * 1.0,
      c.dx,
      c.dy - s * .35,
    )
    ..cubicTo(
      c.dx + s * .45,
      c.dy - s * 1.0,
      c.dx + s * 1.1,
      c.dy - s * .2,
      c.dx,
      c.dy + s * .45,
    );

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .64)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    if (mirrored) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final shift = switch (partner) {
      PartnerSide.right => -size.width * .12,
      PartnerSide.left => size.width * .12,
      null => 0.0,
    };
    // The partner's edge of the frame, where shared gestures meet.
    final edge = switch (partner) {
      PartnerSide.right => size.width,
      PartnerSide.left => 0.0,
      null => size.width / 2,
    };
    if (pose == GuidePose.heart) {
      canvas.drawPath(
        heart(Offset(edge, size.height * .62), size.width * .16),
        paint..strokeWidth = 2,
      );
      paint.strokeWidth = 1.2;
    } else if (pose == GuidePose.hands) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(
            partner == null ? edge : (edge + size.width / 2 + shift) / 2,
            size.height * .70,
          ),
          width: size.width * .14,
          height: size.height * .09,
        ),
        paint..strokeWidth = 2,
      );
      paint.strokeWidth = 1.2;
    }
    canvas.translate(shift, 0);
    final center = Offset(size.width / 2, size.height * .40);
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: size.width * .39,
        height: size.height * .35,
      ),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width * .19, size.height * .84)
        ..quadraticBezierTo(
          size.width * .24,
          size.height * .61,
          size.width * .44,
          size.height * .62,
        )
        ..lineTo(size.width * .56, size.height * .62)
        ..quadraticBezierTo(
          size.width * .76,
          size.height * .61,
          size.width * .81,
          size.height * .84,
        ),
      paint,
    );
    canvas.drawLine(
      center.translate(-size.width * .28, 0),
      center.translate(size.width * .28, 0),
      paint,
    );
    if (pose == GuidePose.portrait) {
      canvas.drawCircle(Offset(size.width * .23, size.height * .55), 16, paint);
      canvas.drawCircle(Offset(size.width * .77, size.height * .55), 16, paint);
    }
  }

  @override
  bool shouldRepaint(covariant GuidePainter oldDelegate) =>
      oldDelegate.partner != partner ||
      oldDelegate.pose != pose ||
      oldDelegate.mirrored != mirrored;
}

class Recreate extends StatefulWidget {
  const Recreate(this.memory, this.name, {super.key});
  final Entry memory;
  final String name;
  @override
  State<Recreate> createState() => _RecreateState();
}

class _RecreateState extends State<Recreate> {
  String? after;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final name = after;
    return Frame(
      title: 'Before and after',
      children: [
        const Section('Original', localize: true),
        AspectRatio(
          aspectRatio: 1.2,
          child: MediaTile(widget.memory, widget.name, fit: BoxFit.contain),
        ),
        if (name != null) ...[
          const Section('Recreated', localize: true),
          AspectRatio(
            aspectRatio: 1.2,
            child: Image.file(world.vault.file(name), fit: BoxFit.contain),
          ),
          FilledButton(
            onPressed: () => page(
              context,
              memoryEditor(
                initial: {
                  'title': context.miyoriLabel('Then and now'),
                  'category': 'Photobooth',
                  'media': [widget.name, name],
                },
              ),
            ),
            child: const LocalizedText('Save comparison'),
          ),
        ],
        OutlinedButton(
          onPressed: () => protect(context, () async {
            await world.getMedia(widget.memory, widget.name);
            if (!context.mounted) return;
            final photo = await page<String>(
              context,
              CameraFrame(
                instruction: 'Line up with the original',
                reference: world.vault.file(widget.name),
              ),
            );
            if (mounted && photo != null) setState(() => after = photo);
          }),
          child: const LocalizedText('Recreate with ghost overlay'),
        ),
      ],
    );
  }
}

import 'dart:async';
import 'dart:io';

import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../core/device.dart';
import '../core/domain.dart';
import '../core/model.dart';
import '../core/premium.dart';
import '../core/storage.dart';
import 'app_lock.dart';
import 'cloud_space.dart';
import 'design.dart';
import 'forms.dart';
import 'paywall.dart';
import 'platform_settings.dart';
import 'strings.dart';
import 'transfer.dart';
import 'world_views.dart';

class Welcome extends StatefulWidget {
  const Welcome({super.key});
  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> with WidgetsBindingObserver {
  static const _draftKey = 'draft/onboarding';
  final name = TextEditingController(), partner = TextEditingController();
  final form = GlobalKey<FormState>();
  DateTime date = DateTime.now();
  int step = 0, avatar = 0;
  String? photo;
  bool busy = false, _ready = false, _dirty = false;
  World? _world;
  String? _owner;
  Timer? _draftTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final world = WorldScope.of(context);
    if (_world == world && _owner == world.me) return;
    _world = world;
    _owner = world.me;
    unawaited(_restore(world, world.me));
  }

  Future<void> _restore(World world, String owner) async {
    _ready = false;
    try {
      final draft = await world.vault.setting(_draftKey, <String, dynamic>{});
      if (!mounted || _owner != owner || _world != world || world.exists) {
        return;
      }
      name.text = draft['name'] as String? ?? '';
      partner.text = draft['partner'] as String? ?? '';
      step = draft['step'] == 1 ? 1 : 0;
      date =
          DateTime.tryParse(draft['date'] as String? ?? '') ?? DateTime.now();
      avatar = (draft['avatar'] as int? ?? 0).clamp(0, 5);
      photo = (draft['media'] as List?)?.whereType<String>().firstOrNull;
    } catch (_) {
      if (mounted) note(context, 'The setup draft could not be recovered.');
    } finally {
      if (mounted && _owner == owner && _world == world) {
        setState(() => _ready = true);
      }
    }
  }

  void _changed({bool immediate = false}) {
    _dirty = true;
    _draftTimer?.cancel();
    if (immediate) {
      _flush();
    } else {
      _draftTimer = Timer(const Duration(milliseconds: 350), _flush);
    }
  }

  void _flush() {
    _draftTimer?.cancel();
    final world = _world;
    final owner = _owner;
    if (!_dirty || !_ready || world == null || owner == null || world.exists) {
      return;
    }
    _dirty = false;
    unawaited(
      world
          .writeDraft(_draftKey, owner, {
            'step': step,
            'name': name.text,
            'partner': partner.text,
            'date': dayKey(date),
            'avatar': avatar,
            'media': [?photo],
          })
          .catchError((Object _) {
            if (mounted) _dirty = true;
          }),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _flush();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flush();
    name.dispose();
    partner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final strings = MiyoriStrings.of(context);
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      body: SafeArea(
        child: Content(
          children: [
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Miyori',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: 18),
            Scene(
              height: step == 0 ? 270 : 165,
              artwork: SceneArtwork.sweetheart,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step == 0 ? strings.tagline : strings.setupTitle,
                    style: Theme.of(context).textTheme.displayMedium!
                        .copyWith(color: paper),
                  ),
                  if (step == 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        strings.privateSpace,
                        style: const TextStyle(color: apricot),
                      ),
                    ),
                ],
              ),
            ),
            if (step == 0) ...[
              Section(strings.letsBegin, subtitle: strings.welcomeSubtitle),
              FilledButton(
                onPressed: () {
                  setState(() => step = 1);
                  _changed(immediate: true);
                },
                child: Text(strings.createSpace),
              ),
              TextButton(
                onPressed: () => importBackup(context),
                child: Text(strings.restoreBackup),
              ),
              if (CloudScope.maybeOf(context) != null)
                TextButton(
                  onPressed: () => page(context, const CloudSpaceView()),
                  child: const LocalizedText('Our cloud space'),
                ),
              TextButton(
                onPressed: () =>
                    openLegal(context, privacyUrl, strings.privacy),
                child: Text(strings.privacy),
              ),
              const _LanguagePicker(),
            ] else ...[
              Section(strings.relationship),
              Form(
                key: form,
                child: Column(
                  children: [
                    TextFormField(
                      controller: name,
                      onChanged: (_) => _changed(),
                      decoration: InputDecoration(labelText: strings.yourName),
                      maxLength: 50,
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? strings.enterYourName
                          : null,
                    ),
                    TextFormField(
                      controller: partner,
                      onChanged: (_) => _changed(),
                      decoration: InputDecoration(
                        labelText: strings.partnerName,
                      ),
                      maxLength: 50,
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? strings.enterPartnerName
                          : null,
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  strings.togetherSince(
                    MaterialLocalizations.of(context).formatMediumDate(date),
                  ),
                ),
                onPressed: () async {
                  final choice = await selectDate(
                    context,
                    initial: date,
                    past: true,
                  );
                  if (choice != null && mounted) {
                    setState(() => date = choice);
                    _changed(immediate: true);
                  }
                },
              ),
              Section(strings.profilePhoto),
              if (photo != null)
                SizedBox.square(
                  dimension: 70,
                  child: Image.file(
                    world.vault.file(photo!),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(Icons.person_outline),
                  ),
                ),
              Wrap(
                spacing: 8,
                children: [
                  for (var i = 0; i < 6; i++)
                    ChoiceChip(
                      label: Text(strings.tone(i + 1)),
                      selected: avatar == i,
                      onSelected: (_) {
                        setState(() => avatar = i);
                        _changed(immediate: true);
                      },
                    ),
                ],
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.photo_outlined),
                label: Text(strings.chooseProfilePhoto),
                onPressed: () => protect(context, () async {
                  final chosen = await pickMedia(context);
                  if (mounted && chosen != null) {
                    setState(() => photo = chosen);
                    _changed(immediate: true);
                  }
                }),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (!form.currentState!.validate()) return;
                        setState(() => busy = true);
                        await protect(context, () async {
                          await world.localSpace(
                            name.text.trim(),
                            partner.text.trim(),
                            date,
                            avatar: avatar,
                            photo: photo,
                          );
                        });
                        if (mounted) setState(() => busy = false);
                      },
                child: Text(strings.finishSetup),
              ),
              TextButton(
                onPressed: () {
                  setState(() => step = 0);
                  _changed(immediate: true);
                },
                child: Text(strings.back),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LanguagePicker extends StatelessWidget {
  const _LanguagePicker();

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final strings = MiyoriStrings.of(context);
    const options = {'system': '', 'en': 'English', 'vi': 'Tiếng Việt'};
    final saved = world.preferences['language'];
    return DropdownButtonFormField<String>(
      initialValue: options.containsKey(saved) ? saved as String : 'system',
      decoration: InputDecoration(labelText: strings.languageLabel),
      items: [
        for (final option in options.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(
              option.key == 'system' ? strings.automatic : option.value,
            ),
          ),
      ],
      onChanged: (value) =>
          protect(context, () => world.setting('language', value ?? 'system')),
    );
  }
}

class SettingsView extends StatelessWidget {
  const SettingsView(this.device, {super.key});
  final DeviceServices device;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final profile = world.profile;
    final premium = PremiumScope.of(context);
    final lock = AppLockScope.maybeOf(context);
    final strings = MiyoriStrings.of(context);
    final lockFailure = lock?.failure;
    return Frame(
      title: strings.settings,
      children: [
        if (profile != null)
          Panel(
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 55,
                  child: profile.media.isEmpty
                      ? AvatarArt(
                          config: Json.from(
                            profile.data['avatar'] as Map? ?? {},
                          ),
                        )
                      : ClipOval(
                          child: MediaTile(profile, profile.media.first),
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    profile.title,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Edit profile',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => page(
                    context,
                    EntryEditor(
                      title: 'Edit profile',
                      kind: 'profile',
                      existing: profile,
                      media: true,
                      fields: [
                        const Field('title', 'Display name', required: true),
                        const Field('partner', 'Partner’s name'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ListTile(
          leading: const Icon(Icons.cloud_outlined),
          title: const LocalizedText('Our cloud space'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => page(context, const CloudSpaceView()),
        ),
        ListTile(
          leading: const Icon(Icons.folder_copy_outlined),
          title: const LocalizedText('Backup & transfer'),
          subtitle: const LocalizedText('Save or import encrypted files'),
          onTap: () => page(context, const TransferView()),
        ),
        ListTile(
          leading: const Icon(Icons.face_outlined),
          title: const LocalizedText('Couple avatars'),
          onTap: () => page(context, const Avatars()),
        ),
        ListTile(
          leading: const Icon(Icons.auto_awesome_outlined),
          title: const Text('Miyori Plus'),
          subtitle: LocalizedText(premium.active ? 'Active' : 'Lifetime'),
          onTap: () => page(context, const Paywall()),
        ),
        const Section('Your preferences', localize: true),
        DropdownButtonFormField(
          initialValue: world.preferences['theme'] as String? ?? 'Device',
          decoration: InputDecoration(
            labelText: context.miyoriLabel('Appearance'),
          ),
          items: ['Device', 'Light', 'Dark']
              .map((e) => DropdownMenuItem(value: e, child: LocalizedText(e)))
              .toList(),
          onChanged: (value) => world.setting('theme', value ?? 'Device'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.palette_outlined),
          title: const LocalizedText('Theme Studio'),
          subtitle: LocalizedText(
            MiyoriPalette.parse(world.preferences['palette']).label,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => page(context, const _ColorThemes()),
        ),
        const SizedBox(height: 12),
        const _LanguagePicker(),
        if (Platform.isAndroid || Platform.isIOS) ...[
          if (lock != null)
            SwitchListTile(
              secondary: const Icon(Icons.lock_outline),
              title: Text(strings.appLock),
              subtitle: Text(
                lockFailure == null
                    ? strings.lockSetting
                    : strings.lockFailure(lockFailure),
              ),
              value: lock.enabled,
              onChanged: lock.busy
                  ? null
                  : (enabled) => lock.setEnabled(
                      enabled,
                      reason: enabled
                          ? strings.enableLock
                          : strings.disableLock,
                    ),
            ),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: const LocalizedText('Reminders'),
            onTap: () => page(context, NotificationSettings(device)),
          ),
          ListTile(
            leading: const Icon(Icons.widgets_outlined),
            title: const LocalizedText('Home-screen widgets'),
            onTap: () => page(context, const WidgetSettings()),
          ),
        ],
        const Section('Your data', localize: true),
        ListTile(
          leading: const Icon(Icons.storage_outlined),
          title: const LocalizedText('Device storage'),
          onTap: () => page(context, const _DeviceStorage()),
        ),
        if (world.conflicts.isNotEmpty)
          for (final conflict in world.conflicts.values)
            ListTile(
              title: Text(
                conflict.title.isEmpty
                    ? 'Conflicting ${conflict.kind}'
                    : conflict.title,
              ),
              subtitle: const LocalizedText('Both devices changed this entry.'),
              trailing: PopupMenuButton<bool>(
                onSelected: (keep) => protect(
                  context,
                  () => world.resolve(conflict, useIncoming: keep),
                ),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: false,
                    child: LocalizedText('Keep this device’s version'),
                  ),
                  PopupMenuItem(
                    value: true,
                    child: LocalizedText('Use imported version'),
                  ),
                ],
              ),
            ),
        ListTile(
          leading: const Icon(Icons.cleaning_services_outlined),
          title: const LocalizedText('Clear unused attachments'),
          onTap: () => protect(context, () async {
            final records = await world.vault.readAll();
            final drafts = await world.vault.editorDrafts();
            final names = {
              for (final e in [...records, ...world.conflicts.values])
                ...e.media,
              for (final draft in drafts)
                ...List<String>.from(draft['media'] as List? ?? const []),
            };
            await world.vault.cleanMedia(names);
            if (context.mounted) note(context, 'Unused attachments cleared.');
          }),
        ),
        ListTile(
          leading: const Icon(Icons.delete_outline),
          title: const LocalizedText('Erase device data'),
          onTap: () => protect(context, () async {
            if (!await confirm(
              context,
              'Erase your data?',
              'This removes your space and saved entries on this device. Copies already exported remain wherever they were saved.',
              'Erase data',
            )) {
              return;
            }
            if (!context.mounted) return;
            final cloud = CloudScope.maybeOf(context);
            if (cloud?.signedIn == true) await cloud!.signOut();
            await world.eraseLocal();
            if (context.mounted) Navigator.pop(context);
          }),
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => openLegal(context, privacyUrl, 'Privacy policy'),
              child: const LocalizedText('Privacy'),
            ),
            TextButton(
              onPressed: () => openLegal(context, termsUrl, 'Terms of use'),
              child: const LocalizedText('Terms'),
            ),
          ],
        ),
      ],
    );
  }
}

class _ColorThemes extends StatelessWidget {
  const _ColorThemes();

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final brightness = Theme.of(context).brightness;
    final current = MiyoriPalette.parse(world.preferences['palette']);
    return Frame(
      title: context.miyoriLabel('Theme Studio'),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Panel(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LocalizedText(
                  current.label,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                const LocalizedText('Theme preview'),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: current == MiyoriPalette.rose
                      ? null
                      : () => protect(
                          context,
                          () =>
                              world.setting('palette', MiyoriPalette.rose.name),
                        ),
                  icon: const Icon(Icons.restart_alt),
                  label: const LocalizedText('Restore default theme'),
                ),
              ],
            ),
          ),
        ),
        for (final palette in MiyoriPalette.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              selected: palette == current,
              button: true,
              child: Panel(
                onTap: () => protect(
                  context,
                  () => world.setting('palette', palette.name),
                ),
                color: brightness == Brightness.dark
                    ? palette.night
                    : palette.surface,
                child: Row(
                  children: [
                    for (final color in [
                      palette.primary,
                      palette.accent,
                      palette.tint,
                    ])
                      Container(
                        width: 13,
                        height: 37,
                        margin: const EdgeInsets.only(right: 3),
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(7),
                        ),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: LocalizedText(
                        palette.label,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    ExcludeSemantics(
                      child: Icon(
                        palette == current
                            ? Icons.check_circle
                            : Icons.circle_outlined,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DeviceStorage extends StatelessWidget {
  const _DeviceStorage();

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final count = NumberFormat.decimalPattern(locale);
    final decimal = NumberFormat.decimalPatternDigits(
      locale: locale,
      decimalDigits: 1,
    );
    String size(int bytes) => bytes >= 1024 * 1024
        ? '${decimal.format(bytes / (1024 * 1024))} MiB'
        : bytes >= 1024
        ? '${decimal.format(bytes / 1024)} KiB'
        : '${count.format(bytes)} B';
    return Frame(
      localizeTitle: true,
      title: 'Device storage',
      children: [
        FutureBuilder<StorageUsage>(
          future: world.vault.storageUsage(),
          builder: (context, snapshot) {
            final usage = snapshot.data;
            if (snapshot.hasError) {
              return const LocalizedText('Could not measure storage.');
            }
            if (usage == null) return const LinearProgressIndicator();
            return Panel(
              child: Column(
                children: [
                  ListTile(
                    title: const LocalizedText('Original attachments'),
                    subtitle: Text(
                      locale == 'vi'
                          ? '${count.format(usage.attachments)} tệp'
                          : '${count.format(usage.attachments)} ${usage.attachments == 1 ? 'file' : 'files'}',
                    ),
                    trailing: Text(size(usage.attachmentBytes)),
                  ),
                  ListTile(
                    title: const LocalizedText('Previews'),
                    trailing: Text(size(usage.previewBytes)),
                  ),
                  ListTile(
                    title: const LocalizedText('Saved entries and settings'),
                    trailing: Text(size(usage.databaseBytes)),
                  ),
                  ListTile(
                    title: const LocalizedText('Total on this device'),
                    trailing: Text(
                      size(
                        usage.attachmentBytes +
                            usage.previewBytes +
                            usage.databaseBytes,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const LocalizedText(
          'Files exported to another folder or provider are stored separately.',
        ),
      ],
    );
  }
}

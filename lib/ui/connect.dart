import 'dart:io';

import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../core/backup_preferences.dart' show looseMedia;
import '../core/device.dart';
import '../core/diagnostics.dart';
import '../core/domain.dart';
import '../core/premium.dart';
import '../core/profile.dart';
import '../core/storage.dart';
import 'app_lock.dart';
import 'cloud_space.dart';
import 'design.dart';
import 'forms.dart';
import 'guest_migration.dart';
import 'haptics.dart';
import 'help.dart';
import 'paywall.dart';
import 'plans.dart' show pickCalendarZone;
import 'platform_settings.dart';
import 'strings.dart';
import 'transfer.dart';
import 'welcome_film.dart' show WelcomeReplay;
import 'world_views.dart';

export 'onboarding.dart' show Welcome;

Future<String?> _pickBirthday(BuildContext context, String current) async {
  final day = await selectDate(
    context,
    initial: DateTime.tryParse(current) ?? DateTime(2000),
    past: true,
  );
  return day == null ? null : dayKey(day);
}

/// Edits the couple's relationship title. An empty name restores the default.
Future<void> renameRelationship(BuildContext context) async {
  final world = WorldScope.of(context);
  final answer = await askText(
    context,
    'Relationship name',
    'Shown at the top of Home. Leave empty for the default.',
    initial: customSpaceTitle(world.space) ? world.spaceTitle : '',
  );
  if (answer == null || !context.mounted) return;
  await protect(context, () => world.renameSpace(answer));
}

/// Language dropdown (device, English, Vietnamese).
class LanguagePicker extends StatelessWidget {
  const LanguagePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final strings = MiyoriStrings.of(context);
    const options = {'system': '', 'en': 'English', 'vi': 'Tiếng Việt'};
    final saved = world.preferences['language'];
    return DropdownButtonFormField<String>(
      isExpanded: true,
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
    MiyoriFeedback.attach(world.preferences);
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
                  tooltip: context.miyoriLabel('Edit profile'),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => page(
                    context,
                    EntryEditor(
                      title: 'Edit profile',
                      kind: 'profile',
                      existing: profile,
                      media: true,
                      description: 'Your birthday and time zone are optional. Your partner can see them once your profile is shared.',
                      fields: const [
                        Field('title', 'Display name', required: true),
                        Field('partner', 'Partner’s name'),
                        Field(
                          'birthday',
                          'Birthday (optional)',
                          pick: _pickBirthday,
                          clearable: true,
                        ),
                        Field(
                          'timeZone',
                          'Your time zone (optional)',
                          pick: pickCalendarZone,
                          clearable: true,
                        ),
                      ],
                      normalize: normalizeProfile,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (world.space != null)
          ListTile(
            leading: const Icon(Icons.favorite_border),
            title: const LocalizedText('Relationship name'),
            subtitle: Text(
              customSpaceTitle(world.space)
                  ? world.spaceTitle
                  : context.miyoriLabel(defaultSpaceTitle),
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => renameRelationship(context),
          ),
        ListTile(
          leading: const Icon(Icons.cloud_outlined),
          title: const LocalizedText('Our cloud space'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => page(context, const CloudSpaceView()),
        ),
        if (CloudScope.maybeOf(context) case final cloud?
            when cloud.paired && cloud.plans != null) ...[
          GuestMigrationOffer(cloud),
          ListTile(
            leading: const Icon(Icons.cloud_upload_outlined),
            title: const LocalizedText('Move to our cloud space'),
            subtitle: const LocalizedText('Copy shared plans from this device'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => page(context, GuestMigrationPage(cloud)),
          ),
          ListTile(
            leading: const Icon(Icons.cloud_download_outlined),
            title: const LocalizedText('Restore from our space'),
            subtitle: const LocalizedText('What the cloud can bring back'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => page(context, CloudRestorePage(cloud)),
          ),
        ],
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
          subtitle: LocalizedText(
            premium.active ? 'Active' : 'For both of you',
          ),
          onTap: () => page(context, const Paywall()),
        ),
        const Section('Your preferences', localize: true),
        DropdownButtonFormField(
          isExpanded: true,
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
        const SizedBox(height: Content.blockSpacing),
        const LanguagePicker(),
        SwitchListTile(
          secondary: const Icon(Icons.vibration),
          title: const LocalizedText('Haptics'),
          subtitle: const LocalizedText('Gentle vibrations when you tap.'),
          value: world.preferences[hapticsSetting] != false,
          onChanged: (value) =>
              protect(context, () => world.setting(hapticsSetting, value)),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.volume_up_outlined),
          title: const LocalizedText('Sounds'),
          subtitle: const LocalizedText('The camera shutter and other sounds.'),
          value: world.preferences[soundsSetting] != false,
          onChanged: (value) =>
              protect(context, () => world.setting(soundsSetting, value)),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.auto_awesome_outlined),
          title: const LocalizedText('Effects'),
          subtitle: const LocalizedText(
            'Heart rain, confetti and breathing chibis. Soft keeps them small, Off keeps the app still.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'full', label: LocalizedText('Full')),
              ButtonSegment(value: 'light', label: LocalizedText('Soft')),
              ButtonSegment(value: 'off', label: LocalizedText('Off')),
            ],
            selected: {
              switch (world.preferences[effectsSetting]) {
                'light' => 'light',
                'off' => 'off',
                _ => 'full',
              },
            },
            onSelectionChanged: (value) => protect(
              context,
              () => world.setting(effectsSetting, value.first),
            ),
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.favorite_border_rounded),
          title: const LocalizedText("Show when we're both here"),
          subtitle: const LocalizedText(
            'When you both turn this on, your chibis hug on Home while you both have Miyori open.',
          ),
          value: world.preferences[togetherSetting] == true,
          onChanged: (value) =>
              protect(context, () => world.setting(togetherSetting, value)),
        ),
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
                    ? context.miyoriLabel('Two versions of one entry')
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
              ...looseMedia(world.preferences, const {}),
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
        const Section('Help', localize: true),
        ListTile(
          leading: const Icon(Icons.play_circle_outline_rounded),
          title: const LocalizedText('Watch the welcome again'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => page(context, const WelcomeReplay()),
        ),
        ListTile(
          leading: const Icon(Icons.help_outline),
          title: const LocalizedText('Help & About'),
          subtitle: const Text('Miyori $appVersion'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => page(context, const HelpAbout()),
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

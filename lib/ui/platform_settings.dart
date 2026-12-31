import 'package:material_ui/material_ui.dart';

import '../core/desk.dart';
import '../core/device.dart';
import '../core/coupons.dart';
import '../core/domain.dart';
import '../core/model.dart';
import '../core/notification_prefs.dart';
import '../core/reminders.dart';
import '../core/widget_presets.dart';
import '../core/widget_snapshot.dart';
import 'avatar_art.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'field_dialog.dart';
import 'strings.dart';
import 'forms.dart';
import 'quick_actions_help.dart';
import '../core/cloud_avatar.dart';
import 'notification_settings.dart' as cloud_notify;
import 'reminder_access.dart';

class WidgetSettings extends StatelessWidget {
  const WidgetSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final enabled = world.preferences['widget'] == true;
    final locked = world.preferences['appLock'] == true;
    final albums = world
        .list('album')
        .where((entry) => !entry.isPrivate)
        .toList();
    final selectedAlbum = world.preferences['widgetMemoryAlbum'];
    const widgetPoses = ['Hugging', 'Side by side', 'Holding hands'];
    final pose = world.preferences['widgetAvatarPose'];
    // Large type or a narrow screen needs the room for words.
    final thumbnails =
        MediaQuery.sizeOf(context).width >= 340 &&
        MediaQuery.textScalerOf(context).scale(16) <= 21;
    return Frame(
      title: context.miyoriLabel('Widget Studio'),
      children: [
        if (!enabled) const _TurnOnWidgetData(),
        Section(context.miyoriLabel('Widget gallery')),
        for (final surface in WidgetSurface.values)
          if (!surface.androidOnly ||
              Theme.of(context).platform == TargetPlatform.android)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: thumbnails
                  ? _WidgetThumbnail(surface)
                  : const Icon(Icons.widgets_outlined),
              title: LocalizedText(surface.title),
              onTap: () => page(context, _WidgetPreview(surface)),
              trailing: Theme.of(context).platform == TargetPlatform.android
                  ? IconButton(
                      tooltip: MiyoriStrings.of(context)
                          .addWidget(surface.title),
                      icon: const Icon(Icons.add_to_home_screen),
                      onPressed: () => protect(context, () async {
                        if (!enabled && !await _offerWidgetData(context)) {
                          return;
                        }
                        final opened = await DeviceServices.widgetChannel
                            .invokeMethod<bool>('pin', {
                              'section': surface.name,
                            });
                        if (opened != true && context.mounted) {
                          note(
                            context,
                            'Open the widget picker from your home screen to add this widget.',
                          );
                        }
                      }),
                    )
                  : null,
              subtitle: LocalizedText(switch (surface) {
                WidgetSurface.counter =>
                  'Days since your saved relationship date',
                WidgetSurface.checkin => 'Today’s check-in status',
                WidgetSurface.calendar => 'Upcoming locally saved events',
                WidgetSurface.ping =>
                  'Opens Love Ping so you can choose a message',
                WidgetSurface.memories => 'Shared memory count or latest title',
                WidgetSurface.goals =>
                  'Active goal count or the latest goal title',
                WidgetSurface.tree => 'Count of saved moments in your tree',
                WidgetSurface.avatar =>
                  'Couple names when you choose to show them',
                WidgetSurface.calendarAge =>
                  'Calendar years, months and days together',
                WidgetSurface.anniversary => 'Time until your next anniversary',
                WidgetSurface.question =>
                  'Opens the daily question and can show your completion',
                WidgetSurface.firsts => 'The moment you selected in Our Firsts',
                WidgetSurface.coupon =>
                  'The title and status of your selected coupon',
                WidgetSurface.couponExpiry =>
                  'Days until your selected coupon expires',
              }),
            ),
        const SizedBox(height: 8),
        const LocalizedText(
          'Touch and hold your home screen, open the widget picker and select a Miyori widget. Widgets refresh when you save changes and when the system schedules an update.',
        ),
        if (enabled) const _WidgetPresetList(),
        // What a widget may show sits under the gallery, so the widgets
        // themselves are the first thing on the page.
        Section(context.miyoriLabel('What widgets show')),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const LocalizedText('Let widgets show local data'),
          subtitle: const LocalizedText(
            'Turn this off to clear the snapshot on your home screen.',
          ),
          value: enabled,
          onChanged: (value) => world.setting('widget', value),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const LocalizedText('Show names and selected titles'),
          subtitle: LocalizedText(
            locked ? 'App lock keeps names and titles off your widgets.' : 'Home-screen widgets can display shared event, memory and goal titles. Lock-screen layouts stay generic.',
          ),
          value:
              enabled && !locked && world.preferences['widgetDetail'] == true,
          onChanged: enabled && !locked
              ? (value) => world.setting('widgetDetail', value)
              : null,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const LocalizedText('Show photos and avatars'),
          subtitle: LocalizedText(
            locked ? 'App lock keeps pictures off your widgets.' : 'Your selected memory photo and couple artwork can appear on the home screen.',
          ),
          value: widgetVisualsAllowed(world),
          onChanged: enabled && !locked
              ? (value) => world.setting('widgetVisuals', value)
              : null,
        ),
        if (enabled) ...[
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: albums.any((entry) => entry.id == selectedAlbum)
                ? selectedAlbum as String
                : '',
            decoration: InputDecoration(
              labelText: context.miyoriLabel('Memories widget album'),
            ),
            items: [
              const DropdownMenuItem(
                value: '',
                child: LocalizedText('All shared memories'),
              ),
              for (final album in albums)
                DropdownMenuItem(
                  value: album.id,
                  child: Text(album.title, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) =>
                world.setting('widgetMemoryAlbum', value ?? ''),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('Rotate the highlighted memory daily'),
            subtitle: LocalizedText(
              Theme.of(context).platform == TargetPlatform.android
                  ? 'The widget changes memories on the next system refresh, even when Miyori is closed.'
                  : 'Selects a highlight for the current date when Miyori refreshes widget data.',
            ),
            value: world.preferences['widgetMemoryRotate'] == true,
            onChanged: (value) => world.setting('widgetMemoryRotate', value),
          ),
          if (widgetVisualsAllowed(world))
            DropdownButtonFormField<String>(
              initialValue: widgetPoses.contains(pose)
                  ? pose as String
                  : widgetPoses.first,
              decoration: InputDecoration(
                labelText: context.miyoriLabel('Couple widget pose'),
              ),
              items: [
                for (final value in widgetPoses)
                  DropdownMenuItem(value: value, child: LocalizedText(value)),
              ],
              onChanged: (value) =>
                  world.setting('widgetAvatarPose', value ?? widgetPoses.first),
            ),
        ],
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.touch_app_outlined),
          title: const LocalizedText('Quick actions'),
          subtitle: const LocalizedText('Shortcuts from the Miyori app icon'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => page(context, const QuickActionsHelp()),
        ),
      ],
    );
  }
}

/// Asks before the first widget goes to the home screen: without widget data
/// it would only say "Turn on widget data". False when the person backs out.
Future<bool> _offerWidgetData(BuildContext context) async {
  final world = WorldScope.of(context);
  final turnOn = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const LocalizedText('Let widgets show local data?'),
      content: const LocalizedText(
        'Widgets stay empty until you allow this. Names, titles and pictures stay off until you turn them on too.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const LocalizedText('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const LocalizedText('Turn on'),
        ),
      ],
    ),
  );
  if (turnOn == true) await world.setting('widget', true);
  return turnOn != null;
}

/// First on the page while widget data is off. A widget that says "Turn on
/// widget data" opens this page.
class _TurnOnWidgetData extends StatelessWidget {
  const _TurnOnWidgetData();

  @override
  Widget build(BuildContext context) => CandyCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LocalizedText(
          'Widgets stay empty until you allow this. Names, titles and pictures stay off until you turn them on too.',
        ),
        const SizedBox(height: 12),
        CandyButton(
          compact: true,
          icon: const Icon(Icons.widgets_outlined),
          label: const LocalizedText('Turn on widget data'),
          onPressed: () => protect(context, () async {
            await WorldScope.of(context).setting('widget', true);
            if (context.mounted) note(context, 'Widget data is on.');
          }),
        ),
      ],
    ),
  );
}

/// A small picture of the widget with sample text, in its current design.
class _WidgetThumbnail extends StatelessWidget {
  const _WidgetThumbnail(this.surface);
  final WidgetSurface surface;

  @override
  Widget build(BuildContext context) {
    final strings = MiyoriStrings.of(context);
    final world = WorldScope.of(context);
    final style =
        widgetStyleFor(world.preferences, surface) ?? const WidgetStyle();
    return ExcludeSemantics(
      child: SizedBox(
        width: 92,
        child: FittedBox(
          child: MediaQuery.withNoTextScaling(
            child: SizedBox(
              width: 184,
              child: _StyledWidgetCard(
                style: style,
                width: 184,
                heading: context.miyoriLabel(surface.title),
                value: switch (surface) {
                  WidgetSurface.counter => strings.daysTogether(365),
                  WidgetSurface.checkin => strings.label('Check in today'),
                  WidgetSurface.calendar => strings.label('Date night'),
                  WidgetSurface.ping => strings.label('Open Love Ping'),
                  WidgetSurface.memories => strings.sharedMemories(12),
                  WidgetSurface.goals => strings.activeGoals(3),
                  WidgetSurface.tree => strings.sharedMoments(24),
                  WidgetSurface.avatar => strings.label('Our little world'),
                  WidgetSurface.calendarAge => strings.calendarAge(
                    1,
                    2,
                    14,
                    spoken: true,
                  ),
                  WidgetSurface.anniversary => strings.anniversaryCountdown(
                    12,
                    null,
                  ),
                  WidgetSurface.question => strings.label(
                    'Open today’s question',
                  ),
                  WidgetSurface.firsts => strings.label('Open Our Firsts'),
                  WidgetSurface.coupon || WidgetSurface.couponExpiry =>
                    strings.label('Open Love Coupons'),
                },
                details: const [],
                picture: surface == WidgetSurface.avatar
                    ? AvatarArt(
                        config: Json.from(myAvatar(world) ?? const {}),
                        other: Json.from(
                          partnerAvatar(world) ?? {'clothes': 1, 'skin': 2},
                        ),
                        pose:
                            world.preferences['widgetAvatarPose'] as String? ??
                            'Hugging',
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview(this.surface);
  final WidgetSurface surface;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    return Frame(
      title: context.miyoriLabel(surface.title),
      children: [
        WidgetPreviewCards(
          surface: surface,
          style:
              widgetStyleFor(world.preferences, surface) ?? const WidgetStyle(),
        ),
        if (widgetStyleFor(world.preferences, surface) != null)
          TextButton.icon(
            icon: const Icon(Icons.restart_alt),
            label: const LocalizedText('Use the original look'),
            onPressed: () => protect(
              context,
              () => world.setting(widgetStyleKey(surface), <String, dynamic>{}),
            ),
          ),
      ],
    );
  }
}

/// The compact and expanded in-app previews of one widget with a style. They
/// approximate the native layouts in `res/layout/widget_*.xml`.
class WidgetPreviewCards extends StatelessWidget {
  const WidgetPreviewCards({
    super.key,
    required this.surface,
    required this.style,
  });
  final WidgetSurface surface;
  final WidgetStyle style;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.now();
    final strings = MiyoriStrings.of(context);
    final world = WorldScope.of(context);
    final stored = widgetSnapshot(world, date)[surface.name] as Json?;
    final row = stored == null
        ? null
        : style.private
        ? redactedWidgetRow(surface, stored)
        : stored;
    final on = world.preferences['widget'] == true;
    final calendar = row?['upcoming'] as List? ?? const [];
    final start = DateTime.tryParse(row?['start'] as String? ?? '');
    final count = row?['count'] as int? ?? 0;
    final headline = row == null
        ? strings.label(on ? 'Open Miyori' : 'Turn on widget data')
        : row['text'] as String? ??
              switch (surface) {
                WidgetSurface.counter when start != null =>
                  strings.daysTogether(Together(start, date).days),
                WidgetSurface.counter => strings.label('Open Miyori'),
                WidgetSurface.checkin => strings.label(
                  row['checked'] == true
                      ? 'Checked in today'
                      : 'Check in today',
                ),
                WidgetSurface.calendar =>
                  row['date'] is String
                      ? displayDate(context, row['date'] as String)
                      : strings.label('No upcoming events'),
                WidgetSurface.ping => strings.label('Open Love Ping'),
                WidgetSurface.memories => strings.sharedMemories(count),
                WidgetSurface.goals => strings.activeGoals(count),
                WidgetSurface.tree => strings.sharedMoments(count),
                WidgetSurface.avatar => strings.label('Our little world'),
                WidgetSurface.calendarAge when start != null =>
                  switch (Together(start, date).calendarAge) {
                    (
                      years: final years,
                      months: final months,
                      days: final days,
                    ) =>
                      MiyoriStrings.of(context)
                          .calendarAge(years, months, days, spoken: true),
                  },
                WidgetSurface.anniversary when start != null =>
                  MiyoriStrings.of(
                    context,
                  ).anniversaryCountdown(Together(start, date).countdown, null),
                WidgetSurface.calendarAge ||
                WidgetSurface.anniversary => strings.label('Open Miyori'),
                WidgetSurface.question => strings.label(
                  row['checked'] == true
                      ? 'Today’s answer is saved'
                      : 'Open today’s question',
                ),
                WidgetSurface.firsts => strings.label('Open Our Firsts'),
                WidgetSurface.coupon || WidgetSurface.couponExpiry =>
                  strings.label('Open Love Coupons'),
              };
    final more = [
      if (surface == WidgetSurface.coupon ||
          surface == WidgetSurface.couponExpiry)
        if (row?['status'] case final String status)
          if (couponStatus({'status': status, 'expiry': row?['date']}, date)
              case final value?)
            context.miyoriLabel(value.label),
      if (surface == WidgetSurface.couponExpiry && row?['date'] is String)
        displayDate(context, row!['date'] as String),
      if (surface == WidgetSurface.firsts && row?['date'] is String)
        displayDate(context, row!['date'] as String),
      if (row?['anniversary'] case final String anniversary)
        '${strings.label('Next anniversary')} · ${displayDate(context, anniversary)}',
      if (row?['partnerChecked'] case final bool checked)
        strings.label(
          checked
              ? 'Your partner checked in'
              : 'No shared check-in from your partner',
        ),
      for (final item in calendar.skip(1).take(2).whereType<Map>())
        if (item['date'] case final String day)
          [
            if (item['text'] case final String title) title,
            displayDate(context, day),
          ].join(' · '),
    ];
    Widget? avatar() => AvatarArt(
      config: Json.from(myAvatar(world) ?? const {}),
      other: Json.from(partnerAvatar(world) ?? {'clothes': 1, 'skin': 2}),
      pose: world.preferences['widgetAvatarPose'] as String? ?? 'Hugging',
    );
    Widget? memory() {
      final name = widgetMemory(world, date)?.media.firstOrNull;
      return name == null
          ? null
          : Image.file(
              world.vault.thumbnail(name),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            );
    }

    final picture = !widgetVisualsAllowed(world) || style.private
        ? null
        : switch (style.photo) {
            WidgetPhoto.none => null,
            WidgetPhoto.avatar => avatar(),
            WidgetPhoto.memory => memory(),
            WidgetPhoto.standard => switch (surface) {
              WidgetSurface.avatar => avatar(),
              WidgetSurface.memories => memory(),
              _ => null,
            },
          };
    final title = context.miyoriLabel(surface.title);
    final value = row?['text'] is String
        ? headline
        : context.miyoriLabel(headline);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(context.miyoriLabel('Compact')),
        _StyledWidgetCard(
          style: style,
          width: 204,
          heading: title,
          value: value,
          details: [context.miyoriLabel('Open Miyori')],
          picture: picture,
        ),
        if (!style.compact) ...[
          Section(context.miyoriLabel('Expanded')),
          _StyledWidgetCard(
            style: style,
            width: 360,
            expanded: true,
            heading: title,
            value: value,
            details: more.take(2).toList(),
            picture: picture,
          ),
        ],
        if (!on)
          const LocalizedText(
            'Turn on widget data at the top of Widget Studio to preview your saved information.',
          ),
      ],
    );
  }
}

class _StyledWidgetCard extends StatelessWidget {
  const _StyledWidgetCard({
    required this.style,
    required this.width,
    required this.heading,
    required this.value,
    required this.details,
    this.picture,
    this.expanded = false,
  });
  final WidgetStyle style;
  final double width;
  final String heading, value;
  final List<String> details;
  final Widget? picture;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final colors = widgetPaletteColors[style.palette]!;
    final scale = switch (style.size) {
      WidgetTextSize.small => .86,
      WidgetTextSize.medium => 1.0,
      WidgetTextSize.large => 1.16,
    };
    final centered = style.layout == WidgetLayout.centered;
    final align = centered ? TextAlign.center : TextAlign.start;
    final sticker = style.sticker == WidgetSticker.none
        ? null
        : 'assets/illustrations/keobong/stickers/sticker-${style.sticker.name}.webp';
    final stickerStart = sticker != null && style.corner.name.endsWith('Start');
    final stickerEnd = sticker != null && style.corner.name.endsWith('End');
    final headingText = Text(
      heading,
      textAlign: align,
      maxLines: expanded ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: Color(colors.heading),
        fontWeight: FontWeight.w800,
        fontSize: (!expanded && !centered ? 15 : 13) * scale,
      ),
    );
    final valueText = Text(
      value,
      textAlign: align,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: Color(colors.primary),
        fontWeight: FontWeight.w800,
        fontSize:
            (centered ? (expanded ? 23 : 20) : (expanded ? 21 : 19)) * scale,
      ),
    );
    final picture = this.picture == null
        ? null
        : SizedBox(
            width: expanded ? 78 : 48,
            height: expanded ? 70 : 44,
            child: this.picture,
          );
    final detailTexts = [
      for (final detail in details)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            detail,
            textAlign: align,
            maxLines: expanded ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Color(colors.secondary),
              fontSize: 14 * scale,
            ),
          ),
        ),
    ];
    final content = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        stickerStart ? 36 : 14,
        style.art == WidgetArt.clouds ? 30 : 14,
        stickerEnd ? 36 : 14,
        style.art == WidgetArt.hill ? 34 : 14,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: centered
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.stretch,
        children: centered
            ? [
                ?picture,
                if (expanded) headingText,
                valueText,
                if (!expanded) headingText,
                ...detailTexts,
              ]
            : [
                headingText,
                Row(
                  children: [
                    Expanded(child: valueText),
                    ?picture,
                  ],
                ),
                ...detailTexts,
              ],
      ),
    );
    Widget asset(String path, {BoxFit fit = BoxFit.contain}) => Image.asset(
      path,
      fit: fit,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width, minHeight: 104),
        child: Semantics(
          container: true,
          label: context.miyoriLabel('Widget preview'),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color(colors.edge),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(colors.top), Color(colors.bottom)],
                  ),
                ),
                child: Stack(
                  children: [
                    if (style.art == WidgetArt.clouds)
                      Positioned(
                        top: 6,
                        left: 0,
                        right: 0,
                        height: 24,
                        child: asset(
                          'assets/illustrations/keobong/scene/cloud-1.webp',
                        ),
                      ),
                    if (style.art == WidgetArt.hill)
                      Positioned(
                        left: 6,
                        right: 6,
                        bottom: 7,
                        height: 30,
                        child: asset(
                          'assets/illustrations/keobong/scene/hill.webp',
                          fit: BoxFit.cover,
                        ),
                      ),
                    if (sticker != null)
                      PositionedDirectional(
                        start: stickerStart ? 6 : null,
                        end: stickerEnd ? 6 : null,
                        top: style.corner.name.startsWith('top') ? 6 : null,
                        bottom: style.corner.name.startsWith('bottom')
                            ? 10
                            : null,
                        width: 28,
                        height: 28,
                        child: asset(sticker),
                      ),
                    content,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Saved Widget Studio designs: apply, edit or delete.
class _WidgetPresetList extends StatelessWidget {
  const _WidgetPresetList();

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final presets = readWidgetPresets(world.preferences[widgetPresetsKey]);
    final android = Theme.of(context).platform == TargetPlatform.android;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          context.miyoriLabel('Designs'),
          subtitle: context.miyoriLabel(
            'Templates and saved presets change colours, text size, stickers and art on the home screen.',
          ),
        ),
        if (presets.isEmpty)
          const LocalizedText(
            'No saved designs yet. Start from a template and save it.',
          ),
        for (final preset in presets)
          if (android || !preset.surface.androidOnly)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: Color(
                  widgetPaletteColors[preset.style.palette]!.bottom,
                ),
                child: Icon(
                  Icons.palette_outlined,
                  color: Color(
                    widgetPaletteColors[preset.style.palette]!.heading,
                  ),
                ),
              ),
              title: Text(preset.name, overflow: TextOverflow.ellipsis),
              subtitle: LocalizedText(preset.surface.title),
              onTap: () => page(context, WidgetDesignEditor(preset: preset)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: context.miyoriLabel('Use this design'),
                    icon: const Icon(Icons.check_circle_outline),
                    onPressed: () => protect(context, () async {
                      await world.setting(
                        widgetStyleKey(preset.surface),
                        preset.style.toJson(),
                      );
                      if (context.mounted) {
                        note(context, 'Design applied to the widget.');
                      }
                    }),
                  ),
                  IconButton(
                    tooltip: context.miyoriLabel('Delete design'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => protect(
                      context,
                      () => world.setting(
                        widgetPresetsKey,
                        removedWidgetPreset(
                          world.preferences[widgetPresetsKey],
                          preset.id,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: CandyButton(
            compact: true,
            icon: const Icon(Icons.add),
            label: const LocalizedText('New design'),
            onPressed: () => page(context, const WidgetDesignEditor()),
          ),
        ),
      ],
    );
  }
}

/// Builds a widget design from a template, previews it and saves it as a
/// preset or applies it straight away.
class WidgetDesignEditor extends StatefulWidget {
  const WidgetDesignEditor({super.key, this.preset});
  final WidgetPreset? preset;
  @override
  State<WidgetDesignEditor> createState() => _WidgetDesignEditorState();
}

class _WidgetDesignEditorState extends State<WidgetDesignEditor> {
  late final name = TextEditingController(text: widget.preset?.name ?? '');
  late WidgetSurface surface = widget.preset?.surface ?? WidgetSurface.counter;
  late WidgetStyle style = widget.preset?.style ?? widgetTemplates.first.style;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _save(World world) async {
    final preset = WidgetPreset(
      id: widget.preset?.id ?? uuid.v4(),
      name: name.text,
      surface: surface,
      style: style,
    );
    await world.setting(
      widgetPresetsKey,
      savedWidgetPresets(world.preferences[widgetPresetsKey], preset),
    );
    if (mounted) note(context, 'Design saved.');
  }

  Future<void> _apply(World world) async {
    await world.setting(widgetStyleKey(surface), style.toJson());
    if (mounted) note(context, 'Design applied to the widget.');
  }

  Widget _chips<T extends Enum>(
    String label,
    List<T> values,
    T selected,
    String Function(T) text,
    void Function(T) pick,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 10),
      Text(
        context.miyoriLabel(label),
        style: Theme.of(context).textTheme.labelLarge,
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final value in values)
            ChoiceChip(
              label: LocalizedText(text(value)),
              selected: value == selected,
              onSelected: (_) => setState(() => pick(value)),
            ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final android = Theme.of(context).platform == TargetPlatform.android;
    return Frame(
      title: context.miyoriLabel(
        widget.preset == null ? 'New design' : 'Edit design',
      ),
      children: [
        TextField(
          controller: name,
          maxLength: widgetPresetNameLimit,
          decoration: InputDecoration(
            labelText: context.miyoriLabel('Design name'),
          ),
        ),
        DropdownButtonFormField<WidgetSurface>(
          isExpanded: true,
          initialValue: surface,
          decoration: InputDecoration(labelText: context.miyoriLabel('Widget')),
          items: [
            for (final item in WidgetSurface.values)
              if (android || !item.androidOnly)
                DropdownMenuItem(value: item, child: LocalizedText(item.title)),
          ],
          onChanged: (value) =>
              setState(() => surface = value ?? WidgetSurface.counter),
        ),
        Section(
          context.miyoriLabel('Templates'),
          subtitle: MiyoriStrings.of(context).label(
            'Each template changes the layout, art or sticker, not only the colours.',
          ),
        ),
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: widgetTemplates.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final template = widgetTemplates[index];
              final colors = widgetPaletteColors[template.style.palette]!;
              final selected = template.style == style;
              return SizedBox(
                width: 132,
                child: CandyCard(
                  selected: selected,
                  padding: const EdgeInsets.all(10),
                  color: Color(colors.bottom),
                  onTap: () {
                    setState(() {
                      style = template.style;
                      if (name.text.trim().isEmpty) {
                        name.text = context.miyoriLabel(template.name);
                      }
                    });
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '123',
                              style: TextStyle(
                                color: Color(colors.primary),
                                fontWeight: FontWeight.w800,
                                fontSize: 22,
                              ),
                            ),
                          ),
                          if (template.style.sticker != WidgetSticker.none)
                            Image.asset(
                              'assets/illustrations/keobong/stickers/sticker-${template.style.sticker.name}.webp',
                              width: 24,
                              height: 24,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        context.miyoriLabel(template.name),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(colors.heading),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Section(context.miyoriLabel('Preview')),
        WidgetPreviewCards(surface: surface, style: style),
        Section(context.miyoriLabel('Customize')),
        _chips(
          'Colours',
          WidgetPalette.values,
          style.palette,
          (value) => value.label,
          (value) => style = style.copyWith(palette: value),
        ),
        _chips(
          'Layout',
          WidgetLayout.values,
          style.layout,
          (value) => switch (value) {
            WidgetLayout.classic => 'Card',
            WidgetLayout.centered => 'Centred',
          },
          (value) => style = style.copyWith(layout: value),
        ),
        _chips(
          'Text size',
          WidgetTextSize.values,
          style.size,
          (value) => switch (value) {
            WidgetTextSize.small => 'Small',
            WidgetTextSize.medium => 'Medium',
            WidgetTextSize.large => 'Large',
          },
          (value) => style = style.copyWith(size: value),
        ),
        _chips(
          'Sticker',
          WidgetSticker.values,
          style.sticker,
          (value) => switch (value) {
            WidgetSticker.none => 'None',
            WidgetSticker.heart => 'Heart',
            WidgetSticker.star => 'Star',
            WidgetSticker.sparkle => 'Sparkle',
            WidgetSticker.cloud => 'Cloud',
            WidgetSticker.strawberry => 'Strawberry',
            WidgetSticker.daisy => 'Daisy',
          },
          (value) => style = style.copyWith(sticker: value),
        ),
        if (style.sticker != WidgetSticker.none)
          _chips(
            'Sticker corner',
            WidgetCorner.values,
            style.corner,
            (value) => switch (value) {
              WidgetCorner.topStart => 'Top start',
              WidgetCorner.topEnd => 'Top end',
              WidgetCorner.bottomStart => 'Bottom start',
              WidgetCorner.bottomEnd => 'Bottom end',
            },
            (value) => style = style.copyWith(corner: value),
          ),
        _chips(
          'Background art',
          WidgetArt.values,
          style.art,
          (value) => switch (value) {
            WidgetArt.none => 'None',
            WidgetArt.clouds => 'Clouds',
            WidgetArt.hill => 'Flower hill',
          },
          (value) => style = style.copyWith(art: value),
        ),
        _chips(
          'Picture',
          WidgetPhoto.values,
          style.photo,
          (value) => switch (value) {
            WidgetPhoto.standard => 'Widget default',
            WidgetPhoto.none => 'No picture',
            WidgetPhoto.avatar => 'Couple art',
            WidgetPhoto.memory => 'Memory photo',
          },
          (value) => style = style.copyWith(photo: value),
        ),
        if (!widgetVisualsAllowed(world))
          const LocalizedText(
            'Pictures appear only when Show photos and avatars is on and app lock is off.',
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const LocalizedText('Always compact'),
          value: style.compact,
          onChanged: (value) =>
              setState(() => style = style.copyWith(compact: value)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const LocalizedText('Keep private'),
          subtitle: const LocalizedText(
            'Hides titles, names and pictures on every copy of this widget.',
          ),
          value: style.private,
          onChanged: (value) =>
              setState(() => style = style.copyWith(private: value)),
        ),
        const SizedBox(height: 12),
        CandyButton(
          icon: const Icon(Icons.check),
          label: const LocalizedText('Use on my widget'),
          onPressed: () => protect(context, () => _apply(world)),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.bookmark_add_outlined),
          label: const LocalizedText('Save design'),
          onPressed: () => protect(context, () => _save(world)),
        ),
      ],
    );
  }
}

Future<void> chooseReminderLead(
  BuildContext context, {
  required World world,
  required String key,
  required int? current,
  bool canTurnOff = false,
}) async {
  final selected = await showDialog<int>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const LocalizedText('When to remind'),
      children: [
        for (final (value, label) in [
          if (canTurnOff) (-1, 'Off'),
          (0, 'On the day'),
          (1, 'One day before'),
          (7, 'One week before'),
          (-2, 'Custom…'),
        ])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, value),
            child: LocalizedText(label),
          ),
      ],
    ),
  );
  if (selected == null || !context.mounted) return;
  int? days = selected;
  if (selected == -2) {
    final value = await askText(
      context,
      'Custom reminder',
      'Days before (0–365)',
      initial: current?.toString(),
      number: true,
    );
    if (!context.mounted || value == null) return;
    days = int.tryParse(value);
    if (days == null || days < 0 || days > 365) {
      note(context, 'Enter a number between 0 and 365.');
      return;
    }
  }
  await protect(context, () => world.setting(key, days!));
}

class NotificationSettings extends StatelessWidget {
  const NotificationSettings(this.device, {super.key});
  final DeviceServices device;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final prefs = ReminderPreferences(world.preferences);
    final android = Theme.of(context).platform == TargetPlatform.android;
    // Quiet hours and previews belong to the account once there is one: saved
    // here only, the next sync would put the old ones back.
    final cloud = CloudScope.maybeOf(context)?.alerts;
    final alerts = cloud != null && cloud.signedIn ? cloud : null;
    Future<void> shared(String key, Object value) => protect(context, () async {
      if (alerts == null) return world.setting(key, value);
      final next = NotificationPrefs.fromSettings({
        ...world.preferences,
        'quietStart': prefs.quietStart,
        'quietEnd': prefs.quietEnd,
        key: value,
      });
      await alerts.saveSettings(next, await alerts.deviceZone() ?? alerts.zone);
    });
    Future<void> quietTime(String key, int minutes) async {
      final result = await showTimePicker(
        context: context,
        builder: pickerRoom,
        initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      );
      if (result == null || !context.mounted) return;
      final value = result.hour * 60 + result.minute;
      if (value == (key == 'quietStart' ? prefs.quietEnd : prefs.quietStart)) {
        note(context, 'Choose different start and end times.');
        return;
      }
      await shared(key, value);
    }

    Future<void> time(String key, int minutes) async {
      final result = await showTimePicker(
        context: context,
        builder: pickerRoom,
        initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      );
      if (result != null) {
        await world.setting(key, result.hour * 60 + result.minute);
      }
    }

    String formatted(int minutes) =>
        TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context);

    return Frame(
      title: context.miyoriLabel('Reminders'),
      children: [
        const LocalizedText(
          'Your device schedules these reminders. Partner notifications from your cloud space follow Notification settings.',
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.tune),
          title: const LocalizedText('Notification settings'),
          onTap: () => page(context, const cloud_notify.NotificationSettings()),
        ),
        // Windows does not tell an app whether its notices are off.
        if (!onPc)
          FutureBuilder<bool>(
            // Asked again when the app comes back from the phone's settings.
            key: ValueKey(ReminderAccessScope.of(context)),
            future: device.permissionGranted(),
            builder: (_, state) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_outline),
              title: LocalizedText(
                state.data == true
                    ? 'Device permission granted'
                    : 'Device permission needed',
              ),
              subtitle: state.data == true
                  ? null
                  : const LocalizedText(
                      'You can make changes in your phone’s notification settings.',
                    ),
              trailing: state.data == false && android
                  ? const Icon(Icons.open_in_new)
                  : null,
              onTap: state.data == false && android
                  ? () => protect(context, device.openNotificationSettings)
                  : null,
            ),
          ),
        SwitchListTile(
          title: const LocalizedText('Enable local reminders'),
          value: prefs.enabled,
          onChanged: (enabled) => protect(context, () async {
            if (!enabled ||
                await device.permissionGranted() ||
                await device.requestPermission()) {
              await world.setting('notifications', enabled);
            } else if (context.mounted) {
              note(
                context,
                'Allow notifications in your phone settings to use reminders.',
              );
            }
          }),
        ),
        for (final category in ReminderCategory.values)
          SwitchListTile(
            title: LocalizedText(switch (category) {
              ReminderCategory.anniversary => 'Anniversary',
              ReminderCategory.milestone => 'Milestones',
              ReminderCategory.calendar => 'Calendar',
              ReminderCategory.goal => 'Bucket list',
              ReminderCategory.checkin => 'Today’s mood',
              ReminderCategory.letter => 'Scheduled letters',
              ReminderCategory.capsule => 'Time Capsule',
              ReminderCategory.memories => 'On this day',
              ReminderCategory.coupon => 'Coupon expiry',
            }),
            value: prefs.allowed.contains(category.name),
            onChanged: prefs.enabled
                ? (enabled) {
                    final next = {...prefs.allowed};
                    if (enabled) {
                      next.add(category.name);
                    } else {
                      next.remove(category.name);
                    }
                    world.setting('reminderCategories', next.toList());
                  }
                : null,
          ),
        if (prefs.allowed.contains('anniversary'))
          ListTile(
            title: const LocalizedText('Anniversary reminder timing'),
            trailing: Text(
              MiyoriStrings.of(
                context,
              ).reminderLead(world.preferences['anniversaryLead'] as int? ?? 0),
            ),
            onTap: () => chooseReminderLead(
              context,
              world: world,
              key: 'anniversaryLead',
              current: world.preferences['anniversaryLead'] as int? ?? 0,
            ),
          ),
        if (prefs.allowed.contains('checkin'))
          ListTile(
            title: const LocalizedText('Mood reminder time'),
            trailing: Text(formatted(prefs.checkinMinute)),
            onTap: () => time('checkinMinute', prefs.checkinMinute),
          ),
        SwitchListTile(
          title: const LocalizedText('Quiet hours'),
          subtitle: const LocalizedText(
            'A reminder due during quiet hours is moved to the end of the quiet period.',
          ),
          value: prefs.quiet,
          onChanged: (value) => shared('quietHours', value),
        ),
        if (prefs.quiet) ...[
          ListTile(
            title: const LocalizedText('Quiet hours start'),
            trailing: Text(formatted(prefs.quietStart)),
            onTap: () => quietTime('quietStart', prefs.quietStart),
          ),
          ListTile(
            title: const LocalizedText('Quiet hours end'),
            trailing: Text(formatted(prefs.quietEnd)),
            onTap: () => quietTime('quietEnd', prefs.quietEnd),
          ),
        ],
        SwitchListTile(
          title: const LocalizedText('Include reminder category'),
          subtitle: const LocalizedText(
            'Personal content stays inside Miyori.',
          ),
          value: prefs.showCategory,
          onChanged: (value) =>
              shared('notificationPreview', value ? 'category' : 'generic'),
        ),
        SwitchListTile(
          title: const LocalizedText('Reminder sound'),
          value: world.preferences['notificationSound'] == true,
          onChanged: (value) => world.setting('notificationSound', value),
        ),
        if (Theme.of(context).platform == TargetPlatform.android)
          SwitchListTile(
            title: const LocalizedText('App icon badge'),
            subtitle: LocalizedText(
              world.preferences['appLock'] == true
                  ? 'App lock hides the unread indicator.'
                  : 'Show an indicator for unread imports on supported launchers.',
            ),
            value: world.preferences['launcherActivityBadge'] == true,
            onChanged: (enabled) => protect(context, () async {
              if (!enabled ||
                  await device.permissionGranted() ||
                  await device.requestPermission()) {
                await world.setting('launcherActivityBadge', enabled);
              } else if (context.mounted) {
                note(
                  context,
                  'Allow notifications in your phone settings to use the app icon badge.',
                );
              }
            }),
          ),
        if (Theme.of(context).platform == TargetPlatform.android)
          SwitchListTile(
            title: const LocalizedText('Vibration'),
            value: world.preferences['notificationVibrate'] == true,
            onChanged: (value) => world.setting('notificationVibrate', value),
          ),
      ],
    );
  }
}

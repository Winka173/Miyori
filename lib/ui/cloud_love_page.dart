import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/calendar.dart';
import '../core/cloud_account.dart';
import '../core/cloud_love.dart';
import '../core/cloud_presence.dart';
import 'field_dialog.dart';
import 'love_gestures.dart';
import 'love_signal_art.dart';
import 'design.dart';
import 'forms.dart';
import 'plans.dart' show pickCalendarZone;
import 'strings.dart';
import 'thumb_kiss.dart';

class CloudLovePage extends StatefulWidget {
  const CloudLovePage(
    this.account, {
    required this.localHistory,
    this.sendHeartbeat = false,
    super.key,
  });
  final CloudAccount account;
  final Widget localHistory;
  final bool sendHeartbeat;

  @override
  State<CloudLovePage> createState() => _CloudLovePageState();
}

class _CloudLovePageState extends State<CloudLovePage> {
  CloudLove get love => widget.account.love;
  CloudPresence get presence => widget.account.presence;
  LoveSignal? _chosen, _last;
  bool _busy = false;
  String? _felt;
  final _note = TextEditingController();
  final _sendRow = GlobalKey();

  /// A signal only selects; its Send button sits under the grid and is often
  /// below the screen, so choosing one brings the button into view.
  void _choose(LoveSignal? signal) {
    setState(() => _chosen = signal);
    if (signal == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _sendRow.currentContext;
      if (!mounted || row == null) return;
      Scrollable.ensureVisible(
        row,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    love.viewers++;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(widget.account.refresh());
      if (widget.sendHeartbeat) {
        unawaited(_run(() => _send(LoveSignal.love, note: heartbeatNote)));
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = ModalRoute.isCurrentOf(context) ?? true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) presence.visibleOn(this, visible);
    });
  }

  @override
  void dispose() {
    presence.visibleOn(this, false);
    love.viewers--;
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await protect(context, action);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _send(
    LoveSignal signal, {
    String? reply,
    DateTime? when,
    String? zone,
    String? note,
  }) async {
    await love.add(
      signal,
      reply: reply,
      deliverAt: when,
      zone: zone,
      note: reply == null ? (note ?? _note.text) : null,
    );
    if (!mounted) return;
    if (reply == null) _note.clear();
    tapFeedback();
    // Sent now: hearts rise over the whole screen.
    if (when == null) heartRain(context);
    setState(() {
      _last = signal;
      _chosen = null;
    });
  }

  Future<void> _schedule(LoveSignal signal) async {
    final couple = love.coupleId;
    if (couple == null) return;
    initializeCalendarZones();
    final zone = await pickCalendarZone(
      context,
      tz.local.name,
      allowDeviceTime: false,
    );
    if (zone == null || !mounted || love.coupleId != couple) return;
    final now = tz.TZDateTime.now(tz.getLocation(zone));
    final firstDay = DateTime(now.year, now.month, now.day);
    final day = await showDatePicker(
      context: context,
      builder: pickerRoom,
      initialDate: firstDay,
      firstDate: firstDay,
      lastDate: DateTime(now.year, now.month, now.day + 30),
    );
    if (day == null || !mounted || love.coupleId != couple) return;
    final time = await showTimePicker(
      context: context,
      builder: pickerRoom,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
    );
    if (time == null || !mounted || love.coupleId != couple) return;
    final when = calendarInstant(day, time.hour * 60 + time.minute, zone);
    await _send(signal, when: when, zone: zone);
  }

  String _moment(BuildContext context, DateTime instant, String? zone) {
    if (zone == null) return displayLocalMoment(context, instant);
    initializeCalendarZones();
    final location = tz.timeZoneDatabase.locations[zone];
    if (location == null) return displayLocalMoment(context, instant);
    final date = tz.TZDateTime.from(instant, location);
    final formatted = MaterialLocalizations.of(context).formatShortDate(date);
    return '$formatted · ${TimeOfDay.fromDateTime(date).format(context)} · ${zone.replaceAll('_', ' ')}';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: love,
    builder: (context, _) {
      final replied = love.recent
          .where((ping) => ping.mine)
          .map((ping) => ping.reply)
          .toSet();
      final chosen = _chosen;
      // A heartbeat that arrived since the page was last open thumps once.
      final beat = love.recent
          .where((ping) => !ping.mine && ping.note == heartbeatNote)
          .firstOrNull;
      if (beat != null && beat.id != _felt) {
        _felt = beat.id;
        WidgetsBinding.instance.addPostFrameCallback((_) => playHeartbeat());
      }
      return ShakeListener(
        // Shake the phone to send a hug.
        onShake: () {
          if (!love.available || _busy) return;
          _run(() => _send(LoveSignal.hug, note: ''));
          note(context, context.miyoriLabel('Hug sent'));
        },
        child: Frame(
          title: 'Love Ping',
          localizeTitle: true,
          actions: [
            // Thumb kiss is a kind of ping now (it had its own tile before).
            IconButton(
              tooltip: context.miyoriLabel('Thumb kiss'),
              icon: const Icon(Icons.touch_app_rounded),
              onPressed: () => page(context, const ThumbKissPage()),
            ),
            IconButton(
              onPressed: love.available ? widget.account.refresh : null,
              icon: const Icon(Icons.refresh),
              tooltip: context.miyoriLabel('Sync love pings'),
            ),
          ],
          children: [
            Scene(
              height: 155,
              artwork: SceneArtwork.ping,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.miyoriLabel('A little signal'),
                    style: Theme.of(context).textTheme.headlineLarge
                        ?.copyWith(color: paper),
                  ),
                  Semantics(
                    liveRegion: true,
                    child: AnimatedSwitcher(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      child: Text(
                        _last == null
                            ? context.miyoriLabel(
                                'Send a small reminder that you care.',
                              )
                            : '${_last!.symbol}  ${context.miyoriLabel(_last!.title)}',
                        key: ValueKey(_last),
                        style: const TextStyle(color: paper),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (love.available) ...[
              const SizedBox(height: 16),
              HeartbeatButton(
                onSend: _busy
                    ? null
                    : () => _run(
                        () => _send(LoveSignal.love, note: heartbeatNote),
                      ),
              ),
              const SizedBox(height: 12),
              _PresenceCard(presence),
              const SizedBox(height: 12),
              _SignalGrid(
                chosen: chosen,
                onChoose: _busy
                    ? null
                    : (signal) => _choose(signal == chosen ? null : signal),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _note,
                enabled: !_busy,
                maxLength: loveNoteLimit,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: context.miyoriLabel('Add a short note (optional)'),
                  helperText: context.miyoriLabel(
                    'Only your partner sees the note in Love Ping. Notifications stay generic.',
                  ),
                  helperMaxLines: 2,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                key: _sendRow,
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: chosen == null || _busy
                        ? null
                        : () => _run(() => _send(chosen)),
                    icon: const Icon(Icons.send_outlined),
                    label: const LocalizedText('Send ping'),
                  ),
                  OutlinedButton.icon(
                    onPressed: chosen == null || _busy
                        ? null
                        : () => _run(() => _schedule(chosen)),
                    icon: const Icon(Icons.schedule),
                    label: const LocalizedText('Schedule a ping'),
                  ),
                ],
              ),
              if (love.problem case final problem?)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: LocalizedText(problem),
                  ),
                ),
              if (love.pending.isNotEmpty) ...[
                const Section('Pings waiting to sync', localize: true),
                for (final item in love.pending)
                  ListTile(
                    title: _PingTitle(item.signal, item.note),
                    subtitle: Semantics(
                      liveRegion: true,
                      child: LocalizedText(
                        item.problem ??
                            (love.sending == item.id
                                ? 'Sending your ping…'
                                : 'Your ping is queued.'),
                      ),
                    ),
                    trailing: love.sending == item.id
                        ? const Skeleton.circle(20)
                        : PopupMenuButton<String>(
                            tooltip: context.miyoriLabel('Queued ping options'),
                            itemBuilder: (_) => [
                              if (item.problem != null)
                                const PopupMenuItem(
                                  value: 'retry',
                                  child: LocalizedText('Try again'),
                                ),
                              const PopupMenuItem(
                                value: 'discard',
                                child: LocalizedText('Discard ping'),
                              ),
                            ],
                            onSelected: (action) => _run(() async {
                              if (action == 'retry') {
                                await love.retry(item);
                              } else {
                                await love.discard(item);
                              }
                            }),
                          ),
                  ),
              ],
              if (love.scheduled.isNotEmpty) ...[
                const Section('Scheduled pings', localize: true),
                for (final ping in love.scheduled)
                  ListTile(
                    leading: const Icon(Icons.schedule_outlined),
                    title: _PingTitle(ping.signal, ping.note),
                    subtitle: Text(_moment(context, ping.instant, ping.zone)),
                    trailing: IconButton(
                      tooltip: context.miyoriLabel('Cancel scheduled ping'),
                      icon: const Icon(Icons.close),
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                              if (await confirm(
                                context,
                                'Cancel this scheduled ping?',
                                'Your partner will not receive it.',
                                'Cancel scheduled ping',
                              )) {
                                await love.cancel(ping);
                              }
                            }),
                    ),
                  ),
              ],
              const Section('Ping history', localize: true),
              if (love.loading) const LinearProgressIndicator(),
              if (love.recent.isEmpty && !love.loading && love.problem == null)
                const LocalizedText('The pings you exchange will appear here.'),
              for (final ping in love.recent)
                ListTile(
                  leading: LoveSignalArt(ping.signal, size: 48),
                  title: _PingTitle(ping.signal, ping.note),
                  subtitle: Text(
                    [
                      context.miyoriLabel(
                        ping.mine
                            ? 'Sent to your partner'
                            : 'From your partner',
                      ),
                      if (ping.reply != null) context.miyoriLabel('Reply'),
                      _moment(context, ping.instant, null),
                    ].join(' · '),
                  ),
                  trailing: ping.mine || replied.contains(ping.id)
                      ? null
                      : IconButton(
                          tooltip: context.miyoriLabel('Reply with a hug'),
                          icon: const Icon(Icons.reply),
                          onPressed: _busy
                              ? null
                              : () => _run(
                                  () => _send(LoveSignal.hug, reply: ping.id),
                                ),
                        ),
                ),
              if (love.hasOlder)
                TextButton(
                  onPressed: love.loading ? null : love.older,
                  child: const LocalizedText('Older pings'),
                ),
            ] else
              const Empty(
                'Love Ping is unavailable.',
                'Pair with your partner to send a ping.',
                Icons.cloud_off_outlined,
                localize: true,
                art: 'nopartner',
              ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => page(context, widget.localHistory),
              icon: const Icon(Icons.phone_android_outlined),
              label: const LocalizedText('Pings on this device'),
            ),
          ],
        ),
      );
    },
  );
}

/// A ping's preset title with its optional note on a second line. The note
/// is the sender's own text, so it is shown as written and never translated.
class _PingTitle extends StatelessWidget {
  const _PingTitle(this.signal, this.note);
  final LoveSignal signal;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    if (note == heartbeatNote) {
      return Row(
        children: [
          const PulsingHeart(size: 20),
          const SizedBox(width: 8),
          LocalizedText(
            'A heartbeat',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      );
    }
    if (note == thumbKissNote) {
      return Row(
        children: [
          const Icon(Icons.touch_app_rounded, color: KeoBong.strawberry),
          const SizedBox(width: 8),
          Expanded(
            child: LocalizedText(
              'An invitation to Thumb kiss',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          TextButton(
            onPressed: () => page(context, const ThumbKissPage()),
            child: const LocalizedText('Join'),
          ),
        ],
      );
    }
    if (note == null || note.isEmpty) return LocalizedText(signal.title);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LocalizedText(signal.title),
        Text(
          '“$note”',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(fontStyle: FontStyle.italic),
        ),
      ],
    );
  }
}

class _PresenceCard extends StatefulWidget {
  const _PresenceCard(this.presence);
  final CloudPresence presence;

  @override
  State<_PresenceCard> createState() => _PresenceCardState();
}

class _PresenceCardState extends State<_PresenceCard> {
  bool _editing = false, _saving = false;

  Future<void> _share(PartnerStatus? choice) async {
    if (_saving) return;
    setState(() => _saving = true);
    await protect(context, () async {
      await widget.presence.set(choice);
      if (mounted) setState(() => _editing = false);
    });
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.presence,
    builder: (context, _) {
      final presence = widget.presence;
      final mine = presence.mine;
      final partner = presence.partner;
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LocalizedText(
              'Partner status',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 5),
            Semantics(
              liveRegion: true,
              child: partner == null
                  ? const LocalizedText(
                      'Choose a status to share while Love Ping is open. Both of you can turn this on.',
                    )
                  : Text(
                      '${context.miyoriLabel('From your partner')} · ${context.miyoriLabel(partner.label)}',
                    ),
            ),
            if (presence.problem case final message?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: LocalizedText(message),
                ),
              ),
            if (mine != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${context.miyoriLabel('Your status')} · ${context.miyoriLabel(mine.label)}',
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: !presence.ready || _saving
                      ? null
                      : () => setState(() => _editing = !_editing),
                  child: LocalizedText(
                    mine == null ? 'Choose a status' : 'Change status',
                  ),
                ),
                if (mine != null)
                  TextButton(
                    onPressed: !presence.ready || _saving
                        ? null
                        : () => _share(null),
                    child: const LocalizedText('Stop sharing status'),
                  ),
              ],
            ),
            if (_editing && presence.ready)
              Wrap(
                spacing: 8,
                runSpacing: 5,
                children: [
                  for (final choice in PartnerStatus.values)
                    ChoiceChip(
                      label: LocalizedText(choice.label),
                      selected: mine == choice,
                      onSelected: _saving
                          ? null
                          : (selected) {
                              if (selected) unawaited(_share(choice));
                            },
                    ),
                ],
              ),
          ],
        ),
      );
    },
  );
}

/// The ten signals as big tappable cards instead of small chips.
class _SignalGrid extends StatelessWidget {
  const _SignalGrid({required this.chosen, required this.onChoose});
  final LoveSignal? chosen;
  final ValueChanged<LoveSignal>? onChoose;
  static const _tones = [
    CandyTone.rose,
    CandyTone.primary,
    CandyTone.lavender,
    CandyTone.sky,
    CandyTone.rose,
    CandyTone.butter,
    CandyTone.lavender,
    CandyTone.butter,
    CandyTone.mint,
    CandyTone.mint,
  ];
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth > 560 ? 5 : 3;
      final width = (box.maxWidth - 10 * (columns - 1)) / columns;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (i, signal) in LoveSignal.values.indexed)
            SizedBox(
              width: width,
              child: StaggerIn(
                index: i,
                child: Semantics(
                  selected: signal == chosen,
                  button: true,
                  child: CandyCard(
                    tone: _tones[i % _tones.length],
                    selected: signal == chosen,
                    radius: 20,
                    padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
                    onTap: onChoose == null ? null : () => onChoose!(signal),
                    child: Column(
                      children: [
                        AnimatedScale(
                          scale: signal == chosen ? 1.12 : 1,
                          duration: KeoBong.still(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 260),
                          curve: Curves.easeOutBack,
                          child: LoveSignalArt(signal),
                        ),
                        const SizedBox(height: 4),
                        LocalizedText(
                          signal.action,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

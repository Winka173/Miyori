import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/cloud_account.dart';
import '../core/cloud_plans.dart';
import '../core/domain.dart';
import 'design.dart';
import 'forms.dart';
import 'strings.dart';

const _moodLabels = {
  'happy': 'Happy',
  'loved': 'Loved',
  'excited': 'Excited',
  'relaxed': 'Relaxed',
  'tired': 'Tired',
  'stressed': 'Stressed',
  'sad': 'Sad',
  'lonely': 'Lonely',
  'missing': 'Missing you',
  'grateful': 'Grateful',
  'angry': 'Angry',
  'calm': 'Calm',
  'anxious': 'Anxious',
  'overwhelmed': 'Overwhelmed',
  'unsure': 'Not sure',
};

class CloudMoodCard extends StatefulWidget {
  const CloudMoodCard(
    this.account,
    this.ledger, {
    required this.mine,
    super.key,
  });

  final CloudAccount account;
  final CloudPlans ledger;
  final Entry? mine;

  @override
  State<CloudMoodCard> createState() => _CloudMoodCardState();
}

class _CloudMoodCardState extends State<CloudMoodCard> {
  late final StreamSubscription<void> _hints;
  final _days = <Json>[];
  String? _today;
  bool _older = false, _loading = false, _problem = false, _writing = false;
  int _requests = 0;

  @override
  void initState() {
    super.initState();
    _hints = widget.account.checkinsChanged.listen((_) => unawaited(_load()));
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_hints.cancel());
    super.dispose();
  }

  Future<void> _load({bool older = false}) async {
    final before = older ? (_days.lastOrNull?['day']) : null;
    if (older && (before == null || _loading)) return;
    final request = ++_requests;
    setState(() {
      _loading = true;
      _problem = false;
    });
    try {
      final result = await widget.account.checkinRequest(
        widget.ledger,
        'list',
        {'before_day': ?before},
      ) as Map;
      if (!mounted || request != _requests) return;
      final days = (result['days'] as List).map(
        (item) => Json.from(item as Map),
      );
      setState(() {
        _today = result['today'] as String;
        if (!older) _days.clear();
        _days.addAll(days);
        _older = days.length == 30;
      });
    } catch (_) {
      if (!mounted || request != _requests) return;
      setState(() {
        _days.clear();
        _today = null;
        _older = false;
        _problem = true;
      });
    } finally {
      if (mounted && request == _requests) setState(() => _loading = false);
    }
  }

  Future<void> _write(String action, Json params) async {
    if (_writing) return;
    setState(() => _writing = true);
    await protect(context, () async {
      await widget.account.checkinRequest(widget.ledger, action, params);
    });
    if (mounted) await _load();
    if (mounted) setState(() => _writing = false);
  }

  Future<void> _share(String day, String preset, String operation) async {
    final approved = await confirm(
      context,
      'Share today’s mood?',
      'Your partner will see this mood and the time you shared it. You can remove it later.',
      'Share mood',
    );
    if (approved &&
        mounted &&
        _today == day &&
        widget.mine?.operation == operation) {
      await _write('share', {'shared_day': day, 'preset': preset});
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.mine;
    final day = _today;
    final mood = _moodLabels.entries
        .where((item) => item.value == current?.title)
        .firstOrNull
        ?.key;
    final today = _days.where((item) => item['day'] == day).firstOrNull;
    final shared = (today?['moods'] as List?)
        ?.where((item) => item['mine'] == true)
        .firstOrNull;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LocalizedText(
            'Moods we share',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          const LocalizedText(
            'Share a mood from your check-in. Keep your notes, photos and other details on this device.',
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_problem)
            TextButton(
              onPressed: _load,
              child: const LocalizedText('Try again'),
            ),
          if (day != null &&
              current != null &&
              mood != null &&
              shared?['mood'] != mood) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.spa_outlined),
              label: const LocalizedText('Share mood'),
              onPressed: _writing
                  ? null
                  : () => _share(day, mood, current.operation),
            ),
          ],
          if (today != null) ..._rows(context, today),
          if (_older || _days.any((item) => item['day'] != day))
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const LocalizedText('Shared mood history'),
              children: [
                for (final item in _days)
                  if (item['day'] != day) ..._rows(context, item),
                if (_older)
                  TextButton(
                    onPressed: _loading ? null : () => _load(older: true),
                    child: const LocalizedText('Show earlier shared moods'),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Iterable<Widget> _rows(BuildContext context, Json item) sync* {
    for (final row in item['moods'] as List) {
      final mine = row['mine'] == true;
      final time = DateTime.parse(row['shared_at'] as String);
      yield ListTile(
        contentPadding: EdgeInsets.zero,
        leading: IconHop(
          key: ValueKey('${item['day']}/${row['mood']}'),
          style: 2,
          child: const Icon(Icons.spa_outlined),
        ),
        title: LocalizedText(_moodLabels[row['mood']] ?? 'Mood'),
        subtitle: Text(
          '${context.miyoriLabel(mine ? 'You' : 'From your partner')} · '
          '${displayLocalMoment(context, time)}',
        ),
        trailing: mine
            ? IconButton(
                tooltip: context.miyoriLabel('Remove shared mood'),
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: _writing
                    ? null
                    : () => _write('revoke', {'shared_day': item['day']}),
              )
            : null,
      );
    }
  }
}

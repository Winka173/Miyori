import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/calendar.dart';
import '../core/cloud_distance.dart';
import '../core/domain.dart';
import 'design.dart';
import 'forms.dart';
import 'plans.dart' show pickCalendarZone;
import 'strings.dart';

class CloudDistanceCard extends StatefulWidget {
  const CloudDistanceCard(
    this.distance, {
    required this.localPlace,
    required this.miles,
    super.key,
  });

  final CloudDistance distance;
  final Entry? localPlace;
  final bool miles;

  @override
  State<CloudDistanceCard> createState() => _CloudDistanceCardState();
}

class _CloudDistanceCardState extends State<CloudDistanceCard> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.distance.viewers++;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.distance.refresh());
    });
  }

  @override
  void dispose() {
    widget.distance.viewers--;
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await protect(context, action);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _share(Entry place) async {
    final distance = widget.distance;
    final room = distance.coupleId;
    if (room == null ||
        !await confirm(
          context,
          'Share your approximate place?',
          'Miyori shares a coarse location and time zone for 24 hours. You can stop sharing at any time.',
          'Continue',
        )) {
      return;
    }
    if (!mounted || distance.coupleId != room) return;
    initializeCalendarZones();
    final zone = await pickCalendarZone(
      context,
      tz.local.name,
      allowDeviceTime: false,
    );
    if (!mounted || zone == null || distance.coupleId != room) return;
    final lat = (place.data['lat'] as num).toDouble();
    final lon = (place.data['lon'] as num).toDouble();
    final accuracyKm = (place.data['accuracyKm'] as int?) ?? 15;
    await distance.share(lat, lon, accuracyKm, zone);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.distance,
    builder: (context, _) {
      final distance = widget.distance;
      final localPlace = widget.localPlace;
      final partner = distance.partner;
      final mine = distance.mine;
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LocalizedText(
              'Distance between you',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            if (distance.loading)
              const LinearProgressIndicator()
            else if (distance.problem case final problem?)
              Semantics(liveRegion: true, child: LocalizedText(problem)),
            if (mine != null && partner != null) ...[
              _DistanceEstimate(mine, partner, miles: widget.miles),
            ] else if (mine != null)
              const LocalizedText(
                'Your place is shared. The distance appears when your partner shares theirs.',
              )
            else
              const LocalizedText(
                'Choose your place below, then both share to see the distance.',
              ),
            if (mine != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${context.miyoriLabel('You last shared')} · ${displayLocalMoment(context, mine.shared)}',
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                if (localPlace != null)
                  FilledButton.tonalIcon(
                    onPressed: _busy || !distance.available
                        ? null
                        : () => _run(() => _share(localPlace)),
                    icon: const Icon(Icons.place_outlined),
                    label: LocalizedText(
                      mine == null ? 'Share my place' : 'Share a new place',
                    ),
                  ),
                if (mine != null)
                  TextButton(
                    onPressed: _busy ? null : () => _run(distance.revoke),
                    child: const LocalizedText('Stop sharing place'),
                  ),
                if (distance.problem != null)
                  TextButton(
                    onPressed: _busy ? null : () => _run(distance.refresh),
                    child: const LocalizedText('Try again'),
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class _DistanceEstimate extends StatelessWidget {
  const _DistanceEstimate(this.mine, this.partner, {required this.miles});
  final SharedDistanceSample mine, partner;
  final bool miles;

  @override
  Widget build(BuildContext context) {
    final units = miles ? 'mi' : 'km';
    final factor = miles ? .621371 : 1.0;
    final value =
        distanceKm(mine.lat, mine.lon, partner.lat, partner.lon) * factor;
    final range = (mine.accuracyKm + partner.accuracyKm) * factor;
    final roundTo = max(10, (range / 10).ceil() * 10);
    final display = MaterialLocalizations.of(context)
        .formatDecimal((value / roundTo).round() * roundTo);
    final nearby = MaterialLocalizations.of(context).formatDecimal(roundTo);
    initializeCalendarZones();
    final location = tz.timeZoneDatabase.locations[partner.zone];
    final time = location == null
        ? null
        : TimeOfDay.fromDateTime(tz.TZDateTime.now(location)).format(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value < roundTo
              ? '${context.miyoriLabel('Within approximately')} $nearby $units'
              : '${context.miyoriLabel('Approximately')} $display $units',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Text(
          '${context.miyoriLabel('Partner shared')} · ${displayLocalMoment(context, partner.shared)}',
        ),
        if (time != null)
          Text('${context.miyoriLabel('Partner’s time')} · $time'),
        if (mine.stale || partner.stale)
          const LocalizedText(
            'One of these places was shared more than six hours ago.',
          ),
      ],
    );
  }
}

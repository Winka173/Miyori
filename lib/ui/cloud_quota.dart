import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/cloud_account.dart';
import '../core/cloud_media.dart';
import '../core/cloud_memories.dart';
import 'design.dart';
import 'strings.dart';

/// Megabytes with one decimal under 10 MB, whole numbers above.
String cloudMegabytes(BuildContext context, int bytes) {
  final local = MaterialLocalizations.of(context);
  final mb = bytes / 1000000;
  if (mb >= 1000) {
    final tenths = (mb / 100).round();
    return tenths % 10 == 0
        ? '${local.formatDecimal(tenths ~/ 10)} GB'
        : '${tenths / 10} GB';
  }
  return mb < 10 && mb > 0
      ? '${(mb * 10).ceil() / 10} MB'
      : '${local.formatDecimal(mb.ceil())} MB';
}

/// Couple cloud storage: used bytes and the plan limit, both from the server
/// (`media_quota`). Over the limit new uploads are blocked; nothing else
/// changes and nothing is deleted.
class CloudQuotaCard extends StatefulWidget {
  const CloudQuotaCard(this.account, {super.key});
  final CloudAccount account;

  @override
  State<CloudQuotaCard> createState() => _CloudQuotaCardState();
}

class _CloudQuotaCardState extends State<CloudQuotaCard> {
  bool _failed = false;

  CloudMedia? get _media => CloudMemoryHub.of(widget.account)?.media;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (CloudMemoryHub.of(widget.account) == null) {
      await CloudMemoryHub.prepare();
    }
    final media = _media;
    if (media == null || !media.available) return;
    try {
      await media.loadQuota();
      if (mounted) setState(() => _failed = false);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = _media;
    if (media == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: media,
      builder: (context, _) {
        final quota = media.quota;
        if (!media.available) return const SizedBox.shrink();
        return Panel(
          tone: quota?.full == true ? CandyTone.rose : CandyTone.sky,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Row(
                children: [
                  const Icon(Icons.cloud_outlined),
                  const SizedBox(width: 8),
                  Expanded(
                    child: LocalizedText(
                      'Cloud storage',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: context.miyoriLabel('Refresh storage'),
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (quota == null)
                LocalizedText(
                  _failed
                      ? 'Storage use could not be loaded.'
                      : 'Loading storage use…',
                )
              else ...[
                LinearProgressIndicator(
                  value: quota.limit == 0
                      ? 1
                      : (quota.used / quota.limit).clamp(0, 1).toDouble(),
                  semanticsLabel: context.miyoriLabel('Cloud storage used'),
                ),
                Text(
                  '${cloudMegabytes(context, quota.used)} / '
                  '${cloudMegabytes(context, quota.limit)} · '
                  '${context.miyoriLabel(switch (quota.plan) {
                    'monthly' => 'Monthly plan',
                    'lifetime' => 'Lifetime plan',
                    _ => 'Free plan',
                  })}',
                ),
                if (quota.plans.isNotEmpty)
                  Text(
                    [
                      for (final plan in const ['free', 'monthly', 'lifetime'])
                        if (quota.plans[plan] case final bytes?)
                          '${context.miyoriLabel(switch (plan) {
                            'monthly' => 'Monthly',
                            'lifetime' => 'Lifetime',
                            _ => 'Free',
                          })} ${cloudMegabytes(context, bytes)}',
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (quota.full)
                  const LocalizedText(
                    'Your couple cloud storage is full. New uploads are paused. Everything already shared stays available and nothing is deleted. Remove shared media or change plan to upload again.',
                  ),
              ],
              const LocalizedText(
                'Photos, voice notes, videos and their previews all count. Shared memories are protected by server access control, not end-to-end encryption.',
              ),
            ],
          ),
        );
      },
    );
  }
}

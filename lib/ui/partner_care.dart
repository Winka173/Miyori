import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart';
import '../core/domain.dart';
import '../core/partner_care.dart';
import 'cloud_space.dart';
import 'design.dart';
import 'forms.dart';
import 'strings.dart';
import 'transfer.dart';

class PartnerProfileAvatar extends StatelessWidget {
  const PartnerProfileAvatar({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => HeroMode(
    enabled: TickerMode.valuesOf(context).enabled && !KeoBong.still(context),
    child: Hero(
      tag: 'partner-profile/avatar',
      child: Chibi.of(
        partnerAvatar(WorldScope.of(context)),
        partner: true,
        mood: ChibiMood.happy,
        pose: ChibiPose.heart,
        size: size,
      ),
    ),
  );
}

class PartnerCare extends StatelessWidget {
  const PartnerCare({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final account = CloudScope.maybeOf(context);
    final own = world.list(privateCareKind).firstOrNull;
    final published = world.list(partnerCareKind);
    final myShare = published
        .where((item) => item.owner == world.me)
        .firstOrNull;
    final peerShare = published
        .where((item) => item.owner != world.me)
        .firstOrNull;
    final active = myShare == null ? null : account?.plans?.row(myShare.id);
    final colors = Theme.of(context).colorScheme;
    return Frame(
      title: 'Love Languages and Profile',
      localizeTitle: true,
      children: [
        Panel(
          tone: CandyTone.rose,
          stitched: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconHop(
                    style: 2,
                    child: CandyIcon(
                      Icons.volunteer_activism_outlined,
                      size: 56,
                      color: colors.primary,
                    ),
                  ),
                  const PartnerProfileAvatar(size: 108),
                ],
              ),
              const SizedBox(height: 10),
              LocalizedText(
                'The little things that make me feel loved',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 6),
              const LocalizedText(
                'Keep what matters to you and choose what to share.',
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                icon: const Icon(Icons.edit_outlined),
                label: const LocalizedText('Edit my profile'),
                onPressed: () => page(
                  context,
                  EntryEditor(
                    title: 'Edit my profile',
                    kind: privateCareKind,
                    id: world.singleton(privateCareKind),
                    existing: own,
                    personal: true,
                    initial: const {'title': partnerCareTitle},
                    fields: [
                      for (final field in CareField.values)
                        Field(
                          field.name,
                          field.label,
                          lines: field == CareField.dates ? 1 : 2,
                        ),
                    ],
                    normalize: (data) {
                      if (!validPartnerCare(data, private: true)) {
                        throw const FormatException(
                          'Keep each answer under 340 characters.',
                        );
                      }
                      return data;
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        const Section('Your reflections', localize: true),
        const LocalizedText(
          'When did an everyday gesture make you feel understood?',
        ),
        const SizedBox(height: 8),
        const LocalizedText(
          'What is one way you enjoy caring for your partner?',
        ),
        if (own != null) ...[
          const Section('My private profile', localize: true),
          _CareDetails(own.data),
          OutlinedButton.icon(
            icon: const Icon(Icons.checklist_outlined),
            label: const LocalizedText('Choose details to share'),
            onPressed: () =>
                page(context, _CareSelection(own: own, shared: myShare)),
          ),
        ],
        if (myShare != null) ...[
          const Section('My shared profile', localize: true),
          _CareDetails(myShare.data),
          if (active != null)
            LocalizedText(
              active.failed
                  ? 'Review your change in Cloud space.'
                  : active.queue.isEmpty
                  ? 'Synced with your partner'
                  : 'Waiting to sync',
            ),
          if (active == null &&
              account?.publishable.any((entry) => entry.id == myShare.id) ==
                  true)
            FilledButton.tonalIcon(
              icon: const Icon(Icons.cloud_upload_outlined),
              label: const LocalizedText('Share profile to cloud'),
              onPressed: () => protect(context, () async {
                if (await confirm(
                  context,
                  'Share these profile details?',
                  'Your paired account can read the details shown in My shared profile.',
                  'Share',
                )) {
                  await account!.publish(myShare.id, myShare.operation);
                }
              }),
            ),
          if (active == null)
            OutlinedButton.icon(
              icon: const Icon(Icons.ios_share),
              label: const LocalizedText('Share selected items'),
              onPressed: () =>
                  page(context, TransferView(selection: [myShare])),
            ),
          TextButton(
            onPressed: () => protect(context, () async {
              if (await confirm(
                context,
                'Remove shared profile?',
                'Saved copies from past exports can remain with the recipient.',
                'Remove',
              )) {
                await world.save(
                  partnerCareKind,
                  myShare.data,
                  id: myShare.id,
                  deleted: true,
                  expectedOperation: myShare.operation,
                );
              }
            }),
            child: const LocalizedText('Remove shared profile'),
          ),
        ],
        const Section('Partner profile', localize: true),
        if (peerShare == null)
          const LocalizedText('Your partner’s chosen details will show here.')
        else
          _CareDetails(peerShare.data),
      ],
    );
  }
}

class _CareDetails extends StatelessWidget {
  const _CareDetails(this.data);
  final Json data;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (index, field) in CareField.values.indexed)
        if (data[field.name] case final String value
            when value.trim().isNotEmpty)
          StaggerIn(
            index: index,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: LocalizedText(field.label),
              subtitle: Text(value),
            ),
          ),
    ],
  );
}

class _CareSelection extends StatefulWidget {
  const _CareSelection({required this.own, required this.shared});
  final Entry own;
  final Entry? shared;

  @override
  State<_CareSelection> createState() => _CareSelectionState();
}

class _CareSelectionState extends State<_CareSelection> {
  late final _selected = CareField.values
      .where(
        (field) =>
            widget.shared?.data.containsKey(field.name) == true &&
            (widget.own.data[field.name] as String? ?? '').trim().isNotEmpty,
      )
      .toSet();
  bool _saving = false;

  Future<void> _save() async {
    if (_saving || _selected.isEmpty) return;
    setState(() => _saving = true);
    await protect(context, () async {
      final world = WorldScope.of(context);
      if (world.entry(widget.own.id)?.operation != widget.own.operation) {
        throw const FormatException(
          'This entry changed. Reopen it to edit the latest version.',
        );
      }
      await world.save(
        partnerCareKind,
        {
          'title': partnerCareTitle,
          for (final field in _selected)
            field.name: widget.own.data[field.name],
        },
        id: widget.shared?.id,
        expectedOperation: widget.shared?.operation,
      );
      if (!mounted) return;
      flyHearts(context);
      Navigator.pop(context);
    });
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.shared?.id;
    final onCloud =
        id != null && CloudScope.maybeOf(context)?.plans?.row(id) != null;
    return Frame(
      title: 'Choose details to share',
      localizeTitle: true,
      children: [
        LocalizedText(
          onCloud
              ? 'Saving these choices updates what your partner can see in the cloud.'
              : 'Only selected details enter your shared profile. Allergies and boundaries can travel in an encrypted file.',
        ),
        for (final field in CareField.values)
          if (widget.own.data[field.name] case final String value
              when value.trim().isNotEmpty)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: LocalizedText(field.label),
              subtitle: Text(value),
              value: _selected.contains(field),
              onChanged: _saving || onCloud && field.sensitive
                  ? null
                  : (checked) => setState(() {
                      if (checked == true) {
                        _selected.add(field);
                      } else {
                        _selected.remove(field);
                      }
                    }),
            ),
        FilledButton(
          onPressed: _selected.isEmpty || _saving ? null : _save,
          child: const LocalizedText('Save shared selection'),
        ),
      ],
    );
  }
}

import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/backup.dart';
import '../core/domain.dart';
import '../core/virtual_gifts.dart';
import 'cloud_space.dart';
import 'design.dart';
import 'forms.dart';
import 'kept.dart';
import 'strings.dart';
import 'transfer.dart';
import 'trash.dart';

Widget _giftEditor({Entry? gift, GiftArtwork artwork = GiftArtwork.bouquet}) =>
    EntryEditor(
      title: gift == null ? 'Write a gift card' : 'Edit gift card',
      kind: virtualGiftKind,
      existing: gift,
      initial: {'title': virtualGiftTitle, 'artwork': artwork.label},
      personal: true,
      fields: [
        Field(
          'artwork',
          'Gift illustration',
          choices: GiftArtwork.values.map((item) => item.label).toList(),
        ),
        const Field('body', 'Optional gift message', lines: 4),
      ],
      normalize: (data) {
        if (!validVirtualGift(data)) {
          throw FormatException('Gift messages can be up to 280 characters.');
        }
        return data;
      },
    );

class VirtualGifts extends StatelessWidget {
  const VirtualGifts({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final gifts = world
        .list(virtualGiftKind)
        .where((item) => validVirtualGift(item.data));
    final mine = gifts.where((item) => item.owner == world.me);
    final received = gifts.where((item) => item.owner != world.me);
    return Frame(
      title: 'Virtual Gifts',
      localizeTitle: true,
      actions: [
        IconButton(
          icon: const Icon(Icons.file_open_outlined),
          tooltip: context.miyoriLabel('Import a gift file'),
          onPressed: () => page(context, const TransferView()),
        ),
      ],
      children: [
        const Section('Choose a gift', localize: true),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 560 ? 4 : 2;
            final tileWidth =
                (constraints.maxWidth - (columns - 1) * 12) / columns;
            return GridView.count(
              crossAxisCount: columns,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              mainAxisExtent: min(tileWidth, 220) + 45,
              physics: const NeverScrollableScrollPhysics(),
              shrinkWrap: true,
              children: [
                for (final artwork in GiftArtwork.values)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.all(6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    onPressed: () async {
                      final gift = await page<Entry>(
                        context,
                        _giftEditor(artwork: artwork),
                      );
                      if (gift != null && context.mounted) {
                        await page(context, VirtualGiftDetail(gift.id));
                      }
                    },
                    child: Column(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox.expand(
                              child: Image.asset(
                                artwork.asset,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(5),
                          child: Text(
                            context.miyoriLabel(artwork.label),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        const Section('My gift cards', localize: true),
        if (mine.isEmpty)
          const LocalizedText('Gift cards you make appear here.'),
        for (final item in mine)
          Kept(id: item.id, child: _GiftLink(item, received: false)),
        const Section('Received gifts', localize: true),
        if (received.isEmpty)
          LocalizedText(
            CloudScope.maybeOf(context)?.paired == true
                ? 'Gifts from your partner arrive here.'
                : 'Open a gift from your partner to keep it here.',
          ),
        for (final item in received)
          Kept(id: item.id, child: _GiftLink(item, received: true)),
      ],
    );
  }
}

class _GiftLink extends StatelessWidget {
  const _GiftLink(this.item, {required this.received});
  final Entry item;
  final bool received;

  @override
  Widget build(BuildContext context) {
    final artwork = GiftArtwork.fromLabel(item.data['artwork'])!;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.asset(artwork.asset, width: 48, height: 48),
      ),
      title: LocalizedText(artwork.label),
      subtitle: LocalizedText(
        received
            ? 'A gift from your partner'
            : item.isPrivate
            ? 'Only for me'
            : 'Ready to send',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => page(context, VirtualGiftDetail(item.id)),
    );
  }
}

class VirtualGiftDetail extends StatefulWidget {
  const VirtualGiftDetail(this.id, {super.key});
  final String id;

  @override
  State<VirtualGiftDetail> createState() => _VirtualGiftDetailState();
}

class _VirtualGiftDetailState extends State<VirtualGiftDetail> {
  final _preview = GlobalKey();
  bool _busy = false;
  bool _unwrapped = false, _opening = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await protect(context, action);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _export() => _run(() async {
    final boundary =
        _preview.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final size = boundary.size;
    final ratio = min(2.5, 3000 / max(size.width, size.height));
    final image = await boundary.toImage(pixelRatio: ratio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) {
      throw const FormatException('Could not export the gift.');
    }
    final temp = await getTemporaryDirectory();
    final card = await File('${temp.path}/miyori-gift-${widget.id}.png')
        .writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    if (mounted) await shareFile(context, card.path);
  });

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final account = CloudScope.maybeOf(context);
    final gift = world.entry(widget.id);
    if (gift == null ||
        gift.kind != virtualGiftKind ||
        gift.deleted ||
        !validVirtualGift(gift.data)) {
      return const Frame(
        title: 'Virtual Gifts',
        localizeTitle: true,
        children: [LocalizedText('This item is unavailable')],
      );
    }
    final artwork = GiftArtwork.fromLabel(gift.data['artwork'])!;
    final plan = account?.plans?.row(gift.id);
    final mine = gift.owner == world.me;
    final labels = context.miyoriLabel;
    return Frame(
      title: 'Virtual Gifts',
      localizeTitle: true,
      actions: [
        if (mine && gift.isPrivate)
          IconButton(
            tooltip: labels('Edit gift card'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: _busy
                ? null
                : () => page(context, _giftEditor(gift: gift)),
          ),
        if (mine)
          IconButton(
            tooltip: labels('Remove gift card'),
            icon: const Icon(Icons.delete_outline),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    if (!await confirm(
                      context,
                      'Remove gift card?',
                      'Copies already exported may still be with your partner.',
                      'Remove',
                    )) {
                      return;
                    }
                    if (!context.mounted) return;
                    await removeAndLeave(
                      context,
                      gift,
                      () => world.save(
                        virtualGiftKind,
                        gift.data,
                        id: gift.id,
                        deleted: true,
                        expectedOperation: gift.operation,
                      ),
                    );
                  }),
          ),
      ],
      children: [
        if (!mine && !_unwrapped)
          Panel(
            tone: CandyTone.rose,
            stitched: true,
            child: Column(
              children: [
                Treasure(
                  kind: TreasureKind.gift,
                  opening: _opening,
                  size: 170,
                  onOpened: () {
                    if (!mounted) return;
                    setState(() => _unwrapped = true);
                    celebrate(context, text: 'A gift for you!');
                  },
                ),
                const SizedBox(height: 12),
                CandyButton(
                  label: const LocalizedText('Open gift'),
                  icon: const Icon(Icons.redeem_rounded),
                  onPressed: _opening
                      ? null
                      : () => setState(() => _opening = true),
                ),
              ],
            ),
          )
        else
          Develop(
            child: RepaintBoundary(
              key: _preview,
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: const Color(0xffffedf1),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AspectRatio(
                      aspectRatio: 1,
                      child: Image.asset(artwork.asset, fit: BoxFit.cover),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LocalizedText(
                            artwork.label,
                            style: const TextStyle(
                              fontFamily: 'Fraunces',
                              fontSize: 24,
                              color: Color(0xff38243d),
                            ),
                          ),
                          if (gift.body.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Text(
                                gift.body,
                                style: const TextStyle(
                                  fontFamily: 'Jakarta',
                                  fontSize: 16,
                                  color: Color(0xff38243d),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 14),
        if (plan != null)
          LocalizedText(
            plan.failed
                ? 'Review your change in Cloud space.'
                : plan.queue.isEmpty
                ? 'Synced with your partner'
                : 'Waiting to sync',
          ),
        if (mine && gift.isPrivate)
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _run(() async {
                    if (!await confirm(
                      context,
                      'Wrap this gift?',
                      'Choose how to send the wrapped card. You can share a copy or send it through your cloud space.',
                      'Wrap gift',
                    )) {
                      return;
                    }
                    await world.save(
                      virtualGiftKind,
                      gift.data,
                      id: gift.id,
                      personal: false,
                      expectedOperation: gift.operation,
                    );
                  }),
            icon: const Icon(Icons.redeem_outlined),
            label: const LocalizedText('Wrap gift'),
          ),
        if (mine && plan == null && canTransfer(gift))
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share selected items'),
            onPressed: _busy
                ? null
                : () => page(context, TransferView(selection: [gift])),
          ),
        if (mine &&
            account?.publishable.any((entry) => entry.id == gift.id) == true)
          OutlinedButton.icon(
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const LocalizedText('Send gift to partner'),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    if (await confirm(
                      context,
                      'Send gift to partner?',
                      'The card and its message will appear in your partner’s gift collection.',
                      'Send gift to partner',
                    )) {
                      await account!.publish(gift.id, gift.operation);
                    }
                  }),
          ),
        if (mine)
          TextButton.icon(
            onPressed: _busy ? null : _export,
            icon: const Icon(Icons.image_outlined),
            label: const LocalizedText('Share image'),
          ),
      ],
    );
  }
}

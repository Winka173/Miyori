import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/backup.dart' show canTransfer;
import '../core/domain.dart';
import '../core/wishlist.dart';
import 'cloud_space.dart';
import 'design.dart';
import 'forms.dart';
import 'kept.dart';
import 'strings.dart';
import 'transfer.dart';
import 'trash.dart';

String _priority(Entry entry) => entry.data['priority'] as String? ?? 'Normal';
String _status(Entry entry) => entry.data['status'] as String? ?? 'Idea';

Widget _wishEditor({Entry? entry, bool shared = false}) => EntryEditor(
  title: entry == null ? 'Add a gift idea' : 'Edit gift idea',
  kind: 'wishlist',
  existing: entry,
  visibility: !shared,
  personal: entry?.isPrivate ?? true,
  media: !shared,
  initial: const {'priority': 'Normal', 'status': 'Idea'},
  fields: const [
    Field('title', 'Gift idea', required: true),
    Field('body', 'Notes', lines: 4),
    Field('link', 'Gift link'),
    Field('budget', 'Budget'),
    Field('priority', 'Priority', choices: wishPriorities),
    Field('status', 'Status', choices: wishStatuses),
  ],
  normalize: (data) {
    final link = (data['link'] as String? ?? '').trim();
    if (link.isNotEmpty && wishLink(link) == null) {
      throw const FormatException('Enter a valid HTTPS link.');
    }
    if ((data['title'] as String).length > 170 ||
        (data['body'] as String? ?? '').length > 12000 ||
        (data['budget'] as String? ?? '').length > 120) {
      throw const FormatException('Shorten the gift name, notes or budget.');
    }
    return {...data, 'link': link};
  },
);

class WishlistView extends StatefulWidget {
  const WishlistView({super.key});

  @override
  State<WishlistView> createState() => _WishlistViewState();
}

class _WishlistViewState extends State<WishlistView> {
  String _query = '';
  String? _statusFilter;
  bool _privateOnly = false;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final all = world.list('wishlist');
    final visible =
        all.where((item) {
          if (_privateOnly && !item.isPrivate) return false;
          if (_statusFilter != null && _status(item) != _statusFilter) {
            return false;
          }
          return '${item.title}\n${item.body}'.toLowerCase().contains(_query);
        }).toList()..sort((a, b) {
          final priority = wishPriorities
              .indexOf(_priority(b))
              .compareTo(wishPriorities.indexOf(_priority(a)));
          return priority != 0 ? priority : b.updated.compareTo(a.updated);
        });
    return Frame(
      title: 'Love Wishlist',
      localizeTitle: true,
      fab: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const LocalizedText('Gift idea'),
        onPressed: () => page(context, _wishEditor()),
      ),
      children: [
        if (all.isNotEmpty) ...[
          TextField(
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              labelText: context.miyoriLabel('Find a gift idea'),
            ),
            onChanged: (text) =>
                setState(() => _query = text.trim().toLowerCase()),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              FilterChip(
                label: const LocalizedText('Private surprises'),
                selected: _privateOnly,
                onSelected: (value) => setState(() => _privateOnly = value),
              ),
              for (final status in wishStatuses)
                FilterChip(
                  label: LocalizedText(status),
                  selected: _statusFilter == status,
                  onSelected: (selected) =>
                      setState(() => _statusFilter = selected ? status : null),
                ),
            ],
          ),
        ],
        if (visible.isEmpty)
          Empty(
            all.isEmpty
                ? 'Little things they’ll love'
                : 'No matching gift ideas',
            all.isEmpty
                ? 'Save a gift idea or start a private surprise.'
                : 'Try a different search or filter.',
            Icons.card_giftcard_outlined,
            localize: true,
            art: all.isEmpty ? './chibi-an-teddy' : null,
          ),
        for (final item in visible)
          Kept(
            id: item.id,
            view: (_query, _statusFilter, _privateOnly),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: item.media.isEmpty
                  ? Icon(
                      item.isPrivate
                          ? Icons.lock_outline
                          : Icons.card_giftcard_outlined,
                    )
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox.square(
                        dimension: 48,
                        child: MediaTile(item, item.media.first),
                      ),
                    ),
              title: Text(item.title),
              subtitle: Text(
                [
                  context.miyoriLabel(_status(item)),
                  if ((item.data['budget'] as String? ?? '').isNotEmpty)
                    item.data['budget'] as String,
                  if (item.isPrivate) context.miyoriLabel('Private'),
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => page(context, WishDetail(item.id)),
            ),
          ),
      ],
    );
  }
}

class WishDetail extends StatelessWidget {
  const WishDetail(this.id, {super.key});

  final String id;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final account = CloudScope.maybeOf(context);
    final item = world.entry(id);
    if (item == null || item.deleted) {
      return const Frame(
        title: 'Gift idea',
        localizeTitle: true,
        children: [
          Empty(
            'This item is unavailable',
            'It may have been removed or stored on another device.',
            Icons.link_off,
            localize: true,
            art: 'error',
          ),
        ],
      );
    }
    final ledger = account?.plans;
    final cloudRow = ledger?.row(id);
    final link = wishLink(item.data['link'] as String? ?? '');
    final budget = item.data['budget'] as String? ?? '';
    final canPublish =
        account?.publishable.any((candidate) => candidate.id == id) == true;
    return Frame(
      title: 'Gift idea',
      localizeTitle: true,
      actions: [
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          tooltip: context.miyoriLabel('Edit gift idea'),
          onPressed: () =>
              page(context, _wishEditor(entry: item, shared: cloudRow != null)),
        ),
        IconButton(
          icon: const Icon(Icons.delete_outline),
          tooltip: context.miyoriLabel('Remove gift idea'),
          onPressed: () => protect(context, () async {
            if (!await confirm(
                  context,
                  'Remove gift idea?',
                  'The idea will be removed from this wishlist.',
                  'Remove',
                ) ||
                !context.mounted) {
              return;
            }
            await removeAndLeave(
              context,
              item,
              () => world.save(
                item.kind,
                item.data,
                id: item.id,
                deleted: true,
                expectedOperation: item.operation,
              ),
            );
          }),
        ),
      ],
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 6),
              Text(
                [
                  context.miyoriLabel(_status(item)),
                  context.miyoriLabel(_priority(item)),
                  if (item.isPrivate) context.miyoriLabel('Private'),
                ].join(' · '),
              ),
              if (budget.isNotEmpty)
                Text('${context.miyoriLabel('Budget')} · $budget'),
              if (item.body.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SelectableText(item.body),
                ),
            ],
          ),
        ),
        for (final photo in item.media)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(height: 225, child: MediaTile(item, photo)),
            ),
          ),
        if (link != null)
          OutlinedButton.icon(
            icon: const Icon(Icons.open_in_new),
            label: Text(
              '${context.miyoriLabel('Open gift link')} · ${link.host}',
            ),
            onPressed: () => protect(context, () async {
              if (!await launchUrl(
                link,
                mode: LaunchMode.externalApplication,
              )) {
                throw const FormatException(
                  'The gift link could not be opened.',
                );
              }
            }),
          ),
        if (canPublish)
          FilledButton.tonalIcon(
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const LocalizedText('Share gift idea to cloud'),
            onPressed: () => protect(context, () async {
              if (await confirm(
                context,
                'Share this gift idea?',
                'Your partner will be able to read and edit this idea on their devices.',
                'Share',
              )) {
                if (!identical(account!.plans, ledger)) {
                  throw const FormatException('Cloud space is unavailable.');
                }
                await account.publish(item.id, item.operation);
              }
            }),
          )
        else if (cloudRow != null)
          LocalizedText(
            cloudRow.failed
                ? 'Review your change in Cloud space.'
                : cloudRow.queue.isNotEmpty
                ? 'Waiting to sync'
                : 'Synced with your partner',
          ),
        if (cloudRow == null && canTransfer(item))
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share selected items'),
            onPressed: () => page(context, TransferView(selection: [item])),
          ),
      ],
    );
  }
}

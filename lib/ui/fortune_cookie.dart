import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import '../core/fortune_cookie.dart';
import 'design.dart';
import 'strings.dart';

class LoveFortuneCookie extends StatefulWidget {
  const LoveFortuneCookie({super.key});

  @override
  State<LoveFortuneCookie> createState() => _LoveFortuneCookieState();
}

class _LoveFortuneCookieState extends State<LoveFortuneCookie> {
  bool _favourites = false;
  bool _daily = true;
  bool _working = false;
  bool _cracking = false;

  Future<void> _update(Future<void> Function() operation) async {
    if (_working) return;
    setState(() => _working = true);
    await protect(context, operation);
    if (mounted) setState(() => _working = false);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final now = DateTime.now();
    final saved = (world.preferences['fortuneFavourites'] as List? ?? const [])
        .whereType<String>()
        .toSet();
    final previous = fortuneWithId(world.preferences['lastFortune']);
    final daily = fortuneForDay(now);
    final reveal = world.preferences['fortuneOpened'] == dayKey(now);
    final current = _daily ? (reveal ? daily : null) : previous;
    final vi = MiyoriStrings.of(context).vi;
    String message(Fortune item) => vi ? item.vi : item.en;

    return Frame(
      title: 'Love Fortune Cookie',
      localizeTitle: true,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const LocalizedText('Messages'),
              selected: !_favourites,
              onSelected: (_) => setState(() => _favourites = false),
            ),
            ChoiceChip(
              label: const LocalizedText('Favorites'),
              selected: _favourites,
              onSelected: (_) => setState(() => _favourites = true),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_favourites && saved.isEmpty)
          const Empty(
            'No saved messages yet',
            'Save the messages you’d like to read again.',
            Icons.bookmark_outline,
            localize: true,
          ),
        if (_favourites)
          for (final item in fortunes.where((item) => saved.contains(item.id)))
            _FortuneCard(
              text: message(item),
              selected: true,
              onFavorite: _working
                  ? null
                  : () => _update(
                      () => world.setting(
                        'fortuneFavourites',
                        (saved..remove(item.id)).toList(),
                      ),
                    ),
            ),
        if (!_favourites) ...[
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            child: current == null
                ? Panel(
                    key: const ValueKey('closed'),
                    tone: CandyTone.butter,
                    stitched: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Treasure(
                            kind: TreasureKind.cookie,
                            opening: _cracking,
                            size: 120,
                            onOpened: () => _update(() async {
                              await world.setting('fortuneOpened', dayKey(now));
                              if (mounted) {
                                setState(() {
                                  _daily = true;
                                  _cracking = false;
                                });
                              }
                            }),
                          ),
                        ),
                        const SizedBox(height: 14),
                        LocalizedText(
                          'A note for today',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 8),
                        const LocalizedText(
                          'Open a small thought to share or keep to yourself.',
                        ),
                      ],
                    ),
                  )
                : _FortuneCard(
                    key: ValueKey(current.id),
                    text: message(current),
                    selected: saved.contains(current.id),
                    onFavorite: _working
                        ? null
                        : () => _update(() {
                            if (!saved.add(current.id)) {
                              saved.remove(current.id);
                            }
                            return world.setting(
                              'fortuneFavourites',
                              saved.toList(),
                            );
                          }),
                  ),
          ),
          const SizedBox(height: 12),
          if (current == null || !_daily)
            FilledButton.icon(
              icon: const Icon(Icons.bakery_dining_outlined),
              label: LocalizedText(
                reveal ? 'Show today’s note' : 'Open today’s note',
              ),
              onPressed: _working || _cracking
                  ? null
                  : current == null
                  ? () => setState(() => _cracking = true)
                  : () => _update(() async {
                      await world.setting('fortuneOpened', dayKey(now));
                      if (mounted) setState(() => _daily = true);
                    }),
            ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: _working
                ? null
                : () => _update(() async {
                    await world.setting(
                      'lastFortune',
                      nextFortune(now, previous?.id).id,
                    );
                    if (mounted) setState(() => _daily = false);
                  }),
            child: const LocalizedText('Open another message'),
          ),
        ],
      ],
    );
  }
}

class _FortuneCard extends StatelessWidget {
  const _FortuneCard({
    super.key,
    required this.text,
    required this.selected,
    this.onFavorite,
  });
  final String text;
  final bool selected;
  final VoidCallback? onFavorite;

  @override
  Widget build(BuildContext context) {
    return Panel(
      tone: CandyTone.lavender,
      stitched: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: TypeText(
              text,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              TextButton.icon(
                icon: Icon(selected ? Icons.bookmark : Icons.bookmark_outline),
                label: LocalizedText(
                  selected ? 'Remove favorite' : 'Add to favorites',
                ),
                onPressed: onFavorite,
              ),
              TextButton.icon(
                icon: const Icon(Icons.ios_share),
                label: const LocalizedText('Share'),
                onPressed: () =>
                    protect(context, () => shareText(context, text)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

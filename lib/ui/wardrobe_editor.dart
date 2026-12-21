import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import 'design.dart';
import 'haptics.dart';
import 'strings.dart';
import 'wardrobe.dart';

/// Wardrobe controls for one avatar map: hair, skin, costume, outfit colour,
/// pattern and the three accessory slots. Changes go through [onChange]
/// (`null` removes a key); premium items call [onLocked] instead when
/// [premium] is off.
class WardrobeEditor extends StatelessWidget {
  const WardrobeEditor({
    super.key,
    required this.config,
    required this.onChange,
    required this.premium,
    required this.onLocked,
  });

  final Json config;
  final void Function(String key, Object? value) onChange;
  final bool premium;
  final VoidCallback onLocked;

  @override
  Widget build(BuildContext context) {
    final hair = (config['hair'] as num?)?.toInt() ?? 0;
    final longHair = const {2, 3, 4}.contains(hair);
    final skin = (config['skin'] as num?)?.toInt() ?? 2;
    final costume = costumeOf(config);
    final clothes = (config['clothes'] as num?)?.toInt() ?? (longHair ? 4 : 3);
    final pattern = patternOf(config);
    final ink = (config['patternInk'] as num?)?.toInt() ?? 0;
    final who = longHair ? 'minh' : 'an';
    void change(String key, Object? value) {
      MiyoriFeedback.selection(context);
      onChange(key, value);
    }

    void pick(bool locked, VoidCallback apply) =>
        locked && !premium ? onLocked() : apply();

    Widget row(List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Wrap(spacing: 8, runSpacing: 8, children: children),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Section('Hair', localize: true),
        row([
          for (final (value, label) in const [
            (0, 'Short hair'),
            (2, 'Long hair'),
          ])
            ChoiceChip(
              label: LocalizedText(label),
              selected: longHair == (value == 2),
              onSelected: (_) => change('hair', value),
            ),
        ]),
        const Section('Skin tone', localize: true),
        row([
          for (var i = 0; i < Chibi.skins.length; i++)
            _Swatch(
              color: Chibi.skins[i],
              label: '${context.miyoriLabel('Skin tone')} ${i + 1}',
              selected: skin == i,
              onTap: () => change('skin', i),
            ),
        ]),
        const Section('Outfit', localize: true),
        _OutfitPicker(
          who: who,
          costume: costume,
          premium: premium,
          onPick: (item) => item == null
              ? change('costume', null)
              : pick(item.premium, () => change('costume', item.id)),
        ),
        if (costume == null) ...[
          const Section('Outfit colour', localize: true),
          row([
            for (var i = 0; i < outfitColors.length; i++)
              _Swatch(
                color: outfitColors[i].$2,
                label: context.miyoriLabel(outfitColors[i].$1),
                selected: clothes == i,
                onTap: () => change('clothes', i),
              ),
          ]),
          const Section('Pattern', localize: true),
          row([
            for (final (id, label) in chibiPatterns)
              _Tile(
                label: label,
                selected: pattern == id,
                onTap: () => change('pattern', id == 'none' ? null : id),
                child: CustomPaint(
                  painter: _PatternSample(
                    outfitColors[clothes.clamp(0, outfitColors.length - 1)].$2,
                    id,
                    patternInks[ink.clamp(0, patternInks.length - 1)].$2,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
          ]),
          if (pattern != 'none') ...[
            const Section('Pattern colour', localize: true),
            row([
              for (var i = 0; i < patternInks.length; i++)
                _Swatch(
                  color: patternInks[i].$2,
                  label: context.miyoriLabel(patternInks[i].$1),
                  selected: ink == i,
                  onTap: () => change('patternInk', i),
                ),
            ]),
          ],
        ],
        for (final slot in WearSlot.values) ...[
          Section(slot.label, localize: true),
          row([
            _Tile(
              label: 'None',
              selected: wearOf(config, slot) == null,
              onTap: () => change(slot.key, null),
              child: Icon(
                Icons.block,
                color: KeoBong.muted.withValues(alpha: .7),
              ),
            ),
            for (final wear in wears.where((w) => w.slot == slot))
              _Tile(
                label: wear.label,
                selected: wearOf(config, slot)?.id == wear.id,
                locked: wear.premium && !premium,
                onTap: () =>
                    pick(wear.premium, () => change(slot.key, wear.id)),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Image.asset(wear.asset, cacheWidth: 140),
                ),
              ),
          ]),
        ],
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: label,
      child: InkResponse(
        onTap: onTap,
        radius: 26,
        child: AnimatedContainer(
          duration: KeoBong.still(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected
                  ? KeoBong.strawberry
                  : KeoBong.line.withValues(alpha: .25),
              width: selected ? 3.5 : 1.5,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: KeoBong.strawberry.withValues(alpha: .3),
                      blurRadius: 8,
                    ),
                  ]
                : null,
          ),
          child: selected
              ? Icon(
                  Icons.check,
                  size: 20,
                  color: color.computeLuminance() > .45
                      ? KeoBong.ink
                      : Colors.white,
                )
              : null,
        ),
      ),
    ),
  );
}

/// Costume tiles one [CostumeGroup] at a time (Everyday first), opening on
/// the group of the costume being worn.
class _OutfitPicker extends StatefulWidget {
  const _OutfitPicker({
    required this.who,
    required this.costume,
    required this.premium,
    required this.onPick,
  });
  final String who;
  final Costume? costume;
  final bool premium;
  final void Function(Costume?) onPick;

  @override
  State<_OutfitPicker> createState() => _OutfitPickerState();
}

class _OutfitPickerState extends State<_OutfitPicker> {
  late CostumeGroup _group = widget.costume?.group ?? CostumeGroup.everyday;

  @override
  void didUpdateWidget(_OutfitPicker old) {
    super.didUpdateWidget(old);
    // Follow outfit changes made elsewhere (Surprise me) so the worn costume
    // stays visible.
    final group = widget.costume?.group;
    if (group != null && widget.costume?.id != old.costume?.id) {
      _group = group;
    }
  }

  @override
  Widget build(BuildContext context) {
    final who = widget.who;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              for (final group in CostumeGroup.values)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: LocalizedText(group.label),
                    selected: _group == group,
                    onSelected: (_) => setState(() => _group = group),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_group == CostumeGroup.everyday)
                _Tile(
                  label: 'Classic',
                  selected: widget.costume == null,
                  onTap: () => widget.onPick(null),
                  child: Image.asset(
                    'assets/illustrations/keobong/chibi-$who-bust-smile.webp',
                    cacheWidth: 160,
                  ),
                ),
              for (final item in costumes)
                if (item.group == _group)
                  _Tile(
                    label: item.label,
                    selected: widget.costume?.id == item.id,
                    locked: item.premium && !widget.premium,
                    onTap: () => widget.onPick(item),
                    child: Image.asset(
                      'assets/illustrations/keobong/chibi-$who-${item.id}-bust-smile.webp',
                      cacheWidth: 160,
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
    this.locked = false,
  });
  final String label;
  final bool selected, locked;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final text = context.miyoriLabel(label);
    return Semantics(
      button: true,
      selected: selected,
      label: locked ? '$text, ${context.miyoriLabel('Premium')}' : text,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 76,
          child: Column(
            children: [
              AnimatedContainer(
                duration: KeoBong.still(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                width: 68,
                height: 68,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: KeoBong.cream,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected
                        ? KeoBong.strawberry
                        : KeoBong.line.withValues(alpha: .18),
                    width: selected ? 3 : 1.5,
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Center(child: child),
                    if (locked)
                      const Positioned(
                        right: 4,
                        top: 4,
                        child: Icon(Icons.lock, size: 15, color: KeoBong.muted),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                text,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.15,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A swatch of fabric: the outfit colour with the pattern tiled over it.
class _PatternSample extends CustomPainter {
  _PatternSample(this.base, this.pattern, this.ink);
  final Color base, ink;
  final String pattern;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    const scale = .6;
    canvas.scale(scale);
    for (var y = 0.0; y < size.height / scale; y += 48) {
      for (var x = 0.0; x < size.width / scale; x += 48) {
        canvas.save();
        canvas.translate(x, y);
        paintPatternTile(canvas, pattern, ink);
        canvas.restore();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PatternSample old) =>
      old.base != base || old.pattern != pattern || old.ink != ink;
}

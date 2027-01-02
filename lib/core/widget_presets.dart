import 'domain.dart';
import 'widget_snapshot.dart';

/// Widget Studio styles, templates and saved presets.
///
/// A [WidgetStyle] is published inside each widget's snapshot row under the
/// optional `style` key. Older native layouts ignore it. A style carries no
/// personal content: only design tokens and two privacy switches that can
/// make a widget more private, never less.

enum WidgetPalette {
  classic('Classic'),
  strawberry('Strawberry Love'),
  cherry('Cherry Pop'),
  sunshine('Sunshine'),
  grape('Grape Dream'),
  bubble('Bubble Sky'),
  matcha('Matcha Love'),
  peach('Peach Kiss'),
  midnight('Midnight Galaxy'),
  paper('Paper');

  const WidgetPalette(this.label);
  final String label;
}

/// Colours of one palette, mirrored by `MiyoriWidget.kt` and the
/// `widget_bg_*.xml` drawables. Every text colour passes WCAG AA (4.5:1)
/// against both gradient stops. `classic` follows the system theme instead.
class WidgetColors {
  const WidgetColors(
    this.top,
    this.bottom,
    this.edge,
    this.heading,
    this.primary,
    this.secondary,
  );
  final int top, bottom, edge, heading, primary, secondary;
}

const widgetPaletteColors = <WidgetPalette, WidgetColors>{
  WidgetPalette.classic: WidgetColors(
    0xFFFFFFFF,
    0xFFFFF6F3,
    0xFFE79AB0,
    0xFFB8345A,
    0xFF4A2C33,
    0xFF6E4A54,
  ),
  WidgetPalette.strawberry: WidgetColors(
    0xFFFDE3E9,
    0xFFF9CFDA,
    0xFFE79AB0,
    0xFFA02C4E,
    0xFF4A2C33,
    0xFF62323F,
  ),
  WidgetPalette.cherry: WidgetColors(
    0xFFFFDDE2,
    0xFFFFC4CE,
    0xFFD94A64,
    0xFF8E1534,
    0xFF4A1622,
    0xFF5F1F2D,
  ),
  WidgetPalette.sunshine: WidgetColors(
    0xFFFFF4C9,
    0xFFFFE597,
    0xFFE5C366,
    0xFF6E4A00,
    0xFF3F2F05,
    0xFF54420F,
  ),
  WidgetPalette.grape: WidgetColors(
    0xFFEFE3FF,
    0xFFDDCBFF,
    0xFFBCA6EC,
    0xFF52339A,
    0xFF2E1F52,
    0xFF46336E,
  ),
  WidgetPalette.bubble: WidgetColors(
    0xFFE1F0FF,
    0xFFC4E0FB,
    0xFF9CC2E6,
    0xFF1B5590,
    0xFF16304D,
    0xFF2A4A6B,
  ),
  WidgetPalette.matcha: WidgetColors(
    0xFFE7F6E0,
    0xFFCBEBC1,
    0xFFA7D29C,
    0xFF2A6125,
    0xFF22381F,
    0xFF33502E,
  ),
  WidgetPalette.peach: WidgetColors(
    0xFFFFE8DA,
    0xFFFFD3BA,
    0xFFF0A27E,
    0xFF8A3727,
    0xFF4A2418,
    0xFF66382A,
  ),
  WidgetPalette.midnight: WidgetColors(
    0xFF322858,
    0xFF211B36,
    0xFF120E22,
    0xFFFFC94D,
    0xFFFFF6F3,
    0xFFE3D7FF,
  ),
  WidgetPalette.paper: WidgetColors(
    0xFFFFFDF8,
    0xFFFFF4E8,
    0xFFE2D3BF,
    0xFF7A5560,
    0xFF4A2C33,
    0xFF5E474D,
  ),
};

enum WidgetLayout { classic, centered }

enum WidgetTextSize { small, medium, large }

enum WidgetSticker { none, heart, star, sparkle, cloud, strawberry, daisy }

enum WidgetCorner { topEnd, topStart, bottomEnd, bottomStart }

enum WidgetArt { none, clouds, hill }

/// Which picture a widget shows. `standard` keeps the widget's own picture
/// (memory photo or couple art), `none` hides it, `avatar` and `memory`
/// borrow the couple art or the highlighted memory photo. Pictures still
/// appear only when "Show photos and avatars" is on and app lock is off.
enum WidgetPhoto { standard, none, avatar, memory }

T _parse<T extends Enum>(List<T> values, Object? value, T fallback) =>
    values.where((item) => item.name == value).firstOrNull ?? fallback;

class WidgetStyle {
  const WidgetStyle({
    this.palette = WidgetPalette.classic,
    this.layout = WidgetLayout.classic,
    this.size = WidgetTextSize.medium,
    this.sticker = WidgetSticker.none,
    this.corner = WidgetCorner.topEnd,
    this.art = WidgetArt.none,
    this.photo = WidgetPhoto.standard,
    this.compact = false,
    this.private = false,
  });

  factory WidgetStyle.fromJson(Json json) => WidgetStyle(
    palette: _parse(WidgetPalette.values, json['palette'], .classic),
    layout: _parse(WidgetLayout.values, json['layout'], .classic),
    size: _parse(WidgetTextSize.values, json['size'], .medium),
    sticker: _parse(WidgetSticker.values, json['sticker'], .none),
    corner: _parse(WidgetCorner.values, json['corner'], .topEnd),
    art: _parse(WidgetArt.values, json['art'], .none),
    photo: _parse(WidgetPhoto.values, json['photo'], .standard),
    compact: json['compact'] == true,
    private: json['private'] == true,
  );

  final WidgetPalette palette;
  final WidgetLayout layout;
  final WidgetTextSize size;
  final WidgetSticker sticker;
  final WidgetCorner corner;
  final WidgetArt art;
  final WidgetPhoto photo;

  /// Forces the small layout on every placed copy of this widget.
  final bool compact;

  /// Hides titles, names and pictures on every placed copy, as the per-widget
  /// "Keep this widget private" switch does.
  final bool private;

  bool get isDefault => this == const WidgetStyle();

  WidgetStyle copyWith({
    WidgetPalette? palette,
    WidgetLayout? layout,
    WidgetTextSize? size,
    WidgetSticker? sticker,
    WidgetCorner? corner,
    WidgetArt? art,
    WidgetPhoto? photo,
    bool? compact,
    bool? private,
  }) => WidgetStyle(
    palette: palette ?? this.palette,
    layout: layout ?? this.layout,
    size: size ?? this.size,
    sticker: sticker ?? this.sticker,
    corner: corner ?? this.corner,
    art: art ?? this.art,
    photo: photo ?? this.photo,
    compact: compact ?? this.compact,
    private: private ?? this.private,
  );

  Json toJson() => {
    'palette': palette.name,
    'layout': layout.name,
    'size': size.name,
    'sticker': sticker.name,
    'corner': corner.name,
    'art': art.name,
    'photo': photo.name,
    'compact': compact,
    'private': private,
  };

  @override
  bool operator ==(Object other) =>
      other is WidgetStyle &&
      other.palette == palette &&
      other.layout == layout &&
      other.size == size &&
      other.sticker == sticker &&
      other.corner == corner &&
      other.art == art &&
      other.photo == photo &&
      other.compact == compact &&
      other.private == private;

  @override
  int get hashCode => Object.hash(
    palette,
    layout,
    size,
    sticker,
    corner,
    art,
    photo,
    compact,
    private,
  );
}

bool _member(List<Enum> values, Object? value) =>
    value is String && values.any((item) => item.name == value);

/// Strict check for a stored style. Unknown keys are rejected so a style can
/// never smuggle content into the widget snapshot.
bool validWidgetStyle(Object? value) {
  if (value is! Map) return false;
  const allowed = {
    'palette',
    'layout',
    'size',
    'sticker',
    'corner',
    'art',
    'photo',
    'compact',
    'private',
  };
  if (value.keys.any((key) => !allowed.contains(key))) return false;
  bool optional(String key, List<Enum> values) =>
      !value.containsKey(key) || _member(values, value[key]);
  bool flag(String key) => !value.containsKey(key) || value[key] is bool;
  return optional('palette', WidgetPalette.values) &&
      optional('layout', WidgetLayout.values) &&
      optional('size', WidgetTextSize.values) &&
      optional('sticker', WidgetSticker.values) &&
      optional('corner', WidgetCorner.values) &&
      optional('art', WidgetArt.values) &&
      optional('photo', WidgetPhoto.values) &&
      flag('compact') &&
      flag('private');
}

/// A named starting point in the Studio gallery.
class WidgetTemplate {
  const WidgetTemplate(this.id, this.name, this.style);
  final String id, name;
  final WidgetStyle style;

  /// What makes a template look different beyond its colours and text size.
  /// Templates with the same key are colour variants of each other.
  String get structure => [
    style.layout.name,
    style.art.name,
    style.sticker == WidgetSticker.none
        ? 'plain'
        : '${style.sticker.name}@${style.corner.name}',
    style.photo == WidgetPhoto.none ? 'nophoto' : 'photo',
  ].join('/');
}

const widgetTemplates = [
  WidgetTemplate(
    'strawberry-love',
    'Strawberry Love',
    WidgetStyle(palette: .strawberry, sticker: .strawberry),
  ),
  WidgetTemplate(
    'strawberry-hill',
    'Strawberry Picnic',
    WidgetStyle(palette: .strawberry, layout: .centered, art: .hill),
  ),
  WidgetTemplate(
    'cherry-pop',
    'Cherry Pop',
    WidgetStyle(
      palette: .cherry,
      size: .large,
      sticker: .heart,
      corner: .bottomEnd,
    ),
  ),
  WidgetTemplate(
    'cherry-centered',
    'Cherry Kiss',
    WidgetStyle(palette: .cherry, layout: .centered, sticker: .heart),
  ),
  WidgetTemplate(
    'sunshine',
    'Sunshine',
    WidgetStyle(palette: .sunshine, sticker: .sparkle, corner: .topStart),
  ),
  WidgetTemplate(
    'sunshine-meadow',
    'Sunshine Meadow',
    WidgetStyle(
      palette: .sunshine,
      art: .hill,
      sticker: .daisy,
      corner: .topEnd,
    ),
  ),
  WidgetTemplate(
    'grape-dream',
    'Grape Dream',
    WidgetStyle(palette: .grape, layout: .centered, sticker: .star),
  ),
  WidgetTemplate(
    'grape-clouds',
    'Grape Clouds',
    WidgetStyle(palette: .grape, art: .clouds),
  ),
  WidgetTemplate(
    'bubble-sky',
    'Bubble Sky',
    WidgetStyle(palette: .bubble, art: .clouds, sticker: .heart),
  ),
  WidgetTemplate(
    'bubble-centered',
    'Bubble Float',
    WidgetStyle(palette: .bubble, layout: .centered, art: .clouds),
  ),
  WidgetTemplate(
    'matcha-love',
    'Matcha Love',
    WidgetStyle(palette: .matcha, art: .hill),
  ),
  WidgetTemplate(
    'matcha-garden',
    'Matcha Garden',
    WidgetStyle(
      palette: .matcha,
      layout: .centered,
      sticker: .daisy,
      corner: .bottomStart,
    ),
  ),
  WidgetTemplate(
    'peach-kiss',
    'Peach Kiss',
    WidgetStyle(
      palette: .peach,
      sticker: .heart,
      corner: .bottomStart,
      size: .large,
    ),
  ),
  WidgetTemplate(
    'peach-sunset',
    'Peach Sunset',
    WidgetStyle(palette: .peach, layout: .centered, art: .hill),
  ),
  WidgetTemplate(
    'midnight-galaxy',
    'Midnight Galaxy',
    WidgetStyle(palette: .midnight, sticker: .star, corner: .topStart),
  ),
  WidgetTemplate(
    'midnight-centered',
    'Starry Night',
    WidgetStyle(
      palette: .midnight,
      layout: .centered,
      sticker: .sparkle,
      size: .large,
    ),
  ),
  WidgetTemplate(
    'polaroid',
    'Instant photo',
    WidgetStyle(palette: .paper, layout: .centered, photo: .memory),
  ),
  WidgetTemplate(
    'scrapbook',
    'Scrapbook',
    WidgetStyle(
      palette: .paper,
      sticker: .strawberry,
      corner: .bottomEnd,
      photo: .memory,
    ),
  ),
  WidgetTemplate(
    'stationery',
    'Handwritten Stationery',
    WidgetStyle(palette: .paper, size: .small, sticker: .daisy),
  ),
  WidgetTemplate(
    'floral',
    'Floral',
    WidgetStyle(palette: .strawberry, art: .hill, sticker: .daisy),
  ),
  WidgetTemplate(
    'minimal',
    'Minimal',
    WidgetStyle(palette: .paper, photo: .none),
  ),
  WidgetTemplate(
    'minimal-centered',
    'Minimal Centered',
    WidgetStyle(palette: .paper, layout: .centered, photo: .none),
  ),
  WidgetTemplate(
    'mascot',
    'Mascot',
    WidgetStyle(palette: .bubble, art: .hill, photo: .avatar),
  ),
  WidgetTemplate(
    'mascot-centered',
    'Mascot Hug',
    WidgetStyle(
      palette: .peach,
      layout: .centered,
      photo: .avatar,
      sticker: .heart,
    ),
  ),
  WidgetTemplate(
    'photo-first',
    'Photo First',
    WidgetStyle(palette: .midnight, photo: .memory, size: .small),
  ),
  WidgetTemplate(
    'cloud-nap',
    'Cloud Nap',
    WidgetStyle(
      palette: .bubble,
      sticker: .cloud,
      corner: .bottomEnd,
      size: .small,
    ),
  ),
  WidgetTemplate(
    'private-glance',
    'Private Glance',
    WidgetStyle(palette: .grape, private: true, photo: .none),
  ),
  WidgetTemplate(
    'tiny-heart',
    'Tiny Heart',
    WidgetStyle(
      palette: .cherry,
      compact: true,
      sticker: .heart,
      corner: .topStart,
    ),
  ),
];

/// How many templates differ in structure, not only in colour or text size.
int get distinctWidgetTemplates =>
    widgetTemplates.map((template) => template.structure).toSet().length;

const widgetPresetsKey = 'widgetPresets';
const widgetPresetLimit = 24;
const widgetPresetNameLimit = 40;

/// The preference that holds the active style for one widget type.
String widgetStyleKey(WidgetSurface surface) => 'widgetStyle/${surface.name}';

/// A saved Studio design: a name, the widget type and its style.
class WidgetPreset {
  const WidgetPreset({
    required this.id,
    required this.name,
    required this.surface,
    required this.style,
  });

  final String id, name;
  final WidgetSurface surface;
  final WidgetStyle style;

  static WidgetPreset? tryParse(Object? value) {
    if (!validWidgetPreset(value)) return null;
    final json = value as Map;
    return WidgetPreset(
      id: json['id'] as String,
      name: json['name'] as String,
      surface: WidgetSurface.values.byName(json['surface'] as String),
      style: WidgetStyle.fromJson(Json.from(json['style'] as Map)),
    );
  }

  Json toJson() => {
    'id': id,
    'name': name,
    'surface': surface.name,
    'style': style.toJson(),
  };
}

final _presetId = RegExp(r'^[a-f0-9-]{36}$');

bool validWidgetPreset(Object? value) {
  if (value is! Map) return false;
  final id = value['id'], name = value['name'], surface = value['surface'];
  return id is String &&
      _presetId.hasMatch(id) &&
      name is String &&
      name.trim().isNotEmpty &&
      name.length <= widgetPresetNameLimit &&
      surface is String &&
      WidgetSurface.values.any((item) => item.name == surface) &&
      validWidgetStyle(value['style']);
}

/// Saved presets, skipping anything malformed.
List<WidgetPreset> readWidgetPresets(Object? stored) => [
  if (stored is List)
    for (final item in stored.take(widgetPresetLimit))
      ?WidgetPreset.tryParse(item),
];

/// Adds or replaces [preset] (matched by id), newest first, bounded.
List<Json> savedWidgetPresets(Object? stored, WidgetPreset preset) {
  final name = preset.name.trim();
  if (name.isEmpty || name.length > widgetPresetNameLimit) {
    throw const FormatException('Use a preset name of 1 to 40 characters.');
  }
  final rest = readWidgetPresets(stored).where((item) => item.id != preset.id);
  if (rest.length >= widgetPresetLimit) {
    throw const FormatException('You can keep up to 24 presets.');
  }
  return [
    WidgetPreset(
      id: preset.id,
      name: name,
      surface: preset.surface,
      style: preset.style,
    ).toJson(),
    for (final item in rest) item.toJson(),
  ];
}

List<Json> removedWidgetPreset(Object? stored, String id) => [
  for (final item in readWidgetPresets(stored))
    if (item.id != id) item.toJson(),
];

/// The active style for [surface], or null for the original look.
WidgetStyle? widgetStyleFor(Json preferences, WidgetSurface surface) {
  final stored = preferences[widgetStyleKey(surface)];
  if (!validWidgetStyle(stored)) return null;
  final style = WidgetStyle.fromJson(Json.from(stored as Map));
  return style.isDefault ? null : style;
}

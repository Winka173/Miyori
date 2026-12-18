import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'chibi_anchors.dart';
import 'wardrobe_data.dart';

/// Chibi wardrobe: outfit colours, code-drawn patterns, Codex-painted
/// accessories placed on per-frame head anchors, and full costumes.
///
/// Avatar map keys (all optional): `clothes` (index into [outfitColors]),
/// `pattern` (a [chibiPatterns] id), `patternInk` (index into
/// [patternInks]), `costume` (a [costumes] id), and one accessory id per
/// slot: `wearHead`, `wearFace`, `wearNeck` (not `face`: the vector
/// portrait already stores its face shape there).

/// Outfit colours. The first five are the original avatar choices, so stored
/// avatars keep their colour.
const outfitColors = <(String, Color)>[
  ('Orchid', Color(0xffc9b6f2)),
  ('Apricot', Color(0xffffc9a8)),
  ('Sage', Color(0xffbfe3b6)),
  ('Denim', Color(0xffa9d3f5)),
  ('Evening', Color(0xfff7b7c3)),
  ('Butter', Color(0xffffe08a)),
  ('Bubblegum', Color(0xffff9db2)),
  ('Strawberry', Color(0xffde4a74)),
  ('Cherry', Color(0xffe85d5d)),
  ('Tangerine', Color(0xffff9f5a)),
  ('Lemon', Color(0xfffff3b0)),
  ('Mint', Color(0xff9be0c8)),
  ('Teal', Color(0xff5fb7a4)),
  ('Olive', Color(0xff8fb36b)),
  ('Sky', Color(0xff7fc8f8)),
  ('Cobalt', Color(0xff4a78c2)),
  ('Navy', Color(0xff2f3e6b)),
  ('Violet', Color(0xff9b7ede)),
  ('Lilac', Color(0xffe6d7ff)),
  ('Rose', Color(0xfff4a6d7)),
  ('White', Color(0xffffffff)),
  ('Cloud grey', Color(0xffd9d9d9)),
  ('Charcoal', Color(0xff4a4a55)),
  ('Black', Color(0xff2b2b2b)),
];

const chibiPatterns = <(String, String)>[
  ('none', 'Plain'),
  ('stripes', 'Stripes'),
  ('pinstripes', 'Pinstripes'),
  ('diagonal', 'Diagonal'),
  ('dots', 'Dots'),
  ('polka', 'Polka'),
  ('hearts', 'Hearts'),
  ('stars', 'Stars'),
  ('gingham', 'Gingham'),
  ('checker', 'Checker'),
  ('plaid', 'Plaid'),
  ('zigzag', 'Zigzag'),
  ('waves', 'Waves'),
  ('flowers', 'Flowers'),
  ('sparkles', 'Sparkles'),
];

const patternInks = <(String, Color)>[
  ('White', Color(0xffffffff)),
  ('Strawberry', Color(0xffde4a74)),
  ('Sky', Color(0xff7fc8f8)),
  ('Mint', Color(0xff8fd9b6)),
  ('Lavender', Color(0xffb39ae8)),
  ('Butter', Color(0xffffd45c)),
  ('Cocoa', Color(0xff6b3f33)),
  ('Navy', Color(0xff2f3e6b)),
];

enum CostumeGroup {
  everyday('Everyday'),
  outings('Outings'),
  home('Sleep & home'),
  occasions('Occasions'),
  world('Around the world'),
  active('Sports & jobs');

  const CostumeGroup(this.label);
  final String label;
}

class Costume {
  const Costume(
    this.id,
    this.label, {
    this.premium = false,
    this.group = CostumeGroup.everyday,
  });
  final String id, label;
  final bool premium;
  final CostumeGroup group;
}

/// Hand-drawn outfits with their own art (standing idle and busts), grouped
/// for the picker. Only costumes drawn for both characters are listed
/// (docs/art-direction-keobong.md §4.2b).
const costumes = [
  // Everyday casual, first because it is what most couples wear.
  Costume('tee', 'Basic tee'),
  Costume('couple', 'Couple tee'),
  Costume('hoodie', 'Hoodie'),
  Costume('denim', 'Denim day'),
  Costume('stripes', 'Breton stripes'),
  Costume('flannel', 'Flannel'),
  Costume('polo', 'Polo'),
  Costume('sweats', 'Sweatshirt'),
  Costume('summer', 'Summer day'),
  Costume('street', 'Streetwear'),
  Costume('bomber', 'Bomber jacket'),
  Costume('leather', 'Leather jacket'),
  Costume('cozy', 'Cozy knit'),
  Costume('autumn', 'Autumn layers'),
  Costume('campus', 'Campus'),
  Costume('overalls', 'Overalls'),
  Costume('date', 'Date night'),
  Costume('winter', 'Winter coat'),
  Costume('western', 'Western'),
  Costume('sailor', 'Sailor suit'),
  // Beach, mountains and days out.
  Costume('beach', 'Beach day', group: CostumeGroup.outings),
  Costume('surf', 'Surf', group: CostumeGroup.outings),
  Costume('resort', 'Resort', group: CostumeGroup.outings),
  Costume('bikini', 'Swim day', group: CostumeGroup.outings),
  Costume('swimsuit', 'Swimsuit', group: CostumeGroup.outings),
  Costume('retroswim', 'Retro swim', group: CostumeGroup.outings),
  Costume('poolfloat', 'Pool float', group: CostumeGroup.outings),
  Costume('hiking', 'Hiking', group: CostumeGroup.outings),
  Costume('trek', 'Mountain trek', group: CostumeGroup.outings),
  Costume('camping', 'Camping', group: CostumeGroup.outings),
  Costume('picnic', 'Picnic', group: CostumeGroup.outings),
  Costume('travel', 'Travel day', group: CostumeGroup.outings),
  Costume('festival', 'Festival', group: CostumeGroup.outings),
  Costume('cycling', 'Cycling', group: CostumeGroup.outings),
  Costume('garden', 'Gardening', group: CostumeGroup.outings),
  Costume('safari', 'Safari', group: CostumeGroup.outings),
  Costume('rain', 'Rainy day', group: CostumeGroup.outings),
  Costume('ski', 'Ski trip', group: CostumeGroup.outings, premium: true),
  // Sleep and home.
  Costume('pajamas', 'Pajamas', group: CostumeGroup.home),
  Costume('onesie', 'Animal onesie', group: CostumeGroup.home),
  Costume('robe', 'Bathrobe', group: CostumeGroup.home),
  Costume('lounge', 'Loungewear', group: CostumeGroup.home),
  Costume('kitchen', 'Home cooking', group: CostumeGroup.home),
  // Occasions.
  Costume('party', 'Party', group: CostumeGroup.occasions, premium: true),
  Costume('office', 'Office', group: CostumeGroup.occasions),
  Costume('wedding', 'Wedding', group: CostumeGroup.occasions, premium: true),
  Costume('xmas', 'Christmas', group: CostumeGroup.occasions, premium: true),
  Costume(
    'halloween',
    'Halloween',
    group: CostumeGroup.occasions,
    premium: true,
  ),
  Costume('stage', 'Stage star', group: CostumeGroup.occasions, premium: true),
  Costume(
    'royal',
    'Prince & princess',
    group: CostumeGroup.occasions,
    premium: true,
  ),
  // Traditional dress from around the world.
  Costume('aodai', 'Áo dài', group: CostumeGroup.world, premium: true),
  Costume('yukata', 'Yukata', group: CostumeGroup.world),
  Costume('hanbok', 'Hanbok', group: CostumeGroup.world),
  Costume('qipao', 'Qipao & tang suit', group: CostumeGroup.world),
  Costume('kurta', 'Kurta & sari', group: CostumeGroup.world),
  Costume('dirndl', 'Dirndl & lederhosen', group: CostumeGroup.world),
  Costume('kilt', 'Kilt', group: CostumeGroup.world),
  Costume('mexico', 'Guayabera & folklórico', group: CostumeGroup.world),
  Costume('aloha', 'Aloha', group: CostumeGroup.world),
  Costume('ankara', 'Dashiki & ankara', group: CostumeGroup.world),
  Costume('thai', 'Chut thai', group: CostumeGroup.world),
  Costume('batik', 'Batik & kebaya', group: CostumeGroup.world),
  Costume('barong', 'Barong & Filipiniana', group: CostumeGroup.world),
  Costume('vyshyvanka', 'Vyshyvanka', group: CostumeGroup.world),
  // Sports and jobs.
  Costume('sporty', 'Tracksuit', group: CostumeGroup.active),
  Costume('yoga', 'Yoga', group: CostumeGroup.active),
  Costume('soccer', 'Football', group: CostumeGroup.active),
  Costume('tennis', 'Tennis', group: CostumeGroup.active),
  Costume('gym', 'Gym', group: CostumeGroup.active),
  Costume('chef', 'Chef', group: CostumeGroup.active),
  Costume('doctor', 'Doctor', group: CostumeGroup.active),
  Costume('astronaut', 'Astronaut', group: CostumeGroup.active, premium: true),
];

enum WearSlot {
  head('wearHead', 'Hats & hair'),
  face('wearFace', 'Glasses & face'),
  neck('wearNeck', 'Neck');

  const WearSlot(this.key, this.label);

  /// Avatar map key holding the accessory id.
  final String key;
  final String label;
}

/// Where an accessory hangs: the hair top, the face centre or the chin.
enum WearRef { top, face, chin }

/// One accessory. It is [k] face widths wide, centred on the face, and its
/// image point at height fraction [ay] sits [dy] face heights from [ref].
class Wear {
  const Wear(
    this.id,
    this.label,
    this.slot, {
    required this.ref,
    this.k = 1.2,
    this.dy = 0,
    this.ay = 1,
    this.premium = false,
  });
  final String id, label;
  final WearSlot slot;
  final WearRef ref;
  final double k, dy, ay;
  final bool premium;

  String get asset => 'assets/illustrations/keobong/wardrobe/acc-$id.webp';
  double get aspect => wearAspects[id] ?? 1;
  String get key => slot.key;
}

const _hat = WearRef.top;
const wears = <Wear>[
  // Hats that cover the head: brim near the hairline.
  Wear('beanie', 'Beanie', WearSlot.head, ref: _hat, k: 1.1, dy: 0.95),
  Wear('bucket', 'Bucket hat', WearSlot.head, ref: _hat, k: 1.24, dy: 0.98),
  Wear('beret', 'Beret', WearSlot.head, ref: _hat, k: 1.12, dy: 0.62),
  Wear('cap', 'Cap', WearSlot.head, ref: _hat, k: 1.1, dy: 0.92),
  Wear('sunhat', 'Sun hat', WearSlot.head, ref: _hat, k: 1.55, dy: 0.92),
  Wear('crown', 'Crown', WearSlot.head, ref: _hat, k: 0.5, dy: 0.2),
  Wear(
    'flowercrown',
    'Flower crown',
    WearSlot.head,
    ref: _hat,
    k: 1.04,
    dy: 0.6,
  ),
  Wear('bunny', 'Bunny ears', WearSlot.head, ref: _hat, k: 0.9, dy: 0.42),
  Wear('cat', 'Cat ears', WearSlot.head, ref: _hat, k: 1.0, dy: 0.45),
  Wear('bear', 'Bear ears', WearSlot.head, ref: _hat, k: 1.04, dy: 0.45),
  Wear(
    'santa',
    'Santa hat',
    WearSlot.head,
    ref: _hat,
    k: 1.2,
    dy: 0.95,
    premium: true,
  ),
  Wear(
    'witch',
    'Witch hat',
    WearSlot.head,
    ref: _hat,
    k: 1.35,
    dy: 0.9,
    premium: true,
  ),
  Wear('party', 'Party hat', WearSlot.head, ref: _hat, k: 0.46, dy: 0.25),
  Wear(
    'chef',
    'Chef hat',
    WearSlot.head,
    ref: _hat,
    k: 0.92,
    dy: 0.82,
    premium: true,
  ),
  Wear(
    'gradcap',
    'Graduation cap',
    WearSlot.head,
    ref: _hat,
    k: 1.18,
    dy: 0.8,
    premium: true,
  ),
  Wear(
    'headphones',
    'Headphones',
    WearSlot.head,
    ref: WearRef.face,
    k: 1.22,
    dy: -0.05,
    ay: 0.62,
  ),
  Wear('bow', 'Big bow', WearSlot.head, ref: _hat, k: 0.56, dy: 0.4),
  Wear(
    'tiara',
    'Tiara',
    WearSlot.head,
    ref: _hat,
    k: 0.56,
    dy: 0.45,
    premium: true,
  ),
  Wear(
    'frog',
    'Frog hat',
    WearSlot.head,
    ref: _hat,
    k: 1.22,
    dy: 0.98,
    premium: true,
  ),
  Wear(
    'strawberry',
    'Strawberry hat',
    WearSlot.head,
    ref: _hat,
    k: 1.12,
    dy: 0.95,
    premium: true,
  ),
  Wear('halo', 'Halo', WearSlot.head, ref: _hat, k: 0.7, dy: 0.02),
  Wear('horns', 'Devil horns', WearSlot.head, ref: _hat, k: 0.88, dy: 0.42),
  Wear('sprout', 'Sprout', WearSlot.head, ref: _hat, k: 0.3, dy: 0.12),
  Wear(
    'sunflower',
    'Sunflower clip',
    WearSlot.head,
    ref: _hat,
    k: 0.4,
    dy: 0.62,
  ),
  Wear(
    'pearlberet',
    'Pearl beret',
    WearSlot.head,
    ref: _hat,
    k: 1.08,
    dy: 0.62,
    premium: true,
  ),
  Wear(
    'sailor',
    'Sailor hat',
    WearSlot.head,
    ref: _hat,
    k: 0.94,
    dy: 0.72,
    premium: true,
  ),
  Wear(
    'chick',
    'Chick nest',
    WearSlot.head,
    ref: _hat,
    k: 0.58,
    dy: 0.24,
    premium: true,
  ),
  // Face: centred on the eyes.
  Wear(
    'roundglasses',
    'Round glasses',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.74,
    dy: 0.12,
    ay: .5,
  ),
  Wear(
    'squareglasses',
    'Square glasses',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.74,
    dy: 0.12,
    ay: .5,
  ),
  Wear(
    'heartshades',
    'Heart shades',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.76,
    dy: 0.12,
    ay: .5,
  ),
  Wear(
    'starshades',
    'Star shades',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.78,
    dy: 0.12,
    ay: .5,
    premium: true,
  ),
  Wear(
    'aviators',
    'Aviators',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.76,
    dy: 0.12,
    ay: .5,
    premium: true,
  ),
  Wear(
    'nerdglasses',
    'Big glasses',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.78,
    dy: 0.12,
    ay: .5,
  ),
  Wear(
    'cateye',
    'Cat-eye glasses',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.78,
    dy: 0.12,
    ay: .5,
    premium: true,
  ),
  Wear(
    'cheekhearts',
    'Cheek hearts',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.81,
    dy: 0.24,
    ay: .5,
  ),
  Wear(
    'mask',
    'Face mask',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.5,
    dy: 0.32,
    ay: .5,
  ),
  // Neck: the item's top edge just above the chin line.
  Wear(
    'scarf',
    'Scarf',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.62,
    dy: -0.04,
    ay: 0,
  ),
  Wear(
    'stripescarf',
    'Striped scarf',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.62,
    dy: -0.04,
    ay: 0,
  ),
  Wear(
    'bowtie',
    'Bow tie',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.28,
    dy: 0.0,
    ay: 0,
  ),
  Wear(
    'pearls',
    'Pearls',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.46,
    dy: -0.02,
    ay: 0,
    premium: true,
  ),
  Wear(
    'heartnecklace',
    'Heart necklace',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.36,
    dy: -0.02,
    ay: 0,
  ),
  Wear(
    'bandana',
    'Bandana',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.5,
    dy: -0.04,
    ay: 0,
  ),
  Wear(
    'lei',
    'Flower lei',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.7,
    dy: -0.06,
    ay: 0,
    premium: true,
  ),
  Wear(
    'collarbow',
    'Collar bow',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.36,
    dy: -0.02,
    ay: 0,
  ),
  Wear(
    'bell',
    'Bell collar',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.42,
    dy: -0.03,
    ay: 0,
  ),
  // Second wave: world, outings, sleep and occasions.
  Wear('aliceband', 'Alice band', WearSlot.head, ref: _hat, k: 1.1, dy: 1.0),
  Wear('earwarmer', 'Ear warmer', WearSlot.head, ref: _hat, k: 1.12, dy: 1.05),
  Wear(
    'sheeptowel',
    'Sheep towel',
    WearSlot.head,
    ref: _hat,
    k: 1.3,
    dy: 0.95,
    premium: true,
  ),
  Wear(
    'pearlband',
    'Pearl headband',
    WearSlot.head,
    ref: _hat,
    k: 1.08,
    dy: 1.0,
    premium: true,
  ),
  Wear(
    'silkscarf',
    'Silk headscarf',
    WearSlot.head,
    ref: _hat,
    k: 1.12,
    dy: 1.0,
  ),
  Wear('nonla', 'Conical hat', WearSlot.head, ref: _hat, k: 1.55, dy: 0.82),
  Wear(
    'kanzashi',
    'Kanzashi',
    WearSlot.head,
    ref: _hat,
    k: 0.5,
    dy: 0.5,
    premium: true,
  ),
  Wear('hibiscus', 'Hibiscus', WearSlot.head, ref: _hat, k: 0.42, dy: 0.55),
  Wear('tam', 'Tartan tam', WearSlot.head, ref: _hat, k: 1.12, dy: 0.62),
  Wear('fez', 'Fez', WearSlot.head, ref: _hat, k: 0.55, dy: 0.3),
  Wear(
    'chullo',
    'Chullo',
    WearSlot.head,
    ref: _hat,
    k: 1.2,
    dy: 1.35,
    premium: true,
  ),
  Wear('alpine', 'Alpine hat', WearSlot.head, ref: _hat, k: 1.1, dy: 0.55),
  Wear(
    'paperflowers',
    'Paper flowers',
    WearSlot.head,
    ref: _hat,
    k: 1.04,
    dy: 0.6,
    premium: true,
  ),
  Wear('boater', 'Boater hat', WearSlot.head, ref: _hat, k: 1.25, dy: 0.6),
  Wear('visor', 'Sun visor', WearSlot.head, ref: _hat, k: 1.15, dy: 1.0),
  Wear('sweatband', 'Sweatband', WearSlot.head, ref: _hat, k: 1.1, dy: 1.0),
  Wear('earmuffs', 'Earmuffs', WearSlot.head, ref: _hat, k: 1.15, dy: 1.3),
  Wear('rainhat', 'Rain hat', WearSlot.head, ref: _hat, k: 1.3, dy: 1.0),
  Wear(
    'cowboy',
    'Cowboy hat',
    WearSlot.head,
    ref: _hat,
    k: 1.5,
    dy: 0.8,
    premium: true,
  ),
  Wear('trapper', 'Trapper hat', WearSlot.head, ref: _hat, k: 1.25, dy: 1.3),
  Wear(
    'bandanaband',
    'Bandana headband',
    WearSlot.head,
    ref: _hat,
    k: 1.05,
    dy: 0.75,
  ),
  Wear('headlamp', 'Headlamp', WearSlot.head, ref: _hat, k: 1.1, dy: 1.0),
  Wear(
    'goggleshead',
    'Goggles up',
    WearSlot.head,
    ref: _hat,
    k: 1.05,
    dy: 0.6,
    premium: true,
  ),
  Wear('nightcap', 'Nightcap', WearSlot.head, ref: _hat, k: 1.2, dy: 0.95),
  Wear(
    'pirate',
    'Pirate hat',
    WearSlot.head,
    ref: _hat,
    k: 1.3,
    dy: 0.6,
    premium: true,
  ),
  Wear('tophat', 'Tiny top hat', WearSlot.head, ref: _hat, k: 0.55, dy: 0.3),
  Wear(
    'sleepmaskup',
    'Sleep mask up',
    WearSlot.head,
    ref: _hat,
    k: 0.8,
    dy: 0.55,
  ),
  Wear(
    'laurel',
    'Laurel wreath',
    WearSlot.head,
    ref: _hat,
    k: 1.04,
    dy: 0.6,
    premium: true,
  ),
  Wear(
    'unicorn',
    'Unicorn horn',
    WearSlot.head,
    ref: _hat,
    k: 0.9,
    dy: 0.42,
    premium: true,
  ),
  Wear(
    'antlers',
    'Reindeer antlers',
    WearSlot.head,
    ref: _hat,
    k: 1.1,
    dy: 0.42,
  ),
  Wear('panda', 'Panda ears', WearSlot.head, ref: _hat, k: 1.04, dy: 0.45),
  Wear(
    'skigoggles',
    'Ski goggles',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.85,
    dy: 0.12,
    ay: 0.5,
  ),
  Wear(
    'snorkel',
    'Snorkel mask',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.9,
    dy: 0.15,
    ay: 0.5,
    premium: true,
  ),
  Wear(
    'retroshades',
    'Retro shades',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.72,
    dy: 0.12,
    ay: 0.5,
  ),
  Wear(
    'sportshades',
    'Sport shades',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.8,
    dy: 0.12,
    ay: 0.5,
  ),
  Wear(
    'masquerade',
    'Masquerade mask',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.85,
    dy: 0.12,
    ay: 0.5,
    premium: true,
  ),
  Wear(
    'pixelshades',
    'Pixel shades',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.76,
    dy: 0.12,
    ay: 0.5,
  ),
  Wear(
    'rainbowpaint',
    'Rainbow paint',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.81,
    dy: 0.24,
    ay: 0.5,
  ),
  Wear(
    'nosebandage',
    'Nose bandage',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.2,
    dy: 0.22,
    ay: 0.5,
  ),
  Wear(
    'starstickers',
    'Star stickers',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.81,
    dy: 0.24,
    ay: 0.5,
  ),
  Wear(
    'sleepmask',
    'Sleep mask',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.8,
    dy: 0.12,
    ay: 0.5,
  ),
  Wear(
    'moustache',
    'Moustache',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.3,
    dy: 0.3,
    ay: 0.5,
  ),
  Wear(
    'clownnose',
    'Clown nose',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.14,
    dy: 0.22,
    ay: 0.5,
  ),
  Wear(
    'freckles',
    'Freckles',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.66,
    dy: 0.22,
    ay: 0.5,
  ),
  Wear(
    'whiskers',
    'Cat whiskers',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.9,
    dy: 0.25,
    ay: 0.5,
  ),
  Wear(
    'sparkles',
    'Sparkles',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.5,
    dy: 0.25,
    ay: 0.5,
    premium: true,
  ),
  Wear(
    'blush',
    'Big blush',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.85,
    dy: 0.25,
    ay: 0.5,
  ),
  Wear(
    'bandaids',
    'Bandages',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.2,
    dy: 0.2,
    ay: 0.5,
  ),
  Wear(
    'vrheadset',
    'VR headset',
    WearSlot.face,
    ref: WearRef.face,
    k: 0.8,
    dy: 0.05,
    ay: 0.5,
    premium: true,
  ),
  Wear(
    'camera',
    'Camera',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.55,
    dy: -0.04,
    ay: 0.0,
    premium: true,
  ),
  Wear(
    'lanyard',
    'Lanyard',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.4,
    dy: -0.04,
    ay: 0.0,
  ),
  Wear(
    'medal',
    'Gold medal',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.36,
    dy: -0.04,
    ay: 0.0,
  ),
  Wear(
    'shells',
    'Shell necklace',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.46,
    dy: -0.02,
    ay: 0.0,
  ),
  Wear(
    'jade',
    'Jade pendant',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.36,
    dy: -0.02,
    ay: 0.0,
    premium: true,
  ),
  Wear(
    'marigold',
    'Marigold garland',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.55,
    dy: -0.06,
    ay: 0.0,
    premium: true,
  ),
  Wear(
    'tartanscarf',
    'Tartan scarf',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.62,
    dy: -0.04,
    ay: 0.0,
  ),
  Wear(
    'binoculars',
    'Binoculars',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.5,
    dy: -0.04,
    ay: 0.0,
  ),
  Wear(
    'towel',
    'Sports towel',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.62,
    dy: -0.04,
    ay: 0.0,
  ),
  Wear(
    'stethoscope',
    'Stethoscope',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.5,
    dy: -0.04,
    ay: 0.0,
  ),
  Wear(
    'necktie',
    'Necktie',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.24,
    dy: 0.0,
    ay: 0.0,
  ),
  Wear(
    'boa',
    'Feather boa',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.7,
    dy: -0.06,
    ay: 0.0,
    premium: true,
  ),
  Wear(
    'whistle',
    'Whistle',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.36,
    dy: -0.02,
    ay: 0.0,
  ),
  Wear(
    'corsage',
    'Rose corsage',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.3,
    dy: 0.02,
    ay: 0.0,
    premium: true,
  ),
  Wear(
    'pawpendant',
    'Paw pendant',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.36,
    dy: -0.02,
    ay: 0.0,
  ),
  Wear(
    'xmasscarf',
    'Christmas scarf',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.62,
    dy: -0.04,
    ay: 0.0,
    premium: true,
  ),
  Wear(
    'clover',
    'Clover pendant',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.36,
    dy: -0.02,
    ay: 0.0,
  ),
  Wear(
    'starpendant',
    'Star pendant',
    WearSlot.neck,
    ref: WearRef.chin,
    k: 0.36,
    dy: -0.02,
    ay: 0.0,
  ),
];

Wear? wearOf(Map<String, Object?> config, WearSlot slot) {
  final id = config[slot.key];
  for (final wear in wears) {
    if (wear.id == id && wear.slot == slot) return wear;
  }
  return null;
}

Costume? costumeOf(Map<String, Object?> config) {
  final id = config['costume'];
  for (final costume in costumes) {
    if (costume.id == id) return costume;
  }
  return null;
}

String patternOf(Map<String, Object?> config) {
  final id = config['pattern'];
  return chibiPatterns.any((p) => p.$1 == id) ? id! as String : 'none';
}

Color patternInkOf(Map<String, Object?> config) {
  final i = (config['patternInk'] as num?)?.toInt() ?? 0;
  return patternInks[i.clamp(0, patternInks.length - 1)].$2;
}

// ---------------------------------------------------------------- patterns

const _tile = 48.0;
final _tiles = <String, ui.Image>{};

/// A seamless 48×48 tile of [pattern] in [ink] on transparent ground.
ui.Image patternTile(String pattern, Color ink) {
  final key = '$pattern${ink.toARGB32()}';
  return _tiles[key] ??= () {
    final recorder = ui.PictureRecorder();
    paintPatternTile(Canvas(recorder), pattern, ink);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(_tile.toInt(), _tile.toInt());
    picture.dispose();
    return image;
  }();
}

Shader outfitShader(String pattern, Color ink, double tile) {
  final scale = tile / _tile;
  return ImageShader(
    patternTile(pattern, ink),
    TileMode.repeated,
    TileMode.repeated,
    Matrix4.diagonal3Values(scale, scale, 1).storage,
    filterQuality: FilterQuality.medium,
  );
}

void paintPatternTile(Canvas c, String pattern, Color ink) {
  const t = _tile;
  final p = Paint()
    ..color = ink
    ..isAntiAlias = true;
  final stroke = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;
  Path heart(Offset o, double r) => Path()
    ..moveTo(o.dx, o.dy + r * .9)
    ..cubicTo(
      o.dx - r * 1.4,
      o.dy - r * .1,
      o.dx - r * .6,
      o.dy - r * 1.1,
      o.dx,
      o.dy - r * .35,
    )
    ..cubicTo(
      o.dx + r * .6,
      o.dy - r * 1.1,
      o.dx + r * 1.4,
      o.dy - r * .1,
      o.dx,
      o.dy + r * .9,
    );
  Path star(Offset o, double r, {int points = 5, double inner = .45}) {
    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final a = -pi / 2 + i * pi / points;
      final d = i.isEven ? r : r * inner;
      final q = o + Offset(cos(a), sin(a)) * d;
      i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
    }
    return path..close();
  }

  switch (pattern) {
    case 'stripes':
      c.drawRect(const Rect.fromLTWH(0, 0, t, t * .3), p);
      c.drawRect(const Rect.fromLTWH(0, t * .5, t, t * .3), p);
    case 'pinstripes':
      for (final x in [t * .25, t * .75]) {
        c.drawRect(Rect.fromLTWH(x - 1.2, 0, 2.4, t), p);
      }
    case 'diagonal':
      stroke.strokeWidth = t * .16;
      for (final d in [-t, 0.0, t]) {
        c.drawLine(Offset(d, t), Offset(d + t, 0), stroke);
      }
    case 'dots':
      for (final o in const [Offset(12, 12), Offset(36, 36)]) {
        c.drawCircle(o, 4.2, p);
      }
    case 'polka':
      for (final o in const [Offset(12, 12), Offset(36, 36)]) {
        c.drawCircle(o, 8.5, p);
      }
    case 'hearts':
      c.drawPath(heart(const Offset(12, 14), 7), p);
      c.drawPath(heart(const Offset(36, 38), 7), p);
    case 'stars':
      c.drawPath(star(const Offset(12, 13), 8), p);
      c.drawPath(star(const Offset(36, 37), 6), p);
    case 'gingham':
      c.drawRect(
        const Rect.fromLTWH(0, 0, t / 2, t),
        p..color = ink.withValues(alpha: .55),
      );
      c.drawRect(const Rect.fromLTWH(0, 0, t, t / 2), p);
      c.drawRect(const Rect.fromLTWH(0, 0, t / 2, t / 2), p..color = ink);
    case 'checker':
      c.drawRect(const Rect.fromLTWH(0, 0, t / 2, t / 2), p);
      c.drawRect(const Rect.fromLTWH(t / 2, t / 2, t / 2, t / 2), p);
    case 'plaid':
      c.drawRect(
        const Rect.fromLTWH(t * .1, 0, t * .22, t),
        p..color = ink.withValues(alpha: .5),
      );
      c.drawRect(const Rect.fromLTWH(0, t * .1, t, t * .22), p);
      stroke
        ..strokeWidth = 2
        ..color = ink;
      c.drawLine(const Offset(t * .7, 0), const Offset(t * .7, t), stroke);
      c.drawLine(const Offset(0, t * .7), const Offset(t, t * .7), stroke);
    case 'zigzag':
      stroke.strokeWidth = 4.5;
      for (final y in [t * .3, t * .8]) {
        c.drawPath(
          Path()
            ..moveTo(0, y)
            ..lineTo(t * .25, y - 8)
            ..lineTo(t * .5, y)
            ..lineTo(t * .75, y - 8)
            ..lineTo(t, y),
          stroke,
        );
      }
    case 'waves':
      stroke.strokeWidth = 4;
      for (final y in [t * .25, t * .75]) {
        c.drawPath(
          Path()
            ..moveTo(0, y)
            ..quadraticBezierTo(t * .25, y - 7, t * .5, y)
            ..quadraticBezierTo(t * .75, y + 7, t, y),
          stroke,
        );
      }
    case 'flowers':
      for (final o in const [Offset(13, 13), Offset(37, 37)]) {
        for (var i = 0; i < 5; i++) {
          final a = i * 2 * pi / 5;
          c.drawCircle(o + Offset(cos(a), sin(a)) * 4.6, 3.6, p..color = ink);
        }
        c.drawCircle(o, 2.6, p..color = const Color(0xffffe08a));
      }
    case 'sparkles':
      c.drawPath(star(const Offset(12, 12), 8, points: 4, inner: .3), p);
      c.drawPath(star(const Offset(36, 36), 5, points: 4, inner: .3), p);
      c.drawCircle(const Offset(36, 10), 1.8, p);
      c.drawCircle(const Offset(10, 38), 1.8, p);
  }
}

/// The outfit mask filled with [pattern]: drawn over the tinted outfit, the
/// pattern keeps the painted shading because the mask modulates it.
class OutfitPattern extends StatelessWidget {
  const OutfitPattern({
    super.key,
    required this.mask,
    required this.pattern,
    required this.ink,
    required this.tile,
    required this.width,
    required this.height,
    required this.decode,
  });
  final String mask, pattern;
  final Color ink;

  /// Screen size of one pattern repeat.
  final double tile;
  final double width, height;
  final int decode;

  @override
  Widget build(BuildContext context) {
    final shader = outfitShader(pattern, ink, tile);
    return ShaderMask(
      blendMode: BlendMode.modulate,
      shaderCallback: (_) => shader,
      child: Image.asset(
        mask,
        width: width,
        height: height,
        cacheWidth: decode,
        fit: BoxFit.contain,
        alignment: Alignment.bottomCenter,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const SizedBox(),
      ),
    );
  }
}

// -------------------------------------------------------------- placement

/// Face anchors of one sprite frame (sprite pixels), from `anchors.py`.
class ChibiAnchor {
  ChibiAnchor(List<double> v)
    : x = v[0],
      y = v[1],
      w = v[2],
      h = v[3],
      top = v[4],
      angle = v[5],
      chin = v[6];
  final double x, y, w, h, top, angle, chin;

  static ChibiAnchor? of(String sprite) {
    final values =
        chibiAnchors[sprite.split('/').last.replaceFirst('chibi-', '')];
    return values == null ? null : ChibiAnchor(values);
  }
}

/// Position of an accessory on a sprite drawn at [scale] screen px per sprite px.
({Rect rect, Offset pivot, double angle, int decode}) wearPlacement(
  Wear wear,
  ChibiAnchor a,
  double scale,
  int decode,
) {
  final w = wear.k * a.w;
  final h = w / wear.aspect;
  final y =
      switch (wear.ref) {
        WearRef.top => a.top,
        WearRef.face => a.y,
        WearRef.chin => a.chin,
      } +
      wear.dy * a.h;
  final left = a.x - w / 2, top = y - wear.ay * h;
  // Head and face items tilt with the head; neck items stay with the body.
  final angle = wear.slot == WearSlot.neck ? 0.0 : a.angle;
  return (
    rect: Rect.fromLTWH(left * scale, top * scale, w * scale, h * scale),
    pivot: Offset(a.x, a.y) * scale,
    angle: angle,
    decode: (decode * wear.k * a.w / 600).ceil().clamp(32, 512),
  );
}

/// [wear] positioned on a sprite drawn at [scale] screen px per sprite px.
Widget placeWear(Wear wear, ChibiAnchor a, double scale, int decode) {
  final placement = wearPlacement(wear, a, scale, decode);
  return Positioned.fromRect(
    rect: placement.rect,
    child: Transform.rotate(
      angle: placement.angle,
      origin: placement.pivot - placement.rect.center,
      child: Image.asset(
        wear.asset,
        fit: BoxFit.fill,
        cacheWidth: placement.decode,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const SizedBox(),
      ),
    ),
  );
}

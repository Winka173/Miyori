import '../ui/wardrobe.dart'
    show WearSlot, chibiPatterns, costumes, outfitColors, patternInks, wears;
import 'domain.dart';
import 'model.dart';

/// One avatar per person (V3 §12.7).
///
/// The single source of truth for a person's look is an `avatar` entry: the
/// wardrobe config (hair, skin, outfit colour, pattern, costume and three
/// accessory slots) plus a fixed title. The owner's entry travels in
/// encrypted transfer packages and, once the owner publishes it, as a cloud
/// record that only its owner can change.
///
/// Older installs stored the look in `profile.data['avatar']`, mixing the
/// wardrobe keys with the retired vector portrait keys (`face`, `eyes`,
/// `headwear`…). [avatarOf] still reads that map when no avatar entry exists,
/// and [saveMyAvatar] keeps it in step (merging, so no stored key is lost).

const avatarKind = 'avatar';
const avatarTitle = 'Avatar';

/// Number of skin tones ([Chibi.skins]) and stored hair values. Hair styles
/// are unchanged: 0, 1 and 5 draw short hair; 2, 3 and 4 draw long hair.
const avatarSkinCount = 6;
const avatarHairCount = 6;

/// Wardrobe keys an avatar entry may hold besides `title`.
const avatarKeys = {
  'hair',
  'skin',
  'clothes',
  'pattern',
  'patternInk',
  'costume',
  'wearHead',
  'wearFace',
  'wearNeck',
};

/// Keys of the retired vector portrait. They stay readable in old profile
/// maps but are never written to an avatar entry.
const legacyPortraitKeys = {
  'face',
  'eyes',
  'brows',
  'mouth',
  'accessory',
  'headwear',
  'glasses',
  'expression',
  'decoration',
};

// Legacy portrait choices that have a painted wardrobe equivalent. Index 0
// was "None" for each of them.
/// Marker written into an older profile map once its portrait keys were
/// carried over, so a slot the person later empties stays empty.
const avatarMigratedKey = 'wardrobe';
const avatarMigratedVersion = 2;

const _legacyHeadwear = [null, 'beanie', 'crown', 'flowercrown'];
const _legacyGlasses = [null, 'roundglasses', 'squareglasses', 'retroshades'];
const _legacyNeck = [null, null, 'scarf', 'starpendant'];

int? _index(Object? value, int length) {
  if (value is! num || value != value.roundToDouble()) return null;
  final index = value.toInt();
  return index >= 0 && index < length ? index : null;
}

bool _wearIn(Object? id, WearSlot slot) =>
    id is String && wears.any((wear) => wear.id == id && wear.slot == slot);

/// The canonical wardrobe config read from [raw] (an avatar entry's data or
/// an older profile avatar map). Unknown or out-of-range values are dropped;
/// legacy portrait headwear, glasses and scarves fill empty accessory slots.
Json normalizeAvatar(Object? raw) {
  if (raw is! Map) return {};
  final out = <String, dynamic>{};
  final hair = _index(raw['hair'], avatarHairCount);
  final skin = _index(raw['skin'], avatarSkinCount);
  final clothes = _index(raw['clothes'], outfitColors.length);
  final ink = _index(raw['patternInk'], patternInks.length);
  if (hair != null) out['hair'] = hair;
  if (skin != null) out['skin'] = skin;
  if (clothes != null) out['clothes'] = clothes;
  final pattern = raw['pattern'];
  if (pattern is String &&
      pattern != 'none' &&
      chibiPatterns.any((item) => item.$1 == pattern)) {
    out['pattern'] = pattern;
    if (ink != null) out['patternInk'] = ink;
  }
  final costume = raw['costume'];
  if (costume is String && costumes.any((item) => item.id == costume)) {
    out['costume'] = costume;
  }
  for (final slot in WearSlot.values) {
    final id = raw[slot.key];
    if (_wearIn(id, slot)) out[slot.key] = id;
  }
  String? legacy(String key, List<String?> map) {
    final index = _index(raw[key], map.length);
    return index == null ? null : map[index];
  }

  if (raw[avatarMigratedKey] != avatarMigratedVersion) {
    out['wearHead'] ??= legacy('headwear', _legacyHeadwear);
    out['wearFace'] ??= legacy('glasses', _legacyGlasses);
    out['wearNeck'] ??= legacy('accessory', _legacyNeck);
  }
  out.removeWhere((_, value) => value == null);
  return out;
}

/// Entry and cloud payload for a config: [avatarTitle] plus canonical keys.
Json avatarPayload(Object? config) => {
  'title': avatarTitle,
  ...normalizeAvatar(config),
};

/// Strict check of an avatar entry or cloud payload. Mirrors
/// `miyori_cloud.valid_avatar` in migration 0032.
bool validAvatar(Json data) {
  if (data['title'] != avatarTitle) return false;
  for (final key in data.keys) {
    if (key != 'title' && !avatarKeys.contains(key)) return false;
  }
  bool exact(String key, int length) =>
      !data.containsKey(key) ||
      data[key] is int && _index(data[key], length) != null;
  if (!exact('hair', avatarHairCount) ||
      !exact('skin', avatarSkinCount) ||
      !exact('clothes', outfitColors.length) ||
      !exact('patternInk', patternInks.length)) {
    return false;
  }
  final pattern = data['pattern'];
  if (data.containsKey('pattern') &&
      (pattern is! String ||
          pattern == 'none' ||
          !chibiPatterns.any((item) => item.$1 == pattern))) {
    return false;
  }
  final costume = data['costume'];
  if (data.containsKey('costume') &&
      (costume is! String || !costumes.any((item) => item.id == costume))) {
    return false;
  }
  for (final slot in WearSlot.values) {
    if (data.containsKey(slot.key) && !_wearIn(data[slot.key], slot)) {
      return false;
    }
  }
  return true;
}

/// Cloud payload for an avatar entry, or null when it is not acceptable.
Json? avatarCloudPayload(Json data) => validAvatar(data) ? data : null;

Iterable<Entry> _avatars(World world) => world
    .list(avatarKind)
    .where((entry) => !entry.isPrivate && validAvatar(entry.data));

/// The person's own avatar entry (local or cloud), newest first.
Entry? myAvatarEntry(World world) => _avatars(world)
    .where((entry) => entry.owner == world.me)
    .fold<Entry?>(
      null,
      (best, entry) =>
          best == null || entry.updated.isAfter(best.updated) ? entry : best,
    );

/// The partner's latest avatar: a cloud record or an imported entry.
Entry? partnerAvatarEntry(World world) => _avatars(world)
    .where((entry) => entry.owner != world.me)
    .fold<Entry?>(
      null,
      (best, entry) =>
          best == null || entry.updated.isAfter(best.updated) ? entry : best,
    );

/// The look drawn for someone who has not shared one. It comes from their
/// name, so the same person looks the same on both phones (a default by
/// "me" versus "partner" drew one person two ways).
Json defaultAvatar(String name) {
  // FNV-1a over the name's code units.
  var hash = 0x811c9dc5;
  for (final unit in name.trim().toLowerCase().codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return {'hair': hash.isOdd ? 2 : 0, 'skin': 2, 'clothes': (hash >> 3) % 5};
}

/// The defaults shown by the first-run wardrobe before any chip is tapped.
Json onboardingAvatar(Object? look) {
  final chosen = normalizeAvatar(look);
  final longHair = const {2, 3, 4}.contains(chosen['hair']);
  return {'hair': 0, 'skin': 2, 'clothes': longHair ? 4 : 3, ...chosen};
}

/// The config to draw for one person. Reads, in order: the avatar entry,
/// the older profile map, then [defaultAvatar] for their name. First-run
/// profiles can omit any of the wardrobe defaults shown during setup.
Json? avatarOf(World world, {bool partner = false}) {
  final setup = partner ? world.preferences[partnerLookSetting] : null;
  final base = {
    ...defaultAvatar(partner ? world.partnerName : world.myName),
    if (setup is Map) ...normalizeAvatar(setup),
  };
  final entry = partner ? partnerAvatarEntry(world) : myAvatarEntry(world);
  if (entry != null) return {...base, ...normalizeAvatar(entry.data)};
  final profile = partner ? world.partner : world.profile;
  final legacy = profile?.data['avatar'];
  if (legacy is Map) {
    if (!legacy.containsKey(avatarMigratedKey) &&
        !legacy.keys.any(legacyPortraitKeys.contains)) {
      return onboardingAvatar(legacy);
    }
    return {...base, ...normalizeAvatar(legacy)};
  }
  return base;
}

/// Whether an avatar entry says the whole look. Early versions shared only what
/// had been picked, and each phone filled the rest in its own way.
bool wholeAvatar(Entry entry) =>
    const {'hair', 'skin', 'clothes'}.every(entry.data.containsKey);

/// Preference set when the person chose "Stop sharing" for their avatar.
const avatarShareOffKey = 'avatarShareOff';

Json? myAvatar(World world) => avatarOf(world);
Json? partnerAvatar(World world) => avatarOf(world, partner: true);

/// Saves the person's look as their avatar entry. When the entry is already
/// published to the cloud the change is staged for upload as well. The older
/// profile map is updated in place for app versions that still read it:
/// canonical keys are replaced, every other stored key is kept.
Future<Entry> saveMyAvatar(World world, Json config) async {
  final payload = avatarPayload(config);
  final existing = myAvatarEntry(world);
  // A cloud tombstone keeps its id, so sharing again after "Stop sharing"
  // needs a fresh record id.
  final fallback = world.singleton(avatarKind);
  final id =
      existing?.id ?? (world.entry(fallback) == null ? fallback : uuid.v4());
  final saved = await world.save(
    avatarKind,
    payload,
    id: id,
    expectedOperation: existing?.operation,
  );
  final profile = world.profile;
  if (profile != null) {
    final previous = profile.data['avatar'];
    final legacy = <String, dynamic>{
      if (previous is Map) ...Map<String, dynamic>.from(previous),
    }..removeWhere((key, _) => avatarKeys.contains(key));
    await world.update(profile, {
      'avatar': {
        ...legacy,
        ...normalizeAvatar(payload),
        avatarMigratedKey: avatarMigratedVersion,
      },
    });
  }
  return saved;
}

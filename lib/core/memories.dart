import 'domain.dart';
import 'model.dart';
import 'storage.dart';
import 'voice.dart';

enum MemoryMedia { photo, video, text }

bool memoryHasMedia(Entry entry, MemoryMedia type) => switch (type) {
  MemoryMedia.photo => entry.media.any(
    (name) => !isVideo(name) && !isAudio(name),
  ),
  MemoryMedia.video => entry.media.any(isVideo),
  MemoryMedia.text => entry.media.isEmpty,
};

const _vietnameseLetters = {
  'a': 'àáảãạăằắẳẵặâầấẩẫậ',
  'e': 'èéẻẽẹêềếểễệ',
  'i': 'ìíỉĩị',
  'o': 'òóỏõọôồốổỗộơờớởỡợ',
  'u': 'ùúủũụưừứửữự',
  'y': 'ỳýỷỹỵ',
  'd': 'đ',
};

final _searchLetters = {
  for (final group in _vietnameseLetters.entries)
    for (final letter in group.value.runes) letter: group.key,
};

String foldMemorySearch(String value) =>
    value.toLowerCase().runes.map((letter) {
      if (letter >= 0x0300 && letter <= 0x036f) return '';
      return _searchLetters[letter] ?? String.fromCharCode(letter);
    }).join();

Set<String> memoryAlbumMembers(Entry album) =>
    (album.data['members'] as List? ?? const []).whereType<String>().toSet();

List<Entry> memoryAlbums(World world) {
  final records = {for (final album in world.list('album')) album.id: album};
  final order = world.preferences['memoryAlbumOrder'];
  return [
    if (order is List)
      for (final id in order.whereType<String>()) ?records.remove(id),
    ...records.values,
  ];
}

List<Entry> albumMemories(Entry album, Iterable<Entry> memories) {
  final eligible = {
    for (final item in memories)
      if (!item.deleted && (album.isPrivate || !item.isPrivate)) item.id: item,
  };
  return [for (final id in memoryAlbumMembers(album)) ?eligible[id]];
}

Entry? albumCover(Entry album, List<Entry> items) {
  final id = album.data['coverMemory'];
  return items
          .where((item) => item.id == id && item.media.isNotEmpty)
          .firstOrNull ??
      items.where((item) => item.media.isNotEmpty).firstOrNull;
}

bool canResurfaceMemory(World world, Entry entry, DateTime on) {
  final original = DateTime.tryParse(entry.date);
  return entry.kind == 'memory' &&
      !entry.deleted &&
      !entry.isPrivate &&
      entry.data['sealed'] != true &&
      !entry.sealed(on) &&
      world.preferences['hideResurface/${entry.id}'] != true &&
      original != null &&
      original.year < on.year &&
      inYear(original, on.year) == civil(on);
}

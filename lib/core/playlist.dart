import 'dart:convert';

import 'domain.dart';
import 'wishlist.dart';

const maxPlaylistTracks = 40;
const maxTrackTitle = 140;
const maxTrackArtist = 140;
const maxTrackNotes = 220;
const maxTrackLink = 512;
const maxPlaylistBytes = 24000;

final _trackId = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

class PlaylistTrack {
  const PlaylistTrack({
    required this.id,
    required this.title,
    this.artist = '',
    this.notes = '',
    this.link = '',
  });

  final String id, title, artist, notes, link;

  Json encode() => {
    'id': id,
    'title': title,
    'artist': artist,
    'notes': notes,
    'link': link,
  };
}

List<PlaylistTrack>? parsePlaylistTracks(Object? tracks) {
  if (tracks is! List || tracks.length > maxPlaylistTracks) return null;
  final ids = <String>{};
  final result = <PlaylistTrack>[];
  for (final item in tracks) {
    if (item is! Map || item.length != 5) return null;
    final id = item['id'];
    final title = item['title'];
    final artist = item['artist'];
    final notes = item['notes'];
    final link = item['link'];
    if (id is! String ||
        !_trackId.hasMatch(id) ||
        !ids.add(id) ||
        title is! String ||
        title.trim().isEmpty ||
        title.runes.length > maxTrackTitle ||
        artist is! String ||
        artist.runes.length > maxTrackArtist ||
        notes is! String ||
        notes.runes.length > maxTrackNotes ||
        link is! String ||
        link.length > maxTrackLink ||
        (link.isNotEmpty &&
            (!link.startsWith('https://') ||
                link.contains(RegExp(r'[\x00-\x1F\x7F]')) ||
                wishLink(link) == null))) {
      return null;
    }
    result.add(
      PlaylistTrack(
        id: id,
        title: title,
        artist: artist,
        notes: notes,
        link: link,
      ),
    );
  }
  return result;
}

bool validPlaylist(Json data) {
  final title = data['title'];
  return data.length == 2 &&
      title is String &&
      title.trim().isNotEmpty &&
      title.runes.length <= maxTrackTitle &&
      parsePlaylistTracks(data['tracks']) != null &&
      utf8.encode(jsonEncode(data)).length <= maxPlaylistBytes;
}

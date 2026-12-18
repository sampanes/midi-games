// How the app points at a song it has saved somewhere: a favorite, a cleanup
// mark, a line of the retired-songs list. A reference names the song by its
// ID or by its title, and is written as "id:<id>" or "title:<title>",
// trimmed and lowercased, so a saved reference keeps finding its song after
// a re-import, a rename or a case change.

import 'song.dart';

enum SongRefKind { id, title }

class SongRef {
  SongRef.id(String id) : this._(SongRefKind.id, id);
  SongRef.title(String title) : this._(SongRefKind.title, title);
  SongRef._(this.kind, String value) : value = value.trim().toLowerCase();

  // Null for text that is not a reference (a blank line, a comment, junk).
  static SongRef? parse(String text) {
    final line = text.trim();
    for (final kind in SongRefKind.values) {
      final prefix = '${kind.name}:';
      if (line.toLowerCase().startsWith(prefix) && line.length > prefix.length) {
        return SongRef._(kind, line.substring(prefix.length));
      }
    }
    return null;
  }

  // Every reference that names [song] now: its ID when it has one, then its
  // title. Saving both lets either one find the song later.
  static List<SongRef> forSong(Song song) => [
        if (song.id case final id?) SongRef.id(id),
        SongRef.title(song.title),
      ];

  final SongRefKind kind;
  final String value;

  String encode() => '${kind.name}:$value';

  // An ID reference also finds the song that replaced it (a bundled revision
  // lists the IDs it supersedes), so a favorite follows the song forward.
  // Pass [followReplacements] false to match only the song itself, as the
  // retired list does: retiring an old edition must not hide its revision.
  bool matches(Song song, {bool followReplacements = true}) => switch (kind) {
        SongRefKind.id => _same(song.id, value) ||
            (followReplacements && song.supersedesIds.any((old) => _same(old, value))),
        SongRefKind.title => song.matchesTitle(value),
      };

  static bool _same(String? id, String value) => id != null && id.trim().toLowerCase() == value;

  @override
  bool operator ==(Object other) => other is SongRef && other.kind == kind && other.value == value;

  @override
  int get hashCode => Object.hash(kind, value);

  @override
  String toString() => encode();
}

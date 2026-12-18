import 'dart:convert';

import '../games/color_keys_rules.dart' show isGameNote;
import 'song.dart';

const maxSongPackBytes = 16 * 1024 * 1024;
const _format = 'key-games-songs';
const _version = 1;
const _maxTime = 24 * 60 * 60 * 1000;
final _idPattern = RegExp(r'^[a-z0-9][a-z0-9-]{0,127}$');

String _label(Object? input, String field, int limit) {
  if (input is! String || input.trim().isEmpty || input.length > limit) {
    throw FormatException('Invalid $field.');
  }
  return input.trim();
}

Map<String, dynamic> _object(Object? input, String field) {
  if (input is! Map<String, dynamic>) throw FormatException('Invalid $field.');
  return input;
}

List<dynamic> _notes(Object? input, String field, {bool required = false}) {
  if (input == null && !required) return const [];
  if (input is! List || (required && input.isEmpty)) {
    throw FormatException('Invalid $field.');
  }
  var previous = -1;
  for (final row in input) {
    if (row is! List ||
        row.length != 3 ||
        row[0] is! int ||
        row[1] is! int ||
        row[2] is! int) {
      throw FormatException('Invalid note in $field.');
    }
    final pitch = row[0] as int;
    final start = row[1] as int;
    final length = row[2] as int;
    if (!isGameNote(pitch) ||
        start < 0 ||
        start < previous ||
        start > _maxTime ||
        length <= 0 ||
        length > _maxTime - start) {
      throw FormatException('Invalid pitch or timing in $field.');
    }
    previous = start;
  }
  return input;
}

List<String> _searchTerms(Object? input) {
  if (input is! List || input.length > 50) {
    throw const FormatException('Invalid search terms.');
  }
  return [for (final term in input) _label(term, 'search term', 180)];
}

class PackedSong {
  PackedSong._(this.id, this.music, this.guide, this.previousTitles);

  factory PackedSong.fromJson(Object? input, {bool stored = false}) {
    final entry = _object(input, 'song entry');
    final id = _label(entry['id'], 'song ID', 128);
    if (!_idPattern.hasMatch(id)) {
      throw const FormatException('Invalid song ID.');
    }
    final music = _object(entry['song'], 'song');
    final title = _label(music['title'], 'song title', 180);
    final song = <String, dynamic>{
      'title': title,
      'group': _label(music['group'] ?? 'Songs', 'song group', 80),
      'notes': _notes(music['notes'], 'the tune for $title', required: true),
      'backing': _notes(music['backing'], 'the backing for $title'),
      if (music['practiceNotice'] != null)
        'practiceNotice': _label(music['practiceNotice'], 'practice notice', 800),
      if (music['searchTerms'] != null)
        'searchTerms': _searchTerms(music['searchTerms']),
    };
    Map<String, dynamic>? guide;
    if (entry['guide'] != null) {
      final candidate = _object(entry['guide'], 'practice guide');
      guide = {
        'notes': _notes(
          candidate['notes'],
          'the guide for $title',
          required: true,
        ),
        'left': _notes(candidate['left'], 'the left hand for $title'),
        if (candidate['beginner'] != null)
          'beginner': _notes(candidate['beginner'], 'the beginner part for $title', required: true),
        if (candidate['description'] != null)
          'description': _label(
            candidate['description'],
            'guide description',
            800,
          ),
        'practice': candidate['practice'] == true,
      };
    }
    final titles = stored ? entry['previousTitles'] ?? const [] : const [];
    if (titles is! List) throw const FormatException('Invalid song history.');
    return PackedSong._(id, song, guide, [
      for (final title in titles) _label(title, 'previous title', 180),
    ]);
  }

  final String id;
  final Map<String, dynamic> music;
  final Map<String, dynamic>? guide;
  final List<String> previousTitles;

  String get title => music['title'] as String;

  Song get song => Song.fromJson(
    music,
    id: id,
    guide: guide,
    previousTitles: previousTitles,
  );

  PackedSong follows(Iterable<Song> old) => PackedSong._(
    id,
    music,
    guide,
    {
      for (final song in old) ...[...song.previousTitles, song.title],
    }.toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'song': music,
    if (guide != null) 'guide': guide,
    if (previousTitles.isNotEmpty) 'previousTitles': previousTitles,
  };
}

class SongPack {
  SongPack._(this.songs);

  factory SongPack.decode(String contents) {
    final root = _object(jsonDecode(contents), 'song pack');
    if (root['format'] != _format || root['version'] != _version) {
      throw const FormatException('Choose a supported Key Games song pack.');
    }
    final entries = root['songs'];
    if (entries is! List || entries.isEmpty) {
      throw const FormatException('This song pack is empty.');
    }
    final songs = [for (final value in entries) PackedSong.fromJson(value)];
    if (songs.map((song) => song.id).toSet().length != songs.length ||
        songs.map((song) => song.title.toLowerCase()).toSet().length !=
            songs.length) {
      throw const FormatException('This song pack contains duplicate songs.');
    }
    return SongPack._(songs);
  }

  final List<PackedSong> songs;
}

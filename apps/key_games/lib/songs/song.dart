// Songs for song mode. Every song is a melody note list, with the rest of
// its music as backing, made by scripts/extract-melodies.py from a MIDI file:
// the built-in tunes from the samples (assets/builtin/*.json, written by
// scripts/make-sample-songs.py and committed), and your own songs from
// private/songs (assets/songs/*.json, local builds only, never committed).
// The rules here are pure so they are unit tested on their own.

import 'dart:convert';

import 'package:flutter/services.dart';

import '../games/color_keys_rules.dart' show pitchClass;

class SongNote {
  const SongNote(this.note, this.startMs, this.lengthMs);

  final int note;
  final int startMs;
  final int lengthMs;
}

class Song {
  const Song(
    this.title,
    this.notes, {
    this.id,
    this.previousTitles = const [],
    this.supersedesIds = const [],
    this.searchTerms = const [],
    this.group = 'Songs',
    this.backing = const [],
    this.guideNotes,
    this.guideDescription,
    this.guideLeft = const [],
    this.guideBeginner = const [],
    this.practiceGuide = false,
    this.practiceNotice,
    this.endMs,
  });

  factory Song.fromJson(
    Map<String, dynamic> json, {
    String? id,
    List<String> previousTitles = const [],
    Map<String, dynamic>? guide,
  }) {
    List<SongNote> read(Object? value) => [
      for (final row in value as List? ?? const [])
        SongNote(row[0] as int, row[1] as int, row[2] as int),
    ];
    final guideNotes = read(guide?['notes']);
    return Song(
      json['title'] as String,
      read(json['notes']),
      id: id,
      // Keep the original score key first when a bundled title changes.
      previousTitles: {
        ...previousTitles,
        for (final title in json['previousTitles'] as List? ?? const [])
          title as String,
      }.toList(),
      supersedesIds: [
        for (final id in json['supersedesIds'] as List? ?? const [])
          if (id is String) id,
      ],
      searchTerms: [
        for (final term in json['searchTerms'] as List? ?? const [])
          if (term is String) term,
      ],
      group: json['group'] as String? ?? 'Songs',
      backing: read(json['backing']),
      guideNotes: guideNotes.isEmpty ? null : guideNotes,
      guideDescription: guide?['description'] as String?,
      guideLeft: read(guide?['left']),
      guideBeginner: read(guide?['beginner']),
      practiceGuide: guide?['practice'] == true,
      practiceNotice: json['practiceNotice'] as String?,
      endMs: json['endMs'] as int?,
    );
  }

  final String title;
  final String? id;
  final List<String> previousTitles;

  // Bundled song revisions may hide superseded library entries without
  // deleting imported files or altering the user's stored edits.
  final List<String> supersedesIds;
  final List<String> searchTerms;

  // Existing scores and saved titles keep working after an imported rename.
  String get progressTitle => previousTitles.firstOrNull ?? title;

  bool matchesTitle(String value) {
    final normalized = value.trim().toLowerCase();
    return title.toLowerCase() == normalized ||
        previousTitles.any((title) => title.toLowerCase() == normalized);
  }

  // Optional unmodified, polyphonic part for the visual song guide.
  final List<SongNote>? guideNotes;
  final String? guideDescription;
  final List<SongNote> guideLeft;
  final List<SongNote> guideBeginner;
  final bool practiceGuide;

  // A note about the game chart itself, rather than a separate score guide.
  final String? practiceNotice;

  // Optional end of a phrase, including any silence after its final note.
  final int? endMs;

  // The tune, one note at a time: what the player plays.
  final List<SongNote> notes;

  // The rest of the music (chords, bass, other parts), on the tune's clock:
  // the band, played by the app.
  final List<SongNote> backing;

  // Heading in the song list (Kids, Classical, ...).
  final String group;
}

// Groups listed first, in this order; any others follow by name.
const songGroupOrder = [
  'Featured', 'Kids', 'Holidays', 'Classical', 'Ballet', 'Musicals', 'Movies', 'Pop', 'Games', 'Anime', 'Rock',
];

// The most stars a song can win in a game.
const songStars = 3;

// Stars for walking a song through in Song Steps: all three for (nearly) no
// wrong keys, two for a few, and one for getting to the end at all.
int stepsStars(int misses, int notes) {
  if (notes == 0) return 0;
  final share = misses / notes;
  return share <= 0.1 ? 3 : share <= 0.35 ? 2 : 1;
}

List<String> songGroups(List<Song> songs) {
  int rank(String group) {
    final i = songGroupOrder.indexOf(group);
    return i < 0 ? songGroupOrder.length : i;
  }

  return {for (final song in songs) song.group}.toList()
    ..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.compareTo(b));
}

// Played when no songs are bundled: up and down the C major scale.
const scaleSong = Song('Scale', [
  SongNote(60, 0, 300), SongNote(62, 0, 300), SongNote(64, 0, 300), SongNote(65, 0, 300),
  SongNote(67, 0, 300), SongNote(69, 0, 300), SongNote(71, 0, 300), SongNote(72, 0, 500),
  SongNote(71, 0, 300), SongNote(69, 0, 300), SongNote(67, 0, 300), SongNote(65, 0, 300),
  SongNote(64, 0, 300), SongNote(62, 0, 300), SongNote(60, 0, 500),
]);

// Prefer private songs over built-ins with the same ID or title. Keep the
// other spellings available for saved song lists and future imports.
Future<List<Song>> loadSongs(AssetBundle bundle) async {
  final manifest = await AssetManifest.loadFromAssetBundle(bundle);
  final assets = manifest.listAssets().toSet();
  final byTitle = <String, Song>{};
  final titleById = <String, String>{};
  for (final folder in ['assets/builtin/', 'assets/songs/']) {
    final paths = assets
        .where((path) => path.startsWith(folder) && path.endsWith('.json'))
        .toList()
      ..sort();
    for (final path in paths) {
      final json = jsonDecode(await bundle.loadString(path)) as Map<String, dynamic>;
      final stem = path.substring(0, path.length - 5);
      final id = stem.substring(folder.length);
      final guidePath = '$stem.roll';
      final title = json['title'] as String;
      final key = title.trim().toLowerCase();
      final oldKey = titleById[id];
      final oldById = byTitle[oldKey];
      final sameId = oldById?.id == id ? oldById : null;
      final replaced = {?sameId, ?byTitle[key]};
      final titles = {
        title,
        for (final old in replaced) ...[old.title, ...old.previousTitles],
      };
      final song = Song.fromJson(
        json,
        id: id,
        previousTitles: titles.length > 1 ? titles.toList() : const [],
        guide: assets.contains(guidePath)
            ? jsonDecode(await bundle.loadString(guidePath)) as Map<String, dynamic>
            : null,
      );
      if (song.notes.isEmpty) continue;
      if (sameId != null) byTitle.remove(oldKey);
      byTitle[key] = song;
      titleById[id] = key;
    }
  }
  return byTitle.values.toList()..sort((a, b) => a.title.compareTo(b.title));
}

enum SongPress { hit, partial, finished, tooLow, tooHigh, miss, ignored }

// Where the player is in a song. The octave matters (a melody can jump from
// A up to the high A and back), but [shift] lets the keyboard's octave
// buttons move everything by whole octaves without making a child "wrong".
class SongRun {
  const SongRun(
    this.song, {
    this.index = 0,
    this.misses = 0,
    this.chords = false,
    this._attacks = const {},
  });

  final Song song;
  final int index;
  final int misses;
  final bool chords;
  final Set<int> _attacks;

  bool get done => index >= song.notes.length;
  SongNote? get current => done ? null : song.notes[index];

  int get _nextIndex {
    if (done) return index;
    var next = index + 1;
    if (chords) {
      final start = song.notes[index].startMs;
      while (next < song.notes.length && song.notes[next].startMs == start) {
        next++;
      }
    }
    return next;
  }

  Set<int> get targets {
    final end = _nextIndex;
    return {for (var i = index; i < end; i++) song.notes[i].note};
  }

  ({SongRun run, SongPress result}) press(int note, {int shift = 0, Set<int> held = const {}}) {
    if (done) return (run: this, result: SongPress.ignored);
    final required = {for (final pitch in targets) pitch + shift};
    if (!required.contains(note)) {
      final missed = SongRun(song, index: index, misses: misses + 1, chords: chords, attacks: _attacks);
      final sameClass = required.where((pitch) => pitchClass(pitch) == pitchClass(note)).firstOrNull;
      if (sameClass == null) return (run: missed, result: SongPress.miss);
      return (run: missed, result: note < sameClass ? SongPress.tooLow : SongPress.tooHigh);
    }
    if (required.length > 1) {
      final attacks = {..._attacks, note};
      if (!required.every((pitch) => attacks.contains(pitch) && (pitch == note || held.contains(pitch)))) {
        return (
          run: SongRun(song, index: index, misses: misses, chords: chords, attacks: attacks),
          result: SongPress.partial,
        );
      }
    }
    final next = SongRun(song, index: _nextIndex, misses: misses, chords: chords);
    return (run: next, result: next.done ? SongPress.finished : SongPress.hit);
  }
}

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/songs/song.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('built-in tunes have notes in order, on the 37-key picture, and a band', () async {
    final songs = await loadSongs(rootBundle);
    // The samples all have a band; a local song from a melody-only MIDI file
    // has none, and plays as the tune alone.
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final samples = {
      for (final path in manifest.listAssets().where((a) => a.startsWith('assets/builtin/')))
        (jsonDecode(await rootBundle.loadString(path)) as Map<String, Object?>)['title'],
    };
    expect(samples.length, greaterThanOrEqualTo(13));
    expect(songs.length, greaterThanOrEqualTo(13));
    for (final title in ['Twinkle Twinkle Little Star', 'Fr\u00e8re Jacques', 'F\u00fcr Elise', 'Canon in D']) {
      expect(samples, contains(title));
      expect(songs.any((song) => song.matchesTitle(title)), isTrue, reason: title);
    }
    for (final song in songs) {
      expect(song.notes, isNotEmpty, reason: song.title);
      if (samples.contains(song.title)) expect(song.backing, isNotEmpty, reason: song.title);
      var last = 0;
      for (final n in song.notes) {
        expect(n.startMs, greaterThanOrEqualTo(last), reason: song.title);
        expect(n.lengthMs, greaterThan(0), reason: song.title);
        // Built-in samples fit the default 37-key keyboard; personal charts
        // may legitimately use other notes supported by the games and synth.
        expect(n.note, inInclusiveRange(samples.contains(song.title) ? 48 : 12,
            samples.contains(song.title) ? 84 : 103), reason: song.title);
        last = n.startMs;
      }
      // Generated samples keep their band within the tune. A user's piano
      // arrangement can legitimately have a left-hand note that ends later.
      final end = song.notes.map((n) => n.startMs + n.lengthMs).reduce((a, b) => a > b ? a : b);
      for (final n in song.backing) {
        expect(n.startMs, greaterThanOrEqualTo(0), reason: song.title);
        expect(n.lengthMs, greaterThan(0), reason: song.title);
        if (samples.contains(song.title)) {
          expect(n.startMs + n.lengthMs, lessThanOrEqualTo(end + 60), reason: song.title);
        }
      }
    }
    final groups = songGroups(songs);
    expect(groups.first, groups.contains('Featured') ? 'Featured' : 'Kids');
  });

  test('a song file without backing reads as a tune with no band', () {
    final song = Song.fromJson({
      'title': 'Old file',
      'notes': [
        [60, 0, 400],
      ],
    });
    expect(song.notes.single.note, 60);
    expect(song.backing, isEmpty);
    expect(song.group, 'Songs');
  });
}

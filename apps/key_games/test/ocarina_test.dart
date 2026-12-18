import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/audio/ocarina_voice.dart';
import 'package:key_games/audio/synth.dart';
import 'package:key_games/main.dart';
import 'package:key_games/midi/midi_input.dart';
import 'package:key_games/ocarina/ocarina.dart';
import 'package:key_games/ocarina/fingering_diagram.dart';
import 'package:key_games/ocarina/ocarina_menu.dart';
import 'package:key_games/ocarina/ocarina_play_page.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/songs/song_list_page.dart';
import 'package:key_games/widgets/piano_strip.dart';

import 'helpers.dart';

class _RecordingVoice extends OcarinaVoice {
  final played = <int>[];
  int? sounding;

  @override
  void play(int note, {int velocity = 90}) {
    played.add(note);
    sounding = note;
  }

  @override
  void stop() => sounding = null;
}

class _RecordingSynth extends Synth {
  final _voice = _RecordingVoice();

  @override
  _RecordingVoice get ocarina => _voice;
}

class _PracticeBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    const song = 'assets/builtin/twinkle.json';
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage({
        song: [
          {'asset': song},
        ],
      })!;
    }
    if (key != song) return rootBundle.load(key);
    const data =
        '{"title":"Twinkle Twinkle Little Star","group":"Kids",'
        '"notes":[[60,0,400],[60,500,400],[67,1000,400]]}';
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(data)));
  }
}

class _ComboAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    const song = 'assets/songs/shared-name.json';
    const combos = 'assets/ocarina/quick-combos.json';
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage({
        song: [{'asset': song}],
        combos: [{'asset': combos}],
      })!;
    }
    final data = key == song
        ? '{"title":"Shared name","notes":[[60,0,400]]}'
        : '[{"title":"Shared name","notes":[[74,0,400]]},'
          '{"title":"Combo only","notes":[[77,0,400]]}]';
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(data)));
  }
}

class _PersonalOcarinaBundle extends CachingAssetBundle {
  _PersonalOcarinaBundle({this.invalidCombo = false, this.shortNote = false});

  final bool invalidCombo;
  final bool shortNote;

  @override
  Future<ByteData> load(String key) async {
    const song = 'assets/songs/shared.json';
    const combos = 'assets/ocarina/quick-combos.json';
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage({
        song: [{'asset': song}],
        combos: [{'asset': combos}],
      })!;
    }
    final data = switch (key) {
      song => '{"title":"Shared tune","group":"Games",'
          '"notes":[[72,0,400],[74,500,400],[76,1000,400],[77,1500,400]]}',
      combos => invalidCombo ? 'not json' : shortNote ? '[{"title":"Broken","notes":[[72,0]]}]' : '[{"title":"Short tune",'
          '"notes":[[69,0,400],[72,500,400],[74,1000,500]],"endMs":1800},'
          '{"title":"Shared tune","notes":[[72,0,400],[74,500,400]]}]',
      _ => null,
    };
    if (data == null) return rootBundle.load(key);
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(data)));
  }
}

void main() {
  testWidgets('IRL menu offers ocarina practice and hole setup without games', (tester) async {
    usePhone(tester, landscape: true);
    await pumpApp(tester, const OcarinaIrlMenu(), keyboard: false);
    expect(find.text('Learn a song'), findsOneWidget);
    expect(find.text('Favorite songs'), findsOneWidget);
    expect(find.text('Quick combos'), findsNothing);
    expect(find.text('Play notes'), findsNothing);
    expect(find.text('Looking for keyboard...'), findsNothing);
    await tester.tap(find.text('Set up ocarina'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Small holes'), findsOneWidget);
    expect(find.text('Bluetooth MIDI keys'), findsNothing);
    expect(find.text('Looking for keyboard...'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('IRL ocarina practice needs no keyboard and leaves last game alone', (tester) async {
    usePhone(tester, landscape: true);
    final services = await testServices(keyboard: false);
    await tester.pumpWidget(DefaultAssetBundle(
      bundle: _PersonalOcarinaBundle(),
      child: KeyGamesApp(services: services, home: const OcarinaSongsPage(irl: true)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Looking for keyboard...'), findsNothing);
    await tester.tap(find.text('Short tune'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Looking for keyboard...'), findsNothing);
    expect(find.byType(PianoStrip), findsNothing);
    expect(find.text('Play slowly'), findsOneWidget);
    await tester.tap(find.text('One note'));
    await tester.pump();
    services.midi.feed(const NoteEvent(57, 100, on: true));
    await tester.pump();
    expect(find.text('Note 1 of 3'), findsOneWidget);
    await tester.tap(find.text('Next note'));
    await tester.pump();
    expect(find.text('Note 2 of 3'), findsOneWidget);
    expect(services.settings.lastGame.value, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ocarina favorites follow shared stars including personal tunes', (tester) async {
    final services = await testServices();
    final bundle = _PersonalOcarinaBundle();
    final library = await services.songLibrary.songs(bundle);
    await services.settings.toggleFavorite(library.single);
    await services.settings.toggleFavorite(const Song('Short tune', []));
    await tester.pumpWidget(DefaultAssetBundle(
      bundle: bundle,
      child: KeyGamesApp(services: services, home: const OcarinaSongsPage(knownOnly: true, irl: true)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Shared tune'), findsOneWidget);
    expect(find.text('Short tune'), findsOneWidget);
    await services.settings.toggleFavorite(library.single);
    await tester.pump();
    expect(find.text('Shared tune'), findsNothing);
    expect(find.text('Short tune'), findsOneWidget);
  });

  testWidgets('empty IRL ocarina favorites do not look for a keyboard', (tester) async {
    usePhone(tester, landscape: true);
    final services = await testServices(keyboard: false);
    await tester.pumpWidget(DefaultAssetBundle(
      bundle: _PersonalOcarinaBundle(),
      child: KeyGamesApp(services: services, home: const OcarinaSongsPage(knownOnly: true, irl: true)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('No favorites fit yet'), findsOneWidget);
    expect(find.text('Looking for keyboard...'), findsNothing);
  });

  for (final screen in ['phone', 'tv']) {
    testWidgets('a 17-note lesson fits on the $screen overview', (tester) async {
      if (screen == 'phone') {
        usePhone(tester);
      } else {
        useTv(tester);
      }
      final song = Song('Practice', [
        for (var i = 0; i < 17; i++) SongNote(69 + i % 8, i * 200, 180),
      ]);
      await pumpApp(tester, OcarinaPlayPage(song: song));
      final grid = tester.widget<GridView>(find.byKey(const ValueKey('ocarina-song-overview')));
      expect(grid.controller!.position.maxScrollExtent, 0);
      expect(find.byType(FingeringDiagram), findsNWidgets(17));
      expect(find.byKey(const ValueKey('ocarina-note-16')), findsOneWidget);
      await tester.tap(find.text('One note'));
      await tester.pump();
      expect(find.text('Note 1 of 17'), findsOneWidget);
      await tester.tap(find.text('All notes'));
      await tester.pump();
      expect(find.byType(FingeringDiagram), findsNWidgets(17));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('long lessons scroll to follow slow playback', (tester) async {
    usePhone(tester);
    final song = Song('Long practice', [
      for (var i = 0; i < 40; i++) SongNote(72 + i % 3, i * 100, 80),
    ]);
    await pumpApp(tester, OcarinaPlayPage(song: song), synth: _RecordingSynth());
    final grid = tester.widget<GridView>(find.byKey(const ValueKey('ocarina-song-overview')));
    expect(grid.controller!.position.maxScrollExtent, greaterThan(0));
    await tester.tap(find.text('Play slowly'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pump(const Duration(milliseconds: 250));
    expect(grid.controller!.offset, greaterThan(0));
    expect(find.byKey(const ValueKey('ocarina-note-25')), findsOneWidget);
    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  test('combo assets do not enter the song library, even with shared titles', () async {
    final songs = await loadSongs(_ComboAssetBundle());
    expect(songs, hasLength(1));
    expect(songs.single.title, 'Shared name');
    expect(songs.single.notes.single.note, 60);
  });

  testWidgets('personal ocarina tunes are learnable without entering other games', (tester) async {
    usePhone(tester, landscape: true);
    final services = await testServices(keyboard: false);
    final bundle = _PersonalOcarinaBundle();
    await tester.pumpWidget(DefaultAssetBundle(
      bundle: bundle,
      child: KeyGamesApp(services: services, home: const OcarinaSongsPage()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Looking for keyboard...'), findsOneWidget);
    final lessons = tester.widget<SongListPage>(find.byType(SongListPage)).songs!;
    expect(lessons.map((song) => song.title), ['Shared tune', 'Short tune']);
    expect(lessons.first.notes, hasLength(4)); // Keep the full library song.
    expect(lessons.last.group, 'Games');
    expect(lessons.last.notes.map((note) => note.note), [69, 72, 74]);
    expect(lessons.last.endMs, 1800);
    final library = await tester.runAsync(() => services.songLibrary.songs(bundle));
    expect(library!.map((song) => song.title), ['Shared tune']);

    await tester.tap(find.text('Short tune'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.descendant(
      of: find.byType(OcarinaPlayPage),
      matching: find.text('Looking for keyboard...'),
    ), findsOneWidget);
    await tester.tap(find.text('One note'));
    await tester.pump();
    expect(find.text('Note 1 of 3'), findsOneWidget);
    expect(find.text('A4'), findsOneWidget);
    expect(services.settings.lastGame.value?.song, 'Short tune');
  });

  testWidgets('a damaged personal combo file does not hide regular lessons', (tester) async {
    final services = await testServices();
    await tester.pumpWidget(DefaultAssetBundle(
      bundle: _PersonalOcarinaBundle(invalidCombo: true),
      child: KeyGamesApp(services: services, home: const OcarinaSongsPage()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Shared tune'), findsOneWidget);
    expect(find.text('Could not load the song library.'), findsNothing);
  });

  testWidgets('a personal ocarina tune can be reopened by title', (tester) async {
    final services = await testServices();
    await tester.pumpWidget(DefaultAssetBundle(
      bundle: _PersonalOcarinaBundle(),
      child: KeyGamesApp(services: services,
          home: const OcarinaSongsPage(autoOpen: 'Short tune')),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.text('One note'));
    await tester.pump();
    expect(find.text('Note 1 of 3'), findsOneWidget);
    expect(services.settings.lastGame.value?.song, 'Short tune');
  });

  testWidgets('an incomplete personal note does not hide regular lessons', (tester) async {
    final services = await testServices();
    await tester.pumpWidget(DefaultAssetBundle(
      bundle: _PersonalOcarinaBundle(shortNote: true),
      child: KeyGamesApp(services: services, home: const OcarinaSongsPage()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Shared tune'), findsOneWidget);
    expect(find.text('Could not load the song library.'), findsNothing);
  });

  testWidgets('locally supplied ocarina tunes appear in lessons when present', (tester) async {
    const path = 'assets/ocarina/quick-combos.json';
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    if (!manifest.listAssets().contains(path)) return;
    final rows = jsonDecode(await rootBundle.loadString(path)) as List<dynamic>;
    final services = await pumpApp(tester, const OcarinaSongsPage());
    await tester.pump(const Duration(milliseconds: 100));
    final lessons = tester.widget<SongListPage>(find.byType(SongListPage)).songs!;
    final library = await tester.runAsync(() => services.songLibrary.songs(rootBundle));
    for (final raw in rows) {
      final row = raw as Map<String, dynamic>;
      final title = row['title'] as String;
      final matching = lessons.where((song) => song.matchesTitle(title)).toList();
      expect(matching, hasLength(1), reason: title);
      if (!library!.any((song) => song.matchesTitle(title))) {
        final actual = matching.single.notes.map((note) => [note.note, note.startMs, note.lengthMs]);
        expect(actual, row['notes'], reason: title);
      }
    }
  });

  test('each keyboard register maps just 21 keys without octave wrapping', () {
    for (final keyboard in OcarinaKeyboard.values) {
      final sounded = [
        for (var key = 0; key < 128; key++) ?keyboard.soundFor(key),
      ];
      expect(sounded, List.generate(21, (i) => 69 + i));
    }
    expect(OcarinaKeyboard.centered.soundFor(60), 72);
    expect(OcarinaKeyboard.concert.soundFor(72), 72);
  });

  test('the fingering chart includes both thumbs and the two small holes', () {
    expect(fingering(69), Hole.values.toSet());
    expect(fingering(71), contains(Hole.firstSmall));
    expect(fingering(71), isNot(contains(Hole.secondSmall)));
    expect(fingering(72), hasLength(10));
    expect(fingering(74), isNot(contains(Hole.rightPinky)));
    expect(fingering(84), {Hole.leftPinky, Hole.leftThumb, Hole.rightThumb});
    expect(fingering(86), {Hole.leftPinky, Hole.rightThumb});
    expect(fingering(89), isEmpty);
  });

  testWidgets('the hole legend matches the diagram colors', (tester) async {
    await pumpApp(tester, const OcarinaPlayPage());
    BoxDecoration decoration(String name) =>
        tester.widget<Container>(find.byKey(ValueKey('hole-legend-$name')))
            .decoration! as BoxDecoration;
    final cover = decoration('cover');
    final open = decoration('open');
    expect(cover.color, FingeringDiagram.ink);
    expect(open.color, isNull);
    expect((open.border! as Border).top.color, FingeringDiagram.ink);
  });

  test(
    'fit preserves intervals and timing and rejects an over-wide melody',
    () {
      const song = Song(
        'Twinkle',
        [SongNote(60, 0, 400), SongNote(67, 620, 550), SongNote(69, 1300, 400)],
        backing: [SongNote(36, 0, 400)],
      );
      final tuned = fitOcarinaSong(song)!;
      expect(tuned.notes.map((n) => n.note), [72, 79, 81]);
      expect(tuned.notes.map((n) => n.startMs), [0, 620, 1300]);
      expect(tuned.notes.map((n) => n.lengthMs), [400, 550, 400]);
      expect(tuned.backing, isEmpty);
      expect(
        fitOcarinaSong(
          const Song('Wide', [SongNote(60, 0, 300), SongNote(81, 350, 300)]),
        ),
        isNull,
      );
    },
  );

  test('ocarina takes the checked melody before the game chart', () {
    const game = [SongNote(60, 0, 450), SongNote(66, 500, 450)];
    const melody = [SongNote(64, 250, 270), SongNote(67, 750, 270)];
    const chord = [SongNote(64, 250, 270), SongNote(67, 250, 270)];
    final easy = fitOcarinaSong(const Song(
      'A lesson', game, guideBeginner: melody, guideNotes: chord,
      practiceGuide: true,
    ))!;
    expect(easy.notes.map((note) => note.startMs), [250, 750]);
    expect(easy.notes.last.note - easy.notes.first.note, 3);
    final written = fitOcarinaSong(const Song(
      'A lesson', game, guideNotes: melody, practiceGuide: true,
    ))!;
    expect(written.notes.map((note) => note.startMs), [250, 750]);
    final fallback = fitOcarinaSong(const Song(
      'A lesson', game, guideNotes: chord, practiceGuide: true,
    ))!;
    expect(fallback.notes.map((note) => note.startMs), [0, 500]);
    expect(fitOcarinaSong(const Song('Only a chord', chord)), isNull);
  });

  testWidgets(
    'learn from the saved song list and keep extra MIDI keys silent',
    (tester) async {
      final synth = _RecordingSynth();
      final services = await testServices(synth: synth);
      await services.settings.setKnownSongs(['Twinkle Twinkle Little Star']);
      services.midi.connected.value = const ['Test keyboard'];
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: _PracticeBundle(),
          child: KeyGamesApp(services: services),
        ),
      );
      Future<void> open(String title) async {
        await tester.tap(find.text(title));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
      }

      await open('Songs');
      await open('Ocarina');
      await open('Saved tunes');
      await open('Twinkle Twinkle Little Star');
      await open('One note');
      expect(find.text('Note 1 of 3'), findsOneWidget);
      expect(find.text('C5'), findsOneWidget);
      expect(find.text('Press C4 \u00b7 Sounds C5'), findsOneWidget);

      services.midi.feed(const NoteEvent(48, 100, on: true));
      services.midi.feed(const NoteEvent(78, 100, on: true));
      await tester.pump();
      expect(synth.ocarina.played, isEmpty);
      expect(find.text('Note 1 of 3'), findsOneWidget);

      services.midi.feed(const NoteEvent(62, 100, on: true));
      services.midi.feed(const NoteEvent(62, 0, on: false));
      services.midi.feed(const NoteEvent(60, 100, on: true));
      await tester.pump();
      expect(synth.ocarina.played, [74, 72]);
      expect(find.text('Note 2 of 3'), findsOneWidget);
      services.midi.feed(const NoteEvent(60, 0, on: false));
      await tester.pump();
      expect(synth.ocarina.sounding, isNull);

      await open('Next note');
      expect(find.text('Note 3 of 3'), findsOneWidget);
      expect(find.text('G5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('landscape preview gives time to get ready and can be paused', (
    tester,
  ) async {
    usePhone(tester, landscape: true);
    const song = Song('Two notes', [
      SongNote(72, 0, 400),
      SongNote(74, 500, 350),
    ]);
    final synth = _RecordingSynth();
    await pumpApp(tester, const OcarinaPlayPage(song: song), synth: synth);
    await tester.tap(find.text('One note'));
    await tester.pump();
    await tester.tap(find.text('Play slowly'));
    await tester.pump();
    expect(find.text('Get ready\u2026'), findsOneWidget);
    expect(synth.ocarina.played, isEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(synth.ocarina.sounding, 72);
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.text('D5'), findsOneWidget);
    expect(synth.ocarina.sounding, 74);
    await tester.tap(find.text('Pause'));
    await tester.pump(const Duration(seconds: 1));
    expect(synth.ocarina.sounding, isNull);
    expect(find.text('Note 2 of 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick combo preview keeps the rest after the last note', (
    tester,
  ) async {
    final song = Song.fromJson({
      'title': 'Ending rest',
      'notes': [[72, 0, 1000]],
      'endMs': 2000,
    });
    final synth = _RecordingSynth();
    await pumpApp(
      tester,
      OcarinaPlayPage(song: song, combo: true),
      synth: synth,
    );
    await tester.tap(find.text('Play slowly'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(synth.ocarina.sounding, 72);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(synth.ocarina.sounding, isNull);
    expect(find.text('Pause'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1490));
    expect(find.text('Pause'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('Play slowly'), findsOneWidget);
  });

  for (final landscape in [false, true]) {
    testWidgets('note navigation stays together in ${landscape ? 'landscape' : 'portrait'}', (
      tester,
    ) async {
      usePhone(tester, landscape: landscape);
      const song = Song('Two notes', [
        SongNote(72, 0, 400),
        SongNote(74, 500, 350),
      ]);
      await pumpApp(tester, const OcarinaPlayPage(song: song));
      await tester.tap(find.text('One note'));
      await tester.pump();
      final previous = find.text('Previous');
      final next = find.text('Next note');
      final previousPosition = tester.getCenter(previous);
      final nextPosition = tester.getCenter(next);
      expect(previousPosition.dy, nextPosition.dy);
      expect(previousPosition.dx, lessThan(nextPosition.dx));
      expect(tester.getCenter(find.text('Hear note')).dy, greaterThan(nextPosition.dy));

      await tester.tap(next);
      await tester.pump();
      expect(find.text('Note 2 of 2'), findsOneWidget);
      await tester.tap(previous);
      await tester.pump();
      expect(find.text('Note 1 of 2'), findsOneWidget);
      await tester.tap(next);
      await tester.pump();
      await tester.tap(next);
      await tester.pump();
      expect(find.text('Song complete!'), findsOneWidget);
      await tester.tap(previous);
      await tester.pump();
      expect(find.text('Note 2 of 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('quick combos stay in Ocarina and advance from the MIDI keys', (
    tester,
  ) async {
    usePhone(tester);
    final synth = _RecordingSynth();
    final services = await testServices(synth: synth);
    final bundle = _PersonalOcarinaBundle();
    await tester.pumpWidget(DefaultAssetBundle(
      bundle: bundle,
      child: KeyGamesApp(services: services),
    ));
    await tester.pump();
    Future<void> open(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }

    await open('Songs');
    await open('Ocarina');
    await open('Quick combos');
    for (var i = 0; i < 5 && find.byType(SongListPage).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Could not load the combos.'), findsNothing);
    expect(find.byType(SongListPage), findsOneWidget);
    final combos = tester.widget<SongListPage>(find.byType(SongListPage)).songs!;
    final exercises = combos.where((combo) => [
      'First steps', 'Little steps', 'Up and back',
      'Double B', 'High D', 'Final mix',
    ].contains(combo.title)).toList();
    expect(exercises.map((combo) => combo.notes.length), [3, 4, 5, 6, 7, 8]);
    expect(
      exercises.expand((combo) => combo.notes).map((note) => note.note).toSet(),
      {74, 77, 81, 83, 86},
    );
    final library = await tester.runAsync(
      () => services.songLibrary.songs(bundle),
    );
    expect(
      library!.any((song) => exercises.any((combo) => song.matchesTitle(combo.title))),
      isFalse,
    );

    // Local combo packs can put extra pages before the bundled exercises.
    for (var page = 0; page < (combos.length / 6).ceil(); page++) {
      if (find.text('First steps').evaluate().isNotEmpty) break;
      final more = find.textContaining('More (page');
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pump();
    }
    await open('First steps');
    await open('One note');
    expect(find.text('Press D4 \u00b7 Sounds D5'), findsOneWidget);
    await tester.tap(find.text('Play slowly'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 720));
    await tester.pump(const Duration(milliseconds: 720));
    await tester.pump(const Duration(milliseconds: 570));
    expect(synth.ocarina.played, [74, 74, 77]);
    expect(find.text('Note 1 of 3'), findsOneWidget);
    synth.ocarina.played.clear();

    services.midi.feed(const NoteEvent(69, 100, on: true));
    services.midi.feed(const NoteEvent(69, 0, on: false));
    await tester.pump();
    expect(find.text('Note 1 of 3'), findsOneWidget);

    services.midi.feed(const NoteEvent(62, 100, on: true));
    services.midi.feed(const NoteEvent(62, 100, on: true));
    await tester.pump();
    expect(find.text('Note 2 of 3'), findsOneWidget);
    services.midi.feed(const NoteEvent(62, 0, on: false));
    services.midi.feed(const NoteEvent(62, 100, on: true));
    services.midi.feed(const NoteEvent(62, 0, on: false));
    services.midi.feed(const NoteEvent(65, 100, on: true));
    services.midi.feed(const NoteEvent(65, 0, on: false));
    await tester.pump(const Duration(milliseconds: 650));
    expect(synth.ocarina.played, [81, 74, 74, 77]);
    expect(find.text('Combo complete!'), findsOneWidget);
    expect(find.text('Next: Little steps'), findsOneWidget);

    services.midi.feed(const NoteEvent(65, 100, on: true));
    services.midi.feed(const NoteEvent(65, 0, on: false));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Little steps'), findsOneWidget);
    await open('One note');
    expect(find.text('Note 1 of 4'), findsOneWidget);
    expect(services.settings.lastGame.value, isNull);
    expect(tester.takeException(), isNull);
  });
}

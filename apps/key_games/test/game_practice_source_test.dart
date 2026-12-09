import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/songs/falling_song_view.dart';
import 'package:key_games/songs/known_songs_page.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/songs/song_play_page.dart';

import 'helpers.dart';

List<List<int>> triples(Iterable<SongNote> notes) => [
  for (final n in notes) [n.note, n.startMs, n.lengthMs],
];

void main() {
  testWidgets('practice uses the game melody and optional game backing', (tester) async {
    usePhone(tester, landscape: true);
    const song = Song(
      'Different reviewed score',
      [SongNote(64, 120, 310), SongNote(67, 600, 480)],
      backing: [SongNote(48, 0, 900)],
      guideNotes: [SongNote(72, 0, 1200)],
      guideLeft: [SongNote(43, 0, 1000)],
      guideBeginner: [SongNote(84, 0, 500)],
      guideDescription: 'Description of a different score.',
      practiceGuide: true,
    );
    await pumpApp(tester, const SongGuidePage(song: song));

    var watch = tester.widget<FallingSongView>(find.byType(FallingSongView));
    expect(triples(watch.notes), triples(song.notes));
    expect(watch.left, isEmpty);
    expect(find.text('Easy'), findsNothing);
    expect(find.text('Both hands'), findsNothing);
    expect(find.text('Melody'), findsOneWidget);

    await tester.tap(find.text('Melody + backing'));
    await tester.pump();
    watch = tester.widget<FallingSongView>(find.byType(FallingSongView));
    expect(triples(watch.notes), [[48, 0, 900], [64, 120, 310], [67, 600, 480]]);
    expect(triples(watch.left), triples(song.backing));
    expect(find.bySemanticsLabel('Backing is turquoise. Melody uses note colors.'), findsOneWidget);

    await tester.tap(find.text('Read'));
    await tester.pump();
    final roll = tester.widget<PianoRoll>(find.byType(PianoRoll));
    expect(triples(roll.notes), [[48, 0, 900], [64, 120, 310], [67, 600, 480]]);
    expect(triples(roll.left), triples(song.backing));
    expect(roll.description, contains('same melody and backing notes'));
    expect(roll.description, isNot(contains('different score')));

    await tester.tap(find.text('Play in game'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final game = tester.widget<SongPlayPage>(find.byType(SongPlayPage));
    expect(game.song, same(song));
    expect(game.chords, isFalse);
    expect(triples(game.song.notes), triples(song.notes));
    expect(triples(game.song.backing), triples(song.backing));
    expect(triples(song.guideNotes!), [[72, 0, 1200]]);
    expect(triples(song.guideLeft), [[43, 0, 1000]]);
    expect(triples(song.guideBeginner), [[84, 0, 500]]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('game melody is used even without a practice guide', (tester) async {
    usePhone(tester, landscape: true);
    const song = Song('Simple', [SongNote(60, 200, 450)],
      guideNotes: [SongNote(72, 0, 900)],
      guideBeginner: [SongNote(84, 0, 900)],
    );
    await pumpApp(tester, const SongGuidePage(song: song));
    expect(triples(tester.widget<FallingSongView>(find.byType(FallingSongView)).notes), [[60, 200, 450]]);
    expect(find.text('Melody + backing'), findsNothing);
    expect(find.text('Easy'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

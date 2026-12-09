import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/input/key_router.dart';
import 'package:key_games/midi/midi_input.dart';
import 'package:key_games/songs/song_list_page.dart';
import 'package:key_games/songs/known_songs_page.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/widgets/piano_strip.dart';

import 'helpers.dart';

const demo = Song('Test Song', [SongNote(61, 0, 300), SongNote(64, 300, 300)]);

void main() {
  testWidgets('favorites come from the shared song library', (tester) async {
    usePhone(tester, landscape: true);
    const another = Song('Another Song', [SongNote(65, 0, 300)], id: 'another');
    final services = await pumpApp(tester, const KnownSongsPage(songs: [demo, another]));
    await services.settings.setKnownSongs(const ['Missing title', 'Test Song']);
    await tester.pump();
    expect(find.text('Test Song'), findsOneWidget);
    expect(find.text('Missing title'), findsNothing);
    expect(services.settings.knownSongs.value, contains('Missing title'));

    await tester.tap(find.text('Browse songs'));
    await tester.pumpAndSettle();
    expect(find.text('Another Song'), findsOneWidget);
    await tester.tap(find.byTooltip('Add Another Song to favorites'));
    await tester.pump();
    expect(services.settings.isFavorite(another), isTrue);
    // The favorite button does not also open the song.
    expect(find.byType(SongGuidePage), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Another Song'), findsOneWidget);
    expect(find.text('Test Song'), findsOneWidget);
    await tester.tap(find.text('Another Song'));
    await tester.pumpAndSettle();
    expect(find.byType(SongGuidePage), findsOneWidget);
    expect(tester.widget<SongGuidePage>(find.byType(SongGuidePage)).song, same(another));
  });

  testWidgets('black-key navigation can favorite songs without opening them', (tester) async {
    usePhone(tester, landscape: true);
    const another = Song('Another Song', [SongNote(65, 0, 300)], id: 'another');
    final services = await pumpApp(tester, const SongListPage(songs: [demo, another]));
    await tester.pump(keySettle);
    Future<void> key(int note) async {
      services.midi.feed(NoteEvent(note, 100, on: true));
      await tester.pump();
      services.midi.feed(NoteEvent(note, 0, on: false));
      await tester.pump();
    }
    expect(find.textContaining('F#: favorite'), findsOneWidget);
    await key(66); // F# favorites the selected first song.
    expect(services.settings.isFavorite(demo), isTrue);
    expect(find.byType(SongListPage), findsOneWidget);
    await key(61); // C# selects the second song.
    await key(66);
    expect(services.settings.isFavorite(another), isTrue);
    await key(70); // A# still opens the selected song.
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SongListPage), findsNothing);
  });

  testWidgets('favorite control and achievement stars fit a phone', (tester) async {
    usePhone(tester);
    const longTitle = Song('A long song title that needs two lines', [SongNote(60, 0, 300)]);
    await pumpApp(
      tester,
      SongListPage(songs: const [longTitle], starsKey: (_) => 'test-stars'),
      textScale: 1.3,
    );
    expect(find.byTooltip('Add A long song title that needs two lines to favorites'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'guide shows the song in a scrollable roll without a playable keyboard',
    (tester) async {
      usePhone(tester);
      const longSong = Song('Roll', [
        SongNote(60, 0, 1000),
        SongNote(64, 0, 1000),
        SongNote(67, 60000, 1000),
      ]);
      await pumpApp(tester, const SongGuidePage(song: longSong));
      await tester.pump();
      await tester.tap(find.text('Read'));
      await tester.pump();
      expect(find.byKey(const ValueKey('roll-note-60')), findsOneWidget);
      expect(find.byKey(const ValueKey('roll-note-64')), findsOneWidget);
      expect(find.byKey(const ValueKey('roll-note-67')), findsOneWidget);
      expect(find.byType(PianoStrip), findsNothing);
      expect(find.text('Previous'), findsNothing);
      expect(find.text('Next'), findsNothing);
      final roll = find.byKey(const ValueKey('song-roll'));
      final before = tester.getTopLeft(roll).dy;
      await tester.drag(
        find.byKey(const ValueKey('song-roll-scroll')),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(roll).dy, lessThan(before));
      expect(
        find.byKey(const ValueKey('roll-note-60')),
        findsOneWidget,
      ); // Header stays visible.
    },
  );
  testWidgets('guide fits a landscape phone', (tester) async {
    usePhone(tester, landscape: true);
    await pumpApp(tester, const SongGuidePage(song: demo));
    await tester.pump();
    await tester.tap(find.text('Read'));
    await tester.pump();
    expect(find.byKey(const ValueKey('roll-note-61')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'key guide shows complete black-key groups without octave numbers',
    (tester) async {
      usePhone(tester);
      const song = Song('Groups', [
        SongNote(62, 0, 1000),
        SongNote(66, 1200, 500),
      ]);
      await pumpApp(tester, const SongGuidePage(song: song));
      await tester.pump();
      await tester.tap(find.text('Read'));
      await tester.pump();
      for (final pitch in [60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71]) {
        expect(find.byKey(ValueKey('roll-note-$pitch')), findsOneWidget);
      }
      final white = tester.widget<Container>(
        find.descendant(
          of: find.byKey(const ValueKey('roll-note-62')),
          matching: find.byType(Container),
        ),
      );
      final black = tester.widget<Container>(
        find.descendant(
          of: find.byKey(const ValueKey('roll-note-61')),
          matching: find.byType(Container),
        ),
      );
      expect(
        (white.decoration! as BoxDecoration).color,
        const Color(0xFFF4F1EC),
      );
      expect(
        (black.decoration! as BoxDecoration).color,
        const Color(0xFF141219),
      );
      expect(
        white.constraints!.maxHeight,
        greaterThan(black.constraints!.maxHeight),
      );
      expect(find.text('4'), findsNothing);
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/midi/midi_input.dart';
import 'package:key_games/songs/known_songs_page.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/songs/song_play_page.dart';
import 'package:key_games/widgets/piano_strip.dart';

import 'helpers.dart';

// A long, two-handed synthetic part: simultaneous notes, sustained notes and
// content at the end exercise the same layout as a real piano MIDI.
const landscapeSong = Song(
  'Landscape practice',
  [SongNote(60, 0, 500)],
  guideNotes: [
    SongNote(48, 0, 2500),
    SongNote(60, 0, 500),
    SongNote(64, 0, 500),
    SongNote(72, 700, 350),
    SongNote(84, 120000, 1500),
  ],
);

void main() {
  testWidgets('guide switches from the beginner line to playable two-hand chords', (
    tester,
  ) async {
    usePhone(tester, landscape: true);
    const song = Song(
      'Starter phrase',
      [SongNote(64, 0, 300)],
      guideNotes: [SongNote(67, 0, 180), SongNote(69, 400, 180)],
      guideLeft: [SongNote(52, 0, 700)],
      guideBeginner: [SongNote(55, 0, 180), SongNote(57, 400, 180)],
      practiceGuide: true,
    );
    final services = await pumpApp(tester, const SongGuidePage(song: song));
    await tester.tap(find.text('Read'));
    await tester.pump();
    expect(find.byKey(const ValueKey('roll-note-52')), findsNothing);
    expect(tester.widget<PianoRoll>(find.byType(PianoRoll)).notes.map((n) => n.note), [55, 57]);
    expect(find.text('Play right hand'), findsOneWidget);
    await tester.tap(find.text('Right hand'));
    await tester.pump();
    expect(tester.widget<PianoRoll>(find.byType(PianoRoll)).notes.map((n) => n.note), [67, 69]);
    expect(find.byKey(const ValueKey('roll-note-52')), findsNothing);
    expect(tester.getSize(find.byKey(const ValueKey('song-roll-scroll'))).height, greaterThan(145));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Easy'));
    await tester.pump();
    expect(tester.widget<PianoRoll>(find.byType(PianoRoll)).notes.map((n) => n.note), [55, 57]);
    await tester.tap(find.text('Both hands'));
    await tester.pump();
    expect(find.byKey(const ValueKey('roll-note-52')), findsOneWidget);
    expect(tester.widget<PianoRoll>(find.byType(PianoRoll)).notes.map((n) => n.note).toSet(), {52, 67, 69});
    expect(find.byKey(const ValueKey('song-roll-scroll')), findsOneWidget);
    await tester.tap(find.text('Play both hands'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final play = tester.widget<SongPlayPage>(find.byType(SongPlayPage));
    expect(play.song.notes.map((note) => note.note).toSet(), {52, 67, 69});
    expect(play.song.backing, isEmpty);
    expect(play.chords, isTrue);
    expect(tester.widget<PianoStrip>(find.byType(PianoStrip)).targetNotes, {52, 67});
    services.midi.feed(NoteEvent(52, 100, on: true));
    await tester.pump();
    expect(tester.widget<PianoStrip>(find.byType(PianoStrip)).targetNotes, {52, 67});
    services.midi.feed(NoteEvent(67, 100, on: true));
    await tester.pump();
    expect(tester.widget<PianoStrip>(find.byType(PianoStrip)).targetNotes, {69});
    expect(play.recordStars, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a beginner line and full right hand can be chosen without a left hand', (tester) async {
    usePhone(tester, landscape: true);
    const song = Song(
      'Right hand choices',
      [SongNote(60, 0, 300)],
      guideNotes: [SongNote(64, 0, 300), SongNote(67, 400, 300)],
      guideBeginner: [SongNote(60, 0, 300)],
      practiceGuide: true,
    );
    await pumpApp(tester, const SongGuidePage(song: song));
    await tester.tap(find.text('Read'));
    await tester.pump();
    expect(tester.widget<PianoRoll>(find.byType(PianoRoll)).notes.map((n) => n.note), [60]);
    expect(find.text('Both hands'), findsNothing);
    await tester.tap(find.text('Right hand'));
    await tester.pump();
    expect(tester.widget<PianoRoll>(find.byType(PianoRoll)).notes.map((n) => n.note), [64, 67]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('landscape roll stays readable and can scroll to the end', (
    tester,
  ) async {
    usePhone(tester, landscape: true);
    await pumpApp(
      tester,
      const SongGuidePage(song: landscapeSong),
      keyboard: false,
    );
    await tester.pump();
    await tester.tap(find.text('Read'));
    await tester.pump();

    final viewport = find.byKey(const ValueKey('song-roll-scroll'));
    final roll = find.byKey(const ValueKey('song-roll'));
    final low = find.byKey(const ValueKey('roll-note-48'));
    final high = find.byKey(const ValueKey('roll-note-84'));
    expect(viewport, findsOneWidget);
    expect(roll, findsOneWidget);
    expect(low, findsOneWidget);
    expect(high, findsOneWidget);
    expect(find.byType(PianoStrip), findsNothing);
    expect(tester.takeException(), isNull);

    // Leave enough actual viewport for a player to read a meaningful passage.
    expect(tester.getSize(viewport).height, greaterThan(145));
    expect(tester.getSize(low).width, greaterThan(14));
    expect(tester.getRect(low).left, greaterThanOrEqualTo(0));
    expect(
      tester.getRect(high).right,
      lessThanOrEqualTo(
        tester.view.physicalSize.width / tester.view.devicePixelRatio,
      ),
    );
    final headerY = tester.getTopLeft(low).dy;
    final rollY = tester.getTopLeft(roll).dy;
    expect(headerY, lessThan(rollY));

    await tester.drag(viewport, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(roll).dy, lessThan(rollY));
    expect(tester.getTopLeft(low).dy, closeTo(headerY, 0.1));

    final scrollable = find.descendant(
      of: viewport,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable.first).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(position.pixels, position.maxScrollExtent);
    expect(position.maxScrollExtent, greaterThan(1000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('landscape guide accommodates larger phone text', (tester) async {
    usePhone(tester, landscape: true);
    await pumpApp(
      tester,
      const SongGuidePage(song: landscapeSong),
      keyboard: false,
      textScale: 1.3,
    );
    await tester.pump();
    await tester.tap(find.text('Read'));
    await tester.pump();
    expect(find.byKey(const ValueKey('song-roll-scroll')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'starts near the first note and zoom preserves the visible time',
    (tester) async {
      usePhone(tester, landscape: true);
      const song = Song('Intro', [
        SongNote(60, 6000, 400),
        SongNote(64, 60000, 400),
      ]);
      await pumpApp(tester, const SongGuidePage(song: song), keyboard: false);
      await tester.pump();
      await tester.tap(find.text('Read'));
      await tester.pump();
      final viewport = find.byKey(const ValueKey('song-roll-scroll'));
      final scrollable = find.descendant(
        of: viewport,
        matching: find.byType(Scrollable),
      );
      final position = tester.state<ScrollableState>(scrollable.first).position;
      expect(position.pixels, closeTo(6000 / 1000 * 56 - 28, 1));
      final before = position.pixels;
      await tester.tap(find.byTooltip('Enlarge timing'));
      await tester.pump();
      await tester.pump();
      expect(position.pixels, closeTo(before * 2, 2));
      await tester.tap(find.byTooltip('About this arrangement'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining(
            'Timing and octaves may have been simplified',
          ),
        ),
        findsOneWidget,
      );
    },
  );
}

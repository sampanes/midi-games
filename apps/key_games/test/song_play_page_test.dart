import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/games/difficulty.dart';
import 'package:key_games/input/key_router.dart';
import 'package:key_games/midi/midi_input.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/songs/song_play_page.dart';
import 'package:key_games/widgets/piano_strip.dart';

import 'helpers.dart';

// C D E: the computer keys A, S, D.
const _song = Song('Three Notes', [
  SongNote(60, 0, 300),
  SongNote(62, 400, 300),
  SongNote(64, 800, 300),
]);

Future<void> _tapKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(key);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.sendKeyUpEvent(key);
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  const wideSong = Song('Wide draft', [
    SongNote(82, 0, 300),
    SongNote(94, 400, 300),
    SongNote(82, 800, 300),
  ]);

  testWidgets('wide song keeps written pitches when a MIDI key moves the picture', (tester) async {
    usePhone(tester, landscape: true);
    final services = await pumpApp(tester, const SongPlayPage(song: wideSong));
    await tester.pump(keySettle);
    Set<int> targets() => tester.widget<PianoStrip>(find.byType(PianoStrip)).targetNotes;
    Future<void> key(int note) async {
      services.midi.feed(NoteEvent(note, 100, on: true));
      await tester.pump();
      services.midi.feed(NoteEvent(note, 0, on: false));
      await tester.pump();
    }

    expect(targets(), {82});
    await key(82);
    expect(targets(), {94});
    await key(94);
    expect(targets(), {82});
    await key(82);
    expect(find.text('YAY!'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('wide song can be completed by touching its written piano keys', (tester) async {
    usePhone(tester, landscape: true);
    await pumpApp(tester, const SongPlayPage(song: wideSong), keyboard: false);
    await tester.pump(keySettle);
    Set<int> targets() => tester.widget<PianoStrip>(find.byType(PianoStrip)).targetNotes;
    Future<void> key(int note) async {
      final finder = find.byType(PianoStrip);
      final piano = tester.widget<PianoStrip>(finder);
      final span = piano.span!;
      final rect = tester.getRect(finder);
      final column = keyColumn(span.low, span.high, rect.width, note);
      await tester.tapAt(Offset(rect.left + column.left + column.width / 2, rect.top + rect.height * .3));
      await tester.pump();
    }

    expect(targets(), {82});
    await key(82);
    expect(targets(), {94});
    await key(94);
    expect(targets(), {82});
    await key(82);
    expect(find.text('YAY!'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('wide songs show their complete key span at hard level', (tester) async {
    usePhone(tester, landscape: true);
    await pumpApp(tester, const SongPlayPage(song: wideSong, difficulty: Difficulty.hard));
    final span = tester.widget<PianoStrip>(find.byType(PianoStrip)).span;
    expect(span, isNotNull);
    expect(span!.low, lessThanOrEqualTo(82));
    expect(span.high, greaterThanOrEqualTo(94));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a normal chart still follows the keyboard octave', (tester) async {
    usePhone(tester, landscape: true);
    final services = await pumpApp(tester, const SongPlayPage(song: _song));
    await tester.pump(keySettle);
    Future<void> key(int note) async {
      services.midi.feed(NoteEvent(note, 100, on: true));
      await tester.pump();
      services.midi.feed(NoteEvent(note, 0, on: false));
      await tester.pump();
    }

    await key(85); // An out-of-range press moves the 37-key picture up an octave.
    expect(tester.widget<PianoStrip>(find.byType(PianoStrip)).targetNotes, {72});
    await key(72);
    expect(tester.widget<PianoStrip>(find.byType(PianoStrip)).targetNotes, {74});
    await key(74);
    await key(76);
    expect(find.text('YAY!'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('song screen walks through the notes and plays back at the end', (tester) async {
    usePhone(tester);
    await pumpApp(tester, const SongPlayPage(song: _song));
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('Three Notes'), findsOneWidget);
    expect(find.text('C'), findsWidgets);

    await _tapKey(tester, LogicalKeyboardKey.keyF); // F: wrong, stays on C
    await _tapKey(tester, LogicalKeyboardKey.keyK); // high C: right letter, too high
    expect(find.text('Lower!'), findsOneWidget);
    await _tapKey(tester, LogicalKeyboardKey.keyA); // C
    await _tapKey(tester, LogicalKeyboardKey.keyS); // D
    await _tapKey(tester, LogicalKeyboardKey.keyD); // E: finished
    expect(find.text('YAY!'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 2000));
    expect(find.text('Listen to your song!'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 2000));
    expect(find.text('Play again'), findsOneWidget);

    // C on the keyboard is the Play again button.
    await _tapKey(tester, LogicalKeyboardKey.keyA);
    expect(find.text('Play again'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(const SizedBox());
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/audio/synth.dart';
import 'package:key_games/midi/midi_input.dart';
import 'package:key_games/songs/falling_song_view.dart';
import 'package:key_games/songs/known_songs_page.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/widgets/piano_strip.dart' show keyColumn;

import 'helpers.dart';

class _Preview implements SongPreviewVoice {
  final active = <int, int>{};
  final events = <String>[];

  @override
  void noteOn(int id, int note) {
    active[id] = note;
    events.add('on $id:$note');
  }

  @override
  void noteOff(int id) {
    if (active.remove(id) != null) events.add('off $id');
  }

  @override
  void stop() {
    active.clear();
    events.add('stop');
  }
}

class _PreviewSynth extends RecordingSynth {
  final preview = _Preview();

  @override
  SongPreviewVoice createSongPreviewVoice() => preview;
}

class _IndependentPreviewSynth extends RecordingSynth {
  final voices = <_Preview>[];

  @override
  SongPreviewVoice createSongPreviewVoice() {
    final voice = _Preview();
    voices.add(voice);
    return voice;
  }
}

void main() {
  testWidgets('falling notes play, pause, seek and mute without releasing MIDI voices', (tester) async {
    usePhone(tester, landscape: true);
    final synth = _PreviewSynth();
    const song = Song('Overlap', [
      SongNote(60, 0, 1000),
      SongNote(60, 500, 1000),
      SongNote(64, 500, 500),
    ]);
    await pumpApp(tester, const SongGuidePage(song: song), synth: synth);
    expect(find.bySemanticsLabel('Backing is turquoise. Melody uses note colors.'), findsNothing);
    expect(find.byKey(const ValueKey('falling-piano')), findsOneWidget);
    expect(find.byType(FallingSongView), findsOneWidget);
    expect(tester.takeException(), isNull);
    // The visual keys do not ask for taps and do not advance the timeline.
    await tester.tap(find.byKey(const ValueKey('falling-piano')));
    await tester.pump();
    expect(synth.preview.active, isEmpty);
    expect(synth.events, isEmpty);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2100));
    expect(synth.preview.active, {0: 60});
    await tester.pump(const Duration(milliseconds: 500));
    expect(synth.preview.active, {0: 60, 1: 60, 2: 64});
    await tester.pump(const Duration(milliseconds: 500));
    expect(synth.preview.active, {1: 60});
    expect(synth.events, isEmpty); // Live keyboard synth is untouched.

    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(synth.preview.active, isEmpty);
    final before = synth.preview.events.length;
    await tester.pump(const Duration(seconds: 1));
    expect(synth.preview.events.length, before);

    // Seeking while paused lights the held keys but makes no sound.
    tester.widget<Slider>(find.byKey(const ValueKey('falling-seek'))).onChanged!(600);
    await tester.pump();
    final dynamic painter = tester.widget<CustomPaint>(find.byKey(const ValueKey('falling-piano'))).painter;
    expect((painter.active as Set<SongNote>).map((n) => n.note).toSet(), {60, 64});
    expect(synth.preview.active, isEmpty);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    expect(synth.preview.active, {0: 60, 1: 60, 2: 64});
    await tester.tap(find.byTooltip('Mute playback'));
    await tester.pump();
    expect(synth.preview.active, isEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    expect(synth.preview.active, isEmpty);
    await tester.tap(find.byTooltip('Unmute playback'));
    await tester.pump();
    expect(synth.preview.active, {0: 60, 1: 60, 2: 64});
    await tester.tap(find.byTooltip('Start again'));
    await tester.pump();
    expect(synth.preview.active, isEmpty);
    await tester.pumpWidget(const SizedBox());
    expect(synth.preview.active, isEmpty);
  });

  testWidgets('piano plays white and black keys with independent multi-touch', (tester) async {
    usePhone(tester, landscape: true);
    final synth = _IndependentPreviewSynth();
    const song = Song('Touch', [SongNote(60, 0, 6000), SongNote(67, 6000, 1000)]);
    await pumpApp(tester, const SongGuidePage(song: song), synth: synth);
    final piano = find.byKey(const ValueKey('helper-piano-keys'));
    final rect = tester.getRect(piano);
    Offset key(int pitch, double y) {
      final col = keyColumn(60, 71, rect.width, pitch);
      return rect.topLeft + Offset(col.left + col.width / 2, rect.height * y);
    }
    final before = tester.widget<Slider>(find.byKey(const ValueKey('falling-seek'))).value;
    final white = await tester.startGesture(key(60, .85), pointer: 1);
    await tester.pump();
    expect(synth.voices, hasLength(2)); // Demo and touch own separate voices.
    expect(synth.voices[0].active, isEmpty);
    expect(synth.voices[1].active.values, [60]);
    dynamic painter = tester.widget<CustomPaint>(find.byKey(const ValueKey('falling-piano'))).painter;
    expect(painter.manualHeld, contains(60));
    final black = await tester.startGesture(key(61, .25), pointer: 2);
    await tester.pump();
    expect(synth.voices[1].active.values.toSet(), {60, 61});
    expect(tester.widget<Slider>(find.byKey(const ValueKey('falling-seek'))).value, before);
    // Dragging on the keyboard plays the next note rather than advancing song.
    await black.moveTo(key(62, .85));
    await tester.pump();
    expect(synth.voices[1].active.values.toSet(), {60, 62});
    await white.cancel();
    await tester.pump();
    expect(synth.voices[1].active.values, [62]);
    await black.up();
    await tester.pump();
    expect(synth.voices[1].active, isEmpty);
    painter = tester.widget<CustomPaint>(find.byKey(const ValueKey('falling-piano'))).painter;
    expect(painter.manualHeld, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MIDI and touch remain independent from the falling song', (tester) async {
    usePhone(tester, landscape: true);
    final synth = _IndependentPreviewSynth();
    const song = Song('Live', [SongNote(60, 0, 6000)]);
    final services = await pumpApp(tester, const SongGuidePage(song: song), synth: synth);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2100));
    expect(synth.voices[0].active.values, [60]);
    services.midi.feed(const NoteEvent(60, 100, on: true));
    await tester.pump();
    expect(synth.voices, hasLength(2));
    expect(synth.voices[1].active.values, [60]);
    expect(synth.voices[0].active.values, [60]);
    final dynamic painter = tester.widget<CustomPaint>(find.byKey(const ValueKey('falling-piano'))).painter;
    expect(painter.manualHeld, contains(60));
    services.midi.feed(const NoteEvent(60, 0, on: false));
    await tester.pump();
    expect(synth.voices[1].active, isEmpty);
    expect(synth.voices[0].active.values, [60]);
    services.midi.feed(const NoteEvent(62, 100, on: true));
    await tester.pump();
    services.midi.connected.value = const [];
    await tester.pump();
    expect(synth.voices[1].active, isEmpty); // Unplugging cannot leave a note held.
    expect(synth.voices[0].active.values, [60]);
    await tester.pumpWidget(const SizedBox());
    expect(synth.voices[0].active, isEmpty);
  });

  testWidgets('muting, pausing and restarting playback do not cut a touched key', (tester) async {
    usePhone(tester, landscape: true);
    final synth = _IndependentPreviewSynth();
    const song = Song('Independent', [SongNote(60, 0, 6000)]);
    await pumpApp(tester, const SongGuidePage(song: song), synth: synth);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2100));
    expect(synth.voices[0].active.values, [60]);
    final rect = tester.getRect(find.byKey(const ValueKey('helper-piano-keys')));
    final column = keyColumn(60, 64, rect.width, 60);
    final finger = await tester.startGesture(rect.topLeft + Offset(column.left + column.width / 2, rect.height * .85));
    await tester.pump();
    expect(synth.voices[1].active.values, [60]);
    await tester.tap(find.byTooltip('Mute playback'));
    await tester.pump();
    expect(synth.voices[0].active, isEmpty);
    expect(synth.voices[1].active.values, [60]);
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    await tester.tap(find.byTooltip('Start again'));
    await tester.pump();
    expect(synth.voices[1].active.values, [60]);
    await finger.up();
    await tester.pump();
    expect(synth.voices[1].active, isEmpty);
  });

  testWidgets('unfinished-song notice stays visible and can be read in full', (tester) async {
    usePhone(tester, landscape: true);
    const notice = 'Unfinished: missing phrases are intentionally silent.';
    const song = Song('Draft', [SongNote(60, 0, 300)], practiceNotice: notice);
    await pumpApp(tester, const SongGuidePage(song: song));
    expect(find.text(notice), findsOneWidget);
    await tester.tap(find.byTooltip('About these notes'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining(notice)), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read'));
    await tester.pump();
    expect(find.text(notice), findsOneWidget);
    expect(tester.widget<PianoRoll>(find.byType(PianoRoll)).description, contains(notice));
  });

  testWidgets('playback controls fit a narrow portrait phone with large text', (tester) async {
    usePhone(tester);
    const song = Song('Controls', [SongNote(60, 0, 300)]);
    await pumpApp(tester, const SongGuidePage(song: song), textScale: 1.3);
    expect(find.byTooltip('Play'), findsOneWidget);
    expect(find.byTooltip('Mute playback'), findsOneWidget);
    expect(find.byKey(const ValueKey('helper-piano-keys')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching parts or reading stops only the preview', (tester) async {
    usePhone(tester, landscape: true);
    final synth = _PreviewSynth();
    const song = Song('Choices', [SongNote(60, 0, 3000)],
      backing: [SongNote(48, 0, 3000)],
      practiceGuide: true,
      guideBeginner: [SongNote(60, 0, 3000)],
      guideNotes: [SongNote(64, 0, 3000)],
      guideLeft: [SongNote(48, 0, 3000)],
    );
    await pumpApp(tester, const SongGuidePage(song: song), synth: synth);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2100));
    expect(synth.preview.active.values, contains(60));
    await tester.tap(find.text('Melody + backing'));
    await tester.pump();
    expect(find.bySemanticsLabel('Backing is turquoise. Melody uses note colors.'), findsOneWidget);
    expect(synth.preview.active, isEmpty);
    expect(find.byTooltip('Play'), findsOneWidget);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2100));
    expect(synth.preview.active.values.toSet(), {48, 60});
    await tester.tap(find.text('Read'));
    await tester.pump();
    expect(synth.preview.active, isEmpty);
    expect(find.byType(PianoRoll), findsOneWidget);
    expect(synth.events, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('speed changes the timeline and replay stops at the end', (tester) async {
    usePhone(tester, landscape: true);
    final synth = _PreviewSynth();
    const song = Song('Speed', [SongNote(60, 0, 6000)]);
    await pumpApp(tester, const SongGuidePage(song: song), synth: synth);
    tester.widget<Slider>(find.byKey(const ValueKey('falling-seek'))).onChanged!(1000);
    await tester.pump();
    await tester.tap(find.byTooltip('Playback speed'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('0.5\u00d7').last);
    await tester.pump();
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Slider>(find.byKey(const ValueKey('falling-seek'))).value, closeTo(1500, 100));
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    tester.widget<Slider>(find.byKey(const ValueKey('falling-seek'))).onChanged!(5900);
    await tester.pump();
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Play'), findsOneWidget);
    expect(synth.preview.active, isEmpty);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    expect(tester.widget<Slider>(find.byKey(const ValueKey('falling-seek'))).value, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a delayed frame skips notes that have completely elapsed', (tester) async {
    usePhone(tester, landscape: true);
    final synth = _PreviewSynth();
    const song = Song('Delayed frame', [
      SongNote(60, 0, 100),
      SongNote(62, 150, 100),
      SongNote(64, 250, 5000),
    ]);
    await pumpApp(tester, const SongGuidePage(song: song), synth: synth);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(synth.preview.events, isNot(contains('on 0:60')));
    expect(synth.preview.events, isNot(contains('on 1:62')));
    expect(synth.preview.active, {2: 64});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a compact piano phrase fits a landscape phone without side scrolling', (tester) async {
    tester.view.physicalSize = const Size(2316, 1080);
    tester.view.devicePixelRatio = 2.8125;
    addTearDown(tester.view.reset);
    const song = Song('Compact phrase', [
      SongNote(57, 0, 300), SongNote(65, 400, 300), SongNote(70, 800, 300),
    ]);
    await pumpApp(tester, const SongGuidePage(song: song));
    final scrollable = find.ancestor(
      of: find.byKey(const ValueKey('falling-piano')),
      matching: find.byType(Scrollable),
    ).first;
    expect(tester.state<ScrollableState>(scrollable).position.maxScrollExtent, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('wide piano follows upcoming melody and respects a manual touch', (tester) async {
    usePhone(tester, landscape: true);
    const song = Song('Wide', [SongNote(24, 0, 6000), SongNote(96, 2500, 6000)]);
    await pumpApp(tester, const SongGuidePage(song: song));
    await tester.pump();
    final scrollable = find.ancestor(
      of: find.byKey(const ValueKey('falling-piano')),
      matching: find.byType(Scrollable),
    ).first;
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(100));
    expect(position.pixels, 0);
    tester.widget<Slider>(find.byKey(const ValueKey('falling-seek'))).onChanged!(3000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(position.pixels, greaterThan(100)); // Seeking shows the new passage.
    tester.widget<Slider>(find.byKey(const ValueKey('falling-seek'))).onChanged!(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(position.pixels, 0);
    // Rewind restores the original lead-in before playback.
    await tester.tap(find.byTooltip('Start again'));
    await tester.pump();
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 3500));
    await tester.pump(const Duration(milliseconds: 400));
    expect(position.pixels, greaterThan(100));
    final followed = position.pixels;
    await tester.pump(const Duration(milliseconds: 400));
    expect(position.pixels, followed); // A long prior note must not pull it back.

    final gesture = await tester.startGesture(tester.getCenter(scrollable));
    final second = await tester.startGesture(tester.getCenter(scrollable));
    position.jumpTo(0);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(position.pixels, 0); // Never fight a finger on the piano roll.
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(position.pixels, 0); // The other finger is still down.
    await second.up();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(position.pixels, 0); // Leave time to explore after a swipe.
    await tester.pumpWidget(const SizedBox());
  });
}

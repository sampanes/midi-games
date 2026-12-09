import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/audio/synth.dart';
import 'package:key_games/songs/falling_song_view.dart';
import 'package:key_games/songs/known_songs_page.dart';
import 'package:key_games/songs/song.dart';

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
    await tester.tap(find.byTooltip('Mute sound'));
    await tester.pump();
    expect(synth.preview.active, isEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    expect(synth.preview.active, isEmpty);
    await tester.tap(find.byTooltip('Turn sound on'));
    await tester.pump();
    expect(synth.preview.active, {0: 60, 1: 60, 2: 64});
    await tester.tap(find.byTooltip('Start again'));
    await tester.pump();
    expect(synth.preview.active, isEmpty);
    await tester.pumpWidget(const SizedBox());
    expect(synth.preview.active, isEmpty);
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
    await tester.tap(find.text('0.5×').last);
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
    position.jumpTo(0);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(position.pixels, 0); // Never fight a finger on the piano roll.
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(position.pixels, 0); // Leave time to explore after a swipe.
    await tester.pumpWidget(const SizedBox());
  });
}

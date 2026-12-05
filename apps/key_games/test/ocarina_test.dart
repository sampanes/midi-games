import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/audio/ocarina_voice.dart';
import 'package:key_games/audio/synth.dart';
import 'package:key_games/main.dart';
import 'package:key_games/midi/midi_input.dart';
import 'package:key_games/ocarina/ocarina.dart';
import 'package:key_games/ocarina/ocarina_play_page.dart';
import 'package:key_games/songs/song.dart';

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

void main() {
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

  testWidgets(
    'learn from the saved song list and keep extra MIDI keys silent',
    (tester) async {
      final synth = _RecordingSynth();
      final services = await testServices(synth: synth);
      await services.settings.setKnownSongs(['Twinkle Twinkle Little Star']);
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
      expect(find.text('Note 1 of 3'), findsOneWidget);
      expect(find.text('C5'), findsOneWidget);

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
    await tester.tap(find.text('Play slowly'));
    await tester.pump();
    expect(find.text('Get ready…'), findsOneWidget);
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
}

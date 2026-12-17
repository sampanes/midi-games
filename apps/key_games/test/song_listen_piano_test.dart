import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/audio/synth.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/songs/song_listen_page.dart';

import 'helpers.dart';

class _Piano implements SongPreviewVoice {
  final events = <String>[];
  @override
  void noteOn(int id, int note) => events.add('on $id:$note');
  @override
  void noteOff(int id) => events.add('off $id');
  @override
  void stop() => events.add('stop');
}

class _Synth extends RecordingSynth {
  final piano = _Piano();
  @override
  SongPreviewVoice createSongPreviewVoice() => piano;
}

void main() {
  testWidgets('song listening plays the melody on its independent piano voice', (tester) async {
    usePhone(tester);
    final synth = _Synth();
    const song = Song('Melody', [SongNote(60, 0, 200), SongNote(64, 300, 200)]);
    await pumpApp(tester, const SongListenPage(song: song), synth: synth, keyboard: false);
    await tester.pump(const Duration(milliseconds: 1));
    expect(synth.piano.events, contains('on 0:60'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(synth.piano.events, contains('off 0'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(synth.piano.events, contains('on 1:64'));
    expect(synth.events, isEmpty);
    await tester.pumpWidget(const SizedBox());
    expect(synth.piano.events.last, 'stop');
  });

  testWidgets('a short note is released at its duration and disposal stops the voice', (tester) async {
    usePhone(tester);
    final synth = _Synth();
    const song = Song('Short note', [SongNote(62, 0, 8), SongNote(64, 100, 500)]);
    await pumpApp(tester, const SongListenPage(song: song), synth: synth, keyboard: false);
    await tester.pump(const Duration(milliseconds: 1));
    expect(synth.piano.events, contains('on 0:62'));
    await tester.pump(const Duration(milliseconds: 8));
    expect(synth.piano.events, contains('off 0'));
    await tester.pumpWidget(const SizedBox());
    expect(synth.piano.events.last, 'stop');
    await tester.pump(const Duration(milliseconds: 200));
    expect(synth.piano.events, isNot(contains('on 1:64')));
  });
}

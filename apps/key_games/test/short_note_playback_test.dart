import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/audio/synth.dart';
import 'package:key_games/songs/known_songs_page.dart';
import 'package:key_games/songs/song.dart';

import 'helpers.dart';

class _Voice implements SongPreviewVoice {
  final events = <String>[];
  @override void noteOn(int id, int note) => events.add('on $id:$note');
  @override void noteOff(int id) => events.add('off $id');
  @override void stop() => events.add('stop');
}

class _Synth extends RecordingSynth {
  final preview = _Voice();
  @override SongPreviewVoice createSongPreviewVoice() => preview;
}

void main() {
  testWidgets('a short note between normal frames gets an audible release', (tester) async {
    usePhone(tester, landscape: true);
    final synth = _Synth();
    const song = Song('Short notes', [
      SongNote(60, 0, 100),
      SongNote(64, 30, 4),
      SongNote(67, 200, 100),
    ]);
    await pumpApp(tester, const SongGuidePage(song: song), synth: synth);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2000));
    await tester.pump(const Duration(milliseconds: 40));
    expect(synth.preview.events, contains('on 1:64'));
    expect(synth.preview.events, isNot(contains('off 1')));
    await tester.pump(const Duration(milliseconds: 30));
    expect(synth.preview.events, contains('off 1'));
  });

  testWidgets('pausing cancels a short note release', (tester) async {
    usePhone(tester, landscape: true);
    final synth = _Synth();
    const song = Song('Short notes', [
      SongNote(60, 0, 100),
      SongNote(64, 30, 4),
      SongNote(67, 200, 100),
    ]);
    await pumpApp(tester, const SongGuidePage(song: song), synth: synth);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2000));
    await tester.pump(const Duration(milliseconds: 40));
    expect(synth.preview.events, contains('on 1:64'));
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    final afterPause = synth.preview.events.length;
    await tester.pump(const Duration(milliseconds: 100));
    expect(synth.preview.events.length, afterPause);
  });
}

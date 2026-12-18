import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/songs/song_listen_page.dart';

import 'helpers.dart';

void main() {
  testWidgets('listening duration includes a trailing accompaniment', (tester) async {
    usePhone(tester);
    const song = Song('Accompanied tune', [SongNote(60, 0, 200)], backing: [
      SongNote(48, 400, 2600),
    ]);
    await pumpApp(tester, const SongListenPage(song: song), keyboard: false);
    expect(find.text('0:00 / 0:03'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

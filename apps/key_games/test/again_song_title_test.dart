import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/app/services.dart';
import 'package:key_games/app/settings.dart';
import 'package:key_games/audio/synth.dart';
import 'package:key_games/main.dart';
import 'package:key_games/midi/midi_input.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/songs/song_library.dart';
import 'package:key_games/songs/song_listen_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

class _Songs extends SongLibrary {
  final ready = Completer<List<Song>>();

  @override
  Future<List<Song>> songs(AssetBundle bundle) => ready.future;
}

void main() {
  testWidgets('Again displays a renamed song and opens its saved title', (tester) async {
    usePhone(tester, landscape: true);
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    settings.setLastGame(const LastGame('box', 0, 'Old tune'));
    final library = _Songs();
    final services = AppServices(
      synth: Synth(), midi: MidiInput(), settings: settings, songLibrary: library,
    );
    services.router.start();
    addTearDown(services.dispose);
    await tester.pumpWidget(KeyGamesApp(services: services));
    await tester.pump();
    expect(find.text('Again'), findsOneWidget);
    expect(find.textContaining('plays Song Box again.'), findsOneWidget);

    library.ready.complete([
      const Song('New tune', [SongNote(60, 0, 200)], previousTitles: ['Old tune']),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('plays New tune again.'), findsOneWidget);
    expect(settings.lastGame.value?.song, 'Old tune');
    await tester.tap(find.text('Again'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<SongListenPage>(find.byType(SongListenPage)).song.title, 'New tune');
  });
}

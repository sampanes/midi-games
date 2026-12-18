import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/app/settings.dart';
import 'package:key_games/input/key_router.dart';
import 'package:key_games/settings/settings_page.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/songs/song_list_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

const _songs = [
  Song('First tune', [SongNote(60, 0, 200)], id: 'first', group: 'Holidays'),
  Song('Second tune', [SongNote(62, 0, 200)], id: 'second', group: 'Holidays'),
];

void main() {
  testWidgets('song lists show no search box or cleanup flags until Parent tools is on', (tester) async {
    usePhone(tester);
    final services = await pumpApp(tester, const SongListPage(songs: _songs, levels: false), keyboard: false);
    expect(find.text('First tune'), findsOneWidget);
    expect(find.byKey(const ValueKey('song-search')), findsNothing);
    expect(find.byTooltip('Mark First tune for cleanup'), findsNothing);
    expect(find.textContaining('Cleanup ('), findsNothing);

    services.settings.setParentTools(true);
    await tester.pump();
    expect(find.byKey(const ValueKey('song-search')), findsOneWidget);
    expect(find.byTooltip('Mark First tune for cleanup'), findsOneWidget);
    expect(find.text('Cleanup (0)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings A turns Parent tools on and off, and the choice is saved', (tester) async {
    final services = await pumpApp(tester, const SettingsPage());
    await tester.pump(keySettle);
    expect(find.text('Parent tools'), findsOneWidget);
    expect(services.settings.parentTools.value, isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyH); // H: the A key
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyH);
    await tester.pump();
    expect(services.settings.parentTools.value, isTrue);
    expect(find.text('On: song search and cleanup flags'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getBool('parentTools'), isTrue);
    expect((await Settings.load()).parentTools.value, isTrue);
  });
}

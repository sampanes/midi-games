import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/songs/song_list_page.dart';
import 'package:key_games/songs/song_search.dart';

import 'helpers.dart';

const _songs = [
  Song('March of the Paper Lantern', [SongNote(60,0,100)], group: 'Parade',
      searchTerms: ['Lanternmaker', 'Festival Suite']),
  Song('Winter Song', [SongNote(62,0,100)], group: 'Holidays'),
  Song('Caf\u00e9 Waltz', [SongNote(65,0,100)], group: 'Dances'),
  Song('Garden Song', [SongNote(64,0,100)], group: 'Pop', searchTerms: ['Ottoline Bramwell']),
];

void main() {
  test('search matches aliases, misspellings, spaces and categories offline', () {
    expect(searchSongs(_songs, 'lantern maker').map((s) => s.title), ['March of the Paper Lantern']);
    expect(searchSongs(_songs, 'lantern makr').map((s) => s.title), ['March of the Paper Lantern']);
    expect(searchSongs(_songs, 'otoline bramwel').map((s) => s.title), ['Garden Song']);
    expect(searchSongs(_songs, 'holiday').map((s) => s.title), ['Winter Song']);
    expect(searchSongs(_songs, 'papr lantrn').map((s) => s.title), ['March of the Paper Lantern']);
    expect(searchSongs(_songs, 'cafe waltz').map((s) => s.title), ['Caf\u00e9 Waltz']);
    expect(searchSongs(_songs, 'zzzzzzz'), isEmpty);
  });

  testWidgets('search reaches songs across groups and opens the matching song', (tester) async {
    usePhone(tester);
    (await pumpApp(tester, SongListPage(
      songs: _songs, levels: false,
      play: (song) => Scaffold(body: Text('Opened ${song.title}')),
    ), keyboard: false)).settings.setParentTools(true);
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('song-search')), 'lantern makr');
    await tester.pump();
    expect(find.text('March of the Paper Lantern'), findsOneWidget);
    expect(find.text('Winter Song'), findsNothing);
    await tester.tap(find.text('March of the Paper Lantern'));
    await tester.pumpAndSettle();
    expect(find.text('Opened March of the Paper Lantern'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('typing backspace in search does not navigate away', (tester) async {
    usePhone(tester);
    (await pumpApp(tester, const SongListPage(songs: _songs, levels: false), keyboard: false))
        .settings.setParentTools(true);
    await tester.pump();
    await tester.tap(find.text('Holidays'));
    await tester.pumpAndSettle();
    expect(find.byType(SongListPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('song-search')));
    await tester.enterText(find.byKey(const ValueKey('song-search')), 'winter');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(find.byType(SongListPage), findsOneWidget);
    expect(find.text('Winter Song'), findsOneWidget);
  });

  testWidgets('search from one category also finds songs in other categories', (tester) async {
    usePhone(tester);
    (await pumpApp(tester, const SongListPage(songs: _songs, levels: false), keyboard: false))
        .settings.setParentTools(true);
    await tester.pump();
    await tester.tap(find.text('Holidays'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('song-search')), 'lantern makr');
    await tester.pump();
    expect(find.text('March of the Paper Lantern'), findsOneWidget);
    expect(find.text('Winter Song'), findsNothing);
  });

  testWidgets('search and cleanup controls fit with phone keyboard and larger text', (tester) async {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    (await pumpApp(tester, const SongListPage(songs: _songs, levels: false), keyboard: false, textScale: 1.3))
        .settings.setParentTools(true);
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('song-search')), 'lantern makr');
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await tester.pump();
    expect(find.text('March of the Paper Lantern'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

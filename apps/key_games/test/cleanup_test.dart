import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/app/settings.dart';
import 'package:key_games/songs/cleanup_mirror.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/songs/song_list_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

const first = Song('First tune', [SongNote(60,0,200)], id: 'first', group: 'Holidays');
const second = Song('Second tune', [SongNote(62,0,200)], id: 'second', group: 'Ballet');

void main() {
  test('marks persist and the readable mirror reflects rapid changes', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    final folder = await Directory.systemTemp.createTemp('key-games-cleanup-');
    addTearDown(() => folder.delete(recursive: true));
    final mirror = CleanupMirror(settings: settings, directory: () async => folder)..start();
    addTearDown(mirror.dispose);
    await Future.wait([settings.toggleCleanup(first), settings.toggleCleanup(second)]);
    await mirror.pending;
    final saved = jsonDecode(await File('${folder.path}/cleanup-list.json').readAsString()) as Map;
    expect((saved['songs'] as List).map((s) => s['title']).toList(), ['First tune', 'Second tune']);
    expect((await Settings.load()).needsCleanup(first), isTrue);
    await settings.toggleCleanup(first);
    await mirror.pending;
    final after = jsonDecode(await File('${folder.path}/cleanup-list.json').readAsString()) as Map;
    expect((after['songs'] as List).map((s) => s['title']).toList(), ['Second tune']);
    expect((await Settings.load()).needsCleanup(first), isFalse);
    expect(cleanupText(settings.cleanupMarks.value), contains('Second tune (Ballet)'));
  });

  testWidgets('song card can be flagged and removed from the cleanup list', (tester) async {
    usePhone(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final services = await pumpApp(tester, const SongListPage(songs: [first], levels: false), keyboard: false);
    services.settings.setParentTools(true);
    await tester.pump();
    await tester.tap(find.byTooltip('Mark First tune for cleanup'));
    await tester.pump();
    expect(find.byTooltip('Unmark First tune for cleanup'), findsOneWidget);
    await tester.tap(find.text('Cleanup (1)'));
    await tester.pumpAndSettle();
    expect(find.text('First tune'), findsOneWidget);
    await tester.tap(find.text('Copy list'));
    await tester.pump();
    expect(copied, contains('First tune (Holidays)'));
    await tester.tap(find.byTooltip('Remove First tune from cleanup list'));
    await tester.pump();
    expect(find.text('No songs marked yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/app/services.dart';
import 'package:key_games/app/settings.dart';
import 'package:key_games/audio/synth.dart';
import 'package:key_games/midi/midi_input.dart';
import 'package:key_games/songs/song_import_page.dart';
import 'package:key_games/songs/song_library.dart';
import 'package:key_games/songs/song_pack.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _BundledSong extends CachingAssetBundle {
  _BundledSong({this.duplicate = false, this.renamed = false});

  static const path = 'assets/builtin/familiar.json';
  static const alternative = 'assets/songs/familiar.json';
  final bool duplicate;
  final bool renamed;

  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage({
        path: [
          {'asset': path},
        ],
        if (duplicate)
          alternative: [
            {'asset': alternative},
          ],
      })!;
    }
    if (key == path || key == alternative) {
      return ByteData.sublistView(
        Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'title': key == path && !renamed ? 'Familiar tune' : 'The familiar tune',
              if (renamed) 'previousTitles': ['Familiar tune'],
              'group': 'Kids',
              'notes': [
                [key == path ? 60 : 62, 0, 300],
              ],
            }),
          ),
        ),
      );
    }
    throw FlutterError('Asset does not exist: $key');
  }
}

class _RevisedSongs extends CachingAssetBundle {
  static const oldPath = 'assets/songs/old.json';
  static const newPath = 'assets/songs/revised.json';

  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage({
        oldPath: [{'asset': oldPath}],
        newPath: [{'asset': newPath}],
      })!;
    }
    if (key != oldPath && key != newPath) throw FlutterError('Unknown asset');
    final revised = key == newPath;
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(jsonEncode({
      'title': revised ? 'Updated tune' : 'Old tune',
      if (revised) ...{
        'supersedesIds': ['old'],
        'previousTitles': ['Old tune'],
      },
      'notes': [[revised ? 72 : 60, 0, 300]],
    }))));
  }
}

class _RetiredSongs extends CachingAssetBundle {
  static const song = 'assets/songs/old.json';
  static const policy = 'assets/songs/retired-song-refs.txt';
  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage({
        song: [{'asset': song}], policy: [{'asset': policy}],
      })!;
    }
    final data = switch (key) {
      song => jsonEncode({'title':'Retired tune', 'notes': [[60,0,200]]}),
      policy => 'id:old\ntitle:retired tune\n',
      _ => throw FlutterError('Unknown asset'),
    };
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(data)));
  }
}

Map<String, Object> _entry(String id, String title, {int pitch = 64}) => {
  'id': id,
  'song': {
    'title': title,
    'group': 'Kids',
    'notes': [
      [pitch, 0, 200],
    ],
  },
  'guide': {
    'notes': [
      [pitch, 0, 200],
    ],
    'left': [
      [48, 0, 200],
    ],
    'beginner': [
      [pitch - 12, 0, 200],
    ],
    'practice': true,
  },
};

String _packJson(List<Map<String, Object>> entries, {int version = 1}) =>
    jsonEncode({
      'format': 'key-games-songs',
      'version': version,
      'songs': entries,
    });

void main() {
  test('retired titles stay out of the song list even with an imported copy', () async {
    final folder = await Directory.systemTemp.createTemp('key-games-retired-');
    addTearDown(() => folder.delete(recursive: true));
    final library = SongLibrary(directory: () async => folder);
    await library.importPack(
      SongPack.decode(_packJson([_entry('another-id', 'Retired tune', pitch: 67)])),
      _BundledSong(),
    );
    expect(await library.songs(_RetiredSongs()), isEmpty);
    expect((await library.importedSongs()).single.notes.single.note, 67);
  });

  test('bundled revision hides an old imported chart without deleting it', () async {
    final folder = await Directory.systemTemp.createTemp('key-games-revision-');
    addTearDown(() => folder.delete(recursive: true));
    final library = SongLibrary(directory: () async => folder);
    await library.importPack(
      SongPack.decode(_packJson([_entry('old', 'Old tune', pitch: 67)])),
      _BundledSong(),
    );
    final file = File('${folder.path}/songs-v1.json');
    final before = await file.readAsString();
    final songs = await SongLibrary(directory: () async => folder).songs(_RevisedSongs());
    expect(songs.map((song) => song.title), ['Updated tune']);
    expect(songs.single.notes.single.note, 72);
    expect(songs.single.matchesTitle('Old tune'), isTrue);
    SharedPreferences.setMockInitialValues({'favoriteSongs': ['id:old']});
    final settings = await Settings.load();
    expect(settings.isFavorite(songs.single), isTrue);
    await settings.toggleFavorite(songs.single);
    expect(settings.favoriteSongs.value, isEmpty);
    expect((await library.importedSongs()).single.notes.single.note, 67);
    expect(await file.readAsString(), before);
  });

  test('a revision also hides an old title under a different imported ID', () async {
    final folder = await Directory.systemTemp.createTemp('key-games-old-title-');
    addTearDown(() => folder.delete(recursive: true));
    final library = SongLibrary(directory: () async => folder);
    await library.importPack(
      SongPack.decode(_packJson([_entry('different-id', 'Old tune', pitch: 67)])),
      _BundledSong(),
    );
    final songs = await SongLibrary(directory: () async => folder).songs(_RevisedSongs());
    expect(songs.map((song) => song.title), ['Updated tune']);
    expect(songs.single.notes.single.note, 72);
    expect((await library.importedSongs()).single.notes.single.note, 67);
  });

  test('an imported edit of the current revision still wins', () async {
    final folder = await Directory.systemTemp.createTemp('key-games-current-edit-');
    addTearDown(() => folder.delete(recursive: true));
    final library = SongLibrary(directory: () async => folder);
    await library.importPack(
      SongPack.decode(_packJson([_entry('revised', 'Updated tune', pitch: 79)])),
      _BundledSong(),
    );
    final songs = await SongLibrary(directory: () async => folder).songs(_RevisedSongs());
    expect(songs.map((song) => song.title), ['Updated tune']);
    expect(songs.single.notes.single.note, 79);
    SharedPreferences.setMockInitialValues({'favoriteSongs': ['id:old']});
    expect((await Settings.load()).isFavorite(songs.single), isTrue);
  });

  test('a bundled rename preserves old favorites and game score keys', () async {
    SharedPreferences.setMockInitialValues({
      'favoriteSongs': ['title:familiar tune'],
    });
    final settings = await Settings.load();
    final song = (await SongLibrary().songs(_BundledSong(renamed: true))).single;
    expect(song.title, 'The familiar tune');
    expect(song.matchesTitle('Familiar tune'), isTrue);
    expect(song.progressTitle, 'Familiar tune');
    expect(settings.isFavorite(song), isTrue);
  });

  test('a bundled rename displays for an imported copy without changing its music', () async {
    final folder = await Directory.systemTemp.createTemp('key-games-renamed-copy-');
    addTearDown(() => folder.delete(recursive: true));
    final library = SongLibrary(directory: () async => folder);
    await library.importPack(
      SongPack.decode(_packJson([_entry('familiar', 'Familiar tune', pitch: 67)])),
      _BundledSong(),
    );
    final file = File('${folder.path}/songs-v1.json');
    final before = await file.readAsString();
    final renamed = (await SongLibrary(directory: () async => folder)
        .songs(_BundledSong(renamed: true))).single;
    expect(renamed.title, 'The familiar tune');
    expect(renamed.progressTitle, 'Familiar tune');
    expect(renamed.matchesTitle('Familiar tune'), isTrue);
    expect(renamed.notes.single.note, 67);
    expect(renamed.guideLeft.single.note, 48);
    expect(renamed.guideBeginner.single.note, 55);
    expect(await file.readAsString(), before);

    await library.importPack(
      SongPack.decode(_packJson([_entry('familiar', 'My own title', pitch: 69)])),
      _BundledSong(),
    );
    final custom = (await SongLibrary(directory: () async => folder)
        .songs(_BundledSong(renamed: true))).single;
    expect(custom.title, 'My own title');
    expect(custom.notes.single.note, 69);
  });

  test('a chart notice survives import and library reload', () async {
    final folder = await Directory.systemTemp.createTemp('key-games-notice-');
    addTearDown(() => folder.delete(recursive: true));
    final asset = _BundledSong();
    final entry = _entry('draft', 'Unfinished draft');
    (entry['song'] as Map<String, Object>)['practiceNotice'] =
        'Unfinished: the unknown phrases are silent.';
    final library = SongLibrary(directory: () async => folder);
    await library.importPack(SongPack.decode(_packJson([entry])), asset);
    final reloaded = SongLibrary(directory: () async => folder);
    final draft = (await reloaded.songs(asset)).singleWhere((song) => song.id == 'draft');
    expect(draft.practiceNotice, 'Unfinished: the unknown phrases are silent.');
  });

  test('a favorite follows an updated shared song and its new notes', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    final library = SongLibrary();
    final asset = _BundledSong();
    final original = (await library.songs(asset)).single;
    await settings.toggleFavorite(original);

    await library.importPack(
      SongPack.decode(_packJson([_entry('familiar', 'Renamed tune', pitch: 67)])),
      asset,
    );
    final updated = (await library.songs(asset)).single;
    expect(settings.isFavorite(updated), isTrue);
    expect(updated.title, 'Renamed tune');
    expect(updated.notes.single.note, 67);
    expect((await Settings.load()).isFavorite(updated), isTrue);
  });

  test('replacement, a new song and undo survive library restarts', () async {
    final folder = await Directory.systemTemp.createTemp('key-games-import-');
    addTearDown(() => folder.delete(recursive: true));
    final asset = _BundledSong();
    final library = SongLibrary(directory: () async => folder);
    final first = SongPack.decode(
      _packJson([
        _entry('familiar', 'Renamed tune'),
        _entry('new-tune', 'New tune'),
      ]),
    );
    expect(await library.importPack(first, asset), 2);
    expect(await library.importPack(first, asset), 0);

    final restarted = SongLibrary(directory: () async => folder);
    final songs = await restarted.songs(asset);
    expect(songs.map((song) => song.title), ['New tune', 'Renamed tune']);
    final renamed = songs.last;
    expect(renamed.matchesTitle('Familiar tune'), isTrue);
    expect(renamed.progressTitle, 'Familiar tune');
    expect(renamed.guideLeft.single.note, 48);
    expect(renamed.guideBeginner.single.note, 52);
    expect(await restarted.canUndo(), isTrue);
    expect(await restarted.undo(), isTrue);

    final restored = SongLibrary(directory: () async => folder);
    expect((await restored.songs(asset)).single.title, 'Familiar tune');
    expect(await restored.canUndo(), isFalse);
  });

  test(
    'an invalid pack or conflicting title leaves the library intact',
    () async {
      final library = SongLibrary();
      final asset = _BundledSong();
      await library.importPack(
        SongPack.decode(_packJson([_entry('other-tune', 'Other tune')])),
        asset,
      );
      expect(
        () =>
            SongPack.decode(_packJson([_entry('bad', 'Invalid', pitch: 200)])),
        throwsFormatException,
      );
      expect(
        () =>
            SongPack.decode(_packJson([_entry('bad', 'Invalid')], version: 2)),
        throwsFormatException,
      );
      expect(
        () => SongPack.decode(
          _packJson([_entry('a', 'First'), _entry('a', 'Second')]),
        ),
        throwsFormatException,
      );
      await expectLater(
        library.importPack(
          SongPack.decode(
            _packJson([
              _entry('familiar', 'Replacement'),
              _entry('other-tune', 'Familiar tune'),
            ]),
          ),
          asset,
        ),
        throwsFormatException,
      );
      expect((await library.songs(asset)).map((song) => song.title), [
        'Familiar tune',
        'Other tune',
      ]);
      expect(await library.undo(), isTrue);
      expect((await library.songs(asset)).single.title, 'Familiar tune');
    },
  );

  test(
    'bundled copies with the same ID use the private chart and keep both names',
    () async {
      final library = SongLibrary();
      final asset = _BundledSong(duplicate: true);
      final bundled = (await library.songs(asset)).single;
      expect(bundled.title, 'The familiar tune');
      expect(bundled.notes.single.note, 62);
      expect(bundled.matchesTitle('Familiar tune'), isTrue);
      expect(bundled.progressTitle, 'The familiar tune');
      await library.importPack(
        SongPack.decode(_packJson([_entry('familiar', 'The familiar tune')])),
        asset,
      );
      final song = (await library.songs(asset)).single;
      expect(song.matchesTitle('Familiar tune'), isTrue);
      expect(song.progressTitle, 'The familiar tune');
      expect(await library.undo(), isTrue);
      expect((await library.songs(asset)).single.notes.single.note, 62);
    },
  );

  testWidgets('an imported tune can be opened then removed with undo', (
    tester,
  ) async {
    const channel = MethodChannel('key_games/song_files');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickSongPack');
      return Uint8List.fromList(
        utf8.encode(_packJson([_entry('new-tune', 'New tune')])),
      );
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    final services = AppServices(
      synth: Synth(),
      midi: MidiInput(),
      settings: (await Settings.load()),
    );
    addTearDown(services.dispose);
    await tester.pumpWidget(
      services.provide(
        child: MaterialApp(
          home: DefaultAssetBundle(
            bundle: _BundledSong(),
            child: SongImportPage(
              guide: (song) => Scaffold(body: Text('Play ${song.title}')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Import song pack'));
    await tester.pumpAndSettle();
    expect(find.text('1 song imported.'), findsOneWidget);
    await tester.tap(find.text('New tune'));
    await tester.pumpAndSettle();
    expect(find.text('Play New tune'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo last import'));
    await tester.pumpAndSettle();
    expect(find.text('Previous versions restored.'), findsOneWidget);
    expect(find.text('New tune'), findsNothing);
  });
}

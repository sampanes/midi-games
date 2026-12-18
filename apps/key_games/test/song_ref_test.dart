import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/songs/cleanup_mark.dart';
import 'package:key_games/songs/song.dart';
import 'package:key_games/songs/song_library.dart';
import 'package:key_games/songs/song_ref.dart';

const _revision = Song('New Tune', [SongNote(60, 0, 100)],
    id: 'tune-v2', previousTitles: ['Old Tune'], supersedesIds: ['Tune-V1']);

// One bundled revision, one bundled unrelated song, and a retired list.
class _Bundle extends CachingAssetBundle {
  _Bundle(this.retired);
  final String retired;
  static const _files = {
    'assets/songs/v2.json': {'title': 'New Tune', 'supersedesIds': ['tune-v1'], 'notes': [[60, 0, 100]]},
    'assets/songs/other.json': {'title': 'Other Tune', 'notes': [[62, 0, 100]]},
  };
  static const _retiredPath = 'assets/songs/retired-song-refs.txt';

  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage({
        for (final path in [..._files.keys, _retiredPath]) path: [{'asset': path}],
      })!;
    }
    final text = key == _retiredPath ? retired : jsonEncode(_files[key] ?? (throw StateError('Unknown asset: $key')));
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(text)));
  }
}

void main() {
  test('references parse, ignore case and spacing, and round-trip', () {
    expect(SongRef.parse('  ID:Tune-V2 '), SongRef.id('tune-v2'));
    expect(SongRef.parse('title: New Tune'), SongRef.title('new tune'));
    expect(SongRef.parse('title:New Tune')!.encode(), 'title:new tune');
    for (final junk in ['', '# note', 'id:', 'name:x', 'tune-v2']) {
      expect(SongRef.parse(junk), isNull, reason: junk);
    }
    expect(SongRef.forSong(_revision).map((r) => r.encode()), ['id:tune-v2', 'title:new tune']);
    expect(SongRef.forSong(const Song('No Id', [])).map((r) => r.encode()), ['title:no id']);
  });

  test('an ID finds the song and, unless told not to, the revision that replaced it', () {
    expect(SongRef.id('TUNE-V2').matches(_revision), isTrue);
    expect(SongRef.id('tune-v1').matches(_revision), isTrue);
    expect(SongRef.id('tune-v1').matches(_revision, followReplacements: false), isFalse);
    expect(SongRef.title('old tune').matches(_revision), isTrue);
    expect(SongRef.title('other').matches(_revision), isFalse);
  });

  test('a cleanup mark matches IDs without caring about case', () {
    expect(const CleanupMark(id: 'TUNE-V1', title: 'Gone', group: 'Songs').matches(_revision), isTrue);
  });

  test('retiring an old edition does not hide the revision that replaced it', () async {
    final library = SongLibrary();
    final shown = await library.songs(_Bundle('id:tune-v1\n# a comment\n\ntitle:other tune\n'));
    expect(shown.map((song) => song.title), ['New Tune']);
  });
}

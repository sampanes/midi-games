import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'song.dart';
import 'song_files.dart';
import 'song_pack.dart';
import 'song_ref.dart';

class SongLibrary {
  SongLibrary({this.directory});

  SongLibrary.onDevice() : this(directory: SongFiles.libraryDirectory);

  final Future<Directory> Function()? directory;
  Future<_LibraryState>? _loaded;
  Future<void> _pending = Future.value();
  final _bundles = <AssetBundle, Future<List<Song>>>{};
  final _retiredLists = <AssetBundle, Future<List<SongRef>>>{};

  Future<File?> _file() async {
    final storage = await directory?.call();
    return storage == null ? null : File('${storage.path}/songs-v1.json');
  }

  Future<_LibraryState> get _state => _loaded ??= _read();

  Future<_LibraryState> _read() async {
    final file = await _file();
    if (file == null || !await file.exists()) return const _LibraryState({});
    final value = jsonDecode(await file.readAsString());
    if (value is! Map<String, dynamic> || value['version'] != 1) {
      throw const FormatException('The stored song library could not be read.');
    }
    Map<String, PackedSong> entries(Object? rows) {
      if (rows is! List) {
        throw const FormatException('Invalid stored song list.');
      }
      final songs = [
        for (final row in rows) PackedSong.fromJson(row, stored: true),
      ];
      return {for (final song in songs) song.id: song};
    }

    return _LibraryState(
      entries(value['current']),
      previous: value['previous'] == null ? null : entries(value['previous']),
    );
  }

  Future<void> _publish(_LibraryState state) async {
    final file = await _file();
    if (file != null) {
      await file.parent.create(recursive: true);
      final staged = File('${file.path}.next');
      await staged.writeAsString(
        jsonEncode({
          'version': 1,
          'current': state.current.values.map((song) => song.toJson()).toList(),
          'previous': state.previous?.values
              .map((song) => song.toJson())
              .toList(),
        }),
        flush: true,
      );
      await staged.rename(file.path);
    }
    _loaded = Future.value(state);
  }

  Future<T> _mutate<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<List<Song>> _bundled(AssetBundle bundle) =>
      _bundles.putIfAbsent(bundle, () => loadSongs(bundle));

  // Songs a local build hides from every list: assets/songs/retired-song-refs.txt,
  // one "id:" or "title:" reference per line. Imported files stay stored.
  Future<List<SongRef>> _retired(AssetBundle bundle) => _retiredLists.putIfAbsent(bundle, () async {
    const path = 'assets/songs/retired-song-refs.txt';
    final manifest = await AssetManifest.loadFromAssetBundle(bundle);
    if (!manifest.listAssets().contains(path)) return const [];
    return [
      for (final line in (await bundle.loadString(path)).split('\n'))
        ?SongRef.parse(line),
    ];
  });

  // The songs to show: imported songs and bundled songs, one per title.
  //
  // 1. A bundled revision hides every song with an ID it supersedes, bundled
  //    or imported. It also hides an imported copy of its own title (or a
  //    title it was renamed from) saved under another ID: that is an older
  //    edition imported before the revision had its ID.
  // 2. Otherwise an imported song wins over the bundled song it edits (same
  //    ID or same title), and borrows that bundled song's naming: a rename,
  //    old titles, superseded IDs and search terms. Its own notes, group and
  //    guide are kept.
  // 3. Bundled songs nobody imported fill in the rest.
  List<Song> _merge(List<Song> bundled, Map<String, PackedSong> imported) {
    final superseded = {
      for (final song in bundled)
        for (final id in song.supersedesIds)
          if (id != song.id) id,
    };
    final current = bundled.where((song) => !superseded.contains(song.id)).toList();
    final revisions = current.where((song) => song.supersedesIds.isNotEmpty).toList();

    bool outdated(PackedSong entry) =>
        superseded.contains(entry.id) ||
        revisions.any((revision) => revision.id != entry.id && revision.matchesTitle(entry.title));

    final songs = [
      for (final entry in imported.values)
        if (!outdated(entry)) _withBundledNaming(entry.song, current),
    ];
    final titles = {
      for (final song in songs)
        for (final title in [song.title, ...song.previousTitles])
          title.toLowerCase(),
    };
    songs.addAll(current.where(
      (song) => !imported.containsKey(song.id) && !titles.contains(song.title.toLowerCase()),
    ));
    return songs..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  // [song] (imported) named the way the bundled song it edits is named now.
  static Song _withBundledNaming(Song song, List<Song> bundled) {
    final sameId = bundled.where((candidate) => candidate.id == song.id).firstOrNull;
    // A bundled rename: same ID, and the imported title is one it used to have.
    final oldTitle = song.title.trim().toLowerCase();
    final renamed = sameId != null && sameId.title != song.title &&
            sameId.previousTitles.any((title) => title.trim().toLowerCase() == oldTitle)
        ? sameId
        : null;
    // A revision this song is an edit of keeps its old favorites working.
    final revision = sameId != null && sameId.title == song.title && sameId.supersedesIds.isNotEmpty
        ? sameId
        : null;
    final searchable = bundled.where((candidate) =>
        candidate.searchTerms.isNotEmpty &&
        (candidate.id == song.id || candidate.matchesTitle(song.title))).firstOrNull;
    final naming = renamed ?? revision ?? searchable;
    if (naming == null) return song;
    return Song(
      renamed?.title ?? song.title,
      song.notes,
      id: song.id,
      // The song's own old titles stay first: progressTitle keys saved stars.
      previousTitles: {...song.previousTitles, song.title, ...naming.previousTitles}.toList(),
      supersedesIds: naming.supersedesIds,
      searchTerms: {...song.searchTerms, ...naming.searchTerms}.toList(),
      group: song.group,
      backing: song.backing,
      guideNotes: song.guideNotes,
      guideDescription: song.guideDescription,
      guideLeft: song.guideLeft,
      guideBeginner: song.guideBeginner,
      practiceGuide: song.practiceGuide,
      practiceNotice: song.practiceNotice,
      endMs: song.endMs,
    );
  }

  Future<List<Song>> songs(AssetBundle bundle) async {
    final bundled = await _bundled(bundle);
    final retired = await _retired(bundle);
    List<Song> shown(Map<String, PackedSong> imported) => [
      for (final song in _merge(bundled, imported))
        if (!retired.any((ref) => ref.matches(song, followReplacements: false))) song,
    ];
    try {
      return shown((await _state).current);
    } on FormatException {
      return shown(const {});
    } on FileSystemException {
      return shown(const {});
    }
  }

  Future<List<Song>> importedSongs() async =>
      (await _state).current.values.map((entry) => entry.song).toList();

  Future<bool> canUndo() async => (await _state).previous != null;

  Future<int> importPack(SongPack pack, AssetBundle bundle) =>
      _mutate(() async {
        final before = await _state;
        final known = _merge(await _bundled(bundle), before.current);
        final next = Map.of(before.current);
        final matched = <Song>{};
        var changed = 0;
        for (final entry in pack.songs) {
          final byId = known.where((song) => song.id == entry.id).toList();
          final byTitle = known
              .where((song) => song.matchesTitle(entry.title))
              .toList();
          if (byId.isNotEmpty && byTitle.any((song) => song.id != entry.id)) {
            throw FormatException(
              'The title "${entry.title}" belongs to a different song.',
            );
          }
          final old =
              byTitle.where((song) => song.title == entry.title).firstOrNull ??
              byId.firstOrNull ??
              byTitle.firstOrNull;
          final replaced = {?old, ...byId, ...byTitle};
          if (replaced.any(matched.contains)) {
            throw FormatException(
              'This pack has two updates for "${old!.title}".',
            );
          }
          matched.addAll(replaced);
          final previous = next[entry.id];
          if (previous != null &&
              jsonEncode(previous.music) == jsonEncode(entry.music) &&
              jsonEncode(previous.guide) == jsonEncode(entry.guide)) {
            continue;
          }
          for (final song in replaced) {
            next.remove(song.id);
          }
          next[entry.id] = entry.follows(replaced);
          changed++;
        }
        if (changed > 0) {
          await _publish(_LibraryState(next, previous: before.current));
        }
        return changed;
      });

  Future<bool> undo() => _mutate(() async {
    final previous = (await _state).previous;
    if (previous == null) return false;
    await _publish(_LibraryState(previous));
    return true;
  });
}

class _LibraryState {
  const _LibraryState(this.current, {this.previous});

  final Map<String, PackedSong> current;
  final Map<String, PackedSong>? previous;
}

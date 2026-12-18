import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'song.dart';
import 'song_files.dart';
import 'song_pack.dart';

class SongLibrary {
  SongLibrary({this.directory});

  SongLibrary.onDevice() : this(directory: SongFiles.libraryDirectory);

  final Future<Directory> Function()? directory;
  Future<_LibraryState>? _loaded;
  Future<void> _pending = Future.value();
  final _bundles = <AssetBundle, Future<List<Song>>>{};
  final _retiredLists = <AssetBundle, Future<Set<String>>>{};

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

  Future<Set<String>> _retired(AssetBundle bundle) => _retiredLists.putIfAbsent(bundle, () async {
    const path = 'assets/songs/retired-song-refs.txt';
    final manifest = await AssetManifest.loadFromAssetBundle(bundle);
    if (!manifest.listAssets().contains(path)) return <String>{};
    return (await bundle.loadString(path)).split('\n')
        .map((line) => line.trim().toLowerCase())
        .where((line) => line.startsWith('id:') || line.startsWith('title:'))
        .toSet();
  });

  List<Song> _merge(List<Song> bundled, Map<String, PackedSong> imported) {
    final superseded = {
      for (final song in bundled)
        for (final id in song.supersedesIds)
          if (id != song.id) id,
    };
    final visibleBundled = bundled.where((song) => !superseded.contains(song.id)).toList();
    // A previously imported edition may have been assigned a different ID.
    // Retire it by title as well, but let an edit of the new ID still win.
    bool replacedByRevision(PackedSong entry) => visibleBundled.any((revision) =>
        revision.supersedesIds.isNotEmpty &&
        revision.id != entry.id &&
        revision.matchesTitle(entry.title));
    final songs = imported.values
        .where((entry) => !superseded.contains(entry.id) && !replacedByRevision(entry))
        .map((entry) {
      final song = entry.song;
      // A bundled rename can update the display of an older imported copy
      // without replacing its independently edited music or stored history.
      final renamed = visibleBundled.where((candidate) =>
          candidate.id == song.id &&
          candidate.title != song.title &&
          candidate.previousTitles.any((title) =>
              title.trim().toLowerCase() == song.title.trim().toLowerCase())).firstOrNull;
      final sameRevision = visibleBundled.where((candidate) =>
          candidate.id == song.id && candidate.title == song.title &&
          candidate.supersedesIds.isNotEmpty).firstOrNull;
      final searchable = visibleBundled.where((candidate) =>
          candidate.searchTerms.isNotEmpty &&
          (candidate.id == song.id || candidate.matchesTitle(song.title))).firstOrNull;
      final metadata = renamed ?? sameRevision ?? searchable;
      if (metadata == null) return song;
      return Song(
        renamed?.title ?? song.title,
        song.notes,
        id: song.id,
        previousTitles: {...song.previousTitles, song.title, ...metadata.previousTitles}.toList(),
        supersedesIds: metadata.supersedesIds,
        searchTerms: {...song.searchTerms, ...metadata.searchTerms}.toList(),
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
    }).toList();
    final titles = {
      for (final song in songs)
        for (final title in [song.title, ...song.previousTitles])
          title.toLowerCase(),
    };
    songs.addAll(
      visibleBundled.where(
        (song) =>
            !imported.containsKey(song.id) &&
            !titles.contains(song.title.toLowerCase()),
      ),
    );
    return songs
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  Future<List<Song>> songs(AssetBundle bundle) async {
    final bundled = await _bundled(bundle);
    final retired = await _retired(bundle);
    List<Song> visible(List<Song> songs) => songs.where((song) {
      if (song.id != null && retired.contains('id:${song.id!.toLowerCase()}')) return false;
      return !retired.any((ref) => ref.startsWith('title:') && song.matchesTitle(ref.substring(6)));
    }).toList();
    try {
      return visible(_merge(bundled, (await _state).current));
    } on FormatException {
      return visible(_merge(bundled, const {}));
    } on FileSystemException {
      return visible(_merge(bundled, const {}));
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

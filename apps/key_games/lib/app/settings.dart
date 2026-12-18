// What the app remembers between runs: the Back control, the key sound, how
// loud the band is, the game played last, best scores and stars. Backed by
// shared_preferences, loaded once at startup and read without waiting after
// that.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../input/back_control.dart';
import '../ocarina/ocarina.dart';
import '../songs/cleanup_mark.dart';
import '../songs/song.dart';

// How a key sounds: struck and fading like a toy piano, or the plain steady
// tone the app started with.
enum KeySound {
  piano('Toy piano'),
  organ('Organ');

  const KeySound(this.label);

  final String label;
}

// How loud a song's band plays under the tune.
enum BandLevel {
  full('Full', 1),
  soft('Soft', 0.5),
  off('Off', 0);

  const BandLevel(this.label, this.gain);

  final String label;
  final double gain;
}

// The game played last, for the home menu's "again" button: the game's
// name, its level, and for a song game the song.
class LastGame {
  const LastGame(this.game, this.level, [this.song]);

  final String game;
  final int level;
  final String? song;

  @override
  bool operator ==(Object other) =>
      other is LastGame && other.game == game && other.level == level && other.song == song;

  @override
  int get hashCode => Object.hash(game, level, song);
}

T _named<T extends Enum>(List<T> values, String? name) =>
    values.where((v) => v.name == name).firstOrNull ?? values.first;

class Settings {
  Settings._(this._prefs)
      : backControl = ValueNotifier(BackControl.parse(_prefs.getString(_backKey))),
        keySound = ValueNotifier(_named(KeySound.values, _prefs.getString(_soundKey))),
        bandLevel = ValueNotifier(_named(BandLevel.values, _prefs.getString(_bandKey))),
        ocarinaKeyboard = ValueNotifier(_named(
          OcarinaKeyboard.values, _prefs.getString(_ocarinaKeyboardKey),
        )),
        ocarinaHoles = ValueNotifier(_named(
          OcarinaHoles.values, _prefs.getString(_ocarinaHolesKey),
        )),
        lastGame = ValueNotifier(_readLast(_prefs)),
        knownSongs = ValueNotifier(_prefs.getStringList(_knownSongsKey) ?? const []),
        favoriteSongs = ValueNotifier(_readFavorites(_prefs)),
        cleanupMarks = ValueNotifier(_readCleanup(_prefs)),
        _savedCleanup = _readCleanup(_prefs),
        _favoritesChosen = _prefs.containsKey(_favoritesKey),
        _savedFavorites = _readFavorites(_prefs),
        _savedFavoritesChosen = _prefs.containsKey(_favoritesKey);

  static Future<Settings> load() async => Settings._(await SharedPreferences.getInstance());

  static const _backKey = 'backControl';
  static const _soundKey = 'keySound';
  static const _bandKey = 'bandLevel';
  static const _lastKey = 'last';
  static const _knownSongsKey = 'knownSongs';
  static const _favoritesKey = 'favoriteSongs';
  static const _cleanupKey = 'cleanupMarks';
  static const _ocarinaKeyboardKey = 'ocarinaKeyboard';
  static const _ocarinaHolesKey = 'ocarinaHoles';

  static LastGame? _readLast(SharedPreferences prefs) {
    final game = prefs.getString('$_lastKey.game');
    if (game == null) return null;
    return LastGame(game, prefs.getInt('$_lastKey.level') ?? 0, prefs.getString('$_lastKey.song'));
  }

  final SharedPreferences _prefs;

  static String _titleRef(String title) => 'title:${title.trim().toLowerCase()}';
  static String _idRef(String id) => 'id:${id.trim().toLowerCase()}';

  // Before favorites are first changed, older saved titles act as candidates.
  // Only matches in the song library are shown; missing titles remain intact.
  static List<String> _readFavorites(SharedPreferences prefs) => List.unmodifiable(
    prefs.getStringList(_favoritesKey) ??
        (prefs.getStringList(_knownSongsKey) ?? const []).map(_titleRef),
  );

  static List<CleanupMark> _readCleanup(SharedPreferences prefs) => List.unmodifiable([
    for (final encoded in prefs.getStringList(_cleanupKey) ?? const <String>[])
      ?CleanupMark.decode(encoded),
  ]);

  final ValueNotifier<List<CleanupMark>> cleanupMarks;
  List<CleanupMark> _savedCleanup;
  int _cleanupRevision = 0;
  Future<void> _cleanupWrites = Future.value();

  bool needsCleanup(Song song) => cleanupMarks.value.any((mark) => mark.matches(song));

  Future<void> toggleCleanup(Song song) {
    final marked = needsCleanup(song);
    return _setCleanup([
      for (final mark in cleanupMarks.value) if (!mark.matches(song)) mark,
      if (!marked) CleanupMark.forSong(song),
    ]);
  }

  Future<void> removeCleanup(CleanupMark target) =>
      _setCleanup([for (final mark in cleanupMarks.value) if (!identical(mark, target)) mark]);

  Future<void> _setCleanup(List<CleanupMark> values) {
    final next = List<CleanupMark>.unmodifiable(values);
    cleanupMarks.value = next;
    final revision = ++_cleanupRevision;
    final write = _cleanupWrites.then((_) async {
      try {
        if (!await _prefs.setStringList(_cleanupKey, [for (final mark in next) jsonEncode(mark.toJson())])) {
          throw StateError('Could not save cleanup list.');
        }
        _savedCleanup = next;
      } catch (_) {
        try {
          await _prefs.setStringList(_cleanupKey, [for (final mark in _savedCleanup) jsonEncode(mark.toJson())]);
        } catch (_) {}
        if (revision == _cleanupRevision) cleanupMarks.value = _savedCleanup;
        rethrow;
      }
    });
    _cleanupWrites = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }

  // The pad or button that goes back; null until one is picked in Settings.
  final ValueNotifier<BackControl?> backControl;

  Future<void> setBackControl(BackControl? control) {
    backControl.value = control;
    return control == null
        ? _prefs.remove(_backKey)
        : _prefs.setString(_backKey, control.encode());
  }

  final ValueNotifier<KeySound> keySound;
  final ValueNotifier<BandLevel> bandLevel;
  final ValueNotifier<OcarinaKeyboard> ocarinaKeyboard;
  final ValueNotifier<OcarinaHoles> ocarinaHoles;

  void setOcarinaKeyboard(OcarinaKeyboard keyboard) {
    ocarinaKeyboard.value = keyboard;
    unawaited(_prefs.setString(_ocarinaKeyboardKey, keyboard.name));
  }

  void setOcarinaHoles(OcarinaHoles holes) {
    ocarinaHoles.value = holes;
    unawaited(_prefs.setString(_ocarinaHolesKey, holes.name));
  }

  // Null until a game has been played.
  final ValueNotifier<LastGame?> lastGame;

  void setKeySound(KeySound sound) {
    keySound.value = sound;
    unawaited(_prefs.setString(_soundKey, sound.name));
  }

  void setBandLevel(BandLevel level) {
    bandLevel.value = level;
    unawaited(_prefs.setString(_bandKey, level.name));
  }

  void setLastGame(LastGame last) {
    if (lastGame.value == last) return;
    lastGame.value = last;
    unawaited(_prefs.setString('$_lastKey.game', last.game));
    unawaited(_prefs.setInt('$_lastKey.level', last.level));
    final song = last.song;
    unawaited(song == null
        ? _prefs.remove('$_lastKey.song')
        : _prefs.setString('$_lastKey.song', song));
  }

  // Personal practice list; an empty list is saved rather than reset to defaults.
  final ValueNotifier<List<String>> knownSongs;

  bool get hasKnownSongsPreference => _prefs.containsKey(_knownSongsKey);

  Future<void> setKnownSongs(List<String> titles) async {
    final copy = List<String>.unmodifiable(titles);
    await _prefs.setStringList(_knownSongsKey, copy);
    knownSongs.value = copy;
    // Initial starter titles may be loaded after Settings.load(). Once the
    // player has changed a favorite, the new list is authoritative instead.
    if (!_favoritesChosen) {
      favoriteSongs.value = List.unmodifiable(copy.map(_titleRef));
      _savedFavorites = favoriteSongs.value;
    }
  }

  // Favorite references are independent of the old personal-title list. New
  // entries include both ID and title, so imports and renames keep the star.
  final ValueNotifier<List<String>> favoriteSongs;
  bool _favoritesChosen;
  List<String> _savedFavorites;
  bool _savedFavoritesChosen;
  int _favoriteRevision = 0;
  Future<void> _favoriteWrites = Future.value();

  bool _favoriteMatches(Song song, String reference) {
    if (reference.startsWith('id:')) {
      final id = song.id;
      return (id != null && _idRef(id) == reference) ||
          song.supersedesIds.any((oldId) => _idRef(oldId) == reference);
    }
    if (reference.startsWith('title:')) {
      return song.matchesTitle(reference.substring('title:'.length));
    }
    return false;
  }

  bool isFavorite(Song song) => favoriteSongs.value.any(
    (reference) => _favoriteMatches(song, reference),
  );

  Future<void> toggleFavorite(Song song) {
    final wasFavorite = isFavorite(song);
    final next = <String>[
      for (final reference in favoriteSongs.value)
        if (!_favoriteMatches(song, reference)) reference,
      if (!wasFavorite && song.id != null) _idRef(song.id!),
      if (!wasFavorite) _titleRef(song.title),
    ];
    _favoritesChosen = true;
    final copy = List<String>.unmodifiable(next);
    favoriteSongs.value = copy;
    final revision = ++_favoriteRevision;
    // Serialize persistence so rapid changes cannot overwrite newer choices.
    final write = _favoriteWrites.then((_) async {
      try {
        final saved = await _prefs.setStringList(_favoritesKey, copy);
        if (!saved) throw StateError('Could not save favorites.');
        _savedFavorites = copy;
        _savedFavoritesChosen = true;
      } catch (_) {
        // SharedPreferences updates its in-memory cache before asking the
        // platform to write. Restore the last saved value there too. A newer
        // queued change still runs afterward and can succeed independently.
        try {
          if (_savedFavoritesChosen) {
            await _prefs.setStringList(_favoritesKey, _savedFavorites);
          } else {
            await _prefs.remove(_favoritesKey);
          }
        } catch (_) {
          // Preserve the original error; the cache is still restored by the
          // SharedPreferences setter before the platform call.
        }
        if (revision == _favoriteRevision) {
          if (!_savedFavoritesChosen) {
            _savedFavorites = List.unmodifiable(knownSongs.value.map(_titleRef));
          }
          _favoritesChosen = _savedFavoritesChosen;
          favoriteSongs.value = _savedFavorites;
        }
        rethrow;
      }
    });
    _favoriteWrites = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }

  // Best score so far for [game] (for example "rush.easy"); 0 when none.
  int best(String game) => _prefs.getInt('best.$game') ?? 0;

  // Keeps [score] when it beats the best so far, and says whether it did.
  bool recordBest(String game, int score) {
    if (score <= best(game)) return false;
    unawaited(_prefs.setInt('best.$game', score));
    return true;
  }
}

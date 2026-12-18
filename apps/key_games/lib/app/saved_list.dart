// A list the player builds (favorite songs, songs marked for cleanup), kept
// in shared_preferences and watched by the screens.
//
// A change shows at once. Saves then run one at a time in the order they
// were made, so a slow save cannot land after a newer one and undo it. When
// a save fails, the stored copy and the list on screen both go back to the
// last list that was saved, and the caller's future fails so it can say so.

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SavedList<T> {
  SavedList(
    this._prefs,
    this._key, {
    required this._decode,
    required this._encode,
    List<T> Function()? fallback,
  })  : _fallback = fallback ?? (() => const []),
        _savedChosen = _prefs.containsKey(_key) {
    _chosen = _savedChosen;
    _saved = _read();
    _values = ValueNotifier(_saved);
  }

  final SharedPreferences _prefs;
  final String _key;
  final T? Function(String) _decode;
  final String Function(T) _encode;
  // What the list holds before the player has ever saved one.
  final List<T> Function() _fallback;

  late final ValueNotifier<List<T>> _values;
  late List<T> _saved;
  bool _savedChosen;
  late bool _chosen;
  int _revision = 0;
  Future<void> _writes = Future.value();

  ValueListenable<List<T>> get listenable => _values;
  List<T> get value => _values.value;

  // True once the player has changed the list, even to an empty one.
  bool get chosen => _chosen;

  List<T> _read() {
    final stored = _prefs.getStringList(_key);
    if (stored == null) return List.unmodifiable(_fallback());
    return List.unmodifiable([for (final text in stored) ?_decode(text)]);
  }

  // Shows a new default while the player has not chosen a list yet.
  void refreshFallback() {
    if (_chosen) return;
    _saved = List.unmodifiable(_fallback());
    _values.value = _saved;
  }

  Future<void> set(List<T> values) {
    final next = List<T>.unmodifiable(values);
    _chosen = true;
    _values.value = next;
    final revision = ++_revision;
    final write = _writes.then((_) async {
      try {
        if (!await _prefs.setStringList(_key, [for (final value in next) _encode(value)])) {
          throw StateError('Could not save $_key.');
        }
        _saved = next;
        _savedChosen = true;
      } catch (_) {
        // SharedPreferences updates its in-memory cache before asking the
        // platform to write, so put the cache back too. A newer queued change
        // still runs afterward and can succeed on its own.
        try {
          if (_savedChosen) {
            await _prefs.setStringList(_key, [for (final value in _saved) _encode(value)]);
          } else {
            await _prefs.remove(_key);
          }
        } catch (_) {
          // Keep the original error.
        }
        if (revision == _revision) {
          if (!_savedChosen) _saved = List.unmodifiable(_fallback());
          _chosen = _savedChosen;
          _values.value = _saved;
        }
        rethrow;
      }
    });
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }
}

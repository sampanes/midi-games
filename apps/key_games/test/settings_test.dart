import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:key_games/app/settings.dart';
import 'package:key_games/input/back_control.dart';
import 'package:key_games/midi/midi_input.dart';
import 'package:key_games/songs/song.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The failure tests exercise SharedPreferences' actual platform boundary.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _ControlledStore extends InMemorySharedPreferencesStore {
  _ControlledStore(super.data) : super.withData();

  final failWrites = <int>{};
  Completer<bool>? firstWrite;
  var writes = 0;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.favoriteSongs') {
      writes++;
      if (writes == 1 && firstWrite != null && !await firstWrite!.future) {
        return false;
      }
      if (failWrites.contains(writes)) return false;
    }
    return super.setValue(valueType, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a back control survives a round trip through its text form', () {
    const pad = BackControl(ControlKind.note, 9, 36);
    expect(BackControl.parse(pad.encode()), pad);
    expect(pad.encode(), 'note:9:36');
    expect(pad.label, 'Pad 36 (channel 10)');
    expect(BackControl.parse('button:0:20')?.label, 'Button 20 (channel 1)');
    expect(BackControl.parse(null), isNull);
    expect(BackControl.parse('nonsense'), isNull);
    expect(BackControl.parse('note:x:36'), isNull);
  });

  test('a back control matches its own note or button only', () {
    const pad = BackControl(ControlKind.note, 9, 36);
    expect(pad.matchesNote(const NoteEvent(36, 100, on: true, channel: 9)), isTrue);
    expect(pad.matchesNote(const NoteEvent(36, 100, on: true, channel: 0)), isFalse);
    expect(pad.matchesNote(const NoteEvent(37, 100, on: true, channel: 9)), isFalse);
    expect(pad.matchesButton(const ButtonEvent(9, 36, 127)), isFalse);

    const button = BackControl(ControlKind.button, 0, 20);
    expect(button.matchesButton(const ButtonEvent(0, 20, 127)), isTrue);
    expect(button.matchesButton(const ButtonEvent(1, 20, 127)), isFalse);
    expect(button.matchesNote(const NoteEvent(20, 100, on: true)), isFalse);
  });

  test('settings remember the back control and the best scores', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    expect(settings.backControl.value, isNull);
    expect(settings.best('rush.easy'), 0);

    expect(settings.recordBest('rush.easy', 12), isTrue);
    expect(settings.recordBest('rush.easy', 12), isFalse);
    expect(settings.recordBest('rush.easy', 9), isFalse);
    expect(settings.recordBest('rush.easy', 20), isTrue);
    expect(settings.best('rush.easy'), 20);
    expect(settings.best('rush.medium'), 0);

    await settings.setBackControl(const BackControl(ControlKind.button, 0, 20));

    // A fresh load reads the same values back.
    final again = await Settings.load();
    expect(again.best('rush.easy'), 20);
    expect(again.backControl.value, const BackControl(ControlKind.button, 0, 20));

    await again.setBackControl(null);
    expect((await Settings.load()).backControl.value, isNull);
  });

  test('favorites migrate legacy titles and survive renames without losing the old list', () async {
    SharedPreferences.setMockInitialValues({
      'knownSongs': ['  Halo  ', 'Unavailable song'],
    });
    final settings = await Settings.load();
    const original = Song('HALO', [], id: 'halo');
    expect(settings.isFavorite(original), isTrue);
    expect(settings.isFavorite(const Song('Else', [], id: 'else')), isFalse);

    await settings.toggleFavorite(original); // Remove migrated favorite.
    await settings.toggleFavorite(original); // Store its stable ID and title.
    final reloaded = await Settings.load();
    expect(reloaded.knownSongs.value, ['  Halo  ', 'Unavailable song']);
    expect(reloaded.isFavorite(const Song('Renamed', [], id: 'halo')), isTrue);
    expect(reloaded.isFavorite(const Song('Renamed', [], id: 'new-id', previousTitles: ['Halo'])), isTrue);
    expect(reloaded.isFavorite(const Song('Unavailable song', [], id: 'later')), isTrue);
  });

  test('a deliberately empty favorites list is not reset by legacy starter titles', () async {
    SharedPreferences.setMockInitialValues({'knownSongs': ['Halo']});
    final settings = await Settings.load();
    const song = Song('Halo', [], id: 'halo');
    await settings.toggleFavorite(song);
    expect(settings.favoriteSongs.value, isEmpty);
    await settings.setKnownSongs(['Halo', 'Other']);
    expect(settings.isFavorite(song), isFalse);
    expect((await Settings.load()).isFavorite(song), isFalse);
  });

  test('late starter titles migrate before a choice and rapid stars persist in order', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    await settings.setKnownSongs(['Halo']);
    const halo = Song('Halo', [], id: 'halo');
    const wonder = Song('Wonder', [], id: 'wonder');
    expect(settings.isFavorite(halo), isTrue);
    final first = settings.toggleFavorite(halo);
    final second = settings.toggleFavorite(wonder);
    await Future.wait([first, second]);
    final reloaded = await Settings.load();
    expect(reloaded.isFavorite(halo), isFalse);
    expect(reloaded.isFavorite(wonder), isTrue);
  });

  test('a failed star restores the legacy list and the preferences cache', () async {
    SharedPreferences.setMockInitialValues({});
    final store = _ControlledStore({'flutter.knownSongs': <String>['Halo']})
      ..failWrites.add(1);
    SharedPreferencesStorePlatform.instance = store;
    final settings = await Settings.load();
    const wonder = Song('Wonder', [], id: 'wonder');
    await expectLater(settings.toggleFavorite(wonder), throwsStateError);
    expect(settings.isFavorite(wonder), isFalse);
    expect(settings.isFavorite(const Song('Halo', [], id: 'halo')), isTrue);
    expect((await Settings.load()).isFavorite(wonder), isFalse);
    await settings.setKnownSongs(['Halo', 'Later']);
    expect(settings.isFavorite(const Song('Later', [])), isTrue);
  });

  test('a failed older write does not undo a newer queued favorite', () async {
    SharedPreferences.setMockInitialValues({});
    final gate = Completer<bool>();
    final store = _ControlledStore({})..firstWrite = gate;
    SharedPreferencesStorePlatform.instance = store;
    final settings = await Settings.load();
    const firstSong = Song('First', [], id: 'first');
    const secondSong = Song('Second', [], id: 'second');
    final first = settings.toggleFavorite(firstSong);
    final firstFailed = expectLater(first, throwsStateError);
    final second = settings.toggleFavorite(secondSong);
    gate.complete(false);
    await firstFailed;
    await second;
    expect(settings.isFavorite(firstSong), isTrue);
    expect(settings.isFavorite(secondSong), isTrue);
    final reloaded = await Settings.load();
    expect(reloaded.isFavorite(firstSong), isTrue);
    expect(reloaded.isFavorite(secondSong), isTrue);
  });

  test('a failed later write restores the most recently saved favorites', () async {
    SharedPreferences.setMockInitialValues({});
    final store = _ControlledStore({})..failWrites.add(2);
    SharedPreferencesStorePlatform.instance = store;
    final settings = await Settings.load();
    const first = Song('First', [], id: 'first');
    const second = Song('Second', [], id: 'second');
    await settings.toggleFavorite(first);
    await expectLater(settings.toggleFavorite(second), throwsStateError);
    expect(settings.isFavorite(first), isTrue);
    expect(settings.isFavorite(second), isFalse);
    final reloaded = await Settings.load();
    expect(reloaded.isFavorite(first), isTrue);
    expect(reloaded.isFavorite(second), isFalse);
  });
}

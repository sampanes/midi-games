// What lives for the whole run and every screen needs: the synth, the MIDI
// keyboard, the key router and the settings. Screens read them with
// AppServices.of(context), so a page's constructor takes only what makes it
// different (a song, a difficulty).

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import '../audio/synth.dart';
import '../input/key_router.dart';
import '../midi/midi_input.dart';
import '../songs/song_library.dart';
import '../songs/cleanup_mirror.dart';
import '../songs/song_files.dart';
import 'settings.dart';

class AppServices {
  AppServices({required this.synth, required this.midi, required this.settings, SongLibrary? songLibrary})
      : songLibrary = songLibrary ?? SongLibrary(),
        router = KeyRouter(midi: midi, settings: settings, synth: synth) {
    settings.keySound.addListener(_applySound);
    settings.bandLevel.addListener(_applySound);
    _applySound();
  }

  // The synth sounds the way Settings says.
  void _applySound() {
    synth
      ..struck = settings.keySound.value == KeySound.piano
      ..bandGain = settings.bandLevel.value.gain;
  }

  // Everything started, for the real app.
  static Future<AppServices> boot() async {
    final settings = await Settings.load();
    // A local build may include a private starter list. Never overwrite a
    // list the player has already saved, including an intentionally empty one.
    if (!settings.hasKnownSongsPreference) {
      try {
        final text = await rootBundle.loadString('assets/songs/known-song-titles.txt');
        final titles = text.split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty).toList();
        if (titles.isNotEmpty) await settings.setKnownSongs(titles);
      } catch (_) {
        // Public builds need no personal starter list.
      }
    }
    final services = AppServices(synth: Synth(), midi: MidiInput(), settings: settings,
        songLibrary: SongLibrary.onDevice());
    services.cleanupMirror = CleanupMirror(settings: settings, directory: SongFiles.cleanupDirectory)..start();
    unawaited(services.synth.start());
    unawaited(services.midi.start());
    services.router.start();
    return services;
  }

  final Synth synth;
  final MidiInput midi;
  final Settings settings;
  final KeyRouter router;
  final SongLibrary songLibrary;
  CleanupMirror? cleanupMirror;

  // True while a MIDI keyboard is connected. A widget that asks is rebuilt
  // when one connects or goes away.
  static bool hasKeyboard(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_KeyboardScope>()?.connected ?? false;

  static AppServices of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<_ServicesScope>();
    assert(scope != null, 'No AppServices above this widget: wrap the tree in KeyGamesApp.');
    return scope!.services;
  }

  Widget provide({required Widget child}) => _ServicesScope(
        services: this,
        child: ValueListenableBuilder<List<String>>(
          valueListenable: midi.connected,
          builder: (context, names, child) =>
              _KeyboardScope(connected: names.isNotEmpty, child: child!),
          child: child,
        ),
      );

  void dispose() {
    cleanupMirror?.dispose();
    settings.keySound.removeListener(_applySound);
    settings.bandLevel.removeListener(_applySound);
    router.dispose();
    midi.dispose();
  }
}

class _ServicesScope extends InheritedWidget {
  const _ServicesScope({required this.services, required super.child});

  final AppServices services;

  @override
  bool updateShouldNotify(_ServicesScope oldWidget) => oldWidget.services != services;
}

class _KeyboardScope extends InheritedWidget {
  const _KeyboardScope({required this.connected, required super.child});

  final bool connected;

  @override
  bool updateShouldNotify(_KeyboardScope oldWidget) => oldWidget.connected != connected;
}

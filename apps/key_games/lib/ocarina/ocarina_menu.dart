import 'package:flutter/material.dart';

import '../app/services.dart';
import '../app/settings.dart';
import '../songs/song.dart';
import '../songs/song_list_page.dart';
import '../widgets/game_page.dart';
import '../widgets/menu_page.dart';
import 'fingering_diagram.dart';
import 'ocarina.dart';
import 'ocarina_play_page.dart';

const ocarinaGameId = 'ocarina';
const ocarinaColors = [Color(0xFFB9654F), Color(0xFFE7A35E)];

class OcarinaMenu extends StatelessWidget {
  const OcarinaMenu({super.key});

  static void _go(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return MenuPage(
      title: 'Ocarina',
      items: [
        MenuItem(
          title: 'Learn a song',
          subtitle: 'Follow the holes, one note at a time',
          icon: Icons.music_note_rounded,
          colors: ocarinaColors,
          onPick: (context) => _go(context, const OcarinaSongsPage()),
        ),
        MenuItem(
          title: 'Play notes',
          subtitle: 'Play the keys and see each fingering',
          icon: Icons.piano_rounded,
          colors: const [Color(0xFF339D88), Color(0xFF3E80AF)],
          onPick: (context) {
            AppServices.of(context).settings
                .setLastGame(const LastGame(ocarinaGameId, 0));
            _go(context, const OcarinaPlayPage());
          },
        ),
        MenuItem(
          title: 'Saved tunes',
          subtitle: 'Practice the tunes you saved',
          icon: Icons.library_music_rounded,
          colors: const [Color(0xFF9964C0), Color(0xFFC2648F)],
          onPick: (context) =>
              _go(context, const OcarinaSongsPage(knownOnly: true)),
        ),
        MenuItem(
          title: 'Set up ocarina',
          subtitle: 'Match your small holes and keyboard',
          icon: Icons.tune_rounded,
          colors: const [Color(0xFF6D628C), Color(0xFF524775)],
          onPick: (context) => _go(context, const _OcarinaSetupPage()),
        ),
      ],
    );
  }
}

class OcarinaSongsPage extends StatefulWidget {
  const OcarinaSongsPage({super.key, this.knownOnly = false, this.autoOpen});

  final bool knownOnly;
  final String? autoOpen;

  @override
  State<OcarinaSongsPage> createState() => _OcarinaSongsPageState();
}

class _OcarinaSongsPageState extends State<OcarinaSongsPage> {
  late final Future<List<Song>> _songs = _load();

  Future<List<Song>> _load() async {
    final known = AppServices.of(context).settings.knownSongs.value
        .map((title) => title.toLowerCase())
        .toSet();
    final songs = await AppServices.of(context).songLibrary.songs(DefaultAssetBundle.of(context));
    return [
      for (final song in songs)
        if (!widget.knownOnly || known.any(song.matchesTitle))
          ?fitOcarinaSong(song),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.knownOnly ? 'My ocarina songs' : 'Ocarina songs';
    return FutureBuilder<List<Song>>(
      future: _songs,
      builder: (context, snapshot) {
        final songs = snapshot.data;
        if (songs != null && songs.isNotEmpty) {
          return SongListPage(
            title: title,
            levels: false,
            songs: songs,
            autoOpen: widget.autoOpen,
            play: (song) => OcarinaPlayPage(song: song),
            onOpen: (song) =>
                AppServices.of(context).settings
                    .setLastGame(LastGame(ocarinaGameId, 0, song.title)),
          );
        }
        return GamePage(
          title: title,
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: switch (snapshot.connectionState) {
                ConnectionState.done => Text(
                  snapshot.hasError
                      ? 'Could not load the song library.'
                      : widget.knownOnly
                      ? 'No saved tunes fit yet. Save a song with a playable melody from Songs → My songs.'
                      : 'No melodies fit the ocarina range.',
                  textAlign: TextAlign.center,
                ),
                _ => const CircularProgressIndicator(),
              },
            ),
          ),
        );
      },
    );
  }
}

class _OcarinaSetupPage extends StatelessWidget {
  const _OcarinaSetupPage();

  @override
  Widget build(BuildContext context) {
    final settings = AppServices.of(context).settings;
    final heading = Theme.of(context).textTheme.titleLarge;
    return GamePage(
      title: 'Set up ocarina',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Small holes', style: heading),
          ValueListenableBuilder<OcarinaHoles>(
            valueListenable: settings.ocarinaHoles,
            builder: (context, holes, _) => Column(
              children: [
                RadioGroup<OcarinaHoles>(
                  groupValue: holes,
                  onChanged: (value) {
                    if (value != null) settings.setOcarinaHoles(value);
                  },
                  child: const Column(
                    children: [
                      RadioListTile<OcarinaHoles>(
                        value: OcarinaHoles.split,
                        title: Text('One small hole per hand'),
                      ),
                      RadioListTile<OcarinaHoles>(
                        value: OcarinaHoles.right,
                        title: Text('Both small holes on the right'),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 130,
                  child: FingeringDiagram(note: 69, layout: holes),
                ),
              ],
            ),
          ),
          const Divider(height: 32),
          Text('Bluetooth MIDI keys', style: heading),
          ValueListenableBuilder<OcarinaKeyboard>(
            valueListenable: settings.ocarinaKeyboard,
            builder: (context, keyboard, _) => RadioGroup<OcarinaKeyboard>(
              groupValue: keyboard,
              onChanged: (value) {
                if (value != null) settings.setOcarinaKeyboard(value);
              },
              child: const Column(
                children: [
                  RadioListTile<OcarinaKeyboard>(
                    value: OcarinaKeyboard.centered,
                    title: Text('A3–F5 · Centered keyboard'),
                    subtitle: Text('Use the keyboard’s normal octave setting.'),
                  ),
                  RadioListTile<OcarinaKeyboard>(
                    value: OcarinaKeyboard.concert,
                    title: Text('A4–F6 · Sounding pitches'),
                    subtitle: Text('Use when your keyboard reaches high F6.'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

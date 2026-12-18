import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

// Concert pitches D5, F5, A5, B5 and D6. Keep the exercises on the ocarina
// menu so they do not appear in the song library or in other games.
final _quickCombos = [
  for (final (title, pitches) in const [
    ('First steps', [74, 74, 77]),
    ('Little steps', [77, 74, 77, 81]),
    ('Up and back', [74, 77, 81, 77, 74]),
    ('Double B', [81, 83, 83, 77, 81, 74]),
    ('High D', [81, 83, 86, 83, 81, 77, 74]),
    ('Final mix', [74, 81, 77, 83, 86, 81, 83, 74]),
  ])
    Song(title, [
      for (final (index, pitch) in pitches.indexed)
        SongNote(pitch, index * 480, 380),
    ]),
];

// Optional personal tunes stay in the ocarina assets, outside the song
// library used by the other games. Both ocarina lists read the same notes.
Future<List<Song>> _loadPersonalCombos(AssetBundle bundle, {String group = 'Songs'}) async {
  const path = 'assets/ocarina/quick-combos.json';
  final manifest = await AssetManifest.loadFromAssetBundle(bundle);
  if (!manifest.listAssets().contains(path)) return [];
  final rows = jsonDecode(await bundle.loadString(path)) as List<dynamic>;
  final songs = <Song>[];
  for (final row in rows) {
    final song = Song.fromJson({'group': group, ...row as Map<String, dynamic>});
    if (song.title.trim().isEmpty || song.notes.isEmpty) {
      throw const FormatException('A combo needs a title and notes.');
    }
    var lastStart = -1;
    for (final note in song.notes) {
      if (!isOcarinaNote(note.note) || note.startMs <= lastStart || note.lengthMs <= 0) {
        throw const FormatException('Invalid ocarina combo notes.');
      }
      lastStart = note.startMs;
    }
    final last = song.notes.last;
    if (song.endMs != null && song.endMs! < last.startMs + last.lengthMs) {
      throw const FormatException('A combo cannot end before its last note.');
    }
    songs.add(song);
  }
  return songs;
}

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
        MenuItem(
          title: 'Quick combos',
          subtitle: 'Play patterns of three to eight notes',
          icon: Icons.bolt_rounded,
          colors: const [Color(0xFF79512D), Color(0xFFB97837)],
          onPick: (context) => _go(context, const _QuickCombosPage()),
        ),
      ],
    );
  }
}

/// Real-instrument practice: no MIDI keyboard or game is needed.
class OcarinaIrlMenu extends StatelessWidget {
  const OcarinaIrlMenu({super.key});

  @override
  Widget build(BuildContext context) => MenuPage(
    title: 'Ocarina',
    hideDisconnectedKeyboard: true,
    items: [
      MenuItem(
        title: 'Learn a song',
        subtitle: 'Fingerings \u00b7 melodies may change key to fit',
        icon: Icons.music_note_rounded,
        colors: ocarinaColors,
        onPick: (context) => OcarinaMenu._go(
          context, const OcarinaSongsPage(irl: true)),
      ),
      MenuItem(
        title: 'Favorite songs',
        subtitle: 'Practice your starred melodies',
        icon: Icons.star_rounded,
        colors: const [Color(0xFF9964C0), Color(0xFFC2648F)],
        onPick: (context) => OcarinaMenu._go(
          context, const OcarinaSongsPage(knownOnly: true, irl: true)),
      ),
      MenuItem(
        title: 'Set up ocarina',
        subtitle: 'Match the diagrams to your small holes',
        icon: Icons.tune_rounded,
        colors: const [Color(0xFF6D628C), Color(0xFF524775)],
        onPick: (context) => OcarinaMenu._go(
          context, const _OcarinaSetupPage(irl: true)),
      ),
    ],
  );
}

class _QuickCombosPage extends StatefulWidget {
  const _QuickCombosPage();

  @override
  State<_QuickCombosPage> createState() => _QuickCombosPageState();
}

class _QuickCombosPageState extends State<_QuickCombosPage> {
  late final Future<List<Song>> _songs = _load();

  Future<List<Song>> _load() async {
    final bundle = DefaultAssetBundle.of(context);
    return [...await _loadPersonalCombos(bundle), ..._quickCombos];
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Song>>(
      future: _songs,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const GamePage(
            title: 'Quick combos',
            body: Center(child: Text('Could not load the combos.')),
          );
        }
        if (!snapshot.hasData) {
          return const GamePage(
            title: 'Quick combos',
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return SongListPage(
          title: 'Quick combos',
          levels: false,
          songs: snapshot.data!,
          play: (song) => OcarinaPlayPage(song: song, combo: true),
        );
      },
    );
  }
}

class OcarinaSongsPage extends StatefulWidget {
  const OcarinaSongsPage({super.key, this.knownOnly = false, this.autoOpen, this.irl = false});

  final bool knownOnly;
  final String? autoOpen;
  final bool irl;

  @override
  State<OcarinaSongsPage> createState() => _OcarinaSongsPageState();
}

class _OcarinaSongsPageState extends State<OcarinaSongsPage> {
  late final Future<List<Song>> _songs = _load();

  Future<List<Song>> _load() async {
    final bundle = DefaultAssetBundle.of(context);
    final songs = await AppServices.of(context).songLibrary.songs(bundle);
    final lessons = <Song>[
      for (final song in songs) ?fitOcarinaSong(song),
    ];
    List<Song> personal;
    try {
      personal = await _loadPersonalCombos(bundle, group: 'Games');
    } on FormatException {
      personal = [];
    } on TypeError {
      personal = [];
    } on RangeError {
      personal = [];
    } on FlutterError {
      personal = [];
    }
    for (final song in personal) {
      if (!lessons.any((existing) => existing.matchesTitle(song.title))) {
        lessons.add(song);
      }
    }
    return lessons..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.knownOnly ? 'Favorite ocarina songs' : 'Ocarina songs';
    final settings = AppServices.of(context).settings;
    return ValueListenableBuilder<List<String>>(
      valueListenable: settings.favoriteSongs,
      builder: (context, favorites, _) => FutureBuilder<List<Song>>(
        future: _songs,
        builder: (context, snapshot) {
          final songs = widget.knownOnly
              ? snapshot.data?.where(settings.isFavorite).toList()
              : snapshot.data;
          if (songs != null && songs.isNotEmpty) {
            return SongListPage(
              key: widget.knownOnly ? ValueKey(favorites.join('\u0000')) : null,
              title: title,
              hideDisconnectedKeyboard: widget.irl,
              levels: false,
              songs: songs,
              autoOpen: widget.autoOpen,
              play: (song) => OcarinaPlayPage(song: song, irl: widget.irl),
              onOpen: widget.irl ? null : (song) =>
                  AppServices.of(context).settings
                      .setLastGame(LastGame(ocarinaGameId, 0, song.title)),
            );
          }
          return GamePage(
            title: title,
            hideDisconnectedKeyboard: widget.irl,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: switch (snapshot.connectionState) {
                  ConnectionState.done => Text(
                    snapshot.hasError
                        ? 'Could not load the song library.'
                        : widget.knownOnly
                        ? 'No favorites fit yet. Star a playable melody in Ocarina songs.'
                        : 'No melodies fit the ocarina range.',
                    textAlign: TextAlign.center,
                  ),
                  _ => const CircularProgressIndicator(),
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

class _OcarinaSetupPage extends StatelessWidget {
  const _OcarinaSetupPage({this.irl = false});

  final bool irl;

  @override
  Widget build(BuildContext context) {
    final settings = AppServices.of(context).settings;
    final heading = Theme.of(context).textTheme.titleLarge;
    return GamePage(
      title: 'Set up ocarina',
      hideDisconnectedKeyboard: irl,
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
          if (!irl) ...[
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
                      title: Text('A3\u2013F5 \u00b7 Centered keyboard'),
                      subtitle: Text('Use the keyboard\u2019s normal octave setting.'),
                    ),
                    RadioListTile<OcarinaKeyboard>(
                      value: OcarinaKeyboard.concert,
                      title: Text('A4\u2013F6 \u00b7 Sounding pitches'),
                      subtitle: Text('Use when your keyboard reaches high F6.'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../app/theme.dart';
import '../audio/synth.dart';
import '../games/color_keys_rules.dart';
import '../midi/midi_input.dart';
import '../widgets/game_page.dart';
import 'song.dart';
import 'falling_song_view.dart';
import 'song_import_page.dart';
import 'song_list_page.dart';
import 'song_listen_page.dart';
import 'song_play_page.dart';

// A practice shortcut into the same library used by the song games.
class KnownSongsPage extends StatefulWidget {
  const KnownSongsPage({super.key, this.songs});
  final List<Song>? songs;

  @override
  State<KnownSongsPage> createState() => _KnownSongsPageState();
}

class _KnownSongsPageState extends State<KnownSongsPage> {
  static const _letters = [0, 2, 4, 5, 7];
  List<Song>? _songs;
  String? _error;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    if (widget.songs != null) {
      _songs = widget.songs;
    } else {
      _load();
    }
  }

  void _load() {
    AppServices.of(context).songLibrary.songs(rootBundle).then(
      (songs) {
        if (mounted) setState(() { _songs = songs; _error = null; });
      },
      onError: (Object _) {
        if (mounted) setState(() => _error = 'Could not load the song library.');
      },
    );
  }

  Future<void> _imports() async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SongImportPage(
      guide: (song) => SongGuidePage(song: song),
    )));
    if (mounted && widget.songs == null) _load();
  }

  void _browse() {
    final songs = _songs;
    if (songs == null) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SongListPage(
          title: 'Browse songs',
          levels: false,
          songs: songs,
          play: (song) => SongGuidePage(song: song),
        ),
      ),
    );
  }

  void _open(Song song) {
    Navigator.push(context,
      MaterialPageRoute<void>(builder: (_) => SongGuidePage(song: song)));
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppServices.of(context).settings;
    return ValueListenableBuilder<List<String>>(
      valueListenable: settings.favoriteSongs,
      builder: (context, _, _) {
        // Resolve favorites through the same library as the games. Unavailable
        // legacy titles remain stored and reappear if their song is imported.
        final favorites = (_songs ?? const <Song>[]).where(settings.isFavorite).toList();
        final pages = max(1, (favorites.length / 5).ceil());
        final page = _page.clamp(0, pages - 1);
        final visible = favorites.skip(page * 5).take(5).toList();
        void next() => setState(() => _page = (page + 1) % pages);
        final picks = <int, VoidCallback>{
          for (var i = 0; i < visible.length; i++) _letters[i]: () => _open(visible[i]),
          if (_songs != null) 9: _browse,
          8: _imports,
          if (pages > 1) 11: next,
        };
        return GamePage(
          title: 'My songs',
          picks: picks,
          favoritePicks: {
            for (var i = 0; i < visible.length; i++)
              _letters[i]: () { unawaited(toggleSongFavorite(context, visible[i])); },
          },
          navigationLabels: {
            for (var i = 0; i < visible.length; i++) _letters[i]: visible[i].title,
            if (_songs != null) 9: 'Browse songs',
            8: 'Song imports',
            if (pages > 1) 11: 'Next page',
          },
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('Your favorite songs, ready for the piano.',
                  style: TextStyle(fontSize: 18)),
              if (_error != null) Text(_error!),
              if (_songs == null && _error == null) const LinearProgressIndicator(),
              if (_songs != null && favorites.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Star a song in Browse songs to see it here.'),
                ),
              for (var i = 0; i < visible.length; i++)
                Card(
                  child: ListTile(
                    leading: Text(pitchClasses[_letters[i]].name),
                    title: Text(visible[i].title),
                    subtitle: const Text('Ready to practice'),
                    onTap: () => _open(visible[i]),
                    trailing: IconButton(
                      tooltip: 'Remove ${visible[i].title} from favorites',
                      icon: const Icon(Icons.star_rounded),
                      onPressed: () { unawaited(toggleSongFavorite(context, visible[i])); },
                    ),
                  ),
                ),
              FilledButton.icon(
                onPressed: _songs == null ? null : _browse,
                icon: const Icon(Icons.library_music_rounded),
                label: const Text('Browse songs'),
              ),
              OutlinedButton.icon(
                onPressed: _imports,
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Song imports'),
              ),
              if (pages > 1)
                TextButton(onPressed: next, child: Text('Next page (${page + 1} of $pages)')),
            ],
          ),
        );
      },
    );
  }
}

// A scrollable reference: time moves downward; each vertical lane is a key.
class SongGuidePage extends StatefulWidget {
  const SongGuidePage({super.key, required this.song});
  final Song song;

  @override
  State<SongGuidePage> createState() => _SongGuidePageState();
}

class _SongGuidePageState extends State<SongGuidePage> with WidgetsBindingObserver {
  bool _watch = true;
  bool _includeBacking = false;
  SongPreviewVoice? _midiVoice;
  final Map<int, int> _midiHeld = {};
  late final MidiInput _midi;
  late Set<String> _connectedDevices;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _midi = AppServices.of(context).midi;
    _connectedDevices = _midi.connected.value.toSet();
    _midi.connected.addListener(_connectionChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _releaseMidi();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midi.connected.removeListener(_connectionChanged);
    _midiVoice?.stop();
    super.dispose();
  }

  // Live keys have their own voices, independent of the falling-note audio.
  void _onMidi(NoteEvent event) {
    final id = event.channel * 128 + event.note;
    if (event.on) {
      (_midiVoice ??= AppServices.of(context).synth.createSongPreviewVoice()).noteOn(id, event.note);
      _midiHeld[id] = event.note;
    } else {
      _midiVoice?.noteOff(id);
      _midiHeld.remove(id);
    }
    setState(() {});
  }

  void _connectionChanged() {
    final now = _midi.connected.value.toSet();
    if (_connectedDevices.difference(now).isNotEmpty) _releaseMidi();
    _connectedDevices = now;
  }

  void _releaseMidi() {
    _midiVoice?.stop();
    if (_midiHeld.isEmpty) return;
    _midiHeld.clear();
    if (mounted) setState(() {});
  }

  void _listen(List<SongNote> notes) {
    _releaseMidi();
    const timeScale = 1.5;
    final preview = Song(widget.song.title, [
      for (final note in notes)
        SongNote(
          note.note,
          (note.startMs * timeScale).round(),
          (note.lengthMs * timeScale).round(),
        ),
    ]);
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => SongListenPage(song: preview)),
    );
  }

  void _play() {
    _releaseMidi();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SongPlayPage(
          song: widget.song,
          recordStars: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final backing = _includeBacking ? song.backing : const <SongNote>[];
    final notes = backing.isEmpty
        ? song.notes
        : ([...song.notes, ...backing]..sort((a, b) => a.startMs.compareTo(b.startMs)));
    const baseDescription = 'These are the same melody and backing notes used in the song games. Backing may include other instruments.';
    final notice = song.practiceNotice;
    final description = notice == null ? baseDescription : '$baseDescription\n\n$notice';
    return GamePage(
      title: song.title,
      onNote: _onMidi,
      compactHeader: true,
      headerPadding: EdgeInsets.zero,
      body: notes.isEmpty
          ? const Center(child: Text('No notes available yet.'))
          : Column(
              children: [
                Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    children: [
                      SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: true, label: Text('Watch')),
                          ButtonSegment(value: false, label: Text('Read')),
                        ],
                        selected: {_watch},
                        onSelectionChanged: (selection) => setState(() => _watch = selection.single),
                      ),
                      if (song.backing.isNotEmpty)
                        SegmentedButton<bool>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: false, label: Text('Melody')),
                            ButtonSegment(value: true, label: Text('Melody + backing')),
                          ],
                          selected: {_includeBacking},
                          onSelectionChanged: (selection) => setState(() => _includeBacking = selection.single),
                        )
                      else
                        const Text('Melody'),
                      if (song.practiceGuide && !_watch) TextButton.icon(
                        onPressed: () => _listen(notes),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Hear it slowly'),
                      ),
                      if (song.practiceGuide && !_watch) FilledButton.tonalIcon(
                        onPressed: _play,
                        icon: const Icon(Icons.piano_rounded),
                        label: const Text('Play in game'),
                      ),
                      if (_watch)
                        IconButton(
                          tooltip: 'About these notes',
                          icon: const Icon(Icons.info_outline_rounded),
                          onPressed: () {
                            _releaseMidi();
                            showDialog<void>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: const Text('About these notes'),
                                content: Text(description),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
                                ],
                              ),
                            );
                          },
                        ),
                      if (_includeBacking)
                        const _PartsLegend(),
                    ],
                  ),
                if (notice != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      notice,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  ),
                Expanded(
                  child: _watch
                      ? FallingSongView(
                          key: ValueKey('falling-$_includeBacking'),
                          notes: notes,
                          left: backing.toSet(),
                          midiHeld: _midiHeld.values.toSet(),
                        )
                      : PianoRoll(
                          notes: notes,
                          left: backing.toSet(),
                          description: description,
                        ),
                ),
              ],
            ),
    );
  }
}

// Backing may include instruments other than piano. Keep the explanation
// outside the falling notes, without calling the band a left hand.
class _PartsLegend extends StatelessWidget {
  const _PartsLegend();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Backing is turquoise. Melody uses note colors.',
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.circle, size: 10, color: _leftHandColor),
          const SizedBox(width: 4),
          const Text('Backing', style: TextStyle(fontSize: 12)),
          const SizedBox(width: 10),
          for (final color in [Color(0xFFFF3B3B), Color(0xFF3DDC4A), Color(0xFF8A4DFF)])
            Icon(Icons.circle, size: 8, color: color),
          const SizedBox(width: 4),
          const Text('Melody', style: TextStyle(fontSize: 12)),
        ],
      ),
    ),
  );
}

const _leftHandColor = Color(0xFF73D5CB);

class PianoRoll extends StatefulWidget {
  const PianoRoll({
    super.key,
    required this.notes,
    required this.description,
    this.left = const {},
  });
  final List<SongNote> notes;
  final String description;
  final Set<SongNote> left;

  static const laneWidth = 8.0;
  static const axisWidth = 30.0;
  static const pixelsPerSecond = 56.0;

  static String noteName(int note) {
    const names = [
      'C',
      'C#',
      'D',
      'D#',
      'E',
      'F',
      'F#',
      'G',
      'G#',
      'A',
      'A#',
      'B',
    ];
    return '${names[pitchClass(note)]}${note ~/ 12 - 1}';
  }

  @override
  State<PianoRoll> createState() => _PianoRollState();
}

class _PianoRollState extends State<PianoRoll> {
  late final ScrollController _vertical;
  double _pixelsPerSecond = PianoRoll.pixelsPerSecond;

  @override
  void initState() {
    super.initState();
    final firstMs = widget.notes.map((n) => n.startMs).reduce(min);
    _vertical = ScrollController(
      initialScrollOffset: max(0, firstMs / 1000 * _pixelsPerSecond - 28),
    );
  }

  @override
  void dispose() {
    _vertical.dispose();
    super.dispose();
  }

  void _zoom(double factor) {
    final old = _pixelsPerSecond;
    final next = (old * factor).clamp(28.0, 112.0);
    final timeAtTop = _vertical.hasClients ? _vertical.offset / old : 0.0;
    setState(() => _pixelsPerSecond = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _vertical.hasClients) {
        _vertical.jumpTo(
          (timeAtTop * next).clamp(0, _vertical.position.maxScrollExtent),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final notes = widget.notes;
    final description = widget.description;
    final first = notes.map((n) => n.note).reduce(min);
    final last = notes.map((n) => n.note).reduce(max);
    final firstClass = pitchClass(first);
    final lastClass = pitchClass(last);
    // Finish the two- or three-black-key group at each end, including unused
    // keys. Even a one-note song gets enough context to find it by sight.
    final low = first - (firstClass <= 4 ? firstClass : firstClass - 5);
    final high = min(
      127,
      last + (lastClass <= 4 ? 4 - lastClass : 11 - lastClass),
    );
    final pitches = List<int>.generate(high - low + 1, (i) => low + i);
    final duration = notes.map((n) => n.startMs + n.lengthMs).reduce(max);
    final height = max(120.0, duration / 1000 * _pixelsPerSecond + 24);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Read down | Aligned notes play together | Longer bar = hold',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: Colors.white),
                    ),
                    Text(
                      description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'About this arrangement',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.info_outline, size: 20),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('About these notes'),
                    content: Text(description),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Fit more music',
                visualDensity: VisualDensity.compact,
                onPressed: _pixelsPerSecond <= 28 ? null : () => _zoom(.5),
                icon: const Icon(Icons.remove_circle_outline, size: 20),
              ),
              IconButton(
                tooltip: 'Enlarge timing',
                visualDensity: VisualDensity.compact,
                onPressed: _pixelsPerSecond >= 112 ? null : () => _zoom(2),
                icon: const Icon(Icons.add_circle_outline, size: 20),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = max(
                constraints.maxWidth,
                PianoRoll.axisWidth + pitches.length * PianoRoll.laneWidth,
              );
              final actualLaneWidth =
                  (width - PianoRoll.axisWidth) / pitches.length;
              return Scrollbar(
                notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: width,
                    child: Column(
                      children: [
                        SizedBox(
                          height: 34,
                          child: Row(
                            children: [
                              const SizedBox(
                                width: PianoRoll.axisWidth,
                                child: Center(child: Text('time')),
                              ),
                              for (final pitch in pitches)
                                SizedBox(
                                  width: actualLaneWidth,
                                  child: _RollKeyHeader(
                                    key: ValueKey('roll-note-$pitch'),
                                    pitch: pitch,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Scrollbar(
                            controller: _vertical,
                            child: SingleChildScrollView(
                              controller: _vertical,
                              key: const ValueKey('song-roll-scroll'),
                              child: CustomPaint(
                                key: const ValueKey('song-roll'),
                                size: Size(width, height),
                                painter: _RollPainter(
                                  notes,
                                  widget.left,
                                  pitches,
                                  actualLaneWidth,
                                  _pixelsPerSecond,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (pitches.length * PianoRoll.laneWidth + PianoRoll.axisWidth >
            MediaQuery.sizeOf(context).width)
          const Padding(
            padding: EdgeInsets.all(6),
            child: Text(
              'Swipe sideways to see more keys',
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ),
      ],
    );
  }
}

// A non-interactive key reference: bars below align with these same lanes.
class _RollKeyHeader extends StatelessWidget {
  const _RollKeyHeader({super.key, required this.pitch});
  final int pitch;

  @override
  Widget build(BuildContext context) {
    final info = pitchClasses[pitchClass(pitch)];
    return Semantics(
      label: PianoRoll.noteName(pitch),
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          height: info.white ? 34 : 23,
          decoration: BoxDecoration(
            color: info.white
                ? const Color(0xFFF4F1EC)
                : const Color(0xFF141219),
            border: Border.all(
              color: info.white ? Colors.black38 : Colors.white54,
              width: .5,
            ),
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(2),
            ),
          ),
          alignment: info.white ? Alignment.bottomCenter : Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              info.name,
              maxLines: 1,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: info.white ? Colors.black : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RollPainter extends CustomPainter {
  _RollPainter(
    this.notes,
    this.left,
    this.pitches,
    this.laneWidth,
    this.pixelsPerSecond,
  );
  final List<SongNote> notes;
  final Set<SongNote> left;
  final List<int> pitches;
  final double laneWidth;
  final double pixelsPerSecond;

  @override
  void paint(Canvas canvas, Size size) {
    final clip = canvas.getLocalClipBounds().intersect(Offset.zero & size);
    if (clip.isEmpty) return;
    final paint = Paint();
    for (var i = 0; i < pitches.length; i++) {
      paint.color = pitchClasses[pitchClass(pitches[i])].white
          ? const Color(0xFF282331)
          : const Color(0xFF17141E);
      canvas.drawRect(
        Rect.fromLTWH(
          PianoRoll.axisWidth + i * laneWidth,
          clip.top,
          laneWidth - 1,
          clip.height,
        ),
        paint,
      );
    }
    final startSecond = max(0, (clip.top / pixelsPerSecond).floor());
    final endSecond = (clip.bottom / pixelsPerSecond).ceil();
    for (var second = startSecond; second <= endSecond; second++) {
      final y = second * pixelsPerSecond;
      paint.color = Colors.white.withValues(alpha: second % 5 == 0 ? .3 : .1);
      canvas.drawRect(
        Rect.fromLTWH(
          PianoRoll.axisWidth,
          y,
          size.width - PianoRoll.axisWidth,
          1,
        ),
        paint,
      );
      if (second % 5 == 0) {
        final label = TextPainter(
          text: TextSpan(
            text: '${second ~/ 60}:${(second % 60).toString().padLeft(2, '0')}',
            style: const TextStyle(color: Colors.white70, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: PianoRoll.axisWidth - 4);
        label.paint(canvas, Offset(2, y + 2));
      }
    }
    final columns = {for (var i = 0; i < pitches.length; i++) pitches[i]: i};
    for (final note in notes) {
      final y = note.startMs / 1000 * pixelsPerSecond;
      final h = max(3.0, note.lengthMs / 1000 * pixelsPerSecond);
      if (y + h < clip.top || y > clip.bottom) continue;
      final x = PianoRoll.axisWidth + columns[note.note]! * laneWidth;
      paint.color = left.contains(note) ? _leftHandColor : noteColor(note.note);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x + 2, y, laneWidth - 4, h),
          const Radius.circular(3),
        ),
        paint,
      );
      paint.color = Colors.white.withValues(alpha: .75);
      canvas.drawRect(Rect.fromLTWH(x + 3, y, laneWidth - 6, min(2, h)), paint);
    }
  }

  @override
  bool shouldRepaint(_RollPainter oldWidget) =>
      oldWidget.notes != notes ||
      oldWidget.left != left ||
      oldWidget.pitches != pitches ||
      oldWidget.laneWidth != laneWidth ||
      oldWidget.pixelsPerSecond != pixelsPerSecond;
}

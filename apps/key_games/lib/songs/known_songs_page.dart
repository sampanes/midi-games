import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../app/theme.dart';
import '../games/color_keys_rules.dart';
import '../widgets/game_page.dart';
import 'song.dart';
import 'falling_song_view.dart';
import 'song_import_page.dart';
import 'song_list_page.dart';
import 'song_listen_page.dart';
import 'song_play_page.dart';

// A personal list can include songs whose note data hasn't been added yet.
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
          if (mounted) {
            setState(() {
              _songs = songs;
              _error = null;
            });
          }
        },
        onError: (Object _) {
          if (mounted) {
            setState(() => _error = 'Could not load the song library.');
          }
        },
    );
  }

  Song? _findSong(String title) {
    for (final song in _songs ?? const <Song>[]) {
      if (song.matchesTitle(title)) return song;
    }
    return null;
  }

  Future<void> _imports() async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SongImportPage(
      guide: (song) => SongGuidePage(song: song),
    )));
    if (mounted && widget.songs == null) _load();
  }

  Future<void> _add() async {
    var entered = '';
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add a song'),
        content: TextField(
          onChanged: (value) => entered = value,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Song title'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, entered),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (!mounted || title == null || title.trim().isEmpty) return;
    final settings = AppServices.of(context).settings;
    final clean = title.trim();
    if (settings.knownSongs.value.any(
      (s) => s.toLowerCase() == clean.toLowerCase(),
    )) {
      return;
    }
    await settings.setKnownSongs([...settings.knownSongs.value, clean]);
  }

  Future<void> _remove(String title) async {
    final settings = AppServices.of(context).settings;
    await settings.setKnownSongs([
      for (final s in settings.knownSongs.value)
        if (s != title) s,
    ]);
    if (mounted) {
      setState(
        () => _page = min(
          _page,
          max(0, (settings.knownSongs.value.length - 1) ~/ 5),
        ),
      );
    }
  }

  void _open(String title) {
    if (_songs == null) return;
    final song = _findSong(title);
    if (song != null) {
      Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => SongGuidePage(song: song)),
      );
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: const Text(
          'Saved to your list. Add this song to your local song library to see its notes.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _remove(title);
            },
            child: const Text('Remove'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppServices.of(context).settings;
    final practice = (_songs ?? const <Song>[])
        .where((song) => song.practiceGuide)
        .toList();
    final featured = (_songs ?? const <Song>[])
        .where((song) => song.group == 'Featured')
        .toList();
    void openFeatured() {
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => featured.length == 1
              ? SongGuidePage(song: featured.single)
              : SongListPage(
                  title: 'Featured songs',
                  levels: false,
                  songs: featured,
                  play: (song) => SongGuidePage(song: song),
                ),
        ),
      );
    }
    void openPractice() {
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => SongListPage(
            title: 'Practice library',
            levels: false,
            songs: practice,
            play: (song) => SongGuidePage(song: song),
          ),
        ),
      );
    }

    return ValueListenableBuilder<List<String>>(
      valueListenable: settings.knownSongs,
      builder: (context, titles, _) {
        final pages = max(1, (titles.length / 5).ceil());
        final page = _page.clamp(0, pages - 1);
        final visible = titles.skip(page * 5).take(5).toList();
        void next() => setState(() => _page = (page + 1) % pages);
        final picks = <int, VoidCallback>{
          for (var i = 0; i < visible.length; i++)
            _letters[i]: () => _open(visible[i]),
          9: _add,
          if (featured.isNotEmpty) 6: openFeatured,
          if (pages > 1) 11: next,
          if (practice.isNotEmpty) 8: openPractice,
        };
        return GamePage(
          title: 'My songs',
          picks: picks,
          navigationLabels: {
            for (var i = 0; i < visible.length; i++) _letters[i]: visible[i],
            9: 'Add a song',
            if (featured.isNotEmpty) 6: 'Featured songs',
            if (pages > 1) 11: 'Next page',
            if (practice.isNotEmpty) 8: 'Practice library',
          },
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Save songs you want to remember. Open one to follow the keys.',
                style: TextStyle(fontSize: 18),
              ),
              if (featured.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: openFeatured,
                  icon: const Icon(Icons.star_outline_rounded),
                  label: Text(featured.length == 1
                      ? 'Featured: ${featured.single.title}'
                      : 'Featured songs'),
                ),
              if (practice.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: openPractice,
                  icon: const Icon(Icons.piano_rounded),
                  label: const Text('Practice library'),
                ),
              if (_error != null) Text(_error!),
              if (_songs == null && _error == null)
                const LinearProgressIndicator(),
              for (var i = 0; i < visible.length; i++)
                Card(
                  child: ListTile(
                    leading: Text(pitchClasses[_letters[i]].name),
                    title: Text(_findSong(visible[i])?.title ?? visible[i]),
                    subtitle: Text(
                      _songs == null
                          ? 'Checking library...'
                          : _findSong(visible[i]) == null
                          ? 'Notes not added yet'
                          : 'Ready to practice',
                    ),
                    onTap: _songs == null ? null : () => _open(visible[i]),
                    trailing: IconButton(
                      tooltip: 'Remove ${visible[i]}',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _remove(visible[i]),
                    ),
                  ),
                ),
              FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: const Text('Add a song'),
              ),
              OutlinedButton.icon(
                onPressed: _imports,
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Song imports'),
              ),
              if (pages > 1)
                TextButton(
                  onPressed: next,
                  child: Text('Next page (${page + 1} of $pages)'),
                ),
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

enum _GuideView { easy, right, both }

class _SongGuidePageState extends State<SongGuidePage> {
  bool _watch = true;
  late _GuideView _view = widget.song.guideBeginner.isNotEmpty
      ? _GuideView.easy
      : _GuideView.right;

  bool get _showLeft => _view == _GuideView.both;

  void _listen(List<SongNote> notes) {
    final timeScale = _showLeft ? 1.0 : 1.5;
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

  void _play(List<SongNote> notes) {
    final chords = _showLeft;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SongPlayPage(
          song: Song(widget.song.title, notes),
          chords: chords,
          recordStars: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final written = song.guideNotes ?? song.notes;
    final right = _view == _GuideView.easy ? song.guideBeginner : written;
    final left = _showLeft ? song.guideLeft : const <SongNote>[];
    final notes = left.isEmpty ? right : ([...right, ...left]..sort((a, b) => a.startMs.compareTo(b.startMs)));
    return GamePage(
      title: song.title,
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
                      if (song.practiceGuide && (song.guideBeginner.isNotEmpty || song.guideLeft.isNotEmpty))
                        SegmentedButton<_GuideView>(
                          showSelectedIcon: false,
                          segments: [
                            if (song.guideBeginner.isNotEmpty)
                              const ButtonSegment(value: _GuideView.easy, label: Text('Easy')),
                            const ButtonSegment(value: _GuideView.right, label: Text('Right hand')),
                            if (song.guideLeft.isNotEmpty)
                              const ButtonSegment(value: _GuideView.both, label: Text('Both hands')),
                          ],
                          selected: {_view},
                          onSelectionChanged: (selection) => setState(() => _view = selection.single),
                        )
                      else if (song.practiceGuide)
                        const Text('Right hand'),
                      if (song.practiceGuide && !_watch) TextButton.icon(
                        onPressed: () => _listen(notes),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(_showLeft ? 'Hear both hands' : 'Hear it slowly'),
                      ),
                      if (song.practiceGuide && !_watch) FilledButton.tonalIcon(
                        onPressed: () => _play(notes),
                        icon: const Icon(Icons.piano_rounded),
                        label: Text(_showLeft ? 'Play both hands' : 'Play right hand'),
                      ),
                      if (_watch)
                        IconButton(
                          tooltip: 'About these notes',
                          icon: const Icon(Icons.info_outline_rounded),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('About these notes'),
                              content: Text(song.guideDescription ??
                                  'Extracted single-note line. Timing and octaves may have been simplified.'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
                              ],
                            ),
                          ),
                        ),
                      if (_watch && _showLeft)
                        const _HandLegend(),
                    ],
                  ),
                Expanded(
                  child: _watch
                      ? FallingSongView(key: ValueKey('falling-${_view.name}'), notes: notes, left: left.toSet())
                      : PianoRoll(
                          notes: notes,
                          left: left.toSet(),
                          description: song.guideDescription ?? 'Extracted single-note line. Timing and octaves may have been simplified.',
                        ),
                ),
              ],
            ),
    );
  }
}

// The left hand uses one consistent color; the right hand follows the
// existing note colors. Keep the explanation outside the falling notes.
class _HandLegend extends StatelessWidget {
  const _HandLegend();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Left hand is turquoise. Right hand uses note colors.',
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.circle, size: 10, color: _leftHandColor),
          const SizedBox(width: 4),
          const Text('Left', style: TextStyle(fontSize: 12)),
          const SizedBox(width: 10),
          for (final color in [Color(0xFFFF3B3B), Color(0xFF3DDC4A), Color(0xFF8A4DFF)])
            Icon(Icons.circle, size: 8, color: color),
          const SizedBox(width: 4),
          const Text('Right', style: TextStyle(fontSize: 12)),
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

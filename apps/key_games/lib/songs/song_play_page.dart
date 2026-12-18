// Song mode: the glowing key walks through a real melody. The game waits for
// each note (no timing pressure). The octave matters: the right letter in the
// wrong octave gets a "Higher!" / "Lower!" nudge. The keyboard's octave
// buttons are followed by whole octaves (its keys send 48-84 when centered,
// the same range as the picture). A row of bubbles shows
// what comes next, higher notes sitting higher. A wrong key is followed by
// that note and then the right one, to compare by ear. If nothing is played for a
// few seconds, the next note sounds as a hint. At the end the whole melody
// plays back at its real speed with its band, so the child hears the song
// they just built. Up to three stars for few wrong keys (see stepsStars);
// the most won per song and level are kept, and the song list shows them.
// The end buttons are picked with keys too: C again, D listen, E more songs,
// F the next song of the list.
//
// Difficulty: Easy glows the key; Medium shows only the colored bubbles;
// Hard shows letters alone on a plain keyboard; Expert is by ear ("?"
// bubbles; the hint note and Higher!/Lower! still help). Easy and Medium
// show only the keys from the song's lowest note to its highest.

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../app/settings.dart';
import '../app/theme.dart';
import '../app/timer_group.dart';
import '../audio/miss_echo.dart';
import '../audio/synth.dart';
import '../games/color_keys_rules.dart';
import '../games/difficulty.dart';
import '../midi/midi_input.dart';
import '../widgets/game_page.dart';
import '../widgets/key_badge.dart';
import '../widgets/piano_strip.dart';
import '../widgets/sparks.dart';
import '../widgets/win_banner.dart';
import 'song.dart';
import 'song_queue.dart';

const _hintEvery = Duration(seconds: 5);
const _slide = Duration(milliseconds: 280);
const _upcoming = 6;
const _playbackCapMs = 45000;

const songLevels = {
  Difficulty.easy: 'The next key glows',
  Difficulty.medium: 'Follow the colored bubbles',
  Difficulty.hard: 'Read the letters',
  Difficulty.expert: 'By ear: hidden notes',
};

// Where the most stars won on [song] at [level] are kept (Settings.best).
String stepsStarsKey(Difficulty level, Song song) => 'stars.steps.${level.name}.${song.progressTitle}';

class SongPlayPage extends StatefulWidget {
  const SongPlayPage({
    super.key,
    required this.song,
    this.difficulty = Difficulty.easy,
    this.recordStars = true,
    this.chords = false,
  });

  final Song song;
  final Difficulty difficulty;
  final bool recordStars;
  final bool chords;

  @override
  State<SongPlayPage> createState() => _SongPlayPageState();
}

class _SongPlayPageState extends State<SongPlayPage> with SingleTickerProviderStateMixin {
  // Looked up when the page opens: a page left before it made a sound must
  // not look it up while it closes.
  late final Synth _synth;
  late final Settings _settings = AppServices.of(context).settings;
  final GlobalKey<SparksState> _sparksKey = GlobalKey();
  late final AnimationController _shake =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  late SongRun _run = SongRun(widget.song, chords: widget.chords);

  // Stars for the walk just finished.
  int _stars = 0;
  late final MissEcho _echo = MissEcho(_synth);
  final Set<int> _held = {};
  final TimerGroup _timers = TimerGroup();
  Timer? _hintTimer;
  Size _laneSize = Size.zero;
  bool _celebrating = false;
  bool _listening = false;
  // Lowest C of the keyboard picture; moves when the octave buttons are used.
  int _base = 48;
  String? _nudge;
  Timer? _nudgeTimer;

  // The usual game charts fit the centered 37-key keyboard, so its octave
  // buttons move the chart with the picture. A chart containing notes outside
  // that range is already in its intended register: moving its target when
  // the player reaches an outer key can make that note impossible to hit.
  bool get _outsideDefaultKeyboard => _lowest < 48 || _highest > 84;
  int get _shift => widget.chords || _outsideDefaultKeyboard ? 0 : _base - 48;
  bool get _glow => widget.difficulty == Difficulty.easy;
  bool get _colored => !widget.difficulty.atLeast(Difficulty.hard);
  bool get _hidden => widget.difficulty == Difficulty.expert;
  Color _bubbleColor(int note) => _colored ? noteColor(note) : AppColors.plain;

  late final int _lowest = widget.song.notes.map((n) => n.note).reduce(min);
  late final int _highest = widget.song.notes.map((n) => n.note).reduce(max);
  // Colored levels picture just the song's keys. So does every level with
  // no keyboard connected, where the picture is the keyboard and a song can
  // be wider than the one octave it shows otherwise.
  ({int low, int high})? get _span => _outsideDefaultKeyboard || _colored || !AppServices.hasKeyboard(context)
      ? whiteSpan(_lowest + _shift, _highest + _shift)
      : null;

  @override
  void initState() {
    super.initState();
    _synth = AppServices.of(context).synth;
    _later(const Duration(milliseconds: 700), _hint);
    _armHint();
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _nudgeTimer?.cancel();
    _echo.cancel();
    _timers.cancelAll();
    _synth.stopBand();
    for (final note in _held) {
      _synth.noteOff(note);
    }
    _shake.dispose();
    super.dispose();
  }

  void _later(Duration delay, void Function() action) {
    _timers.schedule(delay, () {
      if (mounted) action();
    });
  }

  void _armHint() {
    _hintTimer?.cancel();
    _hintTimer = Timer.periodic(_hintEvery, (_) => _hint());
  }

  void _hint() {
    if (_listening) return;
    for (final pitch in _run.targets) {
      final note = pitch + _shift;
      if (!_held.contains(note)) _synth.blip(note, velocity: 55, lengthMs: 450);
    }
  }

  void _onNote(NoteEvent event) {
    if (!isGameNote(event.note)) return;
    if (!event.on) {
      _synth.noteOff(event.note);
      setState(() => _held.remove(event.note));
      return;
    }
    _synth.noteOn(event.note, event.velocity);
    setState(() {
      _held.add(event.note);
      _base = fitBase(_base, event.note);
    });
    final want = _run.current;
    if (want == null || _listening || _celebrating) return;
    final sameClass = _run.targets.where((pitch) => pitchClass(pitch) == pitchClass(event.note)).firstOrNull;
    final target = (sameClass ?? want.note) + _shift;
    final step = _run.press(event.note, shift: _shift, held: _held);
    setState(() => _run = step.run);
    switch (step.result) {
      case SongPress.hit:
        _echo.cancel();
        _burst(event.note - _shift, 22);
        _armHint();
        _showNudge(null);
      case SongPress.finished:
        _echo.cancel();
        _burst(event.note - _shift, 40);
        _finish();
        _showNudge(null);
      case SongPress.partial:
        _echo.cancel();
        _armHint();
        _showNudge(null);
      case SongPress.tooLow:
        _missed(event.note, target, 'Higher!');
      case SongPress.tooHigh:
        _missed(event.note, target, 'Lower!');
      case SongPress.miss:
        _missed(event.note, target, null);
      case SongPress.ignored:
        break;
    }
  }

  void _missed(int note, int target, String? nudge) {
    _shake.forward(from: 0);
    if (nudge != null) _showNudge(nudge);
    _echo.play(note, target);
    _armHint();
  }

  void _showNudge(String? text) {
    _nudgeTimer?.cancel();
    setState(() => _nudge = text);
    if (text != null) {
      _nudgeTimer = Timer(const Duration(milliseconds: 1400), () {
        if (mounted) setState(() => _nudge = null);
      });
    }
  }

  void _burst(int note, int count) {
    final center = _bubbleRect(0, note, note, _laneSize).center;
    _sparksKey.currentState?.burst(center, [_bubbleColor(note), Colors.white], count: count);
  }

  void _finish() {
    _hintTimer?.cancel();
    setState(() {
      _celebrating = true;
      _stars = stepsStars(_run.misses, widget.song.notes.length);
    });
    if (widget.recordStars) {
      _settings.recordBest(stepsStarsKey(widget.difficulty, widget.song), _stars);
    }
    final rainbow = [for (final pc in whitePitchClasses) pitchColor(pc)];
    for (var i = 0; i < 4; i++) {
      _later(Duration(milliseconds: 250 * i), () {
        final at = Offset(
          _laneSize.width * (0.2 + 0.6 * Random().nextDouble()),
          _laneSize.height * (0.2 + 0.6 * Random().nextDouble()),
        );
        _sparksKey.currentState?.burst(at, rainbow, count: 45, speed: 620);
      });
    }
    _later(const Duration(milliseconds: 1800), _playBack);
  }

  // Play the melody at its real speed, with its band, and light the keys as
  // it goes.
  void _playBack() {
    setState(() {
      _celebrating = false;
      _listening = true;
    });
    var endMs = 0;
    for (final n in widget.song.notes) {
      if (widget.recordStars && n.startMs > _playbackCapMs) break;
      final length = max(80, n.lengthMs - 20);
      _later(Duration(milliseconds: n.startMs), () {
        _synth.noteOn(n.note, 85);
        setState(() => _held.add(n.note));
      });
      _later(Duration(milliseconds: n.startMs + length), () {
        _synth.noteOff(n.note);
        setState(() => _held.remove(n.note));
      });
      endMs = max(endMs, n.startMs + length);
    }
    for (final n in widget.song.backing) {
      if (widget.recordStars && n.startMs > _playbackCapMs) break;
      _later(Duration(milliseconds: n.startMs), () => _synth.band(n.note, lengthMs: n.lengthMs));
      endMs = max(endMs, n.startMs + n.lengthMs);
    }
    _later(Duration(milliseconds: endMs + 600), () => setState(() => _listening = false));
  }

  void _restart() {
    setState(() {
      _run = SongRun(widget.song, chords: widget.chords);
      _nudge = null;
    });
    _later(const Duration(milliseconds: 500), _hint);
    _armHint();
  }

  // Bubble k places after the current note (k = -1 is the one just played).
  Rect _bubbleRect(int k, int note, int currentNote, Size size) {
    final big = min(size.height * 0.55, size.width * 0.3);
    final small = big * 0.5;
    final d = k == 0 ? big : small;
    final x0 = size.width * 0.28;
    final double cx;
    if (k < 0) {
      cx = -big;
    } else if (k == 0) {
      cx = x0;
    } else {
      cx = x0 + big / 2 + 24 + (k - 1) * (small + 14) + small / 2;
    }
    final lift = (note - currentNote) * size.height * 0.03;
    final cy = (size.height / 2 - lift).clamp(d / 2, max(d / 2, size.height - d / 2));
    return Rect.fromCenter(center: Offset(cx, cy.toDouble()), width: d, height: d);
  }

  @override
  Widget build(BuildContext context) {
    final want = _run.current;
    final color = want == null ? Colors.white : _bubbleColor(want.note);
    final total = widget.song.notes.length;
    final ended = want == null && !_listening && !_celebrating;
    final queue = SongQueue.of(context);
    return GamePage(
      picks: ended
          ? {
              0: _restart,
              2: _playBack,
              4: _moreSongs,
              if (queue != null) nextSongPc: () => queue.openNext(context),
            }
          : const {},
      navigationLabels: {
        0: 'Play again', 2: 'Listen', 4: 'More songs',
        if (queue != null) nextSongPc: 'Next song',
      },
      onNote: _onNote,
      backdrop: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.45, 0),
            colors: [color.withValues(alpha: 0.22), AppColors.background],
            radius: 0.9,
          ),
        ),
      ),
      header: [
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: _run.index / total,
                  minHeight: 8 * uiScale(context),
                  color: color,
                  backgroundColor: Colors.white12,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
      ],
      body: _buildLane(),
      footer: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: SizedBox(
            height: pianoStripHeight(context),
            child: PianoStrip(
              base: _base,
              span: _span,
              targetNotes: _listening || !_glow ? const {} : {for (final pitch in _run.targets) pitch + _shift},
              plain: !_colored,
              held: _held,
              onNoteOn: (note) => _onNote(NoteEvent(note, 100, on: true)),
              onNoteOff: (note) => _onNote(NoteEvent(note, 0, on: false)),
            ),
          ),
        ),
      ],
      overlays: [if (_celebrating) const WinBanner()],
    );
  }

  void _moreSongs() => Navigator.pop(context);

  Widget _buildLane() {
    return LayoutBuilder(
      builder: (context, constraints) {
        _laneSize = constraints.biggest;
        final want = _run.current;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            if (want != null && widget.chords)
              Center(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    for (final note in _run.targets)
                      Chip(label: Text('${pitchClasses[pitchClass(note)].name}${note ~/ 12 - 1}')),
                  ],
                ),
              )
            else if (want != null)
              AnimatedBuilder(
                animation: _shake,
                builder: (context, child) => Transform.translate(
                  offset: Offset(sin(_shake.value * pi * 6) * 18 * (1 - _shake.value), 0),
                  child: child,
                ),
                child: Stack(children: _bubbles(want.note)),
              )
            else
              Center(child: _endPanel()),
            if (want != null && _nudge != null) _buildNudge(want.note),
            Positioned.fill(child: Sparks(key: _sparksKey)),
          ],
        );
      },
    );
  }

  // "Higher!" / "Lower!" above the current bubble, with an arrow, at phone
  // size grown with the screen.
  Widget _buildNudge(int note) {
    final rect = _bubbleRect(0, note, note, _laneSize);
    final up = _nudge == 'Higher!';
    final s = uiScale(context);
    final width = min(_laneSize.width, 320.0 * s);
    final height = 60 * s;
    return Positioned(
      left: (rect.center.dx - width / 2).clamp(0, _laneSize.width - width),
      width: width,
      height: height,
      top: up ? max(0, rect.top - height - 4) : min(_laneSize.height - height, rect.bottom + 4),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 44 * s),
            Text(_nudge!, style: TextStyle(fontSize: 34 * s, fontWeight: FontWeight.w900)),
          ],
        ),
      ),
    );
  }

  List<Widget> _bubbles(int currentNote) {
    final notes = widget.song.notes;
    final first = max(0, _run.index - 1);
    final last = min(notes.length - 1, _run.index + _upcoming);
    return [
      for (var i = last; i >= first; i--)
        _bubble(i, i - _run.index, notes[i].note, currentNote),
    ];
  }

  Widget _bubble(int i, int k, int note, int currentNote) {
    final rect = _bubbleRect(k, note, currentNote, _laneSize);
    final color = _bubbleColor(note);
    final dark = color.computeLuminance() > 0.5;
    return AnimatedPositioned.fromRect(
      key: ValueKey(i),
      duration: _slide,
      curve: Curves.easeOutCubic,
      rect: rect,
      child: AnimatedOpacity(
        duration: _slide,
        opacity: k < 0 ? 0 : (k == 0 ? 1 : 0.85 - 0.08 * k),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: k == 0 ? [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 40)] : null,
          ),
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.6,
              heightFactor: 0.6,
              child: FittedBox(
                child: Text(
                  _hidden ? '?' : pitchClasses[pitchClass(note)].name,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: dark ? AppColors.ink : Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // The end panel is chrome: phone-sized text grown with the screen.
  Widget _endPanel() {
    if (_celebrating) return const SizedBox.shrink();
    final s = uiScale(context);
    if (_listening) {
      return ScaledChrome(
        scale: s,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.hearing, size: 72 * s, color: Colors.white70),
            SizedBox(height: 8 * s),
            const Text('Listen to your song!',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
          ],
        ),
      );
    }
    return ScaledChrome(
      scale: s,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('You played ${widget.song.title}!',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < songStars; i++)
                Icon(Icons.star_rounded,
                    size: 52 * s, color: i < _stars ? AppColors.starGold : Colors.white24),
            ],
          ),
          SizedBox(height: 12 * s),
          Wrap(
            spacing: 16 * s,
            runSpacing: 12 * s,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: _restart,
                style: keyButtonStyle(s),
                icon: KeyBadge(pc: 0, size: 30 * s),
                label: const Text('Play again'),
              ),
              FilledButton.tonalIcon(
                onPressed: _playBack,
                style: keyButtonStyle(s),
                icon: KeyBadge(pc: 2, size: 30 * s),
                label: const Text('Listen again'),
              ),
              OutlinedButton.icon(
                onPressed: _moreSongs,
                style: keyButtonStyle(s),
                icon: KeyBadge(pc: 4, size: 30 * s),
                label: const Text('More songs'),
              ),
              NextSongButton(scale: s),
            ],
          ),
        ],
      ),
    );
  }
}

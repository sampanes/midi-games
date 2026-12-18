import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../app/services.dart';
import '../app/theme.dart';
import '../audio/synth.dart';
import '../games/color_keys_rules.dart';
import '../widgets/piano_strip.dart' show keyColumn;
import 'song.dart';

// The demonstration clock is independent of touch and MIDI input. The piano
// can also be played freely without advancing the demonstration.
class FallingSongView extends StatefulWidget {
  const FallingSongView({super.key, required this.notes, this.left = const {}, this.midiHeld = const {}});

  final List<SongNote> notes;
  final Set<SongNote> left;
  final Set<int> midiHeld;

  @override
  State<FallingSongView> createState() => _FallingSongViewState();
}

class _NoteEvent {
  const _NoteEvent(this.time, this.index, this.on);
  final int time;
  final int index;
  final bool on;
}

class _FallingSongViewState extends State<FallingSongView>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker;
  late final SongPreviewVoice _voice;
  SongPreviewVoice? _touchVoice;
  late final List<_NoteEvent> _events;
  late final int _duration;
  late final int _leadIn;
  late final ({int low, int high}) _span;
  final ScrollController _horizontal = ScrollController();
  final Set<int> _active = {};
  // A note shorter than a display frame still needs a brief audible attack.
  final Map<int, Timer> _shortReleases = {};
  // Each pointer owns its note, so chords and cancellation are independent.
  final Map<int, int?> _touchNotes = {};
  double _position = 0;
  double _anchor = 0;
  double _speed = 1;
  int _cursor = 0;
  bool _playing = false;
  bool _muted = false;
  bool _centered = false;
  final Set<int> _rollPointers = {};
  bool _following = false;
  Duration _lastTick = Duration.zero;
  Duration _followAfter = Duration.zero;
  double _rollWidth = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _voice = AppServices.of(context).synth.createSongPreviewVoice();
    _ticker = createTicker(_tick);
    _duration = widget.notes.map((n) => n.startMs + n.lengthMs).reduce(math.max);
    final first = widget.notes.map((n) => n.startMs).reduce(math.min);
    _leadIn = first - 2000;
    _position = _leadIn.toDouble();
    final lowest = widget.notes.map((n) => n.note).reduce(math.min);
    final highest = widget.notes.map((n) => n.note).reduce(math.max);
    final lowClass = pitchClass(lowest);
    final highClass = pitchClass(highest);
    _span = (
      low: lowest - (lowClass <= 4 ? lowClass : lowClass - 5),
      high: math.min(127, highest + (highClass <= 4 ? 4 - highClass : 11 - highClass)),
    );
    _events = [
      for (var i = 0; i < widget.notes.length; i++) ...[
        _NoteEvent(widget.notes[i].startMs, i, true),
        _NoteEvent(widget.notes[i].startMs + widget.notes[i].lengthMs, i, false),
      ],
    ]..sort((a, b) {
        final time = a.time.compareTo(b.time);
        if (time != 0) return time;
        // Release an ending note before attacking a repeat at the same time.
        return (a.on ? 1 : 0).compareTo(b.on ? 1 : 0);
      });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      if (_playing) _pause();
      _releaseTouchNotes();
      _rollPointers.clear();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _horizontal.dispose();
    _cancelShortReleases();
    _voice.stop();
    _touchVoice?.stop();
    super.dispose();
  }

  // Black keys are tested first, just as they are drawn above white keys.
  int? _keyAt(Offset point, double width, double height) {
    if (point.dx < 0 || point.dx >= width || point.dy < 0 || point.dy >= height) return null;
    for (final white in [false, true]) {
      if (!white && point.dy >= height * .60) continue;
      for (var note = _span.low; note <= _span.high; note++) {
        if (pitchClasses[pitchClass(note)].white != white) continue;
        final column = keyColumn(_span.low, _span.high, width, note);
        if (point.dx >= column.left && point.dx < column.left + column.width) return note;
      }
    }
    return null;
  }

  void _touchDown(PointerDownEvent event, double width, double height) {
    final note = _keyAt(event.localPosition, width, height);
    if (note == null) return;
    _touchNotes[event.pointer] = note;
    (_touchVoice ??= AppServices.of(context).synth.createSongPreviewVoice()).noteOn(event.pointer, note);
    setState(() {});
  }

  void _touchMove(PointerMoveEvent event, double width, double height) {
    if (!_touchNotes.containsKey(event.pointer)) return;
    final next = _keyAt(event.localPosition, width, height);
    if (_touchNotes[event.pointer] == next) return;
    _touchVoice?.noteOff(event.pointer);
    _touchNotes[event.pointer] = next;
    if (next != null) _touchVoice?.noteOn(event.pointer, next);
    setState(() {});
  }

  void _touchUp(int pointer) {
    if (!_touchNotes.containsKey(pointer)) return;
    _touchNotes.remove(pointer);
    _touchVoice?.noteOff(pointer);
    setState(() {});
  }

  void _releaseTouchNotes() {
    if (_touchNotes.isEmpty) return;
    _touchVoice?.stop();
    _touchNotes.clear();
    if (mounted) setState(() {});
  }

  void _tick(Duration elapsed) {
    final frameTime = elapsed - _lastTick;
    _lastTick = elapsed;
    final next = math.min(_duration.toDouble(), _anchor + elapsed.inMicroseconds / 1000 * _speed);
    while (_cursor < _events.length && _events[_cursor].time <= next) {
      final event = _events[_cursor++];
      if (event.on) {
        final note = widget.notes[event.index];
        // A normal frame can cross a note that is only a few milliseconds
        // long. Give it a short attack; continue to skip notes crossed during
        // a stalled frame so resuming cannot produce a burst of stale notes.
        if (note.startMs + note.lengthMs <= next) {
          if (frameTime <= const Duration(milliseconds: 50) && !_muted) {
            _voice.noteOn(event.index, note.note);
            _shortReleases[event.index] = Timer(const Duration(milliseconds: 30), () {
              _shortReleases.remove(event.index);
              _voice.noteOff(event.index);
              if (_playing && _position >= _duration && _shortReleases.isEmpty) _pause();
            });
          }
          continue;
        }
        _active.add(event.index);
        if (!_muted) _voice.noteOn(event.index, note.note);
      } else {
        _active.remove(event.index);
        if (!_shortReleases.containsKey(event.index)) _voice.noteOff(event.index);
      }
    }
    setState(() => _position = next);
    if (next < _duration) _followNotes();
    if (next >= _duration) {
      if (_shortReleases.isEmpty) {
        _pause();
      } else {
        _ticker.stop();
      }
    }
  }

  void _cancelShortReleases() {
    for (final timer in _shortReleases.values) {
      timer.cancel();
    }
    _shortReleases.clear();
  }

  // When a song spans more keys than fit, follow a melody note only when it
  // would leave the viewport. After a manual swipe, give the player time to
  // explore before following resumes. Playback itself never waits for this.
  void _followNotes({bool force = false}) {
    if ((!_playing && !force) || _rollPointers.isNotEmpty || _following || (!force && _lastTick < _followAfter) ||
        !_horizontal.hasClients || _horizontal.position.maxScrollExtent <= 0) {
      return;
    }
    SongNote? current;
    SongNote? upcoming;
    for (final note in widget.notes) {
      if (widget.left.contains(note)) continue;
      if (note.startMs <= _position && _position < note.startMs + note.lengthMs) {
        if (current == null || note.startMs > current.startMs) current = note;
      } else if (note.startMs > _position &&
          (upcoming == null || note.startMs < upcoming.startMs)) {
        upcoming = note;
      }
    }
    final position = _horizontal.position;
    final edge = math.min(55.0, position.viewportDimension * .12);
    bool outside(SongNote note) {
      final column = keyColumn(_span.low, _span.high, _rollWidth, note.note);
      return column.left < position.pixels + edge ||
          column.left + column.width > position.pixels + position.viewportDimension - edge;
    }
    // Prepare for an upcoming distant note while there is time to move.
    final target = upcoming != null && upcoming.startMs - _position <= 1500
        ? upcoming
        : current ?? upcoming;
    if (target == null || !outside(target)) return;
    final column = keyColumn(_span.low, _span.high, _rollWidth, target.note);
    final offset = (column.left + column.width / 2 - position.viewportDimension / 2)
        .clamp(0.0, position.maxScrollExtent);
    _following = true;
    _horizontal.animateTo(offset, duration: const Duration(milliseconds: 350), curve: Curves.easeInOut)
        .whenComplete(() => _following = false);
  }

  // Rebuild sounding notes after seeking or resuming in the middle of a hold.
  void _resumeAtPosition({bool sound = true}) {
    _cancelShortReleases();
    _voice.stop();
    _active.clear();
    for (var i = 0; i < widget.notes.length; i++) {
      final note = widget.notes[i];
      if (note.startMs <= _position && _position < note.startMs + note.lengthMs) {
        _active.add(i);
        if (sound && !_muted) _voice.noteOn(i, note.note);
      }
    }
    _cursor = 0;
    while (_cursor < _events.length && _events[_cursor].time <= _position) {
      _cursor++;
    }
  }

  void _play() {
    if (_position >= _duration) _position = _leadIn.toDouble();
    _resumeAtPosition();
    _anchor = _position;
    _lastTick = Duration.zero;
    _followAfter = Duration.zero;
    _ticker.start();
    setState(() => _playing = true);
  }

  void _pause() {
    _ticker.stop();
    _cancelShortReleases();
    _voice.stop();
    if (mounted) setState(() => _playing = false);
  }

  void _seek(double at) {
    final resume = _playing;
    if (resume) _pause();
    setState(() => _position = at.clamp(0, _duration).toDouble());
    if (resume) {
      _play();
    } else {
      _resumeAtPosition(sound: false);
    }
    _followNotes(force: true);
  }

  void _restart() {
    final resume = _playing;
    if (resume) _pause();
    setState(() => _position = _leadIn.toDouble());
    if (resume) {
      _play();
    } else {
      _resumeAtPosition(sound: false);
    }
    _followNotes(force: true);
  }

  void _changeSpeed(double speed) {
    final resume = _playing;
    if (resume) _pause();
    setState(() => _speed = speed);
    if (resume) _play();
  }

  void _toggleSound() {
    setState(() => _muted = !_muted);
    if (_muted) {
      _cancelShortReleases();
      _voice.stop();
      if (_playing && _position >= _duration) _pause();
    } else if (_playing) {
      _resumeAtPosition();
    }
  }

  String _time(double ms) {
    final seconds = math.max(0, ms ~/ 1000);
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final whiteCount = [for (var n = _span.low; n <= _span.high; n++)
      if (pitchClasses[pitchClass(n)].white) n].length;
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            final width = math.max(constraints.maxWidth, whiteCount * 23.0);
            final keyHeight = math.min(78.0, constraints.maxHeight * .28);
            _rollWidth = width;
            if (!_centered && width > constraints.maxWidth) {
              _centered = true;
              final first = widget.notes.reduce((a, b) => a.startMs <= b.startMs ? a : b);
              final column = keyColumn(_span.low, _span.high, width, first.note);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _horizontal.hasClients) {
                  _horizontal.jumpTo((column.left - constraints.maxWidth / 2)
                      .clamp(0.0, _horizontal.position.maxScrollExtent));
                }
              });
            }
            return Listener(
              onPointerDown: (event) {
                _rollPointers.add(event.pointer);
                if (_following && _horizontal.hasClients) {
                  _horizontal.jumpTo(_horizontal.offset);
                }
              },
              onPointerUp: (event) {
                _rollPointers.remove(event.pointer);
                _followAfter = _lastTick + const Duration(seconds: 3);
              },
              onPointerCancel: (event) {
                _rollPointers.remove(event.pointer);
                _followAfter = _lastTick + const Duration(seconds: 3);
              },
              child: SingleChildScrollView(
                controller: _horizontal,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: width,
                  height: constraints.maxHeight,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        key: const ValueKey('falling-piano'),
                        painter: _FallingPainter(
                          notes: widget.notes,
                          left: widget.left,
                          active: _active.map((i) => widget.notes[i]).toSet(),
                          manualHeld: {...widget.midiHeld, ..._touchNotes.values.whereType<int>()},
                          position: _position,
                          span: _span,
                        ),
                      ),
                      Positioned(
                        left: 0, right: 0, bottom: 0, height: keyHeight,
                        child: Semantics(
                          label: 'Piano keys. Touch to play.',
                          child: RawGestureDetector(
                            // A swipe on the falling notes scrolls horizontally;
                            // dragging across the keys plays without scrolling.
                            gestures: {
                              EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                                () => EagerGestureRecognizer(), (_) {},
                              ),
                            },
                            child: Listener(
                              key: const ValueKey('helper-piano-keys'),
                              behavior: HitTestBehavior.opaque,
                              onPointerDown: (event) => _touchDown(event, width, keyHeight),
                              onPointerMove: (event) => _touchMove(event, width, keyHeight),
                              onPointerUp: (event) => _touchUp(event.pointer),
                              onPointerCancel: (event) => _touchUp(event.pointer),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
        Row(children: [
          Tooltip(
            message: _playing ? 'Pause' : 'Play',
            child: FilledButton.tonalIcon(
              icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
              label: Text(_playing ? 'Pause' : 'Play'),
              onPressed: _playing ? _pause : _play,
            ),
          ),
          IconButton(
            tooltip: 'Start again',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.replay_rounded),
            onPressed: _restart,
          ),
          IconButton(
            tooltip: _muted ? 'Unmute playback' : 'Mute playback',
            visualDensity: VisualDensity.compact,
            icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
            onPressed: _toggleSound,
          ),
          Text(_time(_position), style: const TextStyle(fontSize: 12)),
          Expanded(
            child: Slider(
              key: const ValueKey('falling-seek'),
              value: _position.clamp(0, _duration).toDouble(),
              max: math.max(1, _duration).toDouble(),
              onChanged: _seek,
            ),
          ),
          Text(_time(_duration.toDouble()), style: const TextStyle(fontSize: 12)),
          PopupMenuButton<double>(
            tooltip: 'Playback speed',
            onSelected: _changeSpeed,
            itemBuilder: (_) => [
              for (final speed in [.5, .75, 1.0])
                PopupMenuItem(value: speed, child: Text('${speed == 1 ? '1' : speed}\u00d7')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Text('${_speed == 1 ? '1' : _speed}\u00d7'),
            ),
          ),
        ]),
        if (whiteCount * 23.0 > MediaQuery.sizeOf(context).width)
          const Text('Swipe sideways to see more keys', style: TextStyle(fontSize: 11, color: Colors.white70)),
      ],
    );
  }
}

class _FallingPainter extends CustomPainter {
  const _FallingPainter({required this.notes, required this.left, required this.active, required this.manualHeld,
    required this.position, required this.span});
  final List<SongNote> notes;
  final Set<SongNote> left;
  final Set<SongNote> active;
  final Set<int> manualHeld;
  final double position;
  final ({int low, int high}) span;
  static const _leftColor = Color(0xFF73D5CB);

  @override
  void paint(Canvas canvas, Size size) {
    final keyHeight = math.min(78.0, size.height * .28);
    final hitY = size.height - keyHeight;
    final pixelsPerMs = math.max(0.025, hitY / 3500);
    final columns = [
      for (var note = span.low; note <= span.high; note++)
        keyColumn(span.low, span.high, size.width, note),
    ];
    final fill = Paint();
    canvas.drawRect(Offset.zero & size, fill..color = const Color(0xFF171323));
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, hitY));
    for (var note = span.low; note <= span.high; note++) {
      final col = columns[note - span.low];
      if (!pitchClasses[pitchClass(note)].white) continue;
      canvas.drawRect(Rect.fromLTWH(col.left, 0, col.width, hitY),
          fill..color = pitchClass(note) == 0 ? const Color(0xFF262138) : const Color(0xFF201C2C));
    }
    for (final note in notes) {
      final bottom = hitY - (note.startMs - position) * pixelsPerMs;
      final top = bottom - note.lengthMs * pixelsPerMs;
      if (top > hitY || bottom < 0) continue;
      final col = columns[note.note - span.low];
      final width = math.max(3.0, col.width * .72);
      final rect = Rect.fromLTWH(col.left + (col.width - width) / 2, top, width,
          math.max(3.0, bottom - top));
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)),
          fill..color = left.contains(note) ? _leftColor : noteColor(note.note));
    }
    canvas.restore();
    canvas.drawRect(Rect.fromLTWH(0, hitY - 2, size.width, 3), fill..color = Colors.white70);
    // White keys first and black keys overlaid in their familiar groups.
    for (final white in [true, false]) {
      for (var note = span.low; note <= span.high; note++) {
        final info = pitchClasses[pitchClass(note)];
        if (info.white != white) continue;
        final col = columns[note - span.low];
        final isActive = active.any((n) => n.note == note);
        final activeNote = active.where((n) => n.note == note).firstOrNull;
        final color = isActive
            ? (left.contains(activeNote) ? _leftColor : noteColor(note))
            : manualHeld.contains(note) ? noteColor(note)
            : white ? const Color(0xFFF5F3EF) : const Color(0xFF18151E);
        final height = white ? keyHeight : keyHeight * .60;
        final rect = Rect.fromLTWH(col.left + .6, hitY, col.width - 1.2, height);
        final rounded = RRect.fromRectAndCorners(rect,
            bottomLeft: const Radius.circular(4), bottomRight: const Radius.circular(4));
        canvas.drawRRect(rounded, fill..color = color);
        canvas.drawRRect(rounded, Paint()..color = const Color(0xFF4A4550)..style = PaintingStyle.stroke);
        final label = TextPainter(
          text: TextSpan(text: info.name, style: TextStyle(
            fontFamily: fontFamily, fontSize: math.min(white ? 13 : 10, col.width * .55),
            fontWeight: FontWeight.w800,
            color: color.computeLuminance() > .5 ? const Color(0xFF29252D) : Colors.white)),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: col.width);
        label.paint(canvas, Offset(rect.center.dx - label.width / 2, rect.bottom - label.height - 4));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FallingPainter old) => true;
}

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../app/theme.dart';
import '../audio/ocarina_voice.dart';
import '../midi/midi_input.dart';
import '../songs/song.dart';
import '../songs/song_queue.dart';
import '../widgets/game_page.dart';
import '../widgets/piano_strip.dart';
import 'fingering_diagram.dart';
import 'ocarina.dart';

typedef _Key = ({int note, int? channel});

class OcarinaPlayPage extends StatefulWidget {
  const OcarinaPlayPage({super.key, this.song, this.combo = false, this.irl = false});

  // The melody in sounding alto C pitches.
  final Song? song;
  final bool combo;
  final bool irl;

  @override
  State<OcarinaPlayPage> createState() => _OcarinaPlayPageState();
}

class _OcarinaPlayPageState extends State<OcarinaPlayPage> {
  late final AppServices _services = AppServices.of(context);
  OcarinaVoice get _voice => _services.synth.ocarina;
  late final AppLifecycleListener _lifecycle;
  late final List<SongNote> _notes = widget.song?.notes ?? const [];
  final Map<_Key, int> _held = {};
  Timer? _stepTimer;
  Timer? _releaseTimer;
  final ScrollController _overviewScroll = ScrollController();
  int _overviewColumns = 1;
  double _overviewRowHeight = 0;
  int _index = 0;
  int _lastNote = 72;
  bool _auto = false;
  bool _gettingReady = false;
  bool _overview = true;

  bool get _lesson => _notes.isNotEmpty;
  bool get _done => _lesson && _index == _notes.length;
  int? get _target => _lesson && !_done ? _notes[_index].note : null;

  @override
  void initState() {
    super.initState();
    _services.midi.connected.addListener(_connectionChanged);
    _lifecycle = AppLifecycleListener(onHide: _stop, onPause: _stop);
  }

  @override
  void dispose() {
    _services.midi.connected.removeListener(_connectionChanged);
    _lifecycle.dispose();
    _stepTimer?.cancel();
    _releaseTimer?.cancel();
    _overviewScroll.dispose();
    _voice.stop();
    super.dispose();
  }

  void _connectionChanged() {
    if (_held.keys.any((key) => key.channel != null)) _stop();
  }

  void _silence() {
    _stepTimer?.cancel();
    _releaseTimer?.cancel();
    _voice.stop();
    _held.clear();
    _auto = false;
    _gettingReady = false;
  }

  void _stop() => setState(_silence);

  void _onMidi(NoteEvent event) {
    final note = _services.settings.ocarinaKeyboard.value.soundFor(event.note);
    if (note == null) return;
    final key = (note: note, channel: event.channel);
    if (event.on) {
      _press(key, event.velocity);
    } else {
      _release(key);
    }
  }

  void _press(_Key key, int velocity) {
    if (_held.containsKey(key)) return;
    setState(() {
      if (_auto) _silence();
      _releaseTimer?.cancel();
      _held[key] = velocity;
      _lastNote = key.note;
      if (key.note == _target) _index++;
    });
    _voice.play(key.note, velocity: velocity);
  }

  void _release(_Key key) {
    if (!_held.containsKey(key)) return;
    final wasPlaying = _held.keys.last == key;
    setState(() => _held.remove(key));
    if (!wasPlaying) return;
    final next = _held.entries.lastOrNull;
    if (next == null) {
      _voice.stop();
    } else {
      if (!_lesson) setState(() => _lastNote = next.key.note);
      _voice.play(next.key.note, velocity: next.value);
    }
  }

  void _reference(int note, int lengthMs) {
    _releaseTimer?.cancel();
    _voice.play(note);
    _releaseTimer = Timer(Duration(milliseconds: lengthMs), _voice.stop);
  }

  void _hear() {
    _stop();
    _reference(_target ?? _lastNote, 650);
  }

  void _move(int index) {
    setState(() {
      _silence();
      _index = index.clamp(0, _notes.length);
    });
  }

  void _togglePreview() {
    if (_auto) {
      _stop();
      return;
    }
    setState(() {
      _silence();
      if (widget.combo || _done) _index = 0;
      _auto = true;
      _gettingReady = true;
    });
    _followOverview();
    _stepTimer = Timer(const Duration(seconds: 2), _previewStep);
  }

  void _previewStep() {
    final current = _notes[_index];
    final next = _index + 1;
    // Leave the phrase's rests in place and play at two-thirds tempo.
    final gap = next < _notes.length
        ? _notes[next].startMs - current.startMs
        : max(current.lengthMs, (widget.song?.endMs ?? 0) - current.startMs);
    final stepMs = max(70, (gap * 1.5).round());
    final heldMs = min(stepMs - 18, max(50, (current.lengthMs * 1.5).round()));
    setState(() => _gettingReady = false);
    _reference(current.note, heldMs);
    _stepTimer = Timer(Duration(milliseconds: stepMs), () {
      if (widget.combo && next == _notes.length) {
        _move(0);
        return;
      }
      setState(() => _index = next);
      _followOverview();
      if (_done) {
        _stop();
      } else {
        _previewStep();
      }
    });
  }

  void _followOverview() {
    if (!_overview || !_auto || !_overviewScroll.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_auto || !_overviewScroll.hasClients) return;
      final row = _index ~/ _overviewColumns;
      final position = _overviewScroll.position;
      final top = row * _overviewRowHeight;
      if (top < position.pixels || top + _overviewRowHeight > position.pixels + position.viewportDimension) {
        final target = top < position.pixels
            ? top
            : top + _overviewRowHeight - position.viewportDimension;
        _overviewScroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
      }
    });
  }

  Widget _songOverview(double scale, OcarinaHoles holes) {
    return Column(
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _togglePreview,
              icon: Icon(_auto ? Icons.pause_rounded : Icons.play_arrow_rounded),
              label: Text(_auto ? 'Pause' : 'Play slowly'),
            ),
            OutlinedButton.icon(
              onPressed: () => setState(() => _overview = false),
              icon: const Icon(Icons.zoom_in),
              label: const Text('One note'),
            ),
            if (widget.combo && _done) NextSongButton(scale: scale),
            _HoleLegend(scale: scale),
          ],
        ),
        if (_gettingReady) const Text('Get ready\u2026'),
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth > 750 ? 6 :
                constraints.maxWidth > 340 ? 3 : 2;
            const spacing = 4.0;
            const aspect = 1.62;
            _overviewColumns = columns;
            _overviewRowHeight =
                (constraints.maxWidth - spacing * (columns - 1)) / columns / aspect + spacing;
            return GridView.builder(
              key: const ValueKey('ocarina-song-overview'),
              controller: _overviewScroll,
              padding: const EdgeInsets.all(2),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                childAspectRatio: aspect,
                crossAxisSpacing: spacing,
                mainAxisSpacing: spacing,
              ),
              itemCount: _notes.length,
              itemBuilder: (context, index) {
                final active = index == _index;
                return Material(
                  color: active ? const Color(0xFF564970) : const Color(0xFF292438),
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    key: ValueKey('ocarina-note-$index'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _move(index),
                    child: Column(
                      children: [
                        Text('${index + 1}. ${ocarinaNoteName(_notes[index].note)}',
                            style: TextStyle(fontWeight: FontWeight.bold,
                                fontSize: 15 * scale, color: FingeringDiagram.clay)),
                        Expanded(child: FingeringDiagram(
                          note: _notes[index].note, layout: holes, showLabels: false,
                        )),
                      ],
                    ),
                  ),
                );
              },
            );
          }),
        ),
      ],
    );
  }

  Widget _controls(double scale) {
    final textStyle = TextStyle(fontSize: 14 * scale);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_lesson) ...[
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _index == 0 ? null : () => _move(_index - 1),
                  icon: const Icon(Icons.navigate_before),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Previous', style: textStyle),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _move(_done ? 0 : _index + 1),
                  icon: Icon(_done ? Icons.replay_rounded : Icons.navigate_next),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(_done ? 'Start again' : 'Next note', style: textStyle),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            if (_lesson)
              OutlinedButton.icon(
                onPressed: () => setState(() => _overview = true),
                icon: const Icon(Icons.grid_view_rounded),
                label: const Text('All notes'),
              ),
            if (!_done)
              OutlinedButton.icon(
                onPressed: _auto ? null : _hear,
                icon: const Icon(Icons.volume_up_rounded),
                label: Text('Hear note', style: textStyle),
              ),
            if (_lesson)
              OutlinedButton.icon(
                onPressed: _togglePreview,
                icon: Icon(_auto ? Icons.pause_rounded : Icons.play_arrow_rounded),
                label: Text(_auto ? 'Pause' : 'Play slowly', style: textStyle),
              ),
            if (widget.combo && _done) NextSongButton(scale: scale),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = uiScale(context);
    final displayed = _target ?? _lastNote;
    final settings = _services.settings;
    final keyboard = settings.ocarinaKeyboard.value;
    final target = _target;
    final next = widget.combo && _done ? SongQueue.of(context) : null;
    final complete = widget.combo ? 'Combo complete!' : 'Song complete!';
    final keyboardHint = switch ((AppServices.hasKeyboard(context), target)) {
      (false, _) => 'Tap the keys \u00b7 A4\u2013F6',
      (true, final int note) when keyboard.shift != 0 =>
        'Press ${ocarinaNoteName(note - keyboard.shift)} \u00b7 Sounds ${ocarinaNoteName(note)}',
      _ => 'Keyboard ${keyboard.range} \u00b7 Sounds A4\u2013F6',
    };
    return GamePage(
      title: widget.song?.title ?? 'Play ocarina',
      hideDisconnectedKeyboard: widget.irl,
      compactHeader: true,
      picks: {if (next != null) nextSongPc: () => next.openNext(context)},
      navigationLabels: {if (next != null) nextSongPc: 'Next combo'},
      onNote: widget.irl ? null : _onMidi,
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (_lesson && _overview) {
            return _songOverview(scale, settings.ocarinaHoles.value);
          }
          final sideBySide =
              constraints.maxWidth > 600 &&
              constraints.maxWidth > constraints.maxHeight * 1.55;
          final chart = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _done ? complete : ocarinaNoteName(displayed),
                style: TextStyle(
                  fontSize: (_done ? 32 : 40) * scale,
                  color: FingeringDiagram.clay,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (!_done) ...[
                SizedBox(
                  height:
                      constraints.maxHeight.clamp(110.0, 220 * scale) *
                      (sideBySide ? .7 : .72),
                  width: 344 * scale,
                  child: FingeringDiagram(
                    note: displayed,
                    layout: settings.ocarinaHoles.value,
                  ),
                ),
                _HoleLegend(scale: scale),
              ],
            ],
          );
          final controls = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_lesson) ...[
                if (!_done)
                  Text(
                    _gettingReady
                        ? 'Get ready\u2026'
                        : 'Note ${_index + 1} of ${_notes.length}',
                    style: TextStyle(
                      fontSize: 16 * scale,
                      color: Colors.white70,
                    ),
                  ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: _index / _notes.length,
                  semanticsLabel: widget.combo ? 'Combo progress' : 'Song progress',
                  backgroundColor: AppColors.plain,
                  color: FingeringDiagram.clay,
                ),
                const SizedBox(height: 12),
              ],
              _controls(scale),
            ],
          );
          return Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: 16 * scale,
                vertical: 4,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (sideBySide ? 860 : 420) * scale,
                ),
                child: sideBySide
                    ? Row(
                        children: [
                          Expanded(child: chart),
                          SizedBox(width: 20 * scale),
                          Expanded(child: controls),
                        ],
                      )
                    : Column(
                        children: [
                          chart,
                          SizedBox(height: 14 * scale),
                          controls,
                        ],
                      ),
              ),
            ),
          );
        },
      ),
      footer: [
        if (!widget.irl) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
            child: Text(
              keyboardHint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13 * scale, color: Colors.white70),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(8 * scale, 0, 8 * scale, 8 * scale),
            child: SizedBox(
              height: pianoStripHeight(context, design: 92, share: .20),
              child: PianoStrip(
                base: ocarinaLow,
                span: (low: ocarinaLow, high: ocarinaHigh),
                targetNote: _target,
                held: {for (final key in _held.keys) key.note},
                onNoteOn: (note) => _press((note: note, channel: null), 100),
                onNoteOff: (note) => _release((note: note, channel: null)),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _HoleLegend extends StatelessWidget {
  const _HoleLegend({required this.scale});

  final double scale;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16 * scale,
      children: [
        for (final (filled, label) in [(true, 'Cover'), (false, 'Open')])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 20 * scale,
                height: 20 * scale,
                decoration: BoxDecoration(
                  color: FingeringDiagram.clay,
                  borderRadius: BorderRadius.circular(5 * scale),
                ),
                alignment: Alignment.center,
                child: Container(
                  key: ValueKey('hole-legend-${label.toLowerCase()}'),
                  width: 12 * scale,
                  height: 12 * scale,
                  decoration: BoxDecoration(
                    color: filled ? FingeringDiagram.ink : null,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: FingeringDiagram.ink,
                      width: 1.5 * scale,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 5 * scale),
              Text(label, style: TextStyle(fontSize: 14 * scale)),
            ],
          ),
      ],
    );
  }
}

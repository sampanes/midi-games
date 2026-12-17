import 'dart:math' as math;

import 'package:flutter_soloud/flutter_soloud.dart';

/// Recorded piano notes, transposed from the nearest sampled octave.
class PianoSamples {
  PianoSamples(this._audio);

  static const pitches = <int>[36, 48, 60, 72, 84, 96];
  final SoLoud _audio;
  final Map<int, AudioSource> _sources = {};

  Future<void> load() async {
    for (final pitch in pitches) {
      try {
        _sources[pitch] = await _audio.loadAsset('assets/piano/C${pitch ~/ 12 - 1}.wav');
      } catch (_) {
        // A missing or unreadable recording must not stop the app starting.
        // Use any remaining recordings, or fall back to the synthesized tone.
      }
    }
  }

  /// Nearest available recording and playback-rate multiplier, if loaded.
  ({AudioSource source, double speed})? forNote(int note) {
    if (_sources.isEmpty) return null;
    final pitch = nearestPianoSample(note, _sources.keys);
    return (source: _sources[pitch]!, speed: pianoPlaybackRate(note, pitch));
  }
}

int nearestPianoSample(int note, Iterable<int> pitches) => pitches.reduce(
  (a, b) => (note - a).abs() <= (note - b).abs() ? a : b,
);

double pianoPlaybackRate(int note, int samplePitch) =>
    math.pow(2, (note - samplePitch) / 12).toDouble();

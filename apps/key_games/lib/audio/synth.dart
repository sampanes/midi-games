// Small polyphonic synth on SoLoud: one looping triangle-wave source per note,
// started silent and faded in/out to avoid clicks. Low-latency settings came
// from the keys_spike test (buffer 256 felt close to instant on a phone).
//
// A key is struck, like a toy piano: it starts at full level with a short
// bright ring an octave up, then fades to a soft hold while it is held, so a
// child leaning on the keys is not a wall of sound. [struck] false gives the
// plain steady tone instead (Settings > Key sound: Organ).
//
// A song's band (its backing) plays on voices of its own, softer sine waves,
// so a band note never takes or cuts off a key the player is holding.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_soloud/flutter_soloud.dart';

import 'ocarina_voice.dart';
import 'piano_samples.dart';

double noteHz(int note) => 440.0 * math.pow(2, (note - 69) / 12).toDouble();

class Synth {
  static const lowestNote = 12;
  static const highestNote = 108;
  static const _attack = Duration(milliseconds: 4);
  static const releaseLength = Duration(milliseconds: 300);
  static const bandLowest = 28;
  static const bandHighest = 96;

  // Band notes this much quieter than a key at the same velocity.
  static const bandLevel = 0.5;

  // A struck key fades to this share of its level over [_decay], and its
  // ring (a sine an octave up, at [_ringLevel] of the key) dies in [_ring].
  static const _hold = 0.3;
  static const _decay = Duration(milliseconds: 1400);
  static const _ringLevel = 0.3;
  static const _ring = Duration(milliseconds: 260);

  // Set from Settings (see AppServices): how keys sound, and the band's
  // loudness on top of [bandLevel] (0 is no band).
  bool struck = true;
  double bandGain = 1;

  // Keys, the band's chords and bass, and their releases at once.
  static const _voices = 64;

  final SoLoud _soloud = SoLoud.instance;
  late final PianoSamples _piano = PianoSamples(_soloud);
  final OcarinaVoice ocarina = OcarinaVoice();
  final Map<int, AudioSource> _sources = {};
  final Map<int, AudioSource> _bandSources = {};
  final Set<SoundHandle> _band = {};
  final Map<int, SoundHandle> _playing = {};
  final Map<int, SoundHandle> _rings = {};
  final Map<int, Set<SoundHandle>> _releasing = {};
  final Map<int, int> _generation = {};

  bool get ready => _soloud.isInitialized && _sources.isNotEmpty;

  // A preview owns separate voices, so pausing it never releases a note the
  // player is holding on their real MIDI keyboard.
  SongPreviewVoice createSongPreviewVoice() => _SynthSongPreviewVoice(this);

  Future<void> start({int bufferSize = 256}) async {
    if (_soloud.isInitialized) return;
    await _soloud.init(bufferSize: bufferSize, lowLatency: true);
    _soloud.setMaxActiveVoiceCount(_voices);
    for (var note = lowestNote; note <= highestNote; note++) {
      final source = await _soloud.loadWaveform(WaveForm.triangle, false, 1, 0);
      _soloud.setWaveformFreq(source, noteHz(note));
      _sources[note] = source;
    }
    for (var note = bandLowest; note <= bandHighest; note++) {
      final source = await _soloud.loadWaveform(WaveForm.sin, false, 1, 0);
      _soloud.setWaveformFreq(source, noteHz(note));
      _bandSources[note] = source;
    }
    await _piano.load();
    await ocarina.load();
  }

  void noteOn(int note, int velocity) {
    final source = _sources[note];
    if (source == null || !ready) return;
    noteOff(note);
    final level = 0.2 + 0.35 * (velocity.clamp(1, 127) / 127);
    final handle = _soloud.play(source, volume: 0, looping: true);
    _soloud.fadeVolume(handle, level, _attack);
    _playing[note] = handle;
    _generation[note] = (_generation[note] ?? 0) + 1;
    if (!struck) return;
    // The fade to the hold level starts once the attack is over, if the key
    // is still down (a fade replaces the one before it).
    Timer(_attack * 2, () {
      if (_playing[note] == handle && _soloud.getIsValidVoiceHandle(handle)) {
        _soloud.fadeVolume(handle, level * _hold, _decay);
      }
    });
    // The ring: a sine starts at zero, so it needs no attack.
    final ring = _bandSources[note + 12];
    if (ring == null) return;
    final ringing = _soloud.play(ring, volume: level * _ringLevel, looping: true);
    _soloud.fadeVolume(ringing, 0, _ring);
    _soloud.scheduleStop(ringing, _ring);
    _rings[note] = ringing;
  }

  void noteOff(int note) {
    final handle = _playing.remove(note);
    if (handle == null || !ready) return;
    final releasing = _releasing.putIfAbsent(note, () => {});
    releasing.add(handle);
    _soloud.fadeVolume(handle, 0, releaseLength);
    _soloud.scheduleStop(handle, releaseLength);
    Timer(releaseLength, () {
      releasing.remove(handle);
      if (releasing.isEmpty && identical(_releasing[note], releasing)) {
        _releasing.remove(note);
      }
    });
  }

  // Immediately silence a held key before a solo correction tone. Normal key
  // releases use the gentle fade above; this is only for replacing a rejected
  // multi-key attempt without leaving its notes audible underneath.
  void noteOffNow(int note) {
    final handles = <SoundHandle>[];
    final playing = _playing.remove(note);
    if (playing != null) handles.add(playing);
    final releasing = _releasing.remove(note);
    if (releasing != null) handles.addAll(releasing);
    final ring = _rings.remove(note);
    if (ring != null) handles.add(ring);
    if (!ready) return;
    for (final handle in handles) {
      _soloud.setVolume(handle, 0);
      unawaited(_soloud.stop(handle));
    }
  }

  // A note with a fixed length, for on-screen taps and little tunes.
  void blip(int note, {int velocity = 90, int lengthMs = 160}) {
    noteOn(note, velocity);
    final generation = _generation[note];
    if (generation == null) return;
    Timer(Duration(milliseconds: lengthMs), () {
      // A newer press or correction may now own this pitch. An old blip timer
      // must never release that newer voice.
      if (_generation[note] == generation) noteOff(note);
    });
  }

  // One band note: its own voice, held for [lengthMs].
  void band(int note, {int velocity = 80, int lengthMs = 400}) {
    final source = _bandSources[note];
    if (source == null || !ready || bandGain <= 0) return;
    final level = bandGain * bandLevel * (0.2 + 0.35 * (velocity.clamp(1, 127) / 127));
    final handle = _soloud.play(source, volume: 0, looping: true);
    _soloud.fadeVolume(handle, level, _attack);
    _band.add(handle);
    Timer(Duration(milliseconds: lengthMs), () {
      if (!_band.remove(handle)) return;
      _soloud.fadeVolume(handle, 0, releaseLength);
      _soloud.scheduleStop(handle, releaseLength);
    });
  }

  // Quiets the band at once (the song stopped, restarted or was left).
  void stopBand() {
    if (!ready) return;
    for (final handle in _band) {
      _soloud.fadeVolume(handle, 0, _stopFade);
      _soloud.scheduleStop(handle, _stopFade);
    }
    _band.clear();
  }

  static const _stopFade = Duration(milliseconds: 40);

  // Notes one after another, e.g. a rising arpeggio for a win.
  void tune(List<int> notes, {int stepMs = 110, int lengthMs = 220}) {
    for (var i = 0; i < notes.length; i++) {
      Timer(
        Duration(milliseconds: i * stepMs),
        () => blip(notes[i], lengthMs: lengthMs),
      );
    }
  }
}

abstract class SongPreviewVoice {
  void noteOn(int id, int note);
  void noteOff(int id);
  void stop();
}

class _SynthSongPreviewVoice implements SongPreviewVoice {
  _SynthSongPreviewVoice(this.synth);

  final Synth synth;
  final Map<int, SoundHandle> _notes = {};

  @override
  void noteOn(int id, int note) {
    noteOff(id);
    final sample = synth._piano.forNote(note);
    final source = sample?.source ?? synth._sources[note];
    if (source == null || !synth.ready) return;
    final handle = synth._soloud.play(source, volume: 0, looping: sample == null);
    if (sample != null) synth._soloud.setRelativePlaySpeed(handle, sample.speed);
    synth._soloud.fadeVolume(handle, .32, const Duration(milliseconds: 4));
    _notes[id] = handle;
  }

  @override
  void noteOff(int id) {
    final handle = _notes.remove(id);
    if (handle == null || !synth.ready || !synth._soloud.getIsValidVoiceHandle(handle)) return;
    synth._soloud.fadeVolume(handle, 0, const Duration(milliseconds: 40));
    synth._soloud.scheduleStop(handle, const Duration(milliseconds: 40));
  }

  @override
  void stop() {
    for (final id in _notes.keys.toList()) {
      noteOff(id);
    }
  }
}

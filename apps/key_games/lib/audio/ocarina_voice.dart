import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import '../ocarina/ocarina.dart';

class OcarinaVoice {
  static const _folder = 'assets/ocarina';
  static const _baseHz = 524.0;
  static const _attack = Duration(milliseconds: 24);
  static const _release = Duration(milliseconds: 65);

  final SoLoud _audio = SoLoud.instance;
  final Map<int, AudioSource> _recordings = {};
  AudioSource? _tone;
  SoundHandle? _playing;

  Future<void> load() async {
    _tone = await _audio.loadMem('ocarina-tone.wav', _makeTone());
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final assets = manifest.listAssets().toSet();
    for (var note = ocarinaLow; note <= ocarinaHigh; note++) {
      final path = '$_folder/$note.wav';
      if (!assets.contains(path)) continue;
      try {
        _recordings[note] = await _audio.loadAsset(path);
      } on SoLoudException {
        // An unreadable local recording falls back to the synthesized note.
      }
    }
  }

  void play(int note, {int velocity = 90}) {
    if (!isOcarinaNote(note) || !_audio.isInitialized) return;
    final recording = _recordings[note];
    final source = recording ?? _tone;
    if (source == null) return;
    stop();
    final handle = _audio.play(source, volume: 0, looping: recording == null);
    if (recording == null) {
      final frequency = 440 * math.pow(2, (note - 69) / 12);
      _audio.setRelativePlaySpeed(handle, frequency / _baseHz);
    }
    final level = 0.26 + 0.3 * (velocity.clamp(1, 127) / 127);
    _audio.fadeVolume(handle, level, _attack);
    _playing = handle;
  }

  void stop() {
    final handle = _playing;
    _playing = null;
    if (handle == null ||
        !_audio.isInitialized ||
        !_audio.getIsValidVoiceHandle(handle)) {
      return;
    }
    _audio.fadeVolume(handle, 0, _release);
    _audio.scheduleStop(handle, _release);
  }

  // A half-second loop of an ocarina-like tone. The harmonics complete whole
  // cycles at the boundary and the quiet breath fades at the seam.
  static Uint8List _makeTone() {
    const rate = 48000;
    const frames = rate ~/ 2;
    const bytes = frames * 2;
    const endian = Endian.little;
    final wav = ByteData(44 + bytes);
    wav
      ..setUint32(0, 0x52494646) // RIFF
      ..setUint32(4, 36 + bytes, endian)
      ..setUint32(8, 0x57415645) // WAVE
      ..setUint32(12, 0x666D7420) // fmt
      ..setUint32(16, 16, endian)
      ..setUint16(20, 1, endian) // PCM
      ..setUint16(22, 1, endian) // mono
      ..setUint32(24, rate, endian)
      ..setUint32(28, rate * 2, endian)
      ..setUint16(32, 2, endian)
      ..setUint16(34, 16, endian)
      ..setUint32(36, 0x64617461) // data
      ..setUint32(40, bytes, endian);
    final random = math.Random(12);
    var breath = 0.0;
    for (var frame = 0; frame < frames; frame++) {
      final phase = 2 * math.pi * _baseHz * frame / rate;
      final seam = math.min(1.0, math.min(frame, frames - 1 - frame) / 480);
      breath = 0.68 * breath + 0.32 * (2 * random.nextDouble() - 1);
      final value =
          0.72 * math.sin(phase) +
          0.095 * math.sin(2 * phase) +
          0.035 * math.sin(3 * phase) +
          0.11 * breath * seam;
      wav.setInt16(44 + frame * 2, (value * 32767).round(), endian);
    }
    return wav.buffer.asUint8List();
  }
}

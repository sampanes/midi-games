import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:key_games/audio/piano_samples.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('uses the closest recorded piano note at the correct musical pitch', () {
    expect(nearestPianoSample(58, PianoSamples.pitches), 60);
    expect(nearestPianoSample(70, PianoSamples.pitches), 72);
    expect(nearestPianoSample(36, PianoSamples.pitches), 36);
    expect(pianoPlaybackRate(60, 60), 1);
    expect(pianoPlaybackRate(72, 60), 2);
    expect(pianoPlaybackRate(58, 60), closeTo(math.pow(2, -2 / 12).toDouble(), 1e-12));
  });

  test('each piano recording is bundled as WAV with attribution', () async {
    for (final pitch in PianoSamples.pitches) {
      final bytes = (await rootBundle.load('assets/piano/C${pitch ~/ 12 - 1}.wav')).buffer.asUint8List();
      expect(String.fromCharCodes(bytes.take(4)), 'RIFF');
      expect(String.fromCharCodes(bytes.skip(8).take(4)), 'WAVE');
    }
    expect(await rootBundle.loadString('assets/piano/ATTRIBUTION.txt'), contains('Alexander Holm'));
  });
}

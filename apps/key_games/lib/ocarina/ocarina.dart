import 'dart:math';

import '../songs/song.dart';

const ocarinaLow = 69; // A4
const ocarinaHigh = 89; // F6

bool isOcarinaNote(int note) => note >= ocarinaLow && note <= ocarinaHigh;

enum OcarinaKeyboard {
  centered(12, 'A3\u2013F5'),
  concert(0, 'A4\u2013F6');

  const OcarinaKeyboard(this.shift, this.range);
  final int shift;
  final String range;

  int? soundFor(int key) {
    final note = key + shift;
    return isOcarinaNote(note) ? note : null;
  }
}

enum OcarinaHoles { split, right }

enum Hole {
  leftPinky('left pinky'),
  leftRing('left ring finger'),
  leftMiddle('left middle finger'),
  leftIndex('left index finger'),
  rightIndex('right index finger'),
  rightMiddle('right middle finger'),
  rightRing('right ring finger'),
  rightPinky('right pinky'),
  leftThumb('left thumb'),
  rightThumb('right thumb'),
  secondSmall('second small hole'),
  firstSmall('first small hole');

  const Hole(this.label);
  final String label;
}

// Standard Asian-system chart. The small hole covered for low B is beside
// the right middle finger in both layouts. See assets/ocarina/README.md.
const _remove = [
  Hole.rightPinky,
  Hole.rightRing,
  Hole.rightMiddle,
  Hole.rightIndex,
  Hole.leftRing,
  Hole.leftMiddle,
  Hole.leftIndex,
  Hole.leftThumb,
  Hole.rightThumb,
  Hole.leftPinky,
];

Set<Hole> fingering(int note) {
  assert(isOcarinaNote(note));
  final (open, extra) = switch (note) {
    69 => (0, const [Hole.secondSmall, Hole.firstSmall]),
    70 => (0, const [Hole.secondSmall]),
    71 => (0, const [Hole.firstSmall]),
    72 => (0, const <Hole>[]),
    73 => (1, const [Hole.firstSmall]),
    74 => (1, const <Hole>[]),
    75 => (2, const [Hole.firstSmall]),
    76 => (2, const <Hole>[]),
    77 => (3, const <Hole>[]),
    78 => (4, const [Hole.rightRing]),
    79 => (4, const <Hole>[]),
    80 => (5, const [Hole.rightRing]),
    81 => (5, const <Hole>[]),
    82 => (6, const [Hole.rightRing]),
    83 => (6, const <Hole>[]),
    84 => (7, const <Hole>[]),
    85 => (8, const [Hole.rightRing]),
    86 => (8, const <Hole>[]),
    87 => (9, const [Hole.rightRing]),
    88 => (9, const <Hole>[]),
    _ => (10, const <Hole>[]),
  };
  return {..._remove.skip(open), ...extra};
}

const _letters = [
  'C',
  'C\u266f',
  'D',
  'D\u266f',
  'E',
  'F',
  'F\u266f',
  'G',
  'G\u266f',
  'A',
  'A\u266f',
  'B',
];

String ocarinaNoteName(int note) => '${_letters[note % 12]}${note ~/ 12 - 1}';

// Move the whole melody together. Prefer the easy C5-C6 register and fewer
// accidentals, then the original key and the smallest shift. Never fold
// individual notes into a different octave or substitute the backing part.
Song? fitOcarinaSong(Song song) {
  final lesson = song.guideBeginner.isNotEmpty
      ? song.guideBeginner
      : song.practiceGuide
      ? song.guideNotes
      : null;
  return (lesson == null ? null : _fitMelody(song, lesson)) ??
      _fitMelody(song, song.notes);
}

Song? _fitMelody(Song song, List<SongNote> notes) {
  if (notes.isEmpty) return null;
  // Simultaneous attacks are chords. The ocarina can only sound one note.
  for (var i = 1; i < notes.length; i++) {
    if (notes[i].startMs <= notes[i - 1].startMs) return null;
  }
  final pitches = notes.map((note) => note.note);
  final lowShift = ocarinaLow - pitches.reduce(min);
  final highShift = ocarinaHigh - pitches.reduce(max);
  int? bestShift;
  int? bestCost;
  for (var shift = lowShift; shift <= highShift; shift++) {
    var cost = 0;
    for (final pitch in pitches) {
      final note = pitch + shift;
      if (note < 72 || note > 84) cost += 3;
      if (_letters[note % 12].length > 1) cost++;
    }
    final current = bestShift;
    if (current == null ||
        cost < bestCost! ||
        (cost == bestCost && _shiftRank(shift) < _shiftRank(current))) {
      bestShift = shift;
      bestCost = cost;
    }
  }
  final shift = bestShift;
  if (shift == null) return null;
  return Song(song.title, [
    for (final note in notes)
      SongNote(note.note + shift, note.startMs, note.lengthMs),
  ], id: song.id, previousTitles: song.previousTitles, group: song.group);
}

int _shiftRank(int shift) => (shift % 12 == 0 ? 0 : 128) + shift.abs();

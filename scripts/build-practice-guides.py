"""Build reviewed one- and two-hand practice excerpts from local MIDI files.

The recipe selects a source part and phrase per song. It does not pick a melody
from an unreviewed track. Output goes to a staging directory for auditioning.
"""

import argparse
from collections import defaultdict, deque
import importlib.util
import json
from pathlib import Path
from typing import NamedTuple


_spec = importlib.util.spec_from_file_location(
    'extract_melodies', Path(__file__).with_name('extract-melodies.py'))
extractor = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(extractor)


class Note(NamedTuple):
    tick: int
    end: int
    pitch: int
    velocity: int


def read_part(events, channel):
    """Pair balanced same-key events in order and retain every valid attack.

    The playback guide represents a real key. A new attack on that key ends
    the preceding attack, but its eventual note-off still has to be consumed.
    This keeps an overlapping off from cutting the wrong attack into a blip.
    """
    pending = defaultdict(deque)
    notes = []
    for tick, kind, fields in events:
        if kind != 'channel' or fields[1] != channel - 1:
            continue
        status, _, *data = fields
        if status not in (0x80, 0x90):
            continue
        pitch, velocity = data
        held = pending[pitch]
        if status == 0x90 and velocity:
            # All but the last queued attack already have a physical end.
            if held and held[-1] is not None:
                old_tick, old_velocity = held.pop()
                if old_tick < tick:
                    notes.append(Note(old_tick, tick, pitch, old_velocity))
                else:
                    velocity = max(velocity, old_velocity)
                held.append(None)
            held.append((tick, velocity))
        elif held:
            old = held.popleft()
            if old is not None and old[0] < tick:
                notes.append(Note(old[0], tick, pitch, old[1]))
    # No end can be inferred from the next track or from an end-of-file marker.
    return sorted(notes)


def snap(tick, step, tolerance):
    if not step:
        return tick
    target = round(round(tick / step) * step)
    return target if abs(target - tick) <= tolerance else tick


def pick_hand(tracks, which, division, start, end, step, tolerance, left=False):
    track = which['track']
    channel = which['channel']
    low = which.get('min_pitch', 0)
    high = which.get('max_pitch', 127)
    shift = which.get('octaves', 0) * 12
    octave_marks = [(round(mark['from_beat'] * division), round(mark['to_beat'] * division),
                     mark['octaves'] * 12) for mark in which.get('octave_marks', [])]
    starts = defaultdict(list)
    for note in read_part(tracks[track], channel):
        if (not low <= note.pitch <= high or
                note.end - note.tick < which.get('omit_under_beats', 0) * division):
            continue
        at = snap(note.tick, step, tolerance)
        if start <= at < end:
            stop = snap(note.end, step, tolerance)
            marked_shift = next((n for first, last, n in octave_marks if first <= at < last), 0)
            starts[at].append(Note(at, max(at + 1, stop), note.pitch + shift + marked_shift, note.velocity))
    if which.get('as_written'):
        return [note for at in sorted(starts) for note in starts[at]]
    picked = []
    if 'on_beats' in which:
        # For a bar-by-bar bass part, only choose a real attack close to
        # the specified beat. Do not synthesize a chord root from silence.
        for beat in which['on_beats']:
            at = round(beat * division)
            candidates = [n for t, group in starts.items()
                          if abs(t - at) <= max(tolerance, division // 16) for n in group]
            if not candidates:
                raise ValueError(f'No source note near bass beat {beat}')
            note = min(candidates, key=lambda n: (n.pitch, abs(n.tick - at)))
            picked.append(note._replace(tick=at))
    else:
        for at in sorted(starts):
            best = min(starts[at], key=lambda n: (
                n.pitch if left else -n.pitch, -n.velocity, -n.end))
            picked.append(best)
    return picked


def broken_chord_notes(tracks, right, division, start, end):
    """Play reviewed three-note piano voicings as high, low, middle, low."""
    voicings = right['broken_chords']
    if not voicings or (end - start) % len(voicings):
        raise ValueError('The broken chords must divide the phrase evenly')
    chord_length = (end - start) // len(voicings)
    step = round(right.get('arpeggio_step_beats', 0.25) * division)
    if step <= 0 or chord_length % (4 * step):
        raise ValueError('Every broken chord must fit a whole high-low-middle-low pattern')

    source = read_part(tracks[right['track']], right['channel'])
    tolerance = max(1, division // 16)
    notes = []
    source_pitches = []
    for index, voicing in enumerate(voicings):
        if len(voicing) != 3 or voicing != sorted(set(voicing)):
            raise ValueError('Each piano voicing needs three different pitches in rising order')
        begin = start + index * chord_length
        stop = begin + chord_length
        heard = {note.pitch for note in source if begin - tolerance <= note.tick < stop - tolerance}
        if not set(voicing) <= heard:
            raise ValueError(f'Piano voicing {index + 1} has pitches missing from this MIDI phrase')
        source_pitches.append(heard)
        pattern = [voicing[i] for i in (2, 0, 1, 0)]
        for i, at in enumerate(range(begin, stop, step)):
            notes.append(Note(at, at + step, pattern[i % 4], 0))
    replacements = {}
    for beat, written in right.get('beat_overrides', {}).items():
        beat = int(beat)
        begin = start + beat * division
        if begin < start or begin + division > end:
            raise ValueError('A written beat is outside the practice phrase')
        at = begin
        replacement = []
        for pitch, length_beats in written:
            stop = at + round(length_beats * division)
            if stop <= at or stop > begin + division:
                raise ValueError('Written notes must fit in one beat')
            if pitch not in source_pitches[(at - start) // chord_length]:
                raise ValueError(f'A written pitch on beat {beat + 1} is missing from this MIDI phrase')
            replacement.append(Note(at, stop, pitch, 0))
            at = stop
        if at != begin + division:
            raise ValueError('Written notes must fill the beat')
        replacements[beat] = replacement
    notes = [n for n in notes if (n.tick - start) // division not in replacements]
    notes.extend(note for replacement in replacements.values() for note in replacement)
    return sorted(notes)


def to_rows(notes, start, end, division, tempos, max_hold=None, *, as_written=False):
    """Use the selected tempo map and clip the rows to the phrase end."""
    origin = extractor.ticks_to_ms(start, tempos, division)
    rows = []
    low, high = (12, 103) if as_written else (48, 84)
    for i, note in enumerate(notes):
        if not low <= note.pitch <= high:
            raise ValueError(f'MIDI {note.pitch} exceeds the allowed keyboard range {low}–{high}')
        next_tick = notes[i + 1].tick if not as_written and i + 1 < len(notes) else end
        stop = min(note.end, next_tick, end)
        if max_hold is not None:
            stop = min(stop, note.tick + round(max_hold * division))
        begin_ms = round(extractor.ticks_to_ms(note.tick, tempos, division) - origin)
        end_ms = round(extractor.ticks_to_ms(stop, tempos, division) - origin)
        if end_ms > begin_ms:
            rows.append([note.pitch, begin_ms, end_ms - begin_ms])
    return rows


def written_notes(rows, division, start, end):
    """Read manually checked [pitch, start beat, length in beats] rows."""
    notes = []
    for pitch, beat, length in rows:
        at = round(beat * division)
        duration = round(length * division)
        if type(pitch) is not int or not 12 <= pitch <= 103:
            raise ValueError(f'Invalid written MIDI pitch {pitch}')
        if not start <= at < end or duration <= 0:
            raise ValueError(f'Invalid written note at beat {beat}')
        notes.append(Note(at, at + duration, pitch, 0))
    return sorted(notes)


def check_guide(guide, checks):
    parts = {'right': 'notes', 'left': 'left', 'beginner': 'beginner'}
    for part, rules in checks.items():
        if part not in parts or set(rules) - {'count', 'end_ms', 'at_ms'}:
            raise ValueError(f'Unknown guide check for {part}')
        rows = guide.get(parts[part], [])
        actual = {'count': len(rows), 'end_ms': max((s + d for _, s, d in rows), default=0)}
        for field, value in actual.items():
            if field in rules and rules[field] != value:
                raise ValueError(f'{part} {field}: expected {rules[field]}, got {value}')
        for at, expected in rules.get('at_ms', {}).items():
            heard = sorted([pitch, length] for pitch, start, length in rows if start == int(at))
            if heard != sorted(expected):
                raise ValueError(f'{part} at {at} ms: expected {expected}, got {heard}')


def build(source, recipe):
    if source is None:
        if 'tempo_bpm' not in recipe:
            raise ValueError('A written-only score needs a tempo in BPM')
        division, tracks, tempos = 960, [], []
    else:
        division, tracks, _, tempos = extractor.load(source)
    if 'tempo_bpm' in recipe:
        bpm = recipe['tempo_bpm']
        if bpm <= 0:
            raise ValueError('The practice tempo must be positive')
        tempos = [(0, round(60_000_000 / bpm))]
    start = round(recipe['from_beat'] * division)
    end = round(recipe['to_beat'] * division)
    if end <= start:
        raise ValueError('The excerpt must end after it starts')
    step = recipe.get('snap_beats', 0) * division
    tolerance = min(division / 16, step / 4)
    right = recipe['right']
    if 'written_notes' in right:
        right_notes = written_notes(right['written_notes'], division, start, end)
    elif source is None:
        raise ValueError('A written-only score needs right-hand written notes')
    elif 'broken_chords' in right:
        right_notes = broken_chord_notes(tracks, right, division, start, end)
    elif right.get('editor_selection'):
        canon = extractor.read_canon(source.parent, source.name)
        if canon is None or canon.get('source') != source.name:
            raise ValueError('The saved editor selection is missing or references a different MIDI')
        right_notes = [Note(a, b, p + 12 * right.get('octaves', 0), 0)
                       for a, b, p in extractor.canon_line(canon['notes']) if start <= a < end]
    else:
        right_notes = pick_hand(tracks, right, division, start, end, step, tolerance)
    right_rows = to_rows(right_notes, start, end, division, tempos, right.get('max_hold_beats'),
                         as_written=right.get('as_written', 'written_notes' in right))
    if not right_rows:
        raise ValueError('The right-hand phrase is empty')
    left_rows = []
    if left := recipe.get('left'):
        if 'written_notes' in left:
            left_notes = written_notes(left['written_notes'], division, start, end)
        elif source is None:
            raise ValueError('A written-only score needs left-hand written notes when a left part is specified')
        else:
            left_notes = pick_hand(tracks, left, division, start, end, step, tolerance, left=True)
        if 'bass_octave_low' in left:
            low = left['bass_octave_low']
            left_notes = [n._replace(pitch=low + (n.pitch - low) % 12) for n in left_notes]
        as_written = left.get('as_written', 'written_notes' in left)
        left_rows = to_rows(left_notes, start, end, division, tempos,
                            left.get('max_hold_beats'), as_written=as_written)
        if not left_rows:
            raise ValueError('The left-hand phrase is empty')
        if not as_written and max(n[0] for n in left_rows) >= min(n[0] for n in right_rows):
            raise ValueError('Simplified hands must use separate, playable registers')
    guide = {
        'practice': True,
        'description': recipe['description'],
        'notes': right_rows,
        'left': left_rows,
    }
    if 'beginner_notes' in recipe:
        beginner = written_notes(recipe['beginner_notes'], division, start, end)
        if not beginner or len({note.tick for note in beginner}) != len(beginner):
            raise ValueError('Written beginner notes must make one nonempty melody')
        guide['beginner'] = to_rows(beginner, start, end, division, tempos)
    elif 'beginner_octaves' in recipe:
        shift = recipe['beginner_octaves'] * 12
        top = {}
        for note in right_notes:
            if note.tick not in top or note.pitch > top[note.tick].pitch:
                top[note.tick] = note
        beginner = [note._replace(pitch=note.pitch + shift) for note in top.values()]
        guide['beginner'] = to_rows(beginner, start, end, division, tempos)
    check_guide(guide, recipe.get('checks', {}))
    return guide


def game_arrangement(song, guide, recipe, source):
    """Use a lesson's single-note line for the existing melody games."""
    if 'beginner' in guide:
        notes = guide['beginner']
    else:
        starts = {}
        for note in guide['notes']:
            if note[1] not in starts or note[0] > starts[note[1]][0]:
                starts[note[1]] = note
        notes = list(starts.values())
    backing = [] if recipe.get('game_right_only') else guide['left']
    arrangement = {**song, 'notes': notes, 'backing': backing}
    right = recipe['right']
    if source is not None:
        arrangement['source'] = source.name
    if 'track' in right and 'channel' in right:
        arrangement['part'] = {'track': right['track'], 'channel': right['channel']}
    return arrangement


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('midi_folder', type=Path)
    parser.add_argument('recipes', type=Path)
    parser.add_argument('staging', type=Path)
    parser.add_argument('--game-assets', type=Path,
                        help='Read song metadata and stage explicitly selected game arrangements')
    args = parser.parse_args()
    recipes = json.loads(args.recipes.read_text(encoding='utf-8'))
    outputs = {}
    for name, recipe in recipes.items():
        try:
            reference = recipe.get('source', name)
            source = args.midi_folder / reference if reference is not None else None
            guide = build(source, recipe)
            outputs[Path(name).with_suffix('.roll').name] = guide
            print(f'{name}: {len(guide["notes"])} right, {len(guide["left"])} left')
            if args.game_assets is not None and recipe.get('use_builtin_game'):
                filename = Path(name).with_suffix('.json').name
                builtin = args.game_assets.parent / 'builtin' / filename
                outputs[filename] = json.loads(builtin.read_text(encoding='utf-8'))
            elif args.game_assets is not None and recipe.get('game_excerpt'):
                filename = Path(name).with_suffix('.json').name
                song = json.loads((args.game_assets / filename).read_text(encoding='utf-8'))
                outputs[filename] = game_arrangement(song, guide, recipe, source)
        except (OSError, ValueError, IndexError, KeyError) as error:
            parser.exit(1, f'{name}: {error}\n')
    if any((args.staging / name).exists() for name in outputs):
        parser.error('The staging folder already contains a guide. Choose a new folder.')
    args.staging.mkdir(parents=True, exist_ok=True)
    for name, data in outputs.items():
        with (args.staging / name).open('x', encoding='utf-8') as handle:
            json.dump(data, handle, separators=(',', ':'))


if __name__ == '__main__':
    main()

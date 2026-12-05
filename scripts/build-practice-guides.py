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
    starts = defaultdict(list)
    for note in read_part(tracks[track], channel):
        if (not low <= note.pitch <= high or
                note.end - note.tick < which.get('omit_under_beats', 0) * division):
            continue
        at = snap(note.tick, step, tolerance)
        if start <= at < end:
            stop = snap(note.end, step, tolerance)
            starts[at].append(Note(at, max(at + 1, stop), note.pitch + shift, note.velocity))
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


def to_rows(notes, start, end, division, tempos, max_hold=None):
    """Use the source tempo map, cap at the next attack and at the phrase end."""
    origin = extractor.ticks_to_ms(start, tempos, division)
    rows = []
    for i, note in enumerate(notes):
        if not 48 <= note.pitch <= 84:
            raise ValueError(f'MIDI {note.pitch} exceeds the centered 37-key keyboard')
        next_tick = notes[i + 1].tick if i + 1 < len(notes) else end
        stop = min(note.end, next_tick, end)
        if max_hold is not None:
            stop = min(stop, note.tick + round(max_hold * division))
        begin_ms = round(extractor.ticks_to_ms(note.tick, tempos, division) - origin)
        end_ms = round(extractor.ticks_to_ms(stop, tempos, division) - origin)
        if end_ms > begin_ms:
            rows.append([note.pitch, begin_ms, end_ms - begin_ms])
    return rows


def build(source, recipe):
    division, tracks, _, tempos = extractor.load(source)
    start = round(recipe['from_beat'] * division)
    end = round(recipe['to_beat'] * division)
    if end <= start:
        raise ValueError('The excerpt must end after it starts')
    step = recipe.get('snap_beats', 0) * division
    tolerance = min(division / 16, step / 4)
    right = recipe['right']
    if right.get('editor_selection'):
        canon = extractor.read_canon(source.parent, source.name)
        if canon is None or canon.get('source') != source.name:
            raise ValueError('The saved editor selection is missing or references a different MIDI')
        right_notes = [Note(a, b, p + 12 * right.get('octaves', 0), 0)
                       for a, b, p in extractor.canon_line(canon['notes']) if start <= a < end]
    else:
        right_notes = pick_hand(tracks, right, division, start, end, step, tolerance)
    right_rows = to_rows(right_notes, start, end, division, tempos, right.get('max_hold_beats'))
    if not right_rows:
        raise ValueError('The right-hand phrase is empty')
    left_rows = []
    if left := recipe.get('left'):
        left_notes = pick_hand(tracks, left, division, start, end, step, tolerance, left=True)
        if 'bass_octave_low' in left:
            low = left['bass_octave_low']
            left_notes = [n._replace(pitch=low + (n.pitch - low) % 12) for n in left_notes]
        left_rows = to_rows(left_notes, start, end, division, tempos, left.get('max_hold_beats'))
        if not left_rows or max(n[0] for n in left_rows) >= min(n[0] for n in right_rows):
            raise ValueError('Hands must use separate, playable registers')
    return {
        'practice': True,
        'description': recipe['description'],
        'notes': right_rows,
        'left': left_rows,
    }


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
            source = args.midi_folder / recipe.get('source', name)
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
                song.update(source=source.name, notes=guide['notes'], backing=guide['left'])
                right = recipe['right']
                song['part'] = {'track': right['track'], 'channel': right['channel']}
                outputs[filename] = song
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

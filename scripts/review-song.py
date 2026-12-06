"""Inspect a MIDI passage or build an importable pack from reviewed recipes."""

import argparse
from collections import defaultdict
from datetime import datetime
import hashlib
import importlib.util
import json
import math
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[1]
MIDI_DIR = ROOT / 'private' / 'songs'
ASSETS = ROOT / 'apps' / 'key_games' / 'assets' / 'songs'
MIDI_SUFFIXES = ('.mid', '.midi', '.kar')


def load_local(name, filename):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(filename))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


practice = load_local('build_practice_guides', 'build-practice-guides.py')
packs = load_local('export_song_pack', 'export-song-pack.py')
extractor = practice.extractor
note_name = extractor.inspect_midi.note_name


def part_key(value):
    if not re.fullmatch(r'\d+:(?:[1-9]|1[0-6])', value):
        raise argparse.ArgumentTypeError('Use a zero-based track and a channel from 1 to 16, such as 0:1')
    return tuple(map(int, value.split(':')))


def find_midi(value, folder):
    path = Path(value)
    if path.is_file():
        return path
    candidates = [folder / path.name] if path.suffix.lower() in MIDI_SUFFIXES else [
        folder / (path.name + suffix) for suffix in MIDI_SUFFIXES
    ]
    matches = [p for p in candidates if p.is_file()]
    if len(matches) != 1:
        raise ValueError(f'Choose one MIDI file for {value}')
    return matches[0]


def midi_report(path, selected=None, first=None, last=None):
    division, tracks, parts, tempos = extractor.load(path)
    if division <= 0:
        raise ValueError('The MIDI has no valid quarter-note clock')
    parts = {(track, channel + 1): notes for track, channel in parts
             if (notes := practice.read_part(tracks[track], channel + 1))}
    names = extractor.track_names(tracks)
    meters = set()
    for track in tracks:
        for tick, kind, fields in track:
            if kind == 'meta' and fields[0] == 0x58:
                payload = fields[1]
                if len(payload) >= 2 and 0 < payload[0] and payload[1] <= 7:
                    meters.add((tick, payload[0], 2 ** payload[1]))
    first_tempo = tempos[0][1] if tempos and tempos[0][0] == 0 else 500000
    tempo_changes = sum(tick > 0 for tick, _ in tempos)
    lines = [f'{path.name} | {division} ticks per quarter note | initial tempo {60e6 / first_tempo:g} BPM']
    if tempo_changes:
        lines.append(f'Tempo changes after beat 0: {tempo_changes}')
    meter_names = [f'{num}/{den} at beat {tick / division:g}' for tick, num, den in sorted(meters)]
    lines.append('Written meter metadata: ' + (', '.join(meter_names) or 'none'))
    for (track, channel), notes in sorted(parts.items()):
        pitches = [n.pitch for n in notes]
        label = 'Drums' if channel == 10 else ' '.join(names[track].split()) or 'Unnamed'
        beat = notes[0].tick / division
        lines.append(f'  {track}:{channel} {label} | {len(notes)} notes | '
                     f'{note_name(min(pitches))} to {note_name(max(pitches))} | first beat {beat:.3f}')
    if selected is None:
        if first is not None or last is not None:
            raise ValueError('Choose a track and channel with --part to inspect a beat range')
        return '\n'.join(lines)

    track, channel = selected
    if selected not in parts:
        raise ValueError(f'Track {track}, channel {channel} has no playable notes')
    notes = parts[selected]
    first = first if first is not None else notes[0].tick // division
    last = last if last is not None else first + 8
    if not math.isfinite(first) or not math.isfinite(last) or not 0 <= first < last:
        raise ValueError('Choose a positive-length range on the MIDI clock')
    start, end = round(first * division), round(last * division)
    lines.append(f'\n{track}:{channel}, beats {first:g} to {last:g} on the MIDI clock '
                 '(beat | offset pitch(duration), in quarter beats)')
    held = [note for note in notes if note.tick < start < note.end]
    if held:
        tails = ', '.join(f'{note_name(n.pitch)} until beat {n.end / division:.3f}' for n in held)
        lines.append(f'Held at selection start: {tails}')
    onsets = defaultdict(list)
    for note in notes:
        if start <= note.tick < end:
            onsets[note.tick].append(note)
    beats = defaultdict(list)
    for tick, group in sorted(onsets.items()):
        beat, offset = divmod(tick, division)
        pitches = ' '.join(f'{note_name(n.pitch)}({(n.end - n.tick) / division:.3f})' for n in group)
        beats[beat].append(f'+{offset / division:.3f} {pitches}')
    lines.extend(f'{beat:4d} | ' + '; '.join(events) for beat, events in beats.items())
    if not beats:
        lines.append('No new attacks in this range.')
    return '\n'.join(lines)


def read_json(path):
    return json.loads(path.read_text(encoding='utf-8'))


def json_bytes(value):
    return json.dumps(value, separators=(',', ':')).encode('utf-8')


def sha(data):
    return hashlib.sha256(data).hexdigest()


def make_stage(name, midi_dir, recipes_file, assets, destination):
    recipes = read_json(recipes_file)
    key = recipe_key(name, recipes)
    return stage_song(key, midi_dir, recipes[key], assets, destination)


def recipe_key(name, recipes):
    if Path(name).name != name or name in ('', '.', '..'):
        raise ValueError(f'Choose one song by filename or stem: {name}')
    matches = [key for key in recipes if key == name or Path(key).stem == name]
    if len(matches) != 1:
        raise ValueError(f'Choose one recipe for {name}')
    return matches[0]


def stage_song(key, midi_dir, recipe, assets, destination):
    reference = recipe.get('source', key)
    source = midi_dir / reference if reference is not None else None
    digest = sha(source.read_bytes()) if source is not None else None
    guide = practice.build(source, recipe)
    if source is not None and sha(source.read_bytes()) != digest:
        raise ValueError('The MIDI changed during this build')

    stem = Path(key).stem
    filename = f'{stem}.json'
    game_path = assets / filename
    if recipe.get('use_builtin_game'):
        song = read_json(assets.parent / 'builtin' / filename)
    else:
        if game_path.is_file():
            song = read_json(game_path)
        else:
            options = extractor.read_picks(midi_dir).get(key, {})
            song = {'title': options.get('title', extractor.title_from_file(stem)),
                    'group': options.get('group', 'Songs')}
        if recipe.get('game_excerpt') or not game_path.is_file():
            song = practice.game_arrangement(song, guide, recipe, source)
    for field in ('title', 'group'):
        if field in recipe:
            song[field] = recipe[field]

    pack = packs.build_pack([packs.pack_entry(stem, song, guide)])
    pack_name = packs.song_id(stem) + '.keygames.json'
    files = {filename: json_bytes(song), f'{stem}.roll': json_bytes(guide), pack_name: json_bytes(pack)}
    receipt = {'recipe': key, 'source': source.name if source is not None else None,
               'source_sha256': digest, 'recipe_sha256': sha(json_bytes(recipe)),
               'score_reference': recipe.get('score_reference'),
               'counts': {part: len(guide.get(field, [])) for part, field in
                          [('right', 'notes'), ('left', 'left'), ('beginner', 'beginner')]},
               'checks': recipe.get('checks', {}),
               'files_sha256': {file: sha(data) for file, data in files.items()}}
    files['review.json'] = json_bytes(receipt)
    destination.mkdir(parents=True, exist_ok=False)
    for filename, data in files.items():
        with (destination / filename).open('xb') as handle:
            handle.write(data)
    return destination / pack_name, receipt


def make_batch(names, midi_dir, recipes_file, assets, destination):
    recipes = read_json(recipes_file)
    keys = [recipe_key(name, recipes) for name in names]
    folders = [packs.song_id(Path(key).stem) for key in keys]
    if len(set(folders)) != len(folders):
        raise ValueError('Choose each song once')
    destination.mkdir(parents=True, exist_ok=False)
    entries = []
    for key, folder in zip(keys, folders):
        try:
            path, _ = stage_song(key, midi_dir, recipes[key], assets, destination / folder)
        except (OSError, ValueError, IndexError, KeyError, TypeError, OverflowError) as error:
            raise ValueError(f'{key}: {error}') from error
        entries.extend(read_json(path)['songs'])
    pack = packs.build_pack(entries)
    output = destination / 'batch.keygames.json'
    temporary = destination / 'batch.tmp'
    with temporary.open('xb') as handle:
        handle.write(json_bytes(pack))
    temporary.replace(output)
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    inspect = commands.add_parser('inspect', help='List parts, or print one part over a MIDI beat range')
    inspect.add_argument('song', help='A MIDI path or local song stem')
    inspect.add_argument('--part', type=part_key, help='Track:channel, such as 0:1')
    inspect.add_argument('--from-beat', type=float)
    inspect.add_argument('--to-beat', type=float)
    inspect.add_argument('--midi-dir', type=Path, default=MIDI_DIR)
    stage = commands.add_parser('stage', help='Run the checks and create a one-song pack')
    stage.add_argument('song', help='Recipe filename or stem')
    batch = commands.add_parser('stage-batch', help='Check multiple recipes and create one pack')
    batch.add_argument('songs', nargs='+', help='Recipe filenames or stems')
    for command in (stage, batch):
        command.add_argument('--midi-dir', type=Path, default=MIDI_DIR)
        command.add_argument('--recipes', type=Path)
        command.add_argument('--assets', type=Path, default=ASSETS)
        command.add_argument('--output', type=Path)
    args = parser.parse_args()
    try:
        if args.command == 'inspect':
            path = find_midi(args.song, args.midi_dir)
            print(midi_report(path, args.part, args.from_beat, args.to_beat))
            return
        stamp = datetime.now().strftime('%Y%m%d-%H%M%S-%f')
        recipes_file = args.recipes or args.midi_dir / 'practice-picks.json'
        if args.command == 'stage-batch':
            output = args.output or args.midi_dir / 'review' / f'batch-{stamp}'
            path = make_batch(args.songs, args.midi_dir, recipes_file, args.assets, output)
            print(f'{path} ({len(args.songs)} songs)')
            return
        name = packs.song_id(Path(args.song).stem)
        output = args.output or args.midi_dir / 'review' / f'{name}-{stamp}'
        path, receipt = make_stage(args.song, args.midi_dir, recipes_file, args.assets, output)
        counts = ', '.join(f'{count} {part}' for part, count in receipt['counts'].items() if count)
        print(f'{path} ({counts}; checked parts: {len(receipt["checks"])})')
    except (OSError, ValueError, IndexError, KeyError, TypeError, OverflowError) as error:
        parser.exit(1, f'{getattr(args, "song", args.command)}: {error}\n')


if __name__ == '__main__':
    main()

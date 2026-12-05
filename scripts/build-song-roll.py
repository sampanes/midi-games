"""Build a piano-roll sidecar from one original MIDI track and channel.

The sidecar is local song data. It preserves simultaneous notes, pitches and
MIDI timing; it does not guess a melody, fold octaves, or shorten rests. Some
multi-voice MIDI exports contain same-key overlap artifacts, so optional note
duration bounds can remove blips and stuck notes for a physical-key guide.
"""

import argparse
import importlib.util
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('extract_melodies', HERE / 'extract-melodies.py')
extractor = importlib.util.module_from_spec(spec)
spec.loader.exec_module(extractor)


def build_roll(path, track, channel, description, min_duration_ms=1,
               max_duration_ms=None):
    if min_duration_ms < 1:
        raise ValueError('min_duration_ms must be at least 1')
    if max_duration_ms is not None and max_duration_ms < min_duration_ms:
        raise ValueError('max_duration_ms must be at least min_duration_ms')
    division, _, parts, tempos = extractor.load(str(path))
    notes = parts.get((track, channel - 1))
    if not notes:
        raise ValueError(f'No notes on track {track}, channel {channel}')
    result = []
    for start, end, pitch in sorted(notes):
        start_ms = round(extractor.ticks_to_ms(start, tempos, division))
        end_ms = round(extractor.ticks_to_ms(end, tempos, division))
        duration_ms = max(1, end_ms - start_ms)
        if duration_ms < min_duration_ms:
            continue
        if max_duration_ms is not None and duration_ms > max_duration_ms:
            continue
        result.append([pitch, start_ms, duration_ms])
    return {'description': description, 'notes': result}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('midi', type=Path)
    parser.add_argument('output', type=Path, help='Sidecar path with the .roll extension')
    parser.add_argument('--track', required=True, type=int, help='Zero-based MIDI track')
    parser.add_argument('--channel', required=True, type=int, choices=range(1, 17))
    parser.add_argument('--description', required=True)
    parser.add_argument('--min-duration-ms', type=int, default=1,
                        help='Drop notes shorter than this (default: keep all)')
    parser.add_argument('--max-duration-ms', type=int,
                        help='Drop notes longer than this (default: keep all)')
    args = parser.parse_args()
    if args.output.suffix != '.roll':
        parser.error('output must have the .roll extension')
    if args.min_duration_ms < 1:
        parser.error('--min-duration-ms must be at least 1')
    if (args.max_duration_ms is not None
            and args.max_duration_ms < args.min_duration_ms):
        parser.error('--max-duration-ms must be at least --min-duration-ms')
    result = build_roll(
        args.midi,
        args.track,
        args.channel,
        args.description,
        args.min_duration_ms,
        args.max_duration_ms,
    )
    # Exclusive creation protects the prior work if the user runs this twice.
    with args.output.open('x', encoding='utf-8', newline='\n') as handle:
        json.dump(result, handle, separators=(',', ':'))
    print(f"Wrote {len(result['notes'])} notes to {args.output}")


if __name__ == '__main__':
    main()

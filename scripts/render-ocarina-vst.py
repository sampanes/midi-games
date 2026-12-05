#!/usr/bin/env python3
"""Render a VST3 instrument to the 21 WAVs used by Key Games."""

import argparse
from pathlib import Path
import wave


NOTES = range(69, 90)  # A4 to F6, sounding MIDI pitches
RATE = 48000
HOLD_SECONDS = 5


def render_notes(instrument):
    import numpy as np

    clips = {}
    for note in NOTES:
        audio = instrument.process(
            [(bytes((0x90, note, 96)), 0), (bytes((0x80, note, 0)), HOLD_SECONDS + 0.25)],
            duration=HOLD_SECONDS + 0.5,
            sample_rate=RATE,
            num_channels=2,
        )
        mono = audio.mean(axis=0)
        peak = float(np.max(np.abs(mono)))
        if not np.isfinite(mono).all() or peak < 0.0001:
            raise ValueError(f'MIDI {note} rendered silence or invalid audio. Check the patch and its range.')
        onset = int(np.flatnonzero(np.abs(mono) >= 0.015 * peak)[0])
        start = max(0, onset - RATE // 200)
        clip = mono[start:start + HOLD_SECONDS * RATE].copy()
        # The app normally fades a released key. Leave a short fade at the
        # file's end as well for a key held through the entire recording.
        fade_frames = min(RATE // 20, len(clip))
        clip[-fade_frames:] *= np.linspace(1, 0, fade_frames, dtype=clip.dtype)
        clips[note] = clip
    return clips


def write_notes(output, clips):
    import numpy as np

    # Set one gain for the bank so the instrument's own note dynamics carry over.
    gain = 0.86 / max(float(np.max(np.abs(clip))) for clip in clips.values())
    output.mkdir(parents=True, exist_ok=True)
    for note, clip in clips.items():
        pcm = np.rint(clip * (32767 * gain)).astype('<i2')
        with (output / f'{note}.wav').open('xb') as target, wave.open(target, 'wb') as wav:
            wav.setparams((1, 2, RATE, 0, 'NONE', 'not compressed'))
            wav.writeframes(pcm.tobytes())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('plugin', type=Path, help='path to an installed VST3 instrument')
    parser.add_argument('output', type=Path, help='directory for the resulting WAVs')
    parser.add_argument('--plugin-name', help='instrument name if the binary contains more than one plugin')
    presets = parser.add_mutually_exclusive_group()
    presets.add_argument('--preset', type=Path, help='a .vstpreset file saved by the VST3 host')
    presets.add_argument('--state', type=Path, help='plugin state previously saved from Pedalboard')
    args = parser.parse_args()

    if any((args.output / f'{note}.wav').exists() for note in NOTES):
        parser.error('The output already contains ocarina notes. Choose a new directory.')

    try:
        from pedalboard import load_plugin

        instrument = load_plugin(
            str(args.plugin.resolve()), plugin_name=args.plugin_name, initialization_timeout=30,
        )
        if not instrument.is_instrument:
            raise ValueError(f'{instrument.name} is an audio effect. Choose a MIDI instrument.')
        if args.preset:
            instrument.load_preset(str(args.preset.resolve()))
        if args.state:
            instrument.raw_state = args.state.read_bytes()
        clips = render_notes(instrument)
        write_notes(args.output, clips)
    except (ImportError, RuntimeError, ValueError, OSError) as error:
        parser.exit(1, f'Ocarina render failed: {error}\n')
    print(f'{instrument.name}: rendered {len(clips)} notes (A4 through F6) to {args.output.resolve()}')


if __name__ == '__main__':
    main()

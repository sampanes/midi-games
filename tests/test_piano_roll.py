"""A piano-roll export retains simultaneous notes and original rests."""
import importlib.util
from pathlib import Path
import tempfile
import unittest

from test_sample_songs import write_midi

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('build_song_roll', ROOT / 'scripts' / 'build-song-roll.py')
roll = importlib.util.module_from_spec(spec)
spec.loader.exec_module(roll)
practice_spec = importlib.util.spec_from_file_location(
    'build_practice_guides', ROOT / 'scripts' / 'build-practice-guides.py')
practice = importlib.util.module_from_spec(practice_spec)
practice_spec.loader.exec_module(practice)


class PianoRollExportTest(unittest.TestCase):
    def test_polyphony_timing_and_track_selection(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'example.mid'
            write_midi(path, [
                ('Piano', 0, [(0, 2, 60), (0, 1, 64), (10, 1, 67)]),
                ('Other', 1, [(0, 1, 48)]),
            ])
            result = roll.build_roll(path, 0, 1, 'Piano')
            self.assertEqual(result['notes'], [[64, 0, 500], [60, 0, 1000], [67, 5000, 500]])
            self.assertEqual(result['description'], 'Piano')
            with self.assertRaises(ValueError):
                roll.build_roll(path, 0, 2, 'Missing')

    def test_opt_in_duration_bounds_remove_blips_and_stuck_notes(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'noisy.mid'
            write_midi(path, [
                ('Piano', 0, [
                    (0, .02, 60),   # 10 ms overlap artifact.
                    (1, 1, 62),     # Real written note.
                    (2, 30, 64),    # 15 s stuck-note artifact.
                ]),
            ])
            raw = roll.build_roll(path, 0, 1, 'Piano')
            cleaned = roll.build_roll(
                path,
                0,
                1,
                'Piano',
                min_duration_ms=60,
                max_duration_ms=10000,
            )
            self.assertEqual(len(raw['notes']), 3)
            self.assertEqual(cleaned['notes'], [[62, 500, 500]])

    def test_duration_bounds_must_be_ordered(self):
        with self.assertRaisesRegex(ValueError, 'max_duration_ms'):
            roll.build_roll(
                Path('unused.mid'),
                0,
                1,
                'Piano',
                min_duration_ms=60,
                max_duration_ms=59,
            )

    def test_overlapping_equal_pitches_keep_the_correct_release(self):
        events = [
            (0, 'channel', (0x90, 0, 60, 90)),
            (96, 'channel', (0x90, 0, 60, 92)),
            (99, 'channel', (0x80, 0, 60, 0)),
            (192, 'channel', (0x90, 0, 60, 0)),
        ]
        self.assertEqual(practice.read_part(events, 1), [
            practice.Note(0, 96, 60, 90), practice.Note(96, 192, 60, 92),
        ])

    def test_practice_excerpt_keeps_both_hands_on_one_source_clock(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'practice.mid'
            write_midi(path, [
                ('Melody', 0, [(2, 0.5, 67), (3, 0.5, 69), (4, 1, 72)]),
                ('Bass', 1, [(2.01, 2, 43), (3, 1, 55)]),
            ])
            guide = practice.build(path, {
                'from_beat': 2, 'to_beat': 4, 'snap_beats': 0.25,
                'right': {'track': 0, 'channel': 1},
                'left': {'track': 1, 'channel': 2, 'max_pitch': 47,
                         'octaves': 1, 'on_beats': [2]},
                'description': 'Excerpt',
            })
            self.assertEqual(guide['notes'], [[67, 0, 250], [69, 500, 250]])
            self.assertEqual(guide['left'], [[55, 0, 1000]])

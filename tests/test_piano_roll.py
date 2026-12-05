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

    def test_reviewed_piano_arpeggio_uses_the_source_voicing_on_a_steady_beat(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'piano.mid'
            write_midi(path, [('Piano', 0, [
                (0.24, 0.5, 60), (0.5, 0.9, 64), (1, 0.4, 67),
                (2, 0.5, 69), (2.26, 0.5, 62), (2.51, 0.75, 65),
            ])])
            right = {'track': 0, 'channel': 1, 'broken_chords': [[60, 64, 67], [62, 65, 69]]}
            recipe = {'from_beat': 0, 'to_beat': 4, 'right': right, 'description': 'Piano part'}
            guide = practice.build(path, recipe)
            self.assertEqual([pitch for pitch, _, _ in guide['notes']],
                             [67, 60, 64, 60] * 2 + [69, 62, 65, 62] * 2)
            self.assertEqual([t for _, t, _ in guide['notes']], list(range(0, 2000, 125)))
            right['beat_overrides'] = {'3': [[69, .25], [65, .125], [69, .125], [62, .25], [65, .25]]}
            guide = practice.build(path, {**recipe, 'tempo_bpm': 75})
            self.assertEqual(guide['notes'][-5:], [
                [69, 2400, 200], [65, 2600, 100], [69, 2700, 100],
                [62, 2800, 200], [65, 3000, 200],
            ])
            right['broken_chords'][1][2] = 70
            with self.assertRaisesRegex(ValueError, 'pitches missing'):
                practice.build(path, recipe)

    def test_written_hands_keep_chords_octave_marks_and_a_separate_beginner_line(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'written.mid'
            write_midi(path, [
                ('Right', 0, [(0, 2, 74), (0, 1, 77), (1, 1, 78)]),
                ('Left', 1, [(0, 1, 38), (1, 1, 40)]),
            ])
            guide = practice.build(path, {
                'from_beat': 0, 'to_beat': 2, 'description': 'Written piano', 'beginner_octaves': -1,
                'right': {'track': 0, 'channel': 1, 'as_written': True},
                'left': {'track': 1, 'channel': 2, 'as_written': True,
                         'octave_marks': [{'from_beat': 0, 'to_beat': 1, 'octaves': 1}]},
            })
            self.assertCountEqual(guide['notes'], [[74, 0, 1000], [77, 0, 500], [78, 500, 500]])
            self.assertEqual(guide['left'], [[50, 0, 500], [40, 500, 500]])
            self.assertEqual(guide['beginner'], [[65, 0, 500], [66, 500, 500]])

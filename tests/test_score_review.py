import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

from test_sample_songs import write_midi


spec = importlib.util.spec_from_file_location(
    'review_song', Path(__file__).resolve().parents[1] / 'scripts' / 'review-song.py')
review = importlib.util.module_from_spec(spec)
spec.loader.exec_module(review)


class ScoreReviewTest(unittest.TestCase):
    def test_midi_report_shows_held_notes_and_only_the_selected_attacks(self):
        with tempfile.TemporaryDirectory() as temp:
            source = Path(temp) / 'example.mid'
            write_midi(source, [
                ('Piano', 0, [(0, 2, 60), (1.5, .5, 64), (1.5, .25, 67), (3, 1, 71)]),
            ])
            report = review.midi_report(source, (0, 1), 1, 2)
        self.assertIn('Held at selection start: C4 until beat 2.000', report)
        self.assertIn('1 | +0.500 G4(0.250) E4(0.500)', report)
        self.assertNotIn('B4(1.000)', report)

    def test_written_score_stages_identical_packs_and_rejects_a_changed_checkpoint(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            recipes = folder / 'practice-picks.json'
            recipe = {'source': None, 'title': 'A practice phrase', 'group': 'Anime',
                      'from_beat': 0, 'to_beat': 2, 'tempo_bpm': 120, 'description': 'Checked from the score.',
                      'beginner_octaves': -1, 'game_right_only': True,
                      'right': {'written_notes': [[76, 0, 1], [81, 0, 2], [79, 1, 1]]},
                      'left': {'written_notes': [[43, 0, 2]]},
                      'checks': {'right': {'count': 3, 'at_ms': {'0': [[76, 500], [81, 1000]]}},
                                 'beginner': {'count': 2}, 'left': {'end_ms': 1000}}}
            recipes.write_text(json.dumps({'example': recipe}), encoding='utf-8')
            first, receipt = review.make_stage('example', folder, recipes, folder / 'assets', folder / 'first')
            second, repeat = review.make_stage('example', folder, recipes, folder / 'assets', folder / 'second')
            self.assertEqual(first.read_bytes(), second.read_bytes())
            self.assertEqual(receipt, repeat)
            self.assertIsNone(receipt['source'])
            entry = json.loads(first.read_text(encoding='utf-8'))['songs'][0]
            self.assertEqual(entry['song']['notes'], [[69, 0, 500], [67, 500, 500]])
            self.assertEqual(entry['song']['backing'], [])
            self.assertEqual(entry['guide']['left'], [[43, 0, 1000]])
            self.assertEqual(len(entry['guide']['notes']), 3)

            recipe['right']['written_notes'][0][0] = 75
            recipes.write_text(json.dumps({'example': recipe}), encoding='utf-8')
            with self.assertRaisesRegex(ValueError, 'right at 0 ms'):
                review.make_stage('example', folder, recipes, folder / 'assets', folder / 'bad')
            self.assertFalse((folder / 'bad').exists())

    def test_stage_reuses_a_games_melody_when_only_the_guide_changes(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            assets = folder / 'assets'
            assets.mkdir()
            original = {'title': 'Existing song', 'group': 'Kids', 'notes': [[60, 0, 500]], 'backing': []}
            asset = assets / 'existing.json'
            asset.write_text(json.dumps(original), encoding='utf-8')
            recipe = {'source': None, 'from_beat': 0, 'to_beat': 1, 'tempo_bpm': 120,
                      'right': {'written_notes': [[63, 0, 1]]}, 'description': 'Different arrangement'}
            recipes = folder / 'practice-picks.json'
            recipes.write_text(json.dumps({'existing': recipe}), encoding='utf-8')
            path, _ = review.make_stage('existing', folder, recipes, assets, folder / 'stage')
            entry = json.loads(path.read_text(encoding='utf-8'))['songs'][0]
            self.assertEqual(entry['song'], original)
            self.assertEqual(entry['guide']['notes'], [[63, 0, 500]])

    def test_batch_keeps_order_and_requires_every_song_to_pass(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            recipes = folder / 'practice-picks.json'
            recipe = {'source': None, 'from_beat': 0, 'to_beat': 1, 'tempo_bpm': 120,
                      'description': 'Checked from the score.',
                      'right': {'written_notes': [[60, 0, 1]]},
                      'checks': {'right': {'count': 1}}}
            songs = {'piece.one.mid': {**recipe, 'title': 'First movement'},
                     'piece.two.mid': {**recipe, 'title': 'Second movement'}}
            recipes.write_text(json.dumps(songs), encoding='utf-8')
            args = (folder, recipes, folder / 'assets')
            path = review.make_batch(['piece.two', 'piece.one'], *args, folder / 'pass')
            entries = json.loads(path.read_text(encoding='utf-8'))['songs']
            self.assertEqual([entry['id'] for entry in entries], ['piece-two', 'piece-one'])
            for name in ('piece-two', 'piece-one'):
                self.assertTrue((folder / 'pass' / name / 'review.json').is_file())
            with self.assertRaisesRegex(ValueError, 'Choose each song once'):
                review.make_batch(['piece.one.mid', 'piece.one'], *args, folder / 'duplicate')

            songs['piece.two.mid']['checks'] = {'right': {'count': 2}}
            recipes.write_text(json.dumps(songs), encoding='utf-8')
            with self.assertRaisesRegex(ValueError, r'piece\.two\.mid:.*count'):
                review.make_batch(['piece.one', 'piece.two'], *args, folder / 'fail')
            self.assertFalse((folder / 'fail' / 'batch.keygames.json').exists())

    def test_written_beginner_can_simplify_and_shift_a_phrase(self):
        recipe = {'source': None, 'from_beat': 0, 'to_beat': 2, 'tempo_bpm': 120,
                  'description': 'Melody across two registers.',
                  'right': {'written_notes': [[60, 0, 1], [86, 1, .5], [88, 1.5, .5]]},
                  'beginner_notes': [[60, 0, 1], [74, 1, 1]],
                  'left': {'written_notes': [[43, 0, 2]]}, 'game_right_only': True}
        guide = review.practice.build(None, recipe)
        self.assertEqual(guide['beginner'], [[60, 0, 500], [74, 500, 500]])
        self.assertEqual(guide['notes'], [[60, 0, 500], [86, 500, 250], [88, 750, 250]])
        self.assertEqual(guide['left'], [[43, 0, 1000]])
        arrangement = review.practice.game_arrangement({}, guide, recipe, None)
        self.assertEqual(arrangement['notes'], guide['beginner'])
        self.assertEqual(arrangement['backing'], [])

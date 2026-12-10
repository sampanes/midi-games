"""Edit existing practice assets without altering unrelated arrangements."""
import json
import io
import tempfile
import threading
import unittest
from email.message import Message
from pathlib import Path
from unittest.mock import Mock

from test_song_editor import editor


class PracticeSongEditorTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        base = Path(self.temp.name)
        self.songs = base / 'songs'
        self.output = base / 'assets'
        self.songs.mkdir()
        self.output.mkdir()
        self.old = editor.SONG_DIR, editor.OUT_DIR, editor.SAMPLE_DIR, editor.DOWNLOADS
        editor.SONG_DIR, editor.OUT_DIR = str(self.songs), str(self.output)
        editor.SAMPLE_DIR, editor.DOWNLOADS = str(base / 'samples'), str(base / 'downloads')
        self.path = self.output / 'my-practice.json'
        self.guide = self.path.with_suffix('.roll')
        self.song = {'title': 'My practice', 'group': 'Featured',
                     'notes': [[58, 1000, 250], [65, 1500, 300]],
                     'backing': [[40, 700, 400]], 'practiceNotice': 'Timing is approximate.'}
        self.roll = {'practice': True, 'notes': self.song['notes'], 'left': [],
                     'description': 'Try this melody.'}
        self.path.write_text(json.dumps(self.song), encoding='utf-8')
        self.guide.write_text(json.dumps(self.roll), encoding='utf-8')
        self.other = self.output / 'other-arrangement.json'
        self.other.write_text('{"untouched":true}', encoding='utf-8')

    def tearDown(self):
        editor.SONG_DIR, editor.OUT_DIR, editor.SAMPLE_DIR, editor.DOWNLOADS = self.old
        self.temp.cleanup()

    def test_list_open_edit_export_and_reopen_preserves_id_and_history(self):
        (self.songs / 'editor-tempos.json').write_text(
            json.dumps({'practice/my-practice': 116}), encoding='utf-8')
        self.assertEqual([s['id'] for s in editor.list_songs()['songs']], ['practice/my-practice'])
        song = editor.load_song('practice/my-practice')
        self.assertEqual(song['tempos'], [[0, round(60_000_000 / 116)]])
        self.assertEqual(song['saved']['kept'], [0, 1])
        result = editor.save_song(song['id'], {
            'revision': song['revision'], 'kept': [1], 'added': [[1100, 1450, 60]],
            'title': song['title'], 'group': song['group'],
        })
        self.assertEqual(result['id'], 'practice/my-practice')
        revised = json.loads(self.path.read_text(encoding='utf-8'))
        self.assertEqual(revised['notes'], [[60, 1100, 350], [65, 1500, 300]])
        self.assertEqual(revised['backing'], self.song['backing'])
        self.assertEqual(revised['practiceNotice'], self.song['practiceNotice'])
        self.assertEqual(json.loads(self.guide.read_text(encoding='utf-8'))['notes'], revised['notes'])
        reopened = editor.load_song(result['id'])
        self.assertEqual(reopened['notes'][0], [1100, 1450, 60, 0])
        exported = editor.packs.make_pack([editor.generated_song(result['id'])])['songs'][0]
        self.assertEqual(exported['id'], 'my-practice')
        self.assertEqual(exported['song']['practiceNotice'], self.song['practiceNotice'])
        backup = next((self.songs / 'editor-history' / 'my-practice').iterdir())
        self.assertEqual(json.loads((backup / self.path.name).read_text(encoding='utf-8')), self.song)
        self.assertEqual(self.other.read_text(encoding='utf-8'), '{"untouched":true}')

    def test_stale_edits_cannot_overwrite_a_newer_song(self):
        song = editor.load_song('practice/my-practice')
        self.song['title'] = 'Changed elsewhere'
        self.path.write_text(json.dumps(self.song), encoding='utf-8')
        with self.assertRaisesRegex(ValueError, 'changed since'):
            editor.save_song(song['id'], {'revision': song['revision'], 'kept': [0]})
        self.assertEqual(json.loads(self.path.read_text(encoding='utf-8')), self.song)

    def test_added_notes_survive_save_reopen_and_export_without_removing_existing_notes(self):
        song = editor.load_song('practice/my-practice')
        result = editor.save_song(song['id'], {
            'revision': song['revision'],
            'kept': song['saved']['kept'],
            'added': [[1129, 1388, 62], [1500, 1650, 67]],
        })
        reopened = editor.load_song(result['id'])
        self.assertEqual(reopened['notes'], [
            [1000, 1250, 58, 0], [1129, 1388, 62, 0],
            [1500, 1800, 65, 0], [1500, 1650, 67, 0],
        ])
        # A second edit uses the newly saved indices and keeps both old and
        # added notes, including two distinct pitches at the same time.
        result = editor.save_song(result['id'], {
            'revision': reopened['revision'],
            'kept': reopened['saved']['kept'],
            'added': [[1900, 2030, 62]],
        })
        pack = editor.packs.make_pack([editor.generated_song(result['id'])])
        exported = pack['songs'][0]
        self.assertEqual(exported['id'], 'my-practice')
        self.assertEqual(exported['song']['notes'], [
            [58, 1000, 250], [62, 1129, 259], [65, 1500, 300],
            [67, 1500, 150], [62, 1900, 130],
        ])
        self.assertEqual(exported['guide']['notes'], exported['song']['notes'])
        self.assertEqual(exported['song']['backing'], self.song['backing'])

    def test_different_guide_is_not_silently_overwritten(self):
        self.roll['notes'] = [[60, 0, 100]]
        self.guide.write_text(json.dumps(self.roll), encoding='utf-8')
        self.assertNotIn('practice/my-practice', editor.practice_files())
        with self.assertRaises(KeyError):
            editor.load_song('practice/my-practice')

    def test_export_failure_reports_successful_save_separately(self):
        # A valid edit can be saved even if a pre-existing guide field prevents
        # packing. The client must reload the changed source and report that the
        # export failed, not claim the song was not saved.
        self.roll['left'] = [[0, 0, 10]]  # outside the pack's supported range
        self.guide.write_text(json.dumps(self.roll), encoding='utf-8')
        song = editor.load_song('practice/my-practice')
        body = json.dumps({
            'revision': song['revision'], 'kept': [1],
            'added': [[1100, 1450, 60]], 'export': True,
        }).encode('utf-8')
        handler = object.__new__(editor.Handler)
        handler.path = '/api/save?id=practice/my-practice'
        handler.headers = Message()
        handler.headers['Host'] = 'localhost:8766'
        handler.headers['Content-Type'] = 'application/json'
        handler.headers['Content-Length'] = str(len(body))
        handler.rfile = io.BytesIO(body)
        handler.send_json = Mock()
        handler.do_POST()
        status, result = handler.send_json.call_args.args
        self.assertEqual(status, 200)
        self.assertIn('exportError', result)
        self.assertNotIn('pack', result)
        self.assertEqual(result['id'], 'practice/my-practice')
        self.assertEqual(json.loads(self.path.read_text(encoding='utf-8'))['notes'],
                         [[60, 1100, 350], [65, 1500, 300]])

    def test_practice_reads_wait_for_an_in_progress_save(self):
        for path in ('/api/songs', '/api/song?id=practice/my-practice'):
            with self.subTest(path=path):
                handler = object.__new__(editor.Handler)
                handler.path = path
                handler.headers = Message()
                handler.headers['Host'] = 'localhost:8766'
                handler.send_json = Mock()
                started = threading.Event()
                finished = threading.Event()

                def read():
                    started.set()
                    handler.do_GET()
                    finished.set()

                with editor.WRITE_LOCK:
                    worker = threading.Thread(target=read)
                    worker.start()
                    self.assertTrue(started.wait(2))
                    self.assertFalse(finished.wait(.1))
                worker.join(2)
                self.assertFalse(worker.is_alive())
                self.assertTrue(finished.is_set())
                self.assertEqual(handler.send_json.call_args.args[0], 200)


if __name__ == '__main__':
    unittest.main()

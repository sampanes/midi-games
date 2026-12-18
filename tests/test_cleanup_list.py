import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'scripts' / 'read-cleanup-list.py'


class CleanupListCliTest(unittest.TestCase):
    def test_reads_titles_and_reports_invalid_file(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'cleanup.json'
            path.write_text(json.dumps({'version': 1, 'updatedUtc': '2026-01-01Z', 'songs': [
                {'id': 'sample', 'title': 'A tune', 'group': 'Ballet'},
            ]}), encoding='utf-8')
            good = subprocess.run([sys.executable, str(SCRIPT), '--file', str(path)],
                                  capture_output=True, text=True, encoding='utf-8')
            self.assertEqual(good.returncode, 0)
            self.assertIn('A tune (Ballet) [sample]', good.stdout)
            path.write_text('{', encoding='utf-8')
            bad = subprocess.run([sys.executable, str(SCRIPT), '--file', str(path)],
                                 capture_output=True, text=True, encoding='utf-8')
            self.assertNotEqual(bad.returncode, 0)
            self.assertIn('Could not read cleanup list', bad.stderr)


if __name__ == '__main__':
    unittest.main()

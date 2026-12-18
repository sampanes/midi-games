"""Every tracked Python and JavaScript file parses.

A cheap stand-in for a linter: the Python files are compiled in memory (no
.pyc is written) and the JavaScript files go through `node --check`, so a
syntax error in a script no test imports still fails CI.
"""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]


def tracked(*patterns):
    listed = subprocess.run(['git', 'ls-files', '-z', '--', *patterns], cwd=ROOT,
                            capture_output=True, check=True)
    names = [name for name in listed.stdout.decode('utf-8').split('\0') if name]
    # Skip files deleted in the working tree but still in the index.
    return [ROOT / name for name in names if (ROOT / name).is_file()]


class PythonSyntaxTest(unittest.TestCase):
    def test_tracked_python_files_compile(self):
        files = tracked('*.py')
        self.assertTrue(files, 'no tracked Python files found')
        failures = []
        for path in files:
            try:
                compile(path.read_bytes(), str(path), 'exec', dont_inherit=True)
            except (SyntaxError, ValueError) as error:
                failures.append(f'{path.relative_to(ROOT).as_posix()}: {error}')
        self.assertEqual(failures, [], 'Python syntax errors:\n' + '\n'.join(failures))


class JavaScriptSyntaxTest(unittest.TestCase):
    def test_tracked_javascript_files_parse(self):
        node = shutil.which('node')
        if node is None:
            self.skipTest('node is not on PATH, so JavaScript syntax was not checked')
        files = tracked('*.js', '*.mjs', '*.cjs')
        self.assertTrue(files, 'no tracked JavaScript files found')
        failures = []
        for path in files:
            result = subprocess.run([node, '--check', path.relative_to(ROOT).as_posix()], cwd=ROOT,
                                    capture_output=True, text=True, encoding='utf-8',
                                    errors='replace')
            if result.returncode != 0:
                failures.append(f'{path.relative_to(ROOT).as_posix()}:\n{result.stderr.strip()}')
        self.assertEqual(failures, [], 'JavaScript syntax errors:\n' + '\n\n'.join(failures))


if __name__ == '__main__':
    unittest.main()

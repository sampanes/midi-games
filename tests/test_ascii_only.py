"""Every tracked text file is plain ASCII.

Non-ASCII in source, logs and docs has broken Windows consoles and tools
here before. Text the app shows can still use any character through an
escape (for example '\\u266f' for a sharp sign in Dart).
"""
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]


def tracked_files():
    listed = subprocess.run(['git', 'ls-files', '-z'], cwd=ROOT, capture_output=True, check=True)
    return [ROOT / name for name in listed.stdout.decode('utf-8').split('\0') if name]


class AsciiOnlyTest(unittest.TestCase):
    def test_tracked_text_files_are_ascii(self):
        offenders = []
        for path in tracked_files():
            if not path.is_file():
                continue  # Deleted in the working tree but still in the index.
            data = path.read_bytes()
            if b'\0' in data:
                continue  # Binary: images, fonts, audio, MIDI.
            for number, line in enumerate(data.split(b'\n'), 1):
                if any(byte > 127 for byte in line):
                    offenders.append(f'{path.relative_to(ROOT).as_posix()}:{number}')
                    break
        self.assertEqual(offenders, [], 'Non-ASCII text (use an escape instead): ' + ', '.join(offenders))


if __name__ == '__main__':
    unittest.main()

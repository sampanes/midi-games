"""Read Key Games cleanup marks from this PC or a specific ADB device."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

PHONE_PATH = '/sdcard/Android/data/dev.midigames.key_games/files/cleanup-list.json'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', help='ADB serial or wireless endpoint of the phone')
    parser.add_argument('--file', type=Path, help='Read an exported JSON file instead')
    args = parser.parse_args()
    if args.device and args.file:
        parser.error('Choose --device or --file, not both.')
    try:
        if args.device:
            result = subprocess.run(['adb', '-s', args.device, 'shell', 'cat', PHONE_PATH],
                                    capture_output=True, text=True, encoding='utf-8', timeout=20)
            if result.returncode:
                raise OSError('Could not read the phone file. Open Key Games once and check ADB access.')
            text = result.stdout
        else:
            base = os.environ.get('LOCALAPPDATA')
            if args.file:
                path = args.file
            elif base:
                path = Path(base) / 'Key Games' / 'songs' / 'cleanup-list.json'
            else:
                raise OSError('Pass --file or --device to select a cleanup list.')
            text = path.read_text(encoding='utf-8')
        value = json.loads(text)
        if not isinstance(value, dict) or value.get('version') != 1 or not isinstance(value.get('songs'), list):
            raise ValueError('Unrecognized cleanup list format.')
        marks = value['songs']
        if not all(isinstance(mark, dict) and isinstance(mark.get('title'), str)
                   and isinstance(mark.get('group'), str) for mark in marks):
            raise ValueError('Invalid cleanup list entry.')
        print(f"Last updated: {value.get('updatedUtc', 'unknown')}")
        if not marks:
            print('No songs marked for cleanup.')
        for mark in marks:
            print(f"- {mark['title']} ({mark['group']})" +
                  (f" [{mark['id']}]" if isinstance(mark.get('id'), str) else ''))
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f'Could not read cleanup list: {error}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())

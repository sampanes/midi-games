"""Run a Flutter command in apps/key_games with the pinned Flutter.

    python scripts/flutter.py test
    python scripts/flutter.py analyze
    python scripts/flutter.py build apk --release

Uses `fvm flutter` when FVM is on PATH, otherwise the `flutter` on PATH.
The pin lives in apps/key_games/.fvmrc (CI reads the same file). When the
Flutter that runs is not the pinned one, a one-line warning is printed and
the command still runs, so local work is not blocked; results can differ
from CI until the pinned version is installed. The exit code is the Flutter
command's own.
"""
import json
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / 'apps' / 'key_games'
PIN_FILE = APP / '.fvmrc'


def read_pin(text):
    """The Flutter version pinned in the text of a .fvmrc file."""
    version = json.loads(text).get('flutter')
    if not isinstance(version, str) or not version.strip():
        raise ValueError('.fvmrc has no "flutter" version')
    return version.strip()


def parse_machine_version(output):
    """The framework version from `flutter --version --machine` output.

    Flutter can print banners (an upgrade notice, a lock wait) around the
    JSON, so only the outermost {...} is parsed.
    """
    start = output.find('{')
    end = output.rfind('}')
    if start < 0 or end < start:
        raise ValueError('no JSON in flutter --version --machine output')
    data = json.loads(output[start:end + 1])
    version = data.get('frameworkVersion') or data.get('flutterVersion')
    if not isinstance(version, str) or not version:
        raise ValueError('flutter --version --machine gave no frameworkVersion')
    return version


def mismatch_warning(running, pinned):
    """The warning line when the running Flutter is not the pin, else None."""
    if running == pinned:
        return None
    return (f'[!] Flutter {running} does not match the pinned {pinned} in '
            'apps/key_games/.fvmrc')


def flutter_command():
    """The argv prefix that runs Flutter: fvm when present, else flutter.

    shutil.which resolves flutter.bat / fvm.bat on Windows, which a bare
    name passed to subprocess does not.
    """
    fvm = shutil.which('fvm')
    if fvm:
        return [fvm, 'flutter']
    flutter = shutil.which('flutter')
    if flutter:
        return [flutter]
    return None


def running_version(command):
    result = subprocess.run(command + ['--version', '--machine'], cwd=APP,
                            capture_output=True, text=True, encoding='utf-8',
                            errors='replace')
    if result.returncode != 0:
        raise ValueError(f'flutter --version --machine exited {result.returncode}')
    return parse_machine_version(result.stdout)


def main(argv):
    command = flutter_command()
    if command is None:
        print('[X] Neither fvm nor flutter is on PATH. Install the Flutter '
              'version pinned in apps/key_games/.fvmrc.', file=sys.stderr)
        return 127
    try:
        pinned = read_pin(PIN_FILE.read_text(encoding='utf-8'))
        warning = mismatch_warning(running_version(command), pinned)
    except (OSError, ValueError) as error:
        warning = f'[!] Could not check the Flutter version against the pin: {error}'
    if warning:
        print(warning, file=sys.stderr, flush=True)
    return subprocess.run(command + argv, cwd=APP).returncode


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))

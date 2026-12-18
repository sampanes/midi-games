"""The Flutter wrapper's pin and version logic, without Flutter installed."""
import importlib.util
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'scripts' / 'flutter.py'

spec = importlib.util.spec_from_file_location('flutter_wrapper', SCRIPT)
wrapper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wrapper)


class ReadPinTest(unittest.TestCase):
    def test_reads_the_flutter_version(self):
        self.assertEqual(wrapper.read_pin('{"flutter": "3.1.4"}'), '3.1.4')

    def test_rejects_a_missing_or_empty_version(self):
        for text in ('{}', '{"flutter": ""}', '{"flutter": 3}'):
            with self.subTest(text=text), self.assertRaises(ValueError):
                wrapper.read_pin(text)

    def test_repository_pin_is_readable(self):
        pinned = wrapper.read_pin(wrapper.PIN_FILE.read_text(encoding='utf-8'))
        self.assertRegex(pinned, r'^\d+\.\d+\.\d+')


class MachineVersionTest(unittest.TestCase):
    def test_reads_framework_version(self):
        output = json.dumps({'frameworkVersion': '3.1.4', 'channel': 'stable'})
        self.assertEqual(wrapper.parse_machine_version(output), '3.1.4')

    def test_ignores_banners_around_the_json(self):
        output = ('Waiting for another flutter command to release the startup lock...\n'
                  '{\n  "frameworkVersion": "3.1.5"\n}\nA new version is available.\n')
        self.assertEqual(wrapper.parse_machine_version(output), '3.1.5')

    def test_rejects_output_without_a_version(self):
        for output in ('', 'not json', '{"channel": "stable"}'):
            with self.subTest(output=output), self.assertRaises(ValueError):
                wrapper.parse_machine_version(output)


class MismatchWarningTest(unittest.TestCase):
    def test_no_warning_when_versions_match(self):
        self.assertIsNone(wrapper.mismatch_warning('3.1.4', '3.1.4'))

    def test_warning_names_both_versions_and_the_pin_file(self):
        self.assertEqual(
            wrapper.mismatch_warning('3.1.3', '3.1.4'),
            '[!] Flutter 3.1.3 does not match the pinned 3.1.4 in apps/key_games/.fvmrc')


if __name__ == '__main__':
    unittest.main()

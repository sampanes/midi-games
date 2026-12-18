"""Export generated Key Games song assets as one portable .keygames.json file."""

import argparse
import json
from pathlib import Path
import re


ASSETS = Path(__file__).resolve().parents[1] / 'apps' / 'key_games' / 'assets' / 'songs'
MAX_PACK_BYTES = 16 * 1024 * 1024


def song_id(name):
    return (re.sub(r'[^a-z0-9]+', '-', name.lower()).strip('-') or 'song')[:128]


def pack_song(path):
    song = json.loads(path.read_text(encoding='utf-8'))
    sidecar = path.with_suffix('.roll')
    guide = json.loads(sidecar.read_text(encoding='utf-8')) if sidecar.is_file() else None
    return pack_entry(path.stem, song, guide)


def pack_entry(name, song, guide):
    entry = {
        'id': song_id(name),
        'song': {
            'title': song['title'],
            'group': song.get('group', 'Songs'),
            'notes': song['notes'],
            'backing': song.get('backing', []),
        },
    }
    if 'practiceNotice' in song:
        entry['song']['practiceNotice'] = song['practiceNotice']
    if 'searchTerms' in song:
        entry['song']['searchTerms'] = song['searchTerms']
    if guide is not None:
        entry['guide'] = {key: guide[key] for key in ('description', 'notes', 'left', 'beginner', 'practice')
                          if key in guide}
    return entry


def make_pack(paths):
    return build_pack([pack_song(path) for path in paths])


def check_label(value, field, limit):
    if not isinstance(value, str) or not value.strip() or len(value.encode('utf-16-le')) // 2 > limit:
        raise ValueError(f'Invalid {field}.')


def check_notes(rows, field, *, required=False):
    if rows is None and not required:
        return
    if not isinstance(rows, list) or (required and not rows):
        raise ValueError(f'Invalid {field}.')
    previous = -1
    for row in rows:
        if not isinstance(row, list) or len(row) != 3 or any(type(value) is not int for value in row):
            raise ValueError(f'Invalid note in {field}.')
        pitch, start, length = row
        if not 12 <= pitch <= 103 or start < 0 or start < previous or not 0 < length <= 86400000 - start:
            raise ValueError(f'Invalid pitch or timing in {field}.')
        previous = start


def build_pack(songs):
    if not songs:
        raise ValueError('Save a song in the editor before exporting.')
    for entry in songs:
        song = entry['song']
        check_label(song['title'], 'song title', 180)
        check_label(song['group'], 'song group', 80)
        terms = song.get('searchTerms', [])
        if not isinstance(terms, list) or len(terms) > 50:
            raise ValueError('Invalid search terms.')
        for term in terms:
            check_label(term, 'search term', 180)
        check_notes(song['notes'], 'the song tune', required=True)
        check_notes(song['backing'], 'the song backing')
        if (guide := entry.get('guide')) is not None:
            check_notes(guide['notes'], 'the right-hand guide', required=True)
            check_notes(guide.get('left'), 'the left-hand guide')
            if guide.get('beginner') is not None:
                check_notes(guide['beginner'], 'the beginner guide', required=True)
            if guide.get('description') is not None:
                check_label(guide['description'], 'guide description', 800)
    if len({entry['id'] for entry in songs}) != len(songs):
        raise ValueError('Two songs have the same file ID. Export them separately.')
    if len({entry['song']['title'].strip().casefold() for entry in songs}) != len(songs):
        raise ValueError('Two songs have the same title. Export them separately.')
    pack = {'format': 'key-games-songs', 'version': 1, 'songs': songs}
    if len(json.dumps(pack, separators=(',', ':')).encode('utf-8')) > MAX_PACK_BYTES:
        raise ValueError('This library is too large for one pack. Export fewer songs.')
    return pack


def library_paths(folder):
    # When someone saves a replacement MIDI with the same title, use the
    # most recently saved version for a library export.
    by_title = {}
    for path in sorted(folder.glob('*.json'), key=lambda p: (p.stat().st_mtime_ns, p.name)):
        song = json.loads(path.read_text(encoding='utf-8'))
        by_title[song['title'].strip().casefold()] = path
    return [by_title[title] for title in sorted(by_title)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path)
    parser.add_argument('--assets', type=Path, default=ASSETS)
    parser.add_argument('--song', action='append', help='Saved song filename stem; repeat for multiple songs')
    args = parser.parse_args()
    if any(Path(name).name != name or name in ('.', '..') for name in args.song or []):
        parser.error('Use a saved song filename without directory or extension.')
    paths = ([args.assets / f'{name}.json' for name in args.song]
             if args.song else library_paths(args.assets))
    pack = make_pack(paths)
    with args.output.open('x', encoding='utf-8') as handle:
        json.dump(pack, handle, separators=(',', ':'))
    print(f'Exported {len(pack["songs"])} songs to {args.output}')


if __name__ == '__main__':
    main()

"""Song editor server: pick by hand which notes of a MIDI file are the tune.

Usage:
  python scripts/song-editor.py [--port 8766]

Start and stop it with scripts\\start-song-editor.bat and
scripts\\stop-song-editor.bat. It listens on 127.0.0.1 only; a phone reaches
it over USB or wireless debugging with "adb reverse tcp:8766 tcp:8766" (the
start script does this) and opens http://localhost:8766/.

It lists the MIDI files in private/songs, the sample songs (samples/, made by
make-sample-songs.py) and the Downloads folder, sends the page every note of
a file, and saves the notes chosen there as the file's canon version
(private/songs/canon/<name>.json, see extract-melodies.py). A sample or a
Downloads file is copied into private/songs first. Saving also rebuilds that
song's melody and backing for the app (apps/key_games/assets/songs; a saved
sample replaces the built-in song of the same title).
"""

import hashlib
import importlib.util
import json
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path
from threading import RLock
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
PAGE_DIR = os.path.join(ROOT, "src")
PAGE_FOLDERS = ("song-editor", "games")
SHARED_PAGE_FILES = {"/midi/pitch-classes.js"}
DOWNLOADS = os.path.join(os.path.expanduser("~"), "Downloads")
SAMPLE_DIR = os.path.join(ROOT, "samples")
MIDI_EXTENSIONS = (".mid", ".midi", ".kar")
MAX_BODY = 2_000_000
LEARN_PARTS = {'any': 'Right-hand tune', 'vocal': 'Sung melody', 'piano': 'Piano part'}
WRITE_LOCK = RLock()
CONTENT_TYPES = {".html": "text/html", ".js": "text/javascript", ".css": "text/css"}

spec = importlib.util.spec_from_file_location("extract_melodies", os.path.join(HERE, "extract-melodies.py"))
extractor = importlib.util.module_from_spec(spec)
spec.loader.exec_module(extractor)
inspect_midi = extractor.inspect_midi
SONG_DIR = extractor.SONG_DIR
OUT_DIR = extractor.OUT_DIR
BUILTIN_DIR = os.path.join(ROOT, 'apps', 'key_games', 'assets', 'builtin')


def local_module(name, filename):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, filename))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


packs = local_module('export_song_pack', 'export-song-pack.py')
practice = local_module('build_practice_guides', 'build-practice-guides.py')


def file_hash(path):
    with open(path, "rb") as handle:
        return hashlib.sha256(handle.read()).hexdigest()


def song_files():
    """{id: path} for every MIDI file the editor offers. Samples and Downloads
    files that are byte-for-byte copies of a song already listed are left out."""
    files = {}
    known = set()
    if os.path.isdir(SONG_DIR):
        for name in sorted(os.listdir(SONG_DIR)):
            path = os.path.join(SONG_DIR, name)
            if name.lower().endswith(MIDI_EXTENSIONS) and os.path.isfile(path):
                files["songs/" + name] = path
                known.add(file_hash(path))
    if os.path.isdir(SAMPLE_DIR):
        for name in sorted(os.listdir(SAMPLE_DIR)):
            path = os.path.join(SAMPLE_DIR, name)
            if name.lower().endswith(MIDI_EXTENSIONS) and os.path.isfile(path):
                digest = file_hash(path)
                if digest not in known:
                    files["samples/" + name] = path
                    known.add(digest)
    if os.path.isdir(DOWNLOADS):
        for folder, dirs, names in os.walk(DOWNLOADS):
            depth = os.path.relpath(folder, DOWNLOADS).count(os.sep)
            if depth >= 2:
                dirs[:] = []
            for name in sorted(names):
                path = os.path.join(folder, name)
                if (name.lower().endswith(MIDI_EXTENSIONS) and os.path.isfile(path)
                        and file_hash(path) not in known):
                    files["downloads/" + os.path.relpath(path, DOWNLOADS).replace(os.sep, "/")] = path
    return files


def practice_files():
    """Editable generated songs with a matching, single-melody guide.

    IDs use the same stem Key Games uses for favorites.  Files with a
    different guide are intentionally excluded: editing their melody must
    not silently replace a separately arranged practice part.
    """
    files = {}
    folder = Path(OUT_DIR)
    if not folder.is_dir():
        return files
    for path in sorted(folder.glob('*.json')):
        if packs.song_id(path.stem) != path.stem:
            continue
        try:
            song = json.loads(path.read_text(encoding='utf-8'))
            guide = json.loads(path.with_suffix('.roll').read_text(encoding='utf-8'))
            if not guide.get('practice') or guide.get('notes') != song.get('notes'):
                continue
            packs.check_label(song.get('title'), 'song title', 180)
            packs.check_notes(song.get('notes'), 'song notes', required=True)
        except (OSError, ValueError, TypeError, AttributeError):
            continue
        files['practice/' + path.stem] = path
    return files


def practice_revision(path):
    digest = hashlib.sha256()
    for item in (path, path.with_suffix('.roll')):
        digest.update(item.read_bytes())
    return digest.hexdigest()


def load_practice(song_id):
    path = practice_files().get(song_id)
    if path is None:
        raise KeyError(song_id)
    song = json.loads(path.read_text(encoding='utf-8'))
    notes = [[at, at + length, pitch, 0] for pitch, at, length in song['notes']]
    tempo_path = Path(SONG_DIR) / 'editor-tempos.json'
    try:
        bpm = json.loads(tempo_path.read_text(encoding='utf-8')).get(song_id)
    except (OSError, ValueError, AttributeError):
        bpm = None
    tempos = [[0, round(60_000_000 / bpm)]] if type(bpm) in (int, float) and 20 <= bpm <= 400 else []
    return {
        'id': song_id, 'source': 'practice', 'file': path.name,
        'title': song['title'], 'group': song.get('group', 'Songs'),
        'groups': sorted({'Songs', song.get('group', 'Songs')}),
        'parts': [{'track': 0, 'channel': 1, 'name': 'Practice melody',
                   'instrument': 'piano', 'drums': False, 'count': len(notes)}],
        'notes': notes, 'lyrics': [], 'auto': list(range(len(notes))),
        'saved': {'kept': list(range(len(notes))), 'added': []},
        'drafts': [], 'learn_part': 'piano', 'revision': practice_revision(path),
        'exportable': True, 'division': 480, 'tempos': tempos,
    }


def save_practice(song_id, body):
    path = practice_files().get(song_id)
    if path is None:
        raise KeyError(song_id)
    if body.get('revision') != practice_revision(path):
        raise ValueError('The song changed since you opened it. Reopen it before saving.')
    song = json.loads(path.read_text(encoding='utf-8'))
    guide_path = path.with_suffix('.roll')
    guide = json.loads(guide_path.read_text(encoding='utf-8'))
    original = song['notes']
    notes = []
    for index in body.get('kept', []):
        if type(index) is not int or not 0 <= index < len(original):
            raise ValueError('A selected note is no longer in this song.')
        notes.append(original[index][:])
    for start, end, pitch in body.get('added', []):
        if any(type(value) is not int for value in (start, end, pitch)):
            raise ValueError('An edited note has invalid pitch or timing.')
        notes.append([pitch, start, end - start])
    notes.sort(key=lambda n: (n[1], n[0]))
    packs.check_notes(notes, 'the song tune', required=True)
    for field, limit in (('title', 180), ('group', 80)):
        value = body.get(field, song.get(field, 'Songs'))
        packs.check_label(value, field, limit)
        song[field] = value.strip()
    song['notes'] = notes
    guide['notes'] = notes

    # Keep an untouched, timestamped copy before each save. The MIDI files and
    # other arrangements are never written by this path.
    history = Path(SONG_DIR) / 'editor-history' / path.stem
    history.mkdir(parents=True, exist_ok=True)
    backup = Path(tempfile.mkdtemp(prefix='before-', dir=history))
    shutil.copy2(path, backup / path.name)
    shutil.copy2(guide_path, backup / guide_path.name)
    try:
        write_json(guide_path, guide)
        write_json(path, song)
    except BaseException:
        shutil.copy2(backup / guide_path.name, guide_path)
        shutil.copy2(backup / path.name, path)
        raise
    return {'id': song_id, 'source': 'practice', 'file': path.name,
            'notes': len(notes), 'left': len(guide.get('left', [])),
            'revision': practice_revision(path)}


def song_title(song_id, picks):
    name = song_id.split("/")[-1]
    if song_id.startswith("songs/"):
        canon = extractor.read_canon(SONG_DIR, name) or {}
        title = canon.get("title") or picks.get(name, {}).get("title")
        if title:
            return title
    if song_id.startswith("samples/"):
        title = extractor.read_picks(SAMPLE_DIR).get(name, {}).get("title")
        if title:
            return title
    return extractor.title_from_file(name)


def song_group(song_id, picks):
    source, name = song_id.split("/", 1)
    if source == "samples":
        return extractor.read_picks(SAMPLE_DIR).get(name, {}).get("group", "Songs")
    if source != "songs":
        return "Songs"
    canon = extractor.read_canon(SONG_DIR, name) or {}
    return canon.get("group") or picks.get(name, {}).get("group", "Songs")


def list_songs():
    picks = extractor.read_picks(SONG_DIR)
    songs = []
    for song_id in song_files():
        source, name = song_id.split("/", 1)
        edited = source == "songs" and extractor.read_canon(SONG_DIR, name) is not None
        songs.append({
            "id": song_id,
            "source": source,
            "file": name,
            "title": song_title(song_id, picks),
            "group": song_group(song_id, picks) if source == "songs" else "",
            "edited": edited,
        })
    for song_id, path in practice_files().items():
        song = json.loads(path.read_text(encoding='utf-8'))
        songs.append({'id': song_id, 'source': 'practice', 'file': path.name,
                      'title': song['title'], 'group': song.get('group', 'Songs'),
                      'edited': True})
    return {"songs": songs}


def ms_to_ticks(ms, tempos, division):
    """Inverse of extractor.ticks_to_ms."""
    done = 0.0
    last_tick, tempo = 0, 500000
    for change_tick, change_tempo in tempos:
        span = (change_tick - last_tick) * tempo / division / 1000
        if done + span >= ms:
            break
        done += span
        last_tick, tempo = change_tick, change_tempo
    return round(last_tick + (ms - done) * division * 1000 / tempo)


def file_notes(parts):
    """Every note of the file in a fixed order: [(key, start, end, note)]."""
    return [(key, *n) for key in sorted(parts) for n in sorted(parts[key])]


def programs_and_lyrics(tracks):
    programs = {}
    lyrics = []
    for index, events in enumerate(tracks):
        texts = []
        for tick, kind, fields in events:
            if kind == "meta":
                if fields[0] in (0x01, 0x05) and tick > 0:
                    texts.append((tick, fields[0], fields[1].decode("latin-1", "replace")))
            elif fields[0] == 0xC0:
                programs.setdefault((index, fields[1]), fields[2])
        if any(meta == 0x05 for _, meta, _ in texts):
            texts = [t for t in texts if t[1] == 0x05]
        lyrics += [(tick, text) for tick, _, text in texts]
    return programs, sorted(lyrics)


def lyric_text(text):
    text = text.lstrip("/\\").replace("\r", " ").replace("\n", " ")
    return "" if text.startswith("@") else text.strip()


def generated_song(song_id):
    source, name = song_id.split('/', 1)
    if source == 'practice':
        return practice_files().get(song_id)
    folder = {'songs': OUT_DIR, 'samples': BUILTIN_DIR}.get(source)
    if folder is None:
        return None
    path = Path(folder) / Path(name).with_suffix('.json').name
    return path if path.is_file() else None


def practice_recipe(source, name):
    path = Path(SONG_DIR) / 'practice-picks.json'
    if source == 'songs' and path.is_file():
        recipe = json.loads(path.read_text(encoding='utf-8')).get(name, {})
        if recipe.get('source', name) == name:
            return recipe
    return {}


def candidate_lines(division, tracks, parts, index_of, automatic, recipe, programs, ms):
    drafts = []

    def add(label, indices, roles=(), added=(), reviewed=False):
        if indices or added:
            for draft in drafts:
                if draft['kept'] == indices and draft['added'] == added:
                    draft['roles'] = sorted(set(draft['roles']).union(roles))
                    return
            drafts.append({'label': label, 'kept': indices, 'added': added,
                           'roles': list(roles), 'reviewed': reviewed})

    # Reuse exact reviewed track and phrase choices where a recipe applies to
    # this same MIDI. Its generated guide remains separately exportable.
    part = recipe.get('right', {})
    key = (part.get('track'), part.get('channel', 0) - 1)
    role = recipe.get('learn_part')
    roles = [role] if role in ('piano', 'vocal') else []
    if key in parts:
        start = round(recipe['from_beat'] * division)
        end = round(recipe['to_beat'] * division)
        if 'broken_chords' in part:
            picked = practice.broken_chord_notes(tracks, part, division, start, end)
            add('Reviewed piano pattern', [], roles,
                [[ms(n.tick), ms(n.end), n.pitch] for n in picked], reviewed=True)
        else:
            step = recipe.get('snap_beats', 0) * division
            tolerance = min(division / 16, step / 4)
            starts = {
                (practice.snap(start, step, tolerance), pitch): i
                for (which, start, pitch), i in index_of.items() if which == key
            }
            picked = practice.pick_hand(tracks, part, division, start, end, step, tolerance)
            identities = [(n.tick, n.pitch - part.get('octaves', 0) * 12) for n in picked]
            add('Reviewed practice phrase', [starts[n] for n in identities if n in starts], roles)

    add('Automatic MIDI pick', automatic)
    names = extractor.track_names(tracks)
    lyrics = extractor.sung_part(parts, extractor.lyric_ticks(tracks), division)
    ranked = sorted((k for k in parts if k[1] != 9), key=lambda k: (
        k == lyrics, extractor.melody_score(parts[k], k[1], names[k[0]]),
    ), reverse=True)
    seen = set()
    for key in ranked:
        fingerprint = tuple(sorted((start, pitch) for start, _, pitch in parts[key]))
        if fingerprint in seen:
            continue
        seen.add(fingerprint)
        track, channel = key
        name = names[track].strip()
        label = name or f'Track {track}, channel {channel + 1}'
        roles = []
        if key == lyrics or re.search(r'\b(vocals?|vox|voice|sung|singer)\b', name, re.I):
            roles.append('vocal')
        piano_name = re.search(r'piano|keyboard|rhodes|wurlitzer', name, re.I)
        if piano_name or ('vocal' not in roles and 0 <= programs.get(key, -1) < 8):
            roles.append('piano')
        if len(drafts) >= 4 and not any(
            sum(role in draft['roles'] for draft in drafts) < 2 for role in roles
        ):
            continue
        if key == lyrics:
            label += ' (matches lyric timing)'
        line = extractor.skyline(parts[key], division, keep_inner='piano' in roles)[:extractor.DEFAULT_MAX_NOTES]
        add(label, [index_of[(key, start, pitch)] for start, _, pitch in line], roles)
    return drafts


def load_song(song_id):
    if song_id.startswith('practice/'):
        return load_practice(song_id)
    path = song_files().get(song_id)
    if path is None:
        raise KeyError(song_id)
    source, name = song_id.split("/", 1)
    picks = extractor.read_picks(SONG_DIR)
    options = picks.get(name, {}) if source == "songs" else {}
    if source == "samples":
        options = extractor.read_picks(SAMPLE_DIR).get(name, {})
    division, tracks, parts, tempos = extractor.load(path)
    names = extractor.track_names(tracks)
    programs, lyrics = programs_and_lyrics(tracks)

    def ms(tick):
        return round(extractor.ticks_to_ms(tick, tempos, division))

    keys = sorted(parts)
    part_list = []
    for key in keys:
        drums = key[1] == 9
        program = programs.get(key, 0)
        part_list.append({
            "track": key[0],
            "channel": key[1] + 1,
            "name": names[key[0]] or "",
            "instrument": "drums" if drums else inspect_midi.GM_FAMILIES[program // 8],
            "drums": drums,
            "count": len(parts[key]),
        })
    notes = file_notes(parts)
    index_of = {(key, start, note): i for i, (key, start, end, note) in enumerate(notes)}

    try:
        key, line = extractor.pick_line(division, tracks, parts, options)
        auto = [index_of[(key, start, note)] for start, end, note in line if (key, start, note) in index_of]
    except Exception:
        auto = []

    canon = extractor.read_canon(SONG_DIR, name) if source == "songs" else None
    recipe = practice_recipe(source, name)
    learn_part = (canon or {}).get('learn_part', recipe.get('learn_part', 'any'))
    saved = None
    if canon:
        free = {}
        for i, (key, start, end, note) in enumerate(notes):
            free.setdefault((key, start, end, note), []).append(i)
        kept, added = [], []
        for start, end, note, track, channel in canon["notes"]:
            matches = free.get(((track, channel - 1), start, end, note))
            if track >= 0 and matches:
                kept.append(matches.pop(0))
            else:
                added.append([ms(start), ms(end), note])
        saved = {"kept": kept, "added": added}

    groups = sorted({p.get("group", "Songs") for p in picks.values()} | {"Songs"})
    drafts = candidate_lines(division, tracks, parts, index_of, auto, recipe, programs, ms)
    return {
        "id": song_id,
        "source": source,
        "file": name,
        "title": song_title(song_id, picks),
        "group": song_group(song_id, picks),
        "groups": groups,
        # Preserve the MIDI tick grid and every tempo change so an editor can
        # snap notes to musical beats even when the tempo changes mid-song.
        # With no event at tick zero, MIDI's default is 500000 us per beat.
        "division": division,
        "tempos": [[tick, tempo] for tick, tempo in tempos],
        "parts": part_list,
        "notes": [[ms(start), ms(end), note, keys.index(key)] for key, start, end, note in notes],
        "lyrics": [[ms(tick), lyric_text(text)] for tick, text in lyrics if lyric_text(text)],
        "auto": auto,
        "saved": saved,
        "drafts": drafts,
        "learn_part": learn_part,
        "revision": file_hash(path),
        "exportable": generated_song(song_id) is not None,
    }


def available_midi_name(name):
    stem = (re.sub(r'[^a-z0-9]+', '-', Path(name).stem.lower()).strip('-') or 'song')[:100]
    if re.fullmatch(r'con|prn|aux|nul|com[1-9]|lpt[1-9]', stem):
        stem = 'song-' + stem
    used = {path.stem.lower() for path in Path(SONG_DIR).glob('*')
            if path.suffix.lower() in MIDI_EXTENSIONS}
    used.update(path.stem.lower() for path in Path(OUT_DIR).glob('*.json'))
    name = stem
    number = 2
    while name in used:
        name = f'{stem}-{number}'
        number += 1
    return name + '.mid'


def write_json(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile('w', encoding='utf-8', dir=path.parent,
                                     delete=False, newline='\n') as handle:
        staged = Path(handle.name)
        try:
            json.dump(value, handle, separators=(',', ':'))
        except BaseException:
            handle.close()
            staged.unlink(missing_ok=True)
            raise
    try:
        os.replace(staged, path)
    finally:
        staged.unlink(missing_ok=True)


def easy_bass(song):
    """Choose occasional low attacks on the same clock as the right hand."""
    top = min(note for note, _, _ in song['notes'])
    by_attack = {}
    for pitch, at, length in song['backing']:
        if pitch >= min(60, top) or length < 200:
            continue
        key = at // 60  # one bass note per closely spaced group of attacks
        candidate = (pitch, at, -length)
        by_attack[key] = min(candidate, by_attack.get(key, candidate))
    bass = []
    next_at = 0
    for pitch, at, negative_length in by_attack.values():
        if at < next_at:
            continue
        while pitch < 48:
            pitch += 12
        if pitch >= top:
            continue
        bass.append([pitch, at, min(-negative_length, 1200)])
        next_at = at + 1500
    return bass


def import_midi(filename, contents):
    if Path(filename).suffix.lower() not in MIDI_EXTENSIONS:
        raise ValueError('Choose a MIDI file (.mid, .midi or .kar).')
    if not contents.startswith(b'MThd') or len(contents) < 14:
        raise ValueError('This is not a Standard MIDI File.')
    folder = Path(SONG_DIR)
    folder.mkdir(parents=True, exist_ok=True)
    with WRITE_LOCK:
        for path in folder.iterdir():
            if (path.suffix.lower() in MIDI_EXTENSIONS and path.is_file()
                    and path.stat().st_size == len(contents) and path.read_bytes() == contents):
                return {'id': 'songs/' + path.name}
        target = folder / available_midi_name(filename)
        with tempfile.NamedTemporaryFile('wb', dir=folder, delete=False) as handle:
            staged = Path(handle.name)
            handle.write(contents)
        try:
            _, _, parts, _ = extractor.load(staged)
            if not any(channel != 9 for _, channel in parts):
                raise ValueError('This MIDI has no pitched notes.')
            os.replace(staged, target)
        finally:
            staged.unlink(missing_ok=True)
    return {'id': 'songs/' + target.name}


def save_song(song_id, body):
    if song_id.startswith('practice/'):
        return save_practice(song_id, body)
    path = song_files().get(song_id)
    if path is None:
        raise KeyError(song_id)
    source, name = song_id.split("/", 1)
    if body.get('revision') is not None and body['revision'] != file_hash(path):
        raise ValueError('The MIDI changed since you opened it. Reopen it before saving.')
    guide_mode = body.get('guide', 'auto')
    if guide_mode not in ('auto', 'right', 'bass'):
        raise ValueError('Choose a practice guide style.')
    previous = extractor.read_canon(SONG_DIR, name) if source == 'songs' else None
    previous_part = (previous or {}).get('learn_part', practice_recipe(source, name).get('learn_part', 'any'))
    learn_part = body.get('learn_part', previous_part)
    if learn_part not in LEARN_PARTS:
        raise ValueError('Choose which part to learn.')
    copy_source = source in ('downloads', 'samples')
    if copy_source:
        name = available_midi_name(os.path.basename(name))
    division, _, parts, tempos = extractor.load(path)
    notes = file_notes(parts)
    out = []
    for i in body.get("kept", []):
        if type(i) is not int or not 0 <= i < len(notes):
            raise ValueError('A selected note is no longer in this MIDI.')
        key, start, end, note = notes[i]
        out.append([start, end, note, key[0], key[1] + 1])
    for start_ms, end_ms, note in body.get("added", []):
        if type(note) is not int or not 0 <= note <= 127 or not 0 <= start_ms < end_ms < 86_400_000:
            raise ValueError('An added note has invalid pitch or timing.')
        start = ms_to_ticks(float(start_ms), tempos, division)
        end = max(start + 1, ms_to_ticks(float(end_ms), tempos, division))
        out.append([start, end, int(note), -1, 0])
    if not out:
        raise ValueError("no notes chosen")
    out.sort()
    canon = {"source": name, "notes": out, "learn_part": learn_part}
    for field in ("title", "group"):
        value = str(body.get(field, "")).strip()
        if value:
            if len(value) > (180 if field == 'title' else 80):
                raise ValueError(f'The {field} is too long.')
            canon[field] = value
    canon_dir = os.path.join(SONG_DIR, "canon")
    os.makedirs(canon_dir, exist_ok=True)
    canon_path = os.path.join(canon_dir, os.path.splitext(name)[0] + ".json")
    song_file = Path(OUT_DIR) / Path(name).with_suffix('.json').name
    guide_file = song_file.with_suffix('.roll')
    if previous and canon['notes'] == previous['notes'] and learn_part == previous_part and song_file.exists():
        song = json.loads(song_file.read_text(encoding='utf-8'))
        song.update({k: v for k, v in canon.items() if k in ('title', 'group')})
    else:
        options = extractor.read_picks(SONG_DIR).get(name, {})
        song = extractor.extract(path, options, canon)
        song['source'] = name
    bass = easy_bass(song) if guide_mode == 'bass' else []
    if guide_mode == 'bass' and not bass:
        raise ValueError('No bass notes fit below this melody. Choose Right hand or Automatic.')
    current_guide = json.loads(guide_file.read_text(encoding='utf-8')) if guide_file.exists() else None
    if copy_source:
        shutil.copyfile(path, os.path.join(SONG_DIR, name))
    if (guide_mode != 'auto' or current_guide is None or learn_part != previous_part
            or current_guide.get('editor_mode') == 'right'):
        write_json(guide_file, {
            'practice': True, 'notes': song['notes'], 'left': bass,
            'editor_mode': 'bass' if bass else 'right',
            'description': LEARN_PARTS[learn_part] + (' with occasional bass notes.' if bass else '.'),
        })
    write_json(canon_path, canon)
    write_json(song_file, song)
    return {"id": "songs/" + name, "file": name, "notes": len(song["notes"]),
            "left": len(bass), "revision": file_hash(path)}


class Handler(BaseHTTPRequestHandler):
    server_version = "SongEditor"

    def log_message(self, fmt, *args):
        pass

    def send_json(self, status, payload):
        data = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def host_ok(self):
        # Only pages served from this machine (or the phone through adb
        # reverse, which also says localhost) may talk to the server.
        host = (self.headers.get("Host") or "").rsplit(":", 1)[0]
        if host in ("localhost", "127.0.0.1"):
            return True
        self.send_json(403, {"error": "forbidden host"})
        return False

    def do_GET(self):
        if not self.host_ok():
            return
        url = urlparse(self.path)
        query = parse_qs(url.query)
        try:
            if url.path == "/api/songs":
                with WRITE_LOCK:
                    result = list_songs()
                return self.send_json(200, result)
            if url.path == "/api/song":
                with WRITE_LOCK:
                    result = load_song(query.get("id", [""])[0])
                return self.send_json(200, result)
            if url.path == '/api/pack':
                song_id = query.get('id', [''])[0]
                with WRITE_LOCK:
                    if song_id:
                        if (song_id not in song_files() and song_id not in practice_files()) or not (path := generated_song(song_id)):
                            raise KeyError(song_id)
                        paths = [path]
                    else:
                        paths = packs.library_paths(Path(OUT_DIR))
                    return self.send_json(200, packs.make_pack(paths))
        except KeyError:
            return self.send_json(404, {"error": "no such song"})
        except ValueError as error:
            return self.send_json(400, {'error': str(error)})
        except Exception as error:
            return self.send_json(500, {"error": str(error)})
        self.send_page(url.path)

    def do_POST(self):
        if not self.host_ok():
            return
        origin = self.headers.get('Origin')
        if origin is not None and origin != 'http://' + self.headers['Host']:
            return self.send_json(403, {'error': 'forbidden origin'})
        url = urlparse(self.path)
        if url.path not in ('/api/save', '/api/import-midi'):
            return self.send_json(404, {"error": "not found"})
        try:
            length = int(self.headers.get('Content-Length') or 0)
            if not 0 < length <= MAX_BODY:
                return self.send_json(413, {'error': 'This request is empty or too large.'})
            query = parse_qs(url.query)
            if url.path == '/api/import-midi':
                if self.headers.get_content_type() != 'application/octet-stream':
                    return self.send_json(415, {'error': 'Choose a MIDI file.'})
                return self.send_json(200, import_midi(query.get('name', [''])[0], self.rfile.read(length)))
            if self.headers.get_content_type() != 'application/json':
                return self.send_json(415, {'error': 'Choose a tune to save.'})
            body = json.loads(self.rfile.read(length))
            with WRITE_LOCK:
                response = save_song(query.get('id', [''])[0], body)
                if body.get('export'):
                    try:
                        response['pack'] = packs.make_pack([generated_song(response['id'])])
                    except Exception as error:
                        # Saving already succeeded. Report export separately so
                        # the browser reloads the saved notes and can retry.
                        response['exportError'] = str(error)
            return self.send_json(200, response)
        except KeyError:
            return self.send_json(404, {"error": "no such song"})
        except Exception as error:
            return self.send_json(400, {"error": str(error)})

    def send_page(self, path):
        if path in ("/", ""):
            path = "/song-editor/index.html"
        parts = [p for p in path.split("/") if p]
        if (len(parts) != 2 or parts[1].startswith(".")
                or (parts[0] not in PAGE_FOLDERS and path not in SHARED_PAGE_FILES)):
            return self.send_json(404, {"error": "not found"})
        full = os.path.join(PAGE_DIR, parts[0], parts[1])
        kind = CONTENT_TYPES.get(os.path.splitext(full)[1])
        if kind is None or not os.path.isfile(full):
            return self.send_json(404, {"error": "not found"})
        with open(full, "rb") as handle:
            data = handle.read()
        self.send_response(200)
        self.send_header("Content-Type", kind + "; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)


def main():
    port = 8766
    if "--port" in sys.argv:
        port = int(sys.argv[sys.argv.index("--port") + 1])
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    print(f"Song editor at http://localhost:{port}/ (Ctrl+C or scripts\\stop-song-editor.bat stops it)")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()

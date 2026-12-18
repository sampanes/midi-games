# Songs

Where the games' songs come from and the tools for choosing their notes.
Run the commands from the repository root.

## Built-in tunes and your own songs

Twenty-eight tunes are built in, all public domain: fifteen nursery and folk
songs (Twinkle Twinkle, Mary Had a Little Lamb, Itsy Bitsy Spider, Yankee
Doodle and friends), seven for the holidays (Jingle Bells, Deck the Halls,
Silent Night, Auld Lang Syne and more) and six classical themes (Ode to Joy,
Fur Elise, Minuet in G, Canon in D, Brahms' Lullaby, In the Hall of the
Mountain King). They are written
out by hand in `scripts/make-sample-songs.py`, melody and chords, which writes
each as a MIDI file in `samples/` (a melody, chords and bass track: the song
editor lists them) and runs it through the same script as your own songs
into `apps/key_games/assets/builtin/`. Both are committed; after changing a
tune run `python scripts\make-sample-songs.py` (CI checks they are up to
date). More songs come from your own MIDI files and are never committed:

```bat
python scripts\extract-melodies.py
cd apps\key_games
flutter build apk --release
```

The script reads `private/songs/*.mid`, picks the melody part (in a
karaoke file, the part that sings the lyrics; otherwise a one-note-at-a-time
part that is not a bass line, preferring tracks named like "Melody" or
"Vocal"), keeps one note at a time, shortens rests longer than
2.5 s (the melody part sitting out), moves it to the key with the fewest
black keys, fits it to the 37 keys, keeps everything else the file plays
(drums aside) as the backing, moved to the same key and with the same
shortened rests, and writes `apps/key_games/assets/songs/*.json` (ignored by
Git). A song of yours with a built-in tune's title replaces it. When it picks the
wrong part, add an override in `private/songs/song-picks.json`; the script's
header documents the options (track, channel, skip, max_notes, min_note,
lowest, title, group, transpose). Songs stop after 200 notes unless an
override says otherwise.

## Song editor (pick the tune by hand)

When the script's pick is not quite the tune, the song editor lets you
choose the notes yourself, on a phone or the PC:

```bat
scripts\start-song-editor.bat -Phone
```

It starts a small server on this PC (`scripts/song-editor.py`, listening on
127.0.0.1:8766 only), runs `adb reverse` for every phone adb can see, and
opens `http://localhost:8766/` in Chrome on the phone (`-Browser brave` for
Brave, `-Pc` to open it on the PC too). `scripts\song-editor-status.bat`
says whether it is running; `scripts\stop-song-editor.bat` stops it.

The page lists the MIDI files in `private/songs`, the samples and your
Downloads folder, plus compatible local practice songs, and shows a song as a
piano roll: every note of every part in grey, the tune in color.

- Drop a MIDI on the page or choose **Import MIDI** in the song picker.
- **Edit**: click empty space to add a note. Drag a colored note to change its
  time or pitch; drag its right edge to change its length. Drag empty space
  to scroll. Set BPM and snap to sixteenth notes, eighth notes, beats, or turn
  snapping off. The MIDI's tempo map is used by default, including tempo
  changes. Undo reverses an edit; Drop removes a note.
- Use **Parts > Part to learn** to choose **Sung melody** or **Piano part**
  for each song. The editor filters its suggestions and remembers the choice
  when you save. Try a reviewed phrase or a suggested track. **Next difference**
  jumps to onsets where two drafts use different pitches.
- Tap: tap a note to keep it in the tune or drop it. The tune is one note at
  a time, so keeping a chord note drops whatever the tune had there.
- Keep / Drop: drag across notes to keep or drop many at once.
- Add: tap an empty spot or press a key (on screen, on the computer as in Key
  Games, or on a MIDI keyboard). New notes use the BPM grid and start one beat
  long; existing notes remain in place. When stopped, each key press advances
  to the next grid position; while playing, notes land where you play them.
- Play plays the tune, or All plays the tune over the rest of the song.
  Parts shows and hides parts and keeps or drops a whole part.

Save writes the chosen notes to `private/songs/canon/<name>.json` and regenerates
the local song assets. **Save & export** also downloads a `.keygames.json` file.
For a local practice song, Save updates its song and guide together and keeps
a backup under `private/songs/editor-history/`; the original MIDI is unchanged.
An already-installed app needs the exported pack imported to receive edits.
Under **Practice guide**, **Automatic** keeps an existing reviewed guide or
generates a right-hand guide. Choose **Right hand + occasional bass** for a new
two-hand guide with a few low notes from the source MIDI.
Use **Export saved version** for a song you already approved or **Export library**
to take the current local arrangements together.

In Key Games on Windows or Android, open **IRL instruments > Piano songs > Song imports**
and choose **Import song pack**. Transfer the file to the device using your
usual file sharing method. The app loads the imported notes into the games
and practice guides alongside its bundled library. **Undo last import**
restores the previous versions. The pack contains notes, timing, backing and
the practice guide.
When a bundled revision explicitly replaces older song IDs, the normal song
lists show the revision and keep old favorites linked to it. Older imported
files remain stored and visible under Song imports.

## Reviewing a song against sheet music

Use `scripts/review-song.py` to get a compact MIDI inventory or inspect just the
notes relevant to the score. Tracks use zero-based numbers and channels are
one-based. The report uses absolute MIDI quarter beats. Find the matching
passage by its notes when the score and MIDI have different intros or pickups.

```powershell
python scripts/review-song.py inspect my-song
python scripts/review-song.py inspect my-song --part 1:2 --from-beat 8 --to-beat 24
.\scripts\Render-ScorePages.ps1 -Pdf 'private\scores\song.pdf' -Output 'private\songs\review\score-pages' -Page 1,2
```

The PDF command renders the requested pages through Windows PowerShell. A
clear screenshot works as the visual reference too. Compare the relevant
staves, tempo, octave marks, ties, and any unusual pitches or note lengths.
Put checked arrangements in `private/songs/practice-picks.json`. For example,
set `beginner_octaves` to `0` for a one-note right-hand line in the same octave,
or `-1` to move the whole line down an octave. Set `as_written` on a MIDI hand
to preserve its chords and overlapping holds.
Use `beginner_notes` for a separate single-note melody when simplifying
ornaments or shifting individual phrases into the beginner keyboard range.

For a score with no MIDI, use `"source": null`, set `tempo_bpm`, and give
each reviewed hand `written_notes` as `[MIDI pitch, start beat, length in
beats]` rows. Use explicit phrase bounds and add the title and group for a new
song. Add `checks` for `right`, `left`, or `beginner`. Each can have a `count`,
`end_ms`, or `at_ms` map from a playback time to the exact `[pitch, lengthMs]`
rows that should start there. Pick checkpoints from the score, including the
start of the melody, a page turn, or a distinctive chord.

```powershell
python scripts/review-song.py stage my-song
```

Staging builds one song and validates its checks before writing the game chart,
guide, and importable song pack to a fresh folder under `private/songs/review`.
The accompanying `review.json` records note counts and hashes of the inputs
and outputs. Import the pack through **IRL instruments > Piano songs > Song imports** to
hear and play it on the app.

```powershell
python scripts/review-song.py stage-batch my-first-song my-second-song
```

Each song keeps its own staged files and review record. Once all songs pass
their checks, `batch.keygames.json` contains the entire group in one import.

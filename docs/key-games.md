# Key Games (Flutter, phone and PC)

`apps/key_games` is the same Color Keys game as a native app for Android and
Windows, with low-latency synth sound (SoLoud). It finds and connects to MIDI
keyboards by itself: Bluetooth LE MIDI devices from a scan, plus wired devices
with an input port. The status chip in the corner lists devices for manual
connect/disconnect. The real keys have no colors, so a 37-key picture of the
keyboard along the bottom shows them (white keys tinted, black keys with a
dot, note letters on the white keys) and makes every key of the target
note glow; the circle shows the note letter in its color; it follows the octave
buttons and can be played by touch. On a PC the keys `a s d f g h j k` play
too, and `w e t y u` are the black keys between them. Each new color plays
its note.

Phone: connect the keyboard from inside the app only. If it is paired in the
phone's Bluetooth settings, Android may treat it as an audio device and send
the game's sound to it instead of the speaker.

Menus: home has seven tiles (C Look, D Listen, E Memory, F Songs, G Arcade,
A Free Play, B IRL instruments) and two buttons in the header: Settings, on the black key F#
where a small child picking letters does not land on it, and, once a game
has been played, D# Again. The categories say what a game asks for. Look: a
note is shown, find it. Listen: a note is heard, find it. Memory: here is a
pattern, play it back. Songs: real tunes, read as they go by. Arcade:
against the clock. Each category lists its games (a category with one game opens it
straight away), and every game starts with a difficulty picker: C Easy (ages
3+), D Medium (5+), E Hard (8+), F Expert (grown-ups). Each game decides what
the levels change (glowing keys, colors, black keys, hints), and a level
with a best score wears it in a gold pill. Free Play has no levels. Again
opens the game played last at its level, a song game straight into its song;
the line under the tiles says which. Settings holds the Back pad (C, D
forgets it), About (E: the version and the licenses page), the key sound (F),
how loud a song's band is (G), and Parent tools (A: song search and cleanup
flags, off until turned on).

Sound: a key is struck like a toy piano: it starts at full level with a short
bright ring and fades to a soft hold while it is held, so a child leaning on
the keys is not a wall of sound. Settings > Key sound switches to Organ, the
plain steady tone the app started with, and plays a few notes to hear the
change. Settings > Band sets the music under a song to Full, Soft or Off.
Both are remembered on the device.

Keyboard only (TV boxes, no touch screen): on menus, song lists, and game-end
choices, C#/Db moves to the next choice and A#/Bb selects it. The current
selection is named on screen. These keys still play notes during games. The
existing letter shortcuts also work: every menu choice wears a note
letter and pressing any key of that letter picks it, so C C reaches the
first game on Easy (songs: first a group such as Kids or Classical, then a
song, C to A, B for the next page; end of a song:
C again, D listen, E more songs, F the next song of the list; end of Key
Rush, Key Runner, Copy Cat or Note Highway: C again, E back). Going back: the on-screen back button, Escape, the remote's
back button, or a **Back pad**. Out of the box any pad goes back, once a
key has been played: a pad is a note on another MIDI channel than the keys
(the keys' channel is taken from the last note above 51, which no pad
sends; when keys and pads share a channel, no pad goes back). To use just
one pad or a panel button, pick it in Settings (F# on the home menu, then C,
then press it); D there forgets it. Either way the Back pad never reaches a
game or makes a sound, and a picked one is remembered on the device. A key
that opens a page cannot also pick something on it: the app ignores menu picks for a moment after every page change. The
Android build also lists itself on Android TV home screens (banner, no touch
screen required).

How the app is put together: one key router (`lib/input/key_router.dart`)
owns every key the player presses (MIDI notes, the computer keys, Escape, the
Back pad) and hands them to the page on top only; every screen is a
`GamePage` (`lib/widgets/game_page.dart`) that supplies its header, body,
keyboard picture and overlays; the synth, the MIDI input, the router and the
settings live in `AppServices` (`lib/app/services.dart`) and are read with
`AppServices.of(context)`; colors, the typeface and the screen scale are in
`lib/app/theme.dart`; and each game keeps its rules in a pure `*_rules.dart`
file with its own unit tests.

Screens from a phone to a TV: the two that matter are a phone on its side
and a PC on a TV. `uiScale` (1 on a phone, 1.5 on a 1080p TV box, 2 on a
full-screen 1080p PC, and growing with the screen past that: 2.67 at 1440p)
grows every page's header, chips, badges and hints, the
countdowns, popups and end panels, and menu tiles are cards that never grow
wider than a hand-sized card at that scale, with everything drawn on them
scaling with the tile. Game boards fill the screen; the phone-sized caps on
their parts (lane widths, the road, the letters on the keyboard picture, its
height) grow with the same scale. The typeface is Nunito, bundled in
`apps/key_games/assets/fonts` under the SIL Open Font License (the license is
in the app's licenses page, Settings > About); text painted on a canvas
names the family itself, since painters do not inherit the theme.
`apps/key_games/tool/shoot-windows.ps1` screenshots every page of a debug
build at any screen size, driving it with the computer keys, for judging a
layout on a TV without one (`-Walk levels` shows just the easy levels,
`-Walk new` Free Play, Copy Cat, Settings and the stars on the song lists,
`-Walk memory` Song Memory from its first note to its end screen).

Playing without a keyboard: while no MIDI keyboard is connected, the
keyboard picture in every game is the keyboard, so it shows one octave of big
keys for fingers, middle C to the C above (also the computer keys' octave).
With a keyboard it shows 37 keys that follow the octave buttons. A song game
that needs more than that octave pictures just the song's keys instead.

In Color Keys, a wrong key sounds once from the player's press and then the
right note sounds once by itself. The guided song and arcade games repeat the
wrong and right notes so they can be compared by ear.

The icon (Android, Android TV banner, Windows) is drawn by
`python scripts\make-app-icons.py` (needs Pillow).

```bat
cd apps\key_games
flutter build apk --release
flutter build windows --release
```

Windows: `scripts\start-key-games.bat` opens it borderless full screen (add
`--windowed` for a normal window); `scripts\stop-key-games.bat` or Alt+F4
quits. The app keeps the screen awake, since keyboard play is not screen
activity.

## Song mode

Songs has two games, Song Steps and Note Highway, plus Song Box. In Song Steps, the glowing key walks
through a real melody one note at a time; the game waits for each note. The
octave matters (the keys send 48-84 with the octave button centered, matching
the picture; the octave buttons are followed by whole octaves), and the right
letter in the wrong octave shows "Higher!" or "Lower!". Bubbles show what comes next (higher notes sit higher), and
the next note sounds as a hint after a few quiet seconds. At the end the
melody plays back at real speed with its band, and the song earns up to
three stars: all three for (nearly) no wrong keys, one for getting to the
end at all. On Easy and Medium the keyboard picture shows only the keys from
the song's lowest note to its highest.

The song list starts with the groups the songs are filed under (Kids,
Holidays, Classical, Ballet, Musicals, Movies, Pop, Games, Anime, Rock), one
letter each (B turns the page when there are more than seven), then the
songs of the picked group. In Song Steps and Note Highway every song card
shows the most stars won on it at that level, and every group how many of
its stars are won. The end of a song offers the next song of the list (F),
so a child can play through a group without going back to the list.

Song Box (no levels) plays a picked song's melody, exactly the notes the
games use, at real speed with the keys lighting up and the song's band under
it: a quick way to hear whether a song came out right. C plays it again, D
stops, F plays the next song, Back returns.

Every song is a melody, the part the player plays (the singer's line, the
part people remember), and a backing: the rest of the music, chords, bass and
other parts, played by the app as a band. Note Highway and Song Box play the
band in time, on softer voices of their own; Song Steps waits for each note,
so it plays the melody alone until the play-back at the end.

The built-in tunes, and how to add songs of your own, are in
[songs.md](songs.md).

## Free Play

No rules and nothing to get wrong, for the smallest players: every key plays
its note and sends a glowing ball of its color up from its place on the
keyboard picture, wearing the note's letter, and the ball bursts into sparks
at the top of its flight. A harder press flies higher.

## Copy Cat (Memory)

After the light-and-sound memory toys: the game plays a pattern on a row of
big pads (each lights up and sounds), then the player plays it back. A
pattern played back right grows by one note; a wrong note shows the pattern
again. The dots under the pads count the pattern and fill as it is played
back. Good for taking turns.

- Easy: the pads are the low, middle and high part of the keyboard (any key
  in the part counts). It cannot be lost, and a pattern of six is a win.
- Medium: C, E and G, in their colors on the keyboard picture; three hearts,
  one lost for each wrong note.
- Hard: C D E F G, a little faster.
- Expert: every white key, by ear: the pads stay dark while the pattern
  plays.

A key that is not one of the pads only sounds. The longest pattern played
back is the score, and the best per level is kept on the device.

## Song Memory (Memory)

A real tune learned by heart. The game plays a bit of the tune in the tune's
own rhythm (the keys light up and a big bubble shows each note), then the
player plays it back from memory. Played back right, it grows; a whole line
known, the next line starts. The letter counts, in any octave, and the
player's timing is never judged: the rhythm is for the ear.

A song is cut into lines where the tune takes a breath: a note held half as
long again as the song's everyday step ends a line of four to eight notes,
so "Twinkle, twinkle, little star" is one line and "how I wonder what you
are" the next. A tune that runs on without a breath is cut after its
longest note within reach.

- Easy: one more note each time, each line from its own start, for the
  first two lines of the song. A wrong key never starts over: the right key
  glows. So does waiting a while.
- Medium: one more note each time, the whole song. A wrong key, or a long
  wait, plays the bit again.
- Hard: a whole new line is played at once, and the player plays the song
  from the top up to it. Three hearts for each line, one lost for each wrong
  key; a wrong key plays everything again from the top.
- Expert: as Hard, by ear: the keys and the bubble stay dark while the game
  plays, and the song plays at its real speed.

A quick tune is slowed down on the other levels (Easy slowest) until its
everyday step is long enough to follow. The dots count what is to be played
back, with a gap between lines, and fill as it is played. At the end the
whole song plays at its real speed with its band, and the song earns up to
three stars per level (with hearts: all three for no wrong key; without: as
in Song Steps), shown on its card in the song list.

## Ear Notes

A mystery note plays and the child finds it by sound alone: nothing glows.
Any octave counts. A wrong key is followed by the right note nearest to it,
the mystery note replays after a quiet spell (or a tap on the circle), and
after two wrong tries the answer lights up. A correct first attempt earns a
star; finding it after a guess still moves on. Answers pressed together count
as one wrong attempt, even if one happens to be right. Six stars move up a
level: high or low, then C G, then C E G, then
C D E F G, then all white keys, then all twelve. High or low plays a very
low or very high note, and any key in the low or high half of the keyboard
picture answers (the halves are colored and named). The letters a level
uses are shown above the keyboard; the level chip skips ahead.

Difficulty picks the starting level and how much help there is. Easy starts
at high or low, Medium at C G; on both the level's notes keep their colors on
the keyboard picture, and a key that is not one of them only sounds, so the
one question is which of the few notes it was. Hard starts at C D E F G and
Expert at all twelve, on a plain picture where every key is an answer.

## Key Rush (Arcade)

After the arcade piano games: 3-2-1, then one minute to hit as many keys as
possible. The minute starts at the first right key, not at GO, so a player
can find the keys and set their fingers first. A board of tiles above the keyboard picture shows the key to press
now (bottom row) and the next three above it, lined up with the keys; each hit
moves the tiles down a row. Three ways to play:

- Easy: the board has three lanes, the low, middle and high part of the
  keyboard, lined up with the parts of the keyboard picture (tinted and
  named, the part to press lit). Any key in the right part counts.
- Medium: one octave is shown and only C, E and G are used, any octave
  counts.
- On both, each hit plays the next note of a random bundled song (or a scale
  when none are bundled) instead of the key pressed, so the melody comes out,
  and a wrong key makes no sound and briefly pauses scoring before a retry.
- Real (the Hard slot): the keys are a random song's own notes in order, on their own keys,
  and each key sounds as itself. A wrong key plays itself and then the right
  note and freezes scoring for that moment while the clock runs.

Best scores are kept per level on the device (Real keeps the ones it had
when it was the second level).

## Note Highway (Songs)

Falling notes, Guitar Hero style: a song's notes come down lanes and are hit
as they reach the line, with a 3-2-1 while the first ones fall. Notes are never
made up: each lane is the note that sounds, and the song notes that are not
the player's (too fast for the level, or off its keys) are played by the game,
so the tune is always whole, and the song's band plays along whatever the
player hits. Easy has three wide lanes, the low, middle and
high part of the keyboard: the song's notes are shared out by how high they
are, so the lanes follow the tune up and down, any key in the part plays the
song's own note, the song is slowed down, and the next part glows on the
keyboard picture. Medium gives the player the notes on five neighboring white
keys (C to G for most songs; a song that is not on the white keys is moved
there first), slows the song down, glows the next key, and pictures only the
keys from the lowest lane to the highest, in the octave last played. Hard
every letter with sharps and flats, any octave; Expert the exact keys at full
speed. Best scores and the most stars per song and level are kept on the
device (Medium keeps the scores it had when it was Easy). A wrong key
plays itself and then the right note, and that note is missed. Extra keys
break the streak; the first two are forgiven for score and stars, and further
ones reduce both. One quick correction after a missed note is free.
Streaks of 10, 20 and 30 raise the score multiplier, and the end shows up to
three stars by the share of notes hit, adjusted for extra presses.

## Key Runner (Arcade)

Temple Run style: a runner on a three-lane road dodges rocks and grabs coins,
and the keys are just buttons that pick a lane. Each coin plays the next note
of a random bundled song, so a good run plays the melody. Easy: the low,
middle or high part of the keyboard picks the lane (marked above the keyboard
picture, which is tinted by part with the runner's part lit), no hearts to
lose, one minute. The parts are the same in every game that uses them: Ear
Notes, Key Rush and Note Highway on Easy. Medium: C, E and G pick the lanes,
three hearts, the run goes on and slowly speeds up. Hard: three letters, sharps
too, that change every 20 seconds (the new ones play low to high). Expert:
faster, letters only, changing every 12 seconds. A row of rocks never blocks
all three lanes, and after a crash there is a moment to recover.


## IRL instruments: practice without a MIDI keyboard

Open **IRL instruments > Piano songs** to see favorite songs from the same library used by
the song games. Star a song in a game picker or choose **Browse songs** here;
the star beside the song toggles the favorite. With a MIDI keyboard, use
C#/Db to highlight a song and F# to toggle its star. Existing saved titles are
preserved; matching library songs carry over as favorites.

With **Parent tools** on (Settings, A; off by default so a child's lists stay
simple), song pickers have **Search all songs**, which searches titles, categories and
available alternate names with forgiving spelling. Search from a category to
look across the whole picker. The flag on a song marks it for cleanup without
removing it. Open **Cleanup** to review or unmark songs and copy the list.
Marks are saved separately on each device. A readable JSON copy is refreshed
at app startup and whenever marks change: on Android it is
`/sdcard/Android/data/dev.midigames.key_games/files/cleanup-list.json`, and on
Windows it is under `%LOCALAPPDATA%/Key Games/songs/cleanup-list.json`.
An assistant can read the Windows copy with `python scripts/read-cleanup-list.py`
or a connected phone with `python scripts/read-cleanup-list.py --device <adb-serial>`.

Choose a favorite to practice. **Watch** shows the game's melody falling onto a
visual piano. Press play to hear the notes and watch them land; pause, seek,
restart, mute, or slow playback to follow along on a real piano. The visual
piano can also be tapped to hear notes without advancing playback; connected
MIDI keys sound independently, too. **Melody + backing** includes the game's
backing notes, in turquoise; backing may contain instruments besides piano. The
view follows notes outside a wide keyboard and can also be swiped sideways.

Choose **Read** for a scrollable roll, read from top to bottom:
columns are keys, bars are notes, and bar length shows how long to hold a note.
The fixed white and black key guide includes the unused keys between notes, so
the familiar groups of two and three black keys stay visible.
Scroll vertically through the whole piece and sideways when there are more keys
than fit on the screen. The key names stay visible at the top. Melody and
backing can show simultaneous notes; the game's melody may be a simplified or
shortened version of the source MIDI. Neither view requires a MIDI keyboard.
The guide opens near the first note. Use the minus and plus buttons to fit more
time on screen or spread the notes out. Time markings are minutes and seconds.
Watch and Read use the same melody and backing data as the games; separately
stored reviewed score guides are retained but do not replace the game's notes.

The app does not download music. Add a MIDI with the local song editor and
local build workflow in [songs.md](songs.md). `scripts/build-song-roll.py` and
`scripts/build-practice-guides.py` can preserve reviewed source arrangements
for later work.
**IRL instruments > Ocarina** offers fingering diagrams, slow playback,
favorites and hole-layout setup without the keyboard-dependent games.
Private song files are bundled only in local builds, not committed or included
in GitHub release builds.

# MIDI Games

Kids' games played on a MIDI keyboard. The game is **Key Games**
(`apps/key_games`), a Flutter app for Android, Android TV and Windows: see
[docs/key-games.md](docs/key-games.md). The rest of this repository is the bench that was
built first and still feeds it: a browser MIDI census and output lab for
learning what a keyboard sends and accepts, and a song editor that turns MIDI
files into the melodies the games play.

## Contents

- [Key Games](docs/key-games.md): the app, its menus, sound and screens,
  every game, IRL instruments, and building it.
- [Songs](docs/songs.md): the built-in tunes, adding your own MIDI songs,
  the song editor, and reviewing a song against sheet music.
- [Releases](docs/releases.md): tagged builds and the Android release key.
- [MIDI bench](docs/midi-bench.md): identifying the keyboard, the MIDI
  capability census, the output lab, and the unattended output probe.
- [apps/key_games/README.md](apps/key_games/README.md): the ocarina.

## Toolchain, tests and checks

| Part | Needs | Run |
|---|---|---|
| Key Games app | Flutter pinned in `apps/key_games/.fvmrc` (install with [FVM](https://fvm.app): `fvm install` in that folder; without FVM, the `flutter` on PATH is used and a version mismatch is warned about) | `npm run analyze:app` and `npm run test:app`, or any command as `python scripts/flutter.py <args>` |
| MIDI bench (browser pages and analysis) | Node 20+ | `npm test` |
| Song editor server, song scripts | Python 3.12+ (no packages) | `npm run test:py` |

GitHub Actions (`.github/workflows/ci.yml`) runs all three on every push and
pull request, plus a check that nothing under `private/` is tracked. The same
privacy check runs locally as a Git hook; wire it once per clone with
`npm run hooks` (or `npm install`, which does the same). A version tag makes
a release with the installable builds: see
[docs/releases.md](docs/releases.md).

## Privacy boundary

Real device inventories can contain stable hardware identifiers. Real MIDI
performances, logs, screenshots, local configuration, paths, and personal notes
can be sensitive too. They belong under `private/`, which is ignored by Git.

Only generic code, documentation, and deliberately synthetic fixtures should be
committed. The scripts do not add hostname, username, or absolute-project-path
metadata, but Windows-provided device names can themselves contain identifying
text. Keep every raw snapshot private. Before publishing anything, inspect the
staged files; `.gitignore` is a guardrail, not a privacy audit.

Synthetic MIDI fixtures may be committed outside `private/` when the project
eventually needs tests. Real recordings should remain under `private/recordings/`.

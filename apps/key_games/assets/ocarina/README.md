# Ocarina recordings and fingering

Key Games includes an ocarina-like tone. For a local build, add any of the
21 notes as WAV files named by sounding MIDI pitch, from `69.wav` (A4) through
`89.wav` (F6). For example, `72.wav` is C5. Use one steady note
per file, trim silence from the start, and keep the levels similar. A note
ends on key release or when the recording runs out. Any missing recording
uses the built-in tone. Open the app from a fresh build after adding files.

## Render a VST3 instrument

Use a Python environment with Pedalboard and NumPy. Audiobooker's existing
environment can run the exporter. From the repository root, run:

```powershell
python scripts/render-ocarina-vst.py "path/to/Instrument.vst3" "build/ocarina-notes" --preset "path/to/Preset.vstpreset"
```

The preset flag can be left off if the instrument opens on the intended
patch. A saved Pedalboard state can also be supplied with `--state`. The
exporter plays each note independently and writes the numbered WAVs once
every pitch produces audio. Copy the chosen bank into this directory and
rebuild Key Games. Both platforms play the exported WAVs locally.

The FreePats ocarina sound bank was recorded by Xavimart, Gonzalo, and
Roberto and released under CC0 1.0. Its local Key Games renders use Decent
Sampler to map the recordings across the 21 pitches. [FreePats source and license](https://freepats.zenvoid.org/Wind/ocarina.html)

## Fingering

Lessons use the checked beginner melody when it fits. The app transposes the
whole phrase together, keeping its intervals and rhythm. With a connected
keyboard in Centered mode, the lesson shows both the key to press and the
sounding ocarina pitch.

**Songs → Ocarina → Quick combos** has six original exercises from three to
eight notes. Finish one to replay it or move to the next.
Optional personal combos also appear under **Learn a song** in Games, using
the same notes. A regular song with the same title keeps its existing lesson.
These personal combos remain in the ocarina menu and do not enter other games.
Lessons open with several fingering diagrams in order. **One note** switches
to the larger diagram, and **All notes** returns to the overview. **Play
slowly** highlights each note and follows longer songs as they scroll.

The fingering diagrams use the common Asian-system alto C chart and support
both common placements of the small holes. Check the maker's chart for
accidental fingerings on your instrument.

- [STL 12-hole C fingering chart](https://www.stlocarina.com/pages/booklets)
- [Chromatic fingerings with the low B correction](https://playocarina.com/fingering-chart/12-hole/)
- [Pure Ocarinas guide to small hole placement](https://www.pureocarinas.com/ocarina-fingering-system)

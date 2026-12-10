import test from "node:test";
import assert from "node:assert/strict";
import {
  DEFAULT_ADDED_MS,
  addNote,
  addGridNote,
  draftDifferences,
  editTuneNote,
  editPitch,
  dropPart,
  keepNote,
  keepPart,
  nextStep,
  nextGridStep,
  msToTick,
  onsetTimes,
  restSkip,
  snapStart,
  snapToGrid,
  tickToMs,
  toggleNote,
  tuneNotes
} from "../src/song-editor/roll.js";

// A made-up song: a chord part (part 0) and a drum part (part 1).
//   0 ms: chord C E G (1000 ms)   1000 ms: chord F A C (1000 ms)
//   drums every 250 ms
const notes = [
  [0, 1000, 60, 0], [0, 1000, 64, 0], [0, 1000, 67, 0],
  [1000, 2000, 65, 0], [1000, 2000, 69, 0], [1000, 2000, 72, 0],
  ...[0, 250, 500, 750, 1000, 1250, 1500, 1750].map((t) => [t, t + 50, 42, 1])
];
const hidden = new Set([1]);
const empty = { kept: new Set(), added: [] };

test("beat snapping follows tempo changes and can be turned off", () => {
  const tempos = [[0, 500000], [960, 250000]];
  assert.equal(tickToMs(1440, 480, tempos), 1250);
  assert.equal(msToTick(1250, 480, tempos), 1440);
  assert.equal(snapToGrid(1260, 480, tempos, 4), 1250);
  assert.equal(snapToGrid(1234, 480, tempos, 0), 1234);
  assert.equal(snapToGrid(-30, 480, tempos, 4), 0);
  assert.equal(snapToGrid(260, 480, [], 4), 250);
  assert.equal(tickToMs(1440, 480, [[960, 250000]]), 1250, "MIDI defaults to 120 BPM before first tempo event");
  assert.equal(snapToGrid(516, 480, [[0, 60000000 / 116]], 4), 517, "116 BPM quarter note");
});

test("new grid notes keep the existing tune, including notes at the same time", () => {
  const state = { kept: new Set([0, 1]), added: [{ s: 0, e: 200, n: 71 }] };
  const config = { division: 480, tempos: [[0, 60000000 / 116]], subdivisions: 4 };
  const added = addGridNote(state, 62, 128, config);
  assert.equal(added.start, 129);
  assert.equal(added.end, 646);
  assert.deepEqual([...added.state.kept], [0, 1]);
  assert.deepEqual(added.state.added, [{ s: 0, e: 200, n: 71 }, { s: 129, e: 646, n: 62 }]);
  assert.deepEqual(state.added, [{ s: 0, e: 200, n: 71 }], "undo retains the previous state");
  const overlap = addGridNote(added.state, 65, 130, config);
  assert.equal(overlap.start, 129);
  assert.equal(overlap.state.added.length, 3, "placing a second pitch never replaces the first");
  assert.deepEqual([...overlap.state.kept], [0, 1]);
  assert.equal(addGridNote(state, 11, 130, config), null);
  assert.equal(addGridNote(state, 104, 130, config), null);
});

test("unsnapped insertion and keyboard entry respect the tempo grid", () => {
  const tempos = [[0, 60000000 / 116]];
  const unsnapped = addGridNote(empty, 60, 137, { division: 480, tempos, subdivisions: 0 });
  assert.equal(unsnapped.start, 137);
  assert.equal(unsnapped.end, 654);
  assert.equal(nextGridStep(517, 480, tempos, 4), 647, "rounded grid positions must still advance");
  assert.equal(nextGridStep(129, 480, tempos, 4), 259);
  assert.equal(nextGridStep(517, 480, tempos, 0), 1034);
});

test("moving a selected source note makes a tune-only copy without deleting neighbors", () => {
  const state = { kept: new Set([0, 1]), added: [{ s: 1000, e: 1200, n: 71 }] };
  const originalNotes = JSON.stringify(notes);
  const moved = editTuneNote(notes, state, { i: 0 }, { s: 1000, e: 2000, n: 62 });
  assert.deepEqual([...moved.kept], [1]);
  assert.deepEqual(moved.added, [{ s: 1000, e: 1200, n: 71 }, { s: 1000, e: 2000, n: 62 }]);
  assert.equal(JSON.stringify(notes), originalNotes);
  assert.deepEqual([...state.kept], [0, 1], "the original state stays available for undo");
  const resized = editTuneNote(notes, moved, { a: 1 }, { s: 1000, e: 2250, n: 62 });
  assert.equal(resized.added[1].e, 2250);
  assert.equal(moved.added[1].e, 2000);
});

test("dragging pitch stays within the supported song range", () => {
  assert.equal(editPitch(13, -5, 0, 127), 12);
  assert.equal(editPitch(102, 5, 0, 127), 103);
  assert.equal(editPitch(60, 2, 48, 72), 62);
});

test("candidate disagreements flag nearby attacks with different pitches", () => {
  const drafts = [
    [100, 200, 60, 0], [300, 400, 64, 0], [800, 950, 65, 0],
    [112, 180, 60, 1], [335, 450, 67, 1], [600, 710, 68, 1]
  ];
  const first = tuneNotes(drafts, new Set([0, 1, 2]), []);
  const second = tuneNotes(drafts, new Set([3, 5]), [{ s: 335, e: 450, n: 67 }]);
  assert.deepEqual(draftDifferences(first, second), [335]);
  assert.deepEqual(draftDifferences([], second), []);
});

test("onsets leave out hidden parts; a lyric close by wins the snap", () => {
  const onsets = onsetTimes(notes, hidden);
  assert.deepEqual(onsets, [0, 1000]);
  assert.equal(snapStart(380, onsets, []), 0);
  assert.equal(snapStart(620, onsets, []), 1000);
  assert.equal(snapStart(620, onsets, [500]), 500);
  assert.equal(snapStart(620, onsets, [100]), 1000);
});

test("keeping a chord note drops the other tune note at that moment", () => {
  let state = keepNote(notes, empty, 2);
  state = toggleNote(notes, state, 0);
  assert.deepEqual([...state.kept], [0]);
  state = toggleNote(notes, state, 0);
  assert.equal(state.kept.size, 0);
});

test("adding the song's own note keeps it instead of making one up", () => {
  const onsets = onsetTimes(notes, hidden);
  const { state } = addNote(notes, empty, 64, 30, { onsets, lyrics: [], hidden });
  assert.deepEqual([...state.kept], [1]);
  assert.equal(state.added.length, 0);
});

test("an added note starts on the beat and lasts as long as the chord under it", () => {
  const onsets = onsetTimes(notes, hidden);
  const ctx = { onsets, lyrics: [], hidden };
  const first = addNote(notes, keepNote(notes, empty, 2), 62, 90, ctx);
  assert.equal(first.start, 0);
  assert.equal(first.end, 1000);
  assert.equal(first.state.kept.size, 0, "the G kept at 0 ms gives way");
  assert.deepEqual(first.state.added, [{ s: 0, e: 1000, n: 62 }]);

  // Nothing in a shown part starts at 2000: the default length applies.
  const late = addNote(notes, empty, 62, 2000, { onsets: [2000], lyrics: [], hidden });
  assert.equal(late.end, 2000 + DEFAULT_ADDED_MS);
});

test("an added note stops at the next tune note or syllable", () => {
  const onsets = onsetTimes(notes, hidden);
  const kept = keepNote(notes, empty, 4);
  const { end } = addNote(notes, kept, 62, 0, { onsets, lyrics: [], hidden });
  assert.equal(end, 1000);
  const sung = addNote(notes, empty, 62, 0, { onsets, lyrics: [0, 400, 1000], hidden });
  assert.equal(sung.end, 400);
});

test("step entry moves to the next syllable, or the next note start", () => {
  assert.equal(nextStep(0, [0, 1000], []), 1000);
  assert.equal(nextStep(0, [0, 1000], [0, 400]), 400);
  assert.equal(nextStep(1000, [0, 1000], []), 1000);
});

test("keeping a part keeps its top note at each moment; dropping clears it", () => {
  const state = keepPart(notes, empty, 0);
  assert.deepEqual(tuneNotes(notes, state.kept, state.added).map((n) => n.n), [67, 72]);
  assert.equal(dropPart(notes, state, 0).kept.size, 0);
});

test("playback skips a long wait for the tune down to the games' longest rest", () => {
  assert.equal(restSkip(1000, 2000), 0);
  assert.equal(restSkip(1000, 3500), 0);
  assert.equal(restSkip(10000, 122500), 110000);
});

// Pure rules for the song editor. No DOM here so it can be unit tested in Node.
//
// A song is every note of a MIDI file: notes[i] = [startMs, endMs, note, part].
// The tune is the file notes the user keeps (a Set of indices) plus notes
// they added by hand ({s, e, n}). The tune is one line a child plays: one note
// per moment, so keeping or adding a note drops whatever else the tune had at
// that moment (that is how a note is picked out of a chord).

// Notes starting this close together count as the same moment.
export const SAME_MOMENT_MS = 40;

// A note added near a lyric syllable starts on it (sung parts follow lyrics).
export const LYRIC_SNAP_MS = 350;

// Length of an added note when nothing in the song says how long it is.
export const DEFAULT_ADDED_MS = 500;
export const MIN_ADDED_MS = 80;

// The games shorten rests to this (extract-melodies.py), so playback here
// does too: a long wait for the tune (the band playing alone) is skipped.
export const MAX_REST_MS = 2500;

// Convert through the actual MIDI tempo map. The grid is measured in ticks,
// so a tempo change changes beat spacing without shifting the beat count.
function tempoMap(tempos) {
  const result = [[0, 500000]];
  for (const [tick, micros] of tempos || []) {
    if (tick < 0 || micros <= 0) continue;
    if (tick === 0) result[0] = [0, micros];
    else result.push([tick, micros]);
  }
  return result.sort((a, b) => a[0] - b[0]);
}

export function msToTick(ms, division, tempos) {
  const changes = tempoMap(tempos);
  let tick = 0, elapsed = 0, micros = 500000;
  for (const [next, tempo] of changes) {
    const duration = (next - tick) * micros / division / 1000;
    if (elapsed + duration >= ms) break;
    elapsed += duration;
    tick = next;
    micros = tempo;
  }
  // Apply an initial tempo even when ms is exactly zero.
  if (tick === 0) micros = changes[0][1];
  return tick + Math.max(0, ms - elapsed) * division * 1000 / micros;
}

export function tickToMs(target, division, tempos) {
  let tick = 0, elapsed = 0, micros = 500000;
  for (const [next, tempo] of tempoMap(tempos)) {
    if (next > target) break;
    elapsed += (next - tick) * micros / division / 1000;
    tick = next;
    micros = tempo;
  }
  return elapsed + Math.max(0, target - tick) * micros / division / 1000;
}

// subdivisions = 4 means sixteenth notes (four per quarter-note beat).
export function snapToGrid(ms, division, tempos, subdivisions) {
  if (!subdivisions) return Math.max(0, Math.round(ms));
  const grid = division / subdivisions;
  const tick = Math.max(0, Math.round(msToTick(Math.max(0, ms), division, tempos) / grid) * grid);
  return Math.round(tickToMs(tick, division, tempos));
}

// Add a new independent note, leaving every existing note in place. Its
// position uses the same grid as dragging; its initial length is one beat.
// Starting at a precise unsnapped time is possible when the grid is off.
export function addGridNote(state, pitch, time, { division, tempos, subdivisions }) {
  if (!Number.isInteger(pitch) || pitch < 12 || pitch > 103 || !Number.isFinite(time)) return null;
  const start = Math.min(86399998, snapToGrid(time, division, tempos, subdivisions));
  const beatEnd = tickToMs(msToTick(start, division, tempos) + division, division, tempos);
  const end = Math.min(86399999, Math.max(start + 1, Math.round(beatEnd)));
  const note = { s: start, e: end, n: pitch };
  return { state: { kept: new Set(state.kept), added: [...state.added, note] }, start, end };
}

// Step entry on a piano key advances by the current grid, or a beat if off.
export function nextGridStep(start, division, tempos, subdivisions) {
  const step = division / (subdivisions || 1);
  const current = msToTick(start, division, tempos);
  let next = Math.floor(current / step) * step + step;
  // Integer millisecond timestamps can lie just below their exact grid tick.
  // Always advance past the current displayed millisecond.
  while (Math.round(tickToMs(next, division, tempos)) <= start) next += step;
  return Math.round(tickToMs(next, division, tempos));
}

// An edited source note becomes a handmade note in the tune; the original
// MIDI and all other notes stay untouched. This also makes undo reversible.
export function editTuneNote(notes, state, hit, replacement) {
  const kept = new Set(state.kept);
  const added = state.added.map((note) => ({ ...note }));
  if (hit.i !== undefined) {
    if (!kept.has(hit.i)) return state;
    kept.delete(hit.i);
    added.push({ ...replacement });
  } else if (hit.a !== undefined && added[hit.a]) {
    added[hit.a] = { ...replacement };
  } else return state;
  return { kept, added };
}

// Key Games packs accept MIDI pitches 12 through 103. Constrain edits before
// they reach save/export so dragging cannot create a note that will be rejected.
export function editPitch(pitch, delta, low, high) {
  const min = Math.max(12, low);
  const max = Math.min(103, high);
  if (min > max) return Math.max(12, Math.min(103, pitch + delta));
  return Math.max(min, Math.min(max, pitch + delta));
}

// Sorted, unique values.
export function uniqueSorted(values) {
  return [...new Set(values)].sort((a, b) => a - b);
}

// Index of the first value >= t in a sorted array.
export function lowerBound(sorted, t) {
  let lo = 0;
  let hi = sorted.length;
  while (lo < hi) {
    const mid = (lo + hi) >> 1;
    if (sorted[mid] < t) lo = mid + 1;
    else hi = mid;
  }
  return lo;
}

export function nearest(sorted, t) {
  if (sorted.length === 0) return null;
  const i = lowerBound(sorted, t);
  if (i === 0) return sorted[0];
  if (i === sorted.length) return sorted[i - 1];
  return t - sorted[i - 1] <= sorted[i] - t ? sorted[i - 1] : sorted[i];
}

// First value after t (strictly later), or null.
export function nextAfter(sorted, t) {
  const i = lowerBound(sorted, t + 1);
  return i < sorted.length ? sorted[i] : null;
}

// Start times notes may snap to: the song's own note starts in the parts
// shown (hidden parts, like drums, are left out so a hi-hat does not count).
export function onsetTimes(notes, hidden = new Set()) {
  return uniqueSorted(notes.filter((n) => !hidden.has(n[3])).map((n) => n[0]));
}

// Where a note placed at t starts: on a lyric syllable if one is close,
// otherwise on the nearest note start, otherwise at t itself.
export function snapStart(t, onsets, lyrics) {
  const syllable = nearest(lyrics, t);
  if (syllable !== null && Math.abs(syllable - t) <= LYRIC_SNAP_MS) return syllable;
  const onset = nearest(onsets, t);
  return onset === null ? Math.round(t) : onset;
}

// The tune, in time order: [{s, e, n, i}] with i the file note index, or
// null for an added note (then a is its index in added).
export function tuneNotes(notes, kept, added) {
  const tune = [];
  for (const i of kept) {
    const [s, e, n] = notes[i];
    tune.push({ s, e, n, i, a: null });
  }
  added.forEach((note, a) => tune.push({ s: note.s, e: note.e, n: note.n, i: null, a }));
  return tune.sort((x, y) => x.s - y.s || y.n - x.n);
}

function sameMoment(a, b) {
  return Math.abs(a - b) <= SAME_MOMENT_MS;
}

// The tune without anything at time t.
function clearMoment(notes, state, t) {
  return {
    kept: new Set([...state.kept].filter((i) => !sameMoment(notes[i][0], t))),
    added: state.added.filter((note) => !sameMoment(note.s, t)),
  };
}

export function keepNote(notes, state, i) {
  const cleared = clearMoment(notes, state, notes[i][0]);
  cleared.kept.add(i);
  return cleared;
}

export function dropNote(state, i) {
  const kept = new Set(state.kept);
  kept.delete(i);
  return { kept, added: state.added };
}

export function removeAdded(state, a) {
  return { kept: state.kept, added: state.added.filter((_, index) => index !== a) };
}

// Tap on a file note: keep it, or drop it if it is already in the tune.
export function toggleNote(notes, state, i) {
  return state.kept.has(i) ? dropNote(state, i) : keepNote(notes, state, i);
}

// Add [pitch] near time t. The start snaps to a lyric syllable or a note
// start. If the song has that very note there, it is kept instead (a real
// note beats a made-up one). An added note lasts until the next tune note or
// syllable, and no longer than the longest note starting with it (the chord
// it sits on). Parts in [hidden] (drums) are not looked at. Returns
// {state, start, end}.
export function addNote(notes, state, pitch, t, { onsets, lyrics, hidden = new Set() }) {
  const start = snapStart(t, onsets, lyrics);
  const shown = (n) => !hidden.has(n[3]) && sameMoment(n[0], start);
  const real = notes.findIndex((n) => n[2] === pitch && shown(n));
  if (real >= 0) {
    return { state: keepNote(notes, state, real), start: notes[real][0], end: notes[real][1] };
  }
  const cleared = clearMoment(notes, state, start);
  let end = start + DEFAULT_ADDED_MS;
  const under = notes.filter(shown);
  if (under.length > 0) end = Math.max(...under.map((n) => n[1]));
  const tuneStarts = uniqueSorted(tuneNotes(notes, cleared.kept, cleared.added).map((n) => n.s));
  for (const next of [nextAfter(tuneStarts, start), nextAfter(lyrics, start)]) {
    if (next !== null) end = Math.min(end, next);
  }
  end = Math.max(end, start + MIN_ADDED_MS);
  const added = [...cleared.added, { s: start, e: end, n: pitch }];
  return { state: { kept: cleared.kept, added }, start, end };
}

// Where the cursor goes after a note is entered at [start] while stopped, so
// the next key press lands on the next syllable (or note start).
export function nextStep(start, onsets, lyrics) {
  const source = lyrics.length > 0 ? lyrics : onsets;
  const next = nextAfter(source, start + SAME_MOMENT_MS);
  return next === null ? start : next;
}

// Keep a whole part: its highest note at each moment.
export function keepPart(notes, state, part) {
  const indices = notes
    .map((n, i) => i)
    .filter((i) => notes[i][3] === part)
    .sort((a, b) => notes[a][0] - notes[b][0] || notes[b][2] - notes[a][2]);
  let next = state;
  let last = null;
  for (const i of indices) {
    if (last !== null && sameMoment(notes[i][0], last)) continue;
    next = keepNote(notes, next, i);
    last = notes[i][0];
  }
  return next;
}

export function dropPart(notes, state, part) {
  return { kept: new Set([...state.kept].filter((i) => notes[i][3] !== part)), added: state.added };
}

// How far to jump ahead when nothing sounds from [quietFrom] until the next
// note at [nextStart]: 0 when the wait is short enough to just wait.
export function restSkip(quietFrom, nextStart) {
  return Math.max(0, nextStart - quietFrom - MAX_REST_MS);
}
// Compare only onsets both drafts hear. A gap can mean a different phrase
// or accompaniment choice, so it is not proof that a note is missing.
export function draftDifferences(before, after, tolerance = 60) {
  const disputed = [];
  let index = 0;
  for (const { s, n } of after) {
    while (index + 1 < before.length && Math.abs(before[index + 1].s - s) <= Math.abs(before[index].s - s)) {
      index++;
    }
    const other = before[index];
    if (other && Math.abs(other.s - s) <= tolerance && other.n !== n) disputed.push(s);
  }
  return [...new Set(disputed)];
}

import assert from 'node:assert/strict';
import test from 'node:test';
import { activeNotesAt, makeResponse, noteName, PerformanceTimeline, pieces } from './music.ts';

test('three original pieces contain ordered, bounded, playable two-hand events', () => {
  assert.equal(pieces.length, 3);
  assert.equal(new Set(pieces.map((piece) => piece.id)).size, 3);
  for (const piece of pieces) {
    assert.match(piece.composer, /原创/);
    assert.ok(piece.duration > 30 && piece.duration < 65);
    assert.ok(piece.notes.length > 70);
    assert.equal(new Set(piece.notes.map((note) => note.id)).size, piece.notes.length);
    assert.deepEqual(new Set(piece.notes.map((note) => note.hand)), new Set(['left', 'right']));
    let previous = -1;
    for (const note of piece.notes) {
      assert.ok(Number.isInteger(note.midi) && note.midi >= 21 && note.midi <= 108);
      assert.ok(note.time >= previous);
      assert.ok(note.duration > 0 && note.time + note.duration <= piece.duration);
      assert.ok(note.velocity > 0 && note.velocity <= 1);
      previous = note.time;
    }
  }
});

test('rendered key activity has exact start and release boundaries', () => {
  const notes = [{ id: 'n', midi: 60, time: 1, duration: 0.5, velocity: 0.6, hand: 'right' as const }];
  assert.deepEqual(activeNotesAt(notes, 0.999), []);
  assert.equal(activeNotesAt(notes, 1).length, 1);
  assert.equal(activeNotesAt(notes, 1.499).length, 1);
  assert.deepEqual(activeNotesAt(notes, 1.5), []);
  assert.deepEqual(activeNotesAt(notes, Number.NaN), []);
  assert.deepEqual(activeNotesAt(notes, Infinity), []);
});

test('pause holds time, resume excludes the paused interval, duplicate play is inert', () => {
  const timeline = new PerformanceTimeline(60);
  timeline.play(10);
  assert.equal(timeline.position(13), 3);
  timeline.play(13);
  assert.equal(timeline.position(14), 4);
  timeline.pause(14);
  assert.equal(timeline.position(99), 4);
  timeline.play(100);
  assert.equal(timeline.position(103), 7);
});

test('rate changes preserve musical position and affect only subsequent elapsed time', () => {
  const timeline = new PerformanceTimeline(60);
  timeline.play(0);
  timeline.setRate(0.5, 8);
  assert.equal(timeline.position(8), 8);
  assert.equal(timeline.position(12), 10);
  timeline.setRate(1.25, 12);
  assert.equal(timeline.position(16), 15);
  timeline.pause(16);
  timeline.setRate(1, 40);
  assert.equal(timeline.position(50), 15);
  timeline.play(60);
  assert.equal(timeline.position(62), 17);
});

test('seek while playing resets the anchor, restart and end replay are deterministic', () => {
  const timeline = new PerformanceTimeline(10);
  timeline.play(20);
  timeline.seek(4, 22);
  assert.equal(timeline.position(24), 6);
  timeline.seek(0, 24);
  assert.equal(timeline.position(25), 1);
  assert.equal(timeline.position(200), 10);
  timeline.pause(200);
  assert.equal(timeline.position(201), 10);
  timeline.play(202);
  assert.equal(timeline.position(203), 1);
});

test('invalid controls cannot corrupt transport state', () => {
  const timeline = new PerformanceTimeline(10);
  timeline.seek(-100, 0);
  assert.equal(timeline.position(0), 0);
  timeline.seek(100, 0);
  assert.equal(timeline.position(0), 10);
  timeline.seek(NaN, 0);
  timeline.seek(4, Infinity);
  assert.equal(timeline.position(0), 10);
  timeline.setRate(Infinity, 0);
  assert.equal(timeline.rate, 1);
  timeline.setRate(0, 0);
  assert.equal(timeline.rate, 0.5);
  timeline.setRate(4, 0);
  assert.equal(timeline.rate, 1.25);
  timeline.play(NaN);
  assert.equal(timeline.playing, false);
  const empty = new PerformanceTimeline(NaN);
  empty.play(0);
  assert.equal(empty.playing, false);
  assert.equal(empty.position(5), 0);
});

test('response is a delayed bounded phrase for every playable user key', () => {
  for (let midi = 21; midi <= 108; midi += 1) {
    const notes = makeResponse(midi, 12.65);
    assert.equal(notes.length, 6);
    assert.equal(notes[0].time, 12.65);
    assert.equal(new Set(notes.map((note) => note.id)).size, 6);
    assert.ok(notes.every((note) => note.midi >= 21 && note.midi <= 108));
    assert.ok(notes.every((note) => note.time >= 12.65 && note.duration > 0));
    assert.deepEqual(activeNotesAt(notes, 12.64), []);
  }
  assert.deepEqual(makeResponse(NaN, 0), []);
  assert.deepEqual(makeResponse(60, Infinity), []);
});

test('piano pitch labels include the complete A0–C8 keyboard', () => {
  assert.equal(noteName(21), 'A0');
  assert.equal(noteName(60), 'C4');
  assert.equal(noteName(61), 'C♯4');
  assert.equal(noteName(108), 'C8');
});

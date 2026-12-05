import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { createElement } from 'react';
import { renderToString } from 'react-dom/server';
import { createServer } from 'vite';
import { usePerformance } from './runtime/usePerformance.ts';
import {
  activeNotesAt, measureAt, noteName, noteRelease, noteSoundOff, pedalAt,
  PerformanceTimeline, pieces, scheduledNote, soundingNotesAt, tempoAt, type NoteEvent, type Piece,
} from './music.ts';
import { PianoAudio, samplePlaybackRatio, selectPianoSample } from './runtime/PianoAudio.ts';
import bank from '../public/assets/audio/salamander/manifest.json' with { type: 'json' };

const piece = pieces[0];
const close = (actual: number, expected: number) => assert.ok(Math.abs(actual - expected) < 1e-8);

test('the complete native plan preserves real score identity, voices and chronological events', () => {
  assert.equal(pieces.length, 1);
  assert.equal(piece.composer, 'Erik Satie');
  assert.equal(piece.source.license, 'CC0 1.0');
  assert.equal(piece.source.order, 'performed');
  assert.equal(piece.notes.length, 469);
  assert.equal(new Set(piece.notes.map((note) => note.id)).size, 469);
  assert.deepEqual(new Set(piece.notes.map((note) => note.voice)), new Set([1, 5, 6, 7]));
  assert.ok(piece.duration > 195 && piece.duration < 205);
  assert.deepEqual(piece.source.unplannedFingerings, {});
  assert.deepEqual(piece.source.presentationIssues, {});
  assert.deepEqual(piece.source.releaseIssues, {});
  let previous = -1;
  for (const note of piece.notes) {
    assert.ok(Number.isInteger(note.midi) && note.midi >= 21 && note.midi <= 108);
    assert.equal(note.occurrenceID, note.id);
    close(note.time - piece.leadInSeconds, note.nativeTime!);
    assert.ok(note.sourceID);
    assert.equal(note.measure, Number(note.sourceID!.split(':')[2]));
    assert.ok(note.time >= previous);
    assert.ok(note.duration > 0);
    close(note.time + note.duration, note.release!);
    assert.ok(note.soundOff! >= note.release! && note.soundOff! < piece.duration);
    assert.ok(note.velocity > 0 && note.velocity <= 1);
    assert.ok(note.hand === 'left' || note.hand === 'right');
    assert.ok(Number.isInteger(note.finger) && note.finger! >= 1 && note.finger! <= 5);
    assert.ok(!note.presentationIssue && !note.unplannedReason);
    previous = note.time;
  }
});

test('one presentation lead-in exposes the first preparation without moving native score facts', () => {
  close(piece.leadInSeconds, .75);
  close(piece.notes[0].time, .75);
  close(piece.notes[0].nativeTime!, 0);
  close(piece.measures[0].time, .75);
  close(piece.tempos[0].time, .75);
  assert.deepEqual(activeNotesAt(piece.notes, 0), []);
  assert.deepEqual(soundingNotesAt(piece.notes, .749), []);
  assert.equal(measureAt(piece, 0), undefined);
  assert.equal(pedalAt(piece.pedals, .749), 0);
  for (const rate of [.5, .75, 1, 1.25]) {
    const scheduled = scheduledNote(piece.notes[0], 0, 100, rate)!;
    close(scheduled.when, 100 + .75 / rate);
    close(scheduled.age, 0);
    const seek = scheduledNote(piece.notes[0], piece.notes[0].time, 100, rate)!;
    close(seek.when, 100);
    close(seek.age, 0);
    const timeline = new PerformanceTimeline(piece.duration);
    timeline.setRate(rate, 0);
    timeline.play(0);
    close(timeline.position(.75 / rate), .75);
    timeline.seek(0, 1);
    close(timeline.position(1), 0);
  }
});

test('the actual key renderer can complete the first press inside the shared lead-in', async () => {
  const server = await createServer({ logLevel: 'silent', server: { middlewareMode: true }, appType: 'custom' });
  try {
    const { keyDepression, prepareKeyMotion } = await server.ssrLoadModule('/src/scene/motion.ts');
    const first = piece.notes[0];
    const gate = prepareKeyMotion(piece.notes).get(first.occurrenceID ?? first.id);
    assert.ok(gate.pressStart > 0);
    close(keyDepression(first, 0, gate), 0);
    close(keyDepression(first, gate.pressStart, gate), 0);
    close(keyDepression(first, (gate.pressStart + first.time) / 2, gate), .5);
    close(keyDepression(first, first.time, gate), 1);
    close(scheduledNote(first, 0, 10, 1)!.when, 10 + first.time);
  } finally { await server.close(); }
});

test('performed measure order includes the repeat and the two real endings without inventing bars', () => {
  const expected = [...Array.from({ length: 39 }, (_, i) => i + 1),
    ...Array.from({ length: 31 }, (_, i) => i + 1),
    ...Array.from({ length: 8 }, (_, i) => i + 40)];
  assert.deepEqual(piece.measures.map((measure) => measure.number), expected);
  piece.measures.forEach((measure, index) => {
    assert.equal(measure.index, index);
    assert.equal(measure.occurrence, index);
    assert.equal(measure.beats, 3);
    assert.equal(measure.beatType, 4);
    assert.ok(measure.end > measure.time);
    if (index > 0) close(measure.time, piece.measures[index - 1].end);
    assert.equal(measureAt(piece, measure.time)?.index, index);
  });
  assert.equal(measureAt(piece, -1), undefined);
  assert.equal(measureAt(piece, NaN), undefined);
  assert.equal(measureAt(piece, piece.duration)?.number, 47);
});

test('native simultaneous fingering is unique and anatomically ordered in both hands', () => {
  const groups = new Map<string, NoteEvent[]>();
  for (const note of piece.notes) {
    const key = `${note.tick}:${note.hand}`;
    groups.set(key, [...groups.get(key) ?? [], note]);
  }
  for (const chord of groups.values()) {
    const sorted = [...chord].sort((a, b) => a.midi - b.midi);
    assert.equal(new Set(sorted.map((note) => note.finger)).size, sorted.length);
    for (let index = 1; index < sorted.length; index += 1) {
      assert.ok(sorted[0].hand === 'left'
        ? sorted[index - 1].finger! > sorted[index].finger!
        : sorted[index - 1].finger! < sorted[index].finger!);
    }
  }
});

test('the actual fourteen-semitone left-hand chords use the outer fingers', () => {
  const lowNotes = piece.notes.filter((note) => note.measure === 31 && note.midi === 48 && note.voice === 5);
  assert.equal(lowNotes.length, 2);
  for (const low of lowNotes) {
    const high = piece.notes.find((note) => note.time === low.time && note.midi === 62 && note.hand === 'left')!;
    assert.equal(low.finger, 5, 'a 188mm chord needs the little finger at the bass');
    assert.equal(high.finger, 1);
  }
});

test('physical contact never holds a repeated key or one finger on two keys at once', () => {
  let held: NoteEvent[] = [];
  for (const note of piece.notes) {
    held = held.filter((prior) => noteRelease(prior) > note.time + 1e-8);
    for (const prior of held) {
      assert.notEqual(prior.midi, note.midi, `overlapping physical key: ${prior.id} / ${note.id}`);
      if (prior.hand === note.hand)
        assert.notEqual(prior.finger, note.finger, `held finger reused: ${prior.id} / ${note.id}`);
    }
    held.push(note);
  }
});

test('pedal carries the early-released bass while the physical hand travels', () => {
  const bass = piece.notes[0];
  const chord = piece.notes.find((note) => note.measure === 1 && note.voice === 5)!;
  assert.ok(noteRelease(bass) < chord.time && noteSoundOff(bass) > noteRelease(chord));
  const time = noteRelease(bass) + .05;
  assert.equal(pedalAt(piece.pedals, time), 1);
  assert.ok(!activeNotesAt(piece.notes, time).includes(bass));
  assert.ok(soundingNotesAt(piece.notes, time).includes(bass));
  assert.equal(pedalAt(piece.pedals, piece.duration), 0);
  assert.equal(pedalAt(piece.pedals, NaN), 0);
  assert.equal(piece.pedals.length, 157);
  for (let index = 1; index < piece.pedals.length; index += 1)
    assert.ok(piece.pedals[index].time >= piece.pedals[index - 1].time);
});

test('authored physical releases leave verified mechanical preparation without shortening sound', () => {
  const byID = new Map(piece.notes.map((note) => [note.id, note]));
  let assisted = 0;
  for (const note of piece.notes) {
    close(note.release!, note.physicalRelease!);
    assert.ok(note.duration >= .035 - 1e-8);
    assert.ok(note.release! <= note.nativeRelease! + piece.leadInSeconds + 1e-8);
    assert.ok(noteSoundOff(note) >= note.nativeRelease! + piece.leadInSeconds - 1e-8);
    assert.ok(!note.releaseIssue);
    if (note.transferTargets?.length) {
      for (const id of note.transferTargets) {
        const target = byID.get(id)!;
        assert.ok(target);
        close(note.transferPreparationSeconds!, .125 + note.transferDistanceMeters! / 1.2);
        assert.ok(note.transferDistanceMeters! >= note.transferWristDistanceMeters!);
        assert.ok(target.time - note.release! >= note.transferPreparationSeconds! - 1e-8,
          `mechanical preparation missing: ${note.id} -> ${id}`);
      }
    }
    if (note.releaseSource === 'pedal-assisted-hand-transfer') {
      assisted += 1;
      assert.equal(pedalAt(piece.pedals, note.release!), 1);
      assert.ok(!piece.pedals.some((pedal) => pedal.time > note.release!
        && pedal.time < note.nativeRelease! + piece.leadInSeconds && pedal.value < .5));
    }
  }
  assert.ok(assisted > 0);
  const largeLeap = piece.notes.find((note) => note.transferTargets?.includes('P1:18:18:2:5:2@17'))!;
  assert.ok(largeLeap.transferWristDistanceMeters! > .5);
  assert.ok(largeLeap.transferPreparationSeconds! > .54, 'the measured 505 mm leap must not inherit a 120 ms cap');
  const geometry = piece.source.transferGeometry!;
  const evidence = readFileSync(new URL('../scores/' + geometry.file, import.meta.url));
  assert.equal(createHash('sha256').update(evidence).digest('hex'), geometry.sha256);
  assert.equal(geometry.averageTravelMetersPerSecond, 1.2);
});

test('pedal edits remain anchored to bar starts even when MusicXML begins with forward', () => {
  for (const measure of piece.measures) {
    const changes = piece.pedals.filter((event) => event.time >= measure.time && event.time < measure.end);
    assert.equal(changes[0]?.value, 0);
    assert.equal(changes[1]?.value, 1);
    assert.ok(changes[0].time - measure.time < .06, `pedal-up drifted in source bar ${measure.number}`);
    assert.ok(changes[1].time - measure.time < .15, `pedal-down drifted in source bar ${measure.number}`);
  }
});

test('the four authored rolled tenths have a real release/travel gap and a shared pedal tail', () => {
  for (const measure of [37, 45]) {
    const basses = piece.notes.filter((note) => note.measure === measure && note.voice === 7);
    assert.equal(basses.length, 2);
    for (const bass of basses) {
      const upper = piece.notes.find((note) => note.measure === measure && note.voice === 5
        && note.time > bass.time && note.time < bass.time + .45)!;
      assert.ok(upper);
      assert.ok(noteRelease(bass) < upper.time);
      assert.ok(upper.time - bass.time > .37 && upper.time - bass.time < .38);
      assert.equal(pedalAt(piece.pedals, bass.time), 1);
      close(noteSoundOff(bass), noteSoundOff(upper));
      assert.ok(upper.tick! > upper.writtenOnTick!);
    }
  }
});

test('tempo changes and exact key-release boundaries use the exported score clock', () => {
  assert.equal(piece.tempos.length, 22);
  assert.equal(tempoAt(piece, 0), 72);
  assert.equal(tempoAt(piece, piece.duration), 58);
  const note: NoteEvent = { id: 'n', midi: 60, time: 1, duration: .5, release: 1.5,
    soundOff: 2.5, velocity: .6, hand: 'right' };
  assert.deepEqual(activeNotesAt([note], .999), []);
  assert.equal(activeNotesAt([note], 1).length, 1);
  assert.equal(activeNotesAt([note], 1.499).length, 1);
  assert.deepEqual(activeNotesAt([note], 1.5), []);
  assert.equal(soundingNotesAt([note], 1.5).length, 1);
  assert.deepEqual(soundingNotesAt([note], 2.5), []);
  assert.deepEqual(activeNotesAt([note], Infinity), []);
});

test('the generated plan and displayed static PDF have traceable source bytes', () => {
  const source = readFileSync(new URL('../scores/satie-gymnopedie-1.performance.musicxml', import.meta.url));
  assert.equal(createHash('sha256').update(source).digest('hex'), piece.source.sha256);
  assert.ok(piece.source.nativePlanID.includes(piece.source.sha256));
  assert.equal(piece.scorePages?.length, 2);
  for (const path of piece.scorePages!) {
    const png = readFileSync(new URL('../public/' + path, import.meta.url));
    assert.equal(png.subarray(1, 4).toString(), 'PNG');
  }
  assert.ok(readFileSync(new URL('../public/' + piece.scorePDF, import.meta.url)).subarray(0, 5).equals(Buffer.from('%PDF-')));
});

test('sample bank licensing, all 120 asset checksums, and playable pitch coverage are complete', () => {
  assert.equal(bank.author, 'Alexander Holm');
  assert.equal(bank.license, 'CC BY 3.0');
  assert.equal(bank.samples.length, 120);
  for (const sample of bank.samples) {
    const bytes = readFileSync(new URL('../public/assets/audio/salamander/' + sample.file, import.meta.url));
    assert.equal(createHash('sha256').update(bytes).digest('hex'), sample.sha256);
    assert.ok(Number.isFinite(sample.tuneCents));
  }
  for (let midi = 21; midi <= 108; midi += 1) {
    for (let velocity = 1; velocity <= 127; velocity += 1) {
      const sample = selectPianoSample(midi, velocity / 127);
      assert.ok(Math.abs(sample.midi - midi) <= 1);
      assert.ok(sample.velocity >= 1 && sample.velocity <= 127);
      assert.ok(samplePlaybackRatio(midi, sample.midi, sample.tuneCents) > .85);
    }
  }
  assert.throws(() => selectPianoSample(NaN, .5), RangeError);
  assert.throws(() => selectPianoSample(20, .5), RangeError);
  assert.throws(() => selectPianoSample(60, Infinity), RangeError);
});

test('seek resumes a decaying sustained sample, and speed changes timing without changing pitch', () => {
  const note = piece.notes[0];
  const sample = selectPianoSample(note.midi, note.velocity);
  const pitch = samplePlaybackRatio(note.midi, sample.midi, sample.tuneCents);
  for (const rate of [.5, .75, 1, 1.25]) {
    const position = note.time + 1;
    const timing = scheduledNote(note, position, 100, rate)!;
    close(timing.when, 100);
    close(timing.age, 1 / rate);
    close(timing.duration, (noteSoundOff(note) - position) / rate);
    close(samplePlaybackRatio(note.midi, sample.midi, sample.tuneCents), pitch);
  }
  close(samplePlaybackRatio(72, 60, 0), 2);
  close(samplePlaybackRatio(60, 60, 100), 2 ** (1 / 12));
  assert.equal(scheduledNote(note, noteSoundOff(note), 100, 1), undefined);
  assert.equal(scheduledNote(note, 1, 100, 0), undefined);
  assert.equal(scheduledNote(note, NaN, 100, 1), undefined);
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
  timeline.setRate(.5, 8);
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

test('presentation follows historical rate anchors until the output device reaches each change', () => {
  const timeline = new PerformanceTimeline(60);
  timeline.play(0);
  timeline.setRate(.5, 2);
  timeline.setRate(1.25, 2.02);
  close(timeline.presentationPosition(1.96), 1.96);
  close(timeline.presentationPosition(1.98), 1.98);
  close(timeline.presentationPosition(2.01), 2.005);
  close(timeline.presentationPosition(2.03), 2.0225);
  close(timeline.presentationPosition(2.025), 2.0225); // Device timestamp jitter cannot reverse a key.
  close(timeline.presentationPosition(NaN), 2.0225);
  close(timeline.presentationPosition(2.08), 2.085);
  close(timeline.position(2.1), 2.11);
});

test('user pause drains only the already-rendered interval and resume excludes the silent gap', () => {
  const timeline = new PerformanceTimeline(60);
  timeline.play(10);
  close(timeline.presentationPosition(11.96), 1.96);
  timeline.pause(12);
  assert.equal(timeline.playing, false);
  close(timeline.presentationPosition(11.98), 1.98);
  close(timeline.presentationPosition(12), 2);
  close(timeline.presentationPosition(19.96), 2);
  timeline.setRate(.5, 20);
  timeline.play(20);
  close(timeline.presentationPosition(19.97), 2);
  close(timeline.presentationPosition(20.2), 2.1);
});

test('seek, replay, suspension, and a replacement audio context reset the presentation epoch', () => {
  const timeline = new PerformanceTimeline(10);
  timeline.play(10);
  close(timeline.presentationPosition(11.96), 1.96);
  timeline.seek(7, 12);
  close(timeline.presentationPosition(11.97), 7);
  close(timeline.presentationPosition(12.1), 7.1);
  timeline.seek(0, 12.2);
  close(timeline.presentationPosition(12.16), 0);
  close(timeline.presentationPosition(12.3), .1);
  timeline.pause(12.4, true);
  close(timeline.presentationPosition(12.35), .2);
  close(timeline.presentationPosition(20), .2);
  timeline.play(0); // An old closed AudioContext has been replaced.
  close(timeline.presentationPosition(0), .2);
  close(timeline.presentationPosition(.1), .3);
  timeline.seek(10, .2);
  timeline.pause(.2);
  timeline.play(.3);
  close(timeline.presentationPosition(.26), 0);
  close(timeline.presentationPosition(.4), .1);
});

test('rate-anchor pruning handles repeated changes inside the device buffer without losing a segment', () => {
  const timeline = new PerformanceTimeline(60);
  timeline.play(1);
  const expected = [{ at: 1, position: 0, rate: 1 }];
  for (let index = 1; index <= 200; index++) {
    const at = 1 + index * .005, prior = expected.at(-1)!;
    const next = { at, position: prior.position + (at - prior.at) * prior.rate,
      rate: index % 2 ? .5 : 1.25 };
    expected.push(next);
    timeline.setRate(next.rate, at);
    const output = at - .06;
    const segment = expected.findLast((anchor) => anchor.at <= output) ?? expected[0];
    close(timeline.presentationPosition(output), segment.position + Math.max(0, output - segment.at) * segment.rate);
  }
  const last = expected.at(-1)!;
  close(timeline.presentationPosition(last.at + .1), last.position + .1 * last.rate);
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
  assert.equal(timeline.rate, .5);
  timeline.setRate(4, 0);
  assert.equal(timeline.rate, 1.25);
  timeline.play(NaN);
  assert.equal(timeline.playing, false);
  const empty = new PerformanceTimeline(NaN);
  empty.play(0);
  assert.equal(empty.playing, false);
  assert.equal(empty.position(5), 0);
});

// Exercise the real hook and sampler against a deterministic Web Audio platform.
// These source scheduling assertions supplement, rather than replace, live browser audio checks.
class TestAudioParam {
  value = 1;
  events: { kind: string; value?: number; time: number }[] = [];
  setValueAtTime(value: number, time: number) { this.events.push({ kind: 'set', value, time }); return this; }
  linearRampToValueAtTime(value: number, time: number) { this.events.push({ kind: 'linear', value, time }); return this; }
  exponentialRampToValueAtTime(value: number, time: number) { this.events.push({ kind: 'exponential', value, time }); return this; }
  setTargetAtTime(value: number, time: number) { this.events.push({ kind: 'target', value, time }); return this; }
  cancelScheduledValues(time: number) { this.events.push({ kind: 'cancel', time }); return this; }
  cancelAndHoldAtTime(time: number) { this.events.push({ kind: 'hold', time }); return this; }
}
class TestAudioNode {
  gain = new TestAudioParam();
  buffer: unknown;
  connect(target: unknown) { return target; }
  disconnect() {}
}
class TestAudioSource extends TestAudioNode {
  playbackRate = new TestAudioParam();
  starts: { when: number; offset: number }[] = [];
  stops: number[] = [];
  onended: (() => void) | null = null;
  start(when = 0, offset = 0) { this.starts.push({ when, offset }); }
  stop(when = 0) { this.stops.push(when); }
}
class TestAudioContext {
  static instances: TestAudioContext[] = [];
  static sampleDuration = 12;
  static wallTime = 100000;
  currentTime = 0;
  baseLatency = 0;
  outputLatency = 0;
  outputTimestamp = { contextTime: 0, performanceTime: 0 };
  getOutputTimestamp() { return this.outputTimestamp; }
  state = 'suspended';
  sampleRate = 48000;
  destination = new TestAudioNode();
  sources: TestAudioSource[] = [];
  onstatechange: (() => void) | null = null;
  constructor() { TestAudioContext.instances.push(this); }
  createGain() { return new TestAudioNode(); }
  createConvolver() { return new TestAudioNode(); }
  createDynamicsCompressor() {
    return Object.assign(new TestAudioNode(), Object.fromEntries(
      ['threshold', 'knee', 'ratio', 'attack', 'release'].map((key) => [key, new TestAudioParam()])));
  }
  createBuffer(channels: number, length: number, sampleRate: number) {
    return { numberOfChannels: channels, duration: length / sampleRate,
      getChannelData: () => new Float32Array(length) };
  }
  createBufferSource() { const source = new TestAudioSource(); this.sources.push(source); return source; }
  async decodeAudioData() { return this.createBuffer(2, TestAudioContext.sampleDuration * this.sampleRate, this.sampleRate); }
  async resume() { this.state = 'running'; this.onstatechange?.(); }
  async close() { this.state = 'closed'; }
}
async function withAudioHarness(notes: NoteEvent[], run: (controls: ReturnType<typeof usePerformance>) => Promise<void>) {
  const descriptors = new Map(['AudioContext', 'document', 'fetch', 'performance'].map((key) =>
    [key, Object.getOwnPropertyDescriptor(globalThis, key)]));
  const mutablePieces = pieces as Piece[];
  const originals = [...mutablePieces];
  mutablePieces[0] = { ...originals[0], notes, leadInSeconds: 0, duration: 20, pedals: [], tempos: [], measures: [] };
  TestAudioContext.instances = [];
  TestAudioContext.sampleDuration = 12;
  TestAudioContext.wallTime = 100000;
  Object.defineProperties(globalThis, {
    AudioContext: { configurable: true, value: TestAudioContext },
    document: { configurable: true, value: { hidden: false } },
    fetch: { configurable: true, value: async () => new Response(new Uint8Array([1])) },
    performance: { configurable: true, value: { now: () => TestAudioContext.wallTime } },
  });
  let controls!: ReturnType<typeof usePerformance>;
  function Harness() { controls = usePerformance(); return null; }
  renderToString(createElement(Harness));
  try { await run(controls); }
  finally {
    controls.pause();
    mutablePieces.splice(0, mutablePieces.length, ...originals);
    for (const [key, descriptor] of descriptors) {
      if (descriptor) Object.defineProperty(globalThis, key, descriptor);
      else Reflect.deleteProperty(globalThis, key);
    }
  }
}
const sustainedTestNote: NoteEvent = { id: 'sustained', midi: 60, time: 0, duration: 4,
  release: 4, soundOff: 8, velocity: .5, hand: 'right' };

test('the real transport presents output time across a rate boundary, not the render-ahead position', async () => {
  await withAudioHarness([sustainedTestNote], async (controls) => {
    await controls.togglePlay();
    const context = TestAudioContext.instances[0];
    context.currentTime = 2;
    context.baseLatency = .01;
    context.outputLatency = .032;
    context.outputTimestamp = { contextTime: 1.96, performanceTime: 99995 };
    controls.setRate(.5);
    // 5 ms since the device timestamp, less the compressor's specified 6 ms pre-delay.
    close(controls.clock.current.time, 1.959);
    assert.equal(context.sources.length, 1);
    context.currentTime = 2.02;
    context.outputTimestamp = { contextTime: 1.98, performanceTime: 99995 };
    controls.setRate(1.25);
    close(controls.clock.current.time, 1.979);
    assert.equal(context.sources.length, 1);
  });
});

test('device timestamp conversion does not double-count latency and handles unavailable estimates', async () => {
  await withAudioHarness([], async () => {
    const audio = new PianoAudio();
    const context = TestAudioContext.instances[0];
    try {
      context.state = 'running';
      context.currentTime = 10;
      context.baseLatency = .01;
      context.outputLatency = .032;
      context.outputTimestamp = { contextTime: 9.9, performanceTime: 99995 };
      close(audio.presentationTime(), 9.899);
      context.outputLatency = .5;
      close(audio.presentationTime(), 9.899); // A valid timestamp already includes the device path.
      context.outputLatency = .032;
      for (const stamp of [
        { contextTime: 0, performanceTime: 0 },
        { contextTime: NaN, performanceTime: 99995 },
        { contextTime: 11, performanceTime: 99995 },
        { contextTime: 9.9, performanceTime: NaN },
        { contextTime: 9.9, performanceTime: 99000 },
        { contextTime: 9.9, performanceTime: 101000 },
      ]) {
        context.outputTimestamp = stamp;
        close(audio.presentationTime(), 9.952);
      }
      context.getOutputTimestamp = () => { throw new Error('route changed'); };
      close(audio.presentationTime(), 9.952);
      context.baseLatency = NaN;
      context.outputLatency = NaN;
      close(audio.presentationTime(), 9.994);
      context.currentTime = .003;
      close(audio.presentationTime(), 0);
      context.state = 'suspended';
      close(audio.presentationTime(), .003);
    } finally { audio.dispose(); }
  });
});

test('real controls distinguish user pause draining from immediate suspension and never restart paused output', async () => {
  await withAudioHarness([sustainedTestNote], async (controls) => {
    await controls.togglePlay();
    const context = TestAudioContext.instances[0];
    context.currentTime = 2;
    context.outputTimestamp = { contextTime: 1.96, performanceTime: 100000 };
    controls.pause();
    assert.equal(controls.clock.current.playing, false);
    close(controls.clock.current.time, 1.954);
    const stoppedSources = context.sources.length;
    context.currentTime = 2.1;
    context.outputTimestamp = { contextTime: 2.06, performanceTime: 100000 };
    controls.setRate(.75);
    close(controls.clock.current.time, 2);
    controls.seek(1);
    close(controls.clock.current.time, 1);
    controls.setRate(1.25);
    controls.restart();
    close(controls.clock.current.time, 0);
    assert.equal(context.sources.length, stoppedSources);
    await controls.togglePlay();
    close(controls.clock.current.time, 0); // New output has not reached the device yet.
    context.currentTime = 2.2;
    context.outputTimestamp = { contextTime: 2.16, performanceTime: 100000 };
    controls.suspend();
    close(controls.clock.current.time, .125);
    assert.equal(controls.clock.current.playing, false);
    const suspendedSources = context.sources.length;
    context.currentTime = 4;
    context.outputTimestamp = { contextTime: 3.96, performanceTime: 100000 };
    controls.setRate(.5);
    close(controls.clock.current.time, .125);
    controls.seek(.5);
    controls.restart();
    assert.equal(context.sources.length, suspendedSources);
    assert.equal(controls.clock.current.playing, false);
  });
});

test('an interrupted AudioContext ends a pending user-pause drain without restarting output', async () => {
  await withAudioHarness([sustainedTestNote], async (controls) => {
    await controls.togglePlay();
    const context = TestAudioContext.instances[0];
    context.currentTime = 2;
    context.outputTimestamp = { contextTime: 1.96, performanceTime: 100000 };
    controls.pause();
    close(controls.clock.current.time, 1.954);
    context.state = 'suspended';
    context.onstatechange?.();
    close(controls.clock.current.time, 2);
    assert.equal(controls.clock.current.playing, false);
    const count = context.sources.length;
    controls.setRate(.5);
    controls.restart();
    assert.equal(context.sources.length, count);
    assert.equal(controls.clock.current.playing, false);
  });
});

test('live rate changes preserve the existing sample source and its real elapsed age', async () => {
  await withAudioHarness([sustainedTestNote], async (controls) => {
    await controls.togglePlay();
    const context = TestAudioContext.instances[0];
    const source = context.sources[0];
    const pitch = source.playbackRate.value;
    context.currentTime = 2;
    controls.setRate(.5);
    assert.equal(context.sources.length, 1, 'a rate change must not recreate the already-sounding sample');
    assert.deepEqual(source.starts, [{ when: 0, offset: 0 }]);
    close(source.playbackRate.value, pitch);
    close(controls.clock.current.time, 1.994);
    close(controls.clock.current.rate, .5);
    context.currentTime = 3;
    controls.setRate(1.25);
    assert.equal(context.sources.length, 1);
    close(controls.clock.current.time, 2.497);
    close(source.stops.at(-1)!, 3 + (8 - 2.5) / 1.25 + .22 + (108 - 60) / 87 * .3 + .01);
    close(source.playbackRate.value, pitch);
  });
});

test('pause after a rate change freezes real sample age, including stale ended callbacks', async () => {
  await withAudioHarness([sustainedTestNote], async (controls) => {
    await controls.togglePlay();
    const context = TestAudioContext.instances[0];
    const original = context.sources[0];
    context.currentTime = 2;
    controls.setRate(.5);
    context.currentTime = 3;
    controls.pause();
    close(controls.clock.current.time, 2.497);
    context.currentTime = 10;
    controls.setRate(1.25);
    await controls.togglePlay();
    assert.equal(context.sources.length, 2);
    const resumed = context.sources[1];
    close(resumed.starts[0].offset, 3 * resumed.playbackRate.value);
    close(resumed.starts[0].when, 10);
    original.onended?.();
    context.currentTime = 10.3;
    controls.setRate(.75);
    assert.equal(context.sources.length, 2, 'an old ended callback must not discard the current occurrence');
    context.currentTime = 11;
    controls.pause();
    context.currentTime = 20;
    await controls.togglePlay();
    assert.equal(context.sources.length, 3);
    close(context.sources[2].starts[0].offset, 4 * context.sources[2].playbackRate.value);
  });
});

test('seek, restart, end replay and piece switch explicitly discard historical sample cursors', async () => {
  await withAudioHarness([sustainedTestNote], async (controls) => {
    await controls.togglePlay();
    const context = TestAudioContext.instances[0];
    context.currentTime = 2;
    controls.setRate(.5);
    controls.seek(2);
    close(context.sources.at(-1)!.starts[0].offset, 4 * context.sources.at(-1)!.playbackRate.value);
    controls.seek(1);
    close(context.sources.at(-1)!.starts[0].offset, 2 * context.sources.at(-1)!.playbackRate.value);
    controls.restart();
    close(context.sources.at(-1)!.starts[0].offset, 0);
    close(controls.clock.current.time, 0);
    controls.seek(20);
    controls.pause();
    context.currentTime = 10;
    await controls.togglePlay();
    close(context.sources.at(-1)!.starts[0].offset, 0);
    close(controls.clock.current.time, 0);
    (pieces as Piece[]).push({ ...pieces[0], id: 'another-piece',
      notes: [{ ...sustainedTestNote, midi: 64 }] });
    context.currentTime = 11;
    controls.selectPiece(1);
    assert.equal(controls.clock.current.playing, false);
    close(controls.clock.current.time, 0);
    await controls.togglePlay();
    close(context.sources.at(-1)!.starts[0].offset, 0);
  });
});

test('live rate changes cancel future attacks before they start and schedule each identity once', async () => {
  const future: NoteEvent = { ...sustainedTestNote, id: 'future', midi: 64,
    time: .1, duration: .2, release: .3, soundOff: .3 };
  await withAudioHarness([sustainedTestNote, future], async (controls) => {
    await controls.togglePlay();
    const context = TestAudioContext.instances[0];
    assert.equal(context.sources.length, 2);
    const first = context.sources[0];
    const oldFuture = context.sources[1];
    context.currentTime = .04;
    controls.setRate(.5);
    assert.equal(context.sources.length, 3);
    close(oldFuture.stops.at(-1)!, .04);
    close(context.sources[2].starts[0].when, .16);
    close(context.sources[2].starts[0].offset, 0);
    context.currentTime = .05;
    controls.setRate(1.25);
    assert.equal(context.sources.length, 4);
    close(context.sources[2].stops.at(-1)!, .05);
    close(context.sources[3].starts[0].when, .094);
    assert.equal(first.starts.length, 1);
    oldFuture.onended?.();
    context.currentTime = .055;
    controls.pause();
    close(context.sources[3].stops.at(-1)!, .055);
    context.currentTime = 10;
    await controls.togglePlay();
    assert.equal(context.sources.length, 6);
    close(context.sources[4].starts[0].offset, .055 * context.sources[4].playbackRate.value);
    close(context.sources[5].starts[0].offset, 0);
    close(context.sources[5].starts[0].when, 10.039);
  });
});

test('a naturally exhausted sample stays exhausted across rate and pause until an explicit restart', async () => {
  await withAudioHarness([{ ...sustainedTestNote, soundOff: 18 }], async (controls) => {
    TestAudioContext.sampleDuration = 1;
    await controls.togglePlay();
    const context = TestAudioContext.instances[0];
    context.currentTime = 2;
    context.sources[0].onended?.();
    controls.setRate(.5);
    assert.equal(context.sources.length, 1);
    context.currentTime = 3;
    controls.pause();
    context.currentTime = 10;
    await controls.togglePlay();
    assert.equal(context.sources.length, 1);
    controls.restart();
    assert.equal(context.sources.length, 2);
    close(context.sources[1].starts[0].offset, 0);
  });
});

test('cancelled startup and a hidden document cannot leak an attack, and explicit replay recovers', async () => {
  await withAudioHarness([sustainedTestNote], async (controls) => {
    const pending = controls.togglePlay();
    controls.pause();
    await pending;
    const context = TestAudioContext.instances[0];
    assert.equal(context.sources.length, 0);
    assert.equal(controls.clock.current.playing, false);
    Object.defineProperty(document, 'hidden', { configurable: true, value: true });
    await controls.togglePlay();
    assert.equal(context.sources.length, 0);
    assert.equal(controls.clock.current.playing, false);
    Object.defineProperty(document, 'hidden', { configurable: true, value: false });
    await controls.togglePlay();
    assert.equal(context.sources.length, 1);
    assert.equal(controls.clock.current.playing, true);
  });
});

test('a failed sample fetch is silent and a later user play retries the actual load path', async () => {
  await withAudioHarness([sustainedTestNote], async (controls) => {
    Object.defineProperty(globalThis, 'fetch', { configurable: true,
      value: async () => new Response(null, { status: 503 }) });
    await controls.togglePlay();
    const context = TestAudioContext.instances[0];
    assert.equal(context.sources.length, 0);
    assert.equal(controls.clock.current.playing, false);
    Object.defineProperty(globalThis, 'fetch', { configurable: true,
      value: async () => new Response(new Uint8Array([1])) });
    await controls.togglePlay();
    assert.equal(context.sources.length, 1);
    assert.equal(controls.clock.current.playing, true);
  });
});

test('pitch labels include the full A0–C8 keyboard', () => {
  assert.equal(noteName(21), 'A0');
  assert.equal(noteName(60), 'C4');
  assert.equal(noteName(61), 'C♯4');
  assert.equal(noteName(108), 'C8');
});

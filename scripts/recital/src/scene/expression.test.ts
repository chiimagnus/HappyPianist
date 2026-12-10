import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { Quaternion, Vector3, type Object3D, type Mesh } from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { PerformanceTimeline, pieces, type NoteEvent, type Piece } from '../music.ts';
import { ExpressionMotion, expressionLimits, prepareExpression, sampleExpression } from './expression.ts';

const piece = pieces[0];
const note = (id: string, time: number, midi = 60, duration = 1): NoteEvent => ({
  id, time, midi, duration, release: time + duration, soundOff: time + duration,
  nativeTime: time, nativeRelease: time + duration, velocity: .5, hand: 'right', staff: 1,
});
const fixture = (notes: NoteEvent[], extra: Partial<Piece> = {}): Piece => ({
  ...piece, id: 'expression-test', duration: 40, leadInSeconds: .75,
  notes, tempos: [{ time: .75, bpm: 72 }], measures: [], pedals: [], ...extra,
});
const plan = prepareExpression(piece);

test('all expression targets and transitions are traceable derived interpretation of the unchanged score', () => {
  const before = JSON.stringify(piece);
  const recreated = prepareExpression(piece);
  const ids = new Set(piece.notes.map((note) => note.id));
  assert.equal(recreated.interpretation, 'derived-performance-expression');
  assert.deepEqual(recreated.ignoredNoteIDs, []);
  assert.ok(recreated.focus.length > 100);
  assert.ok(recreated.cues.some((cue) => cue.kind === 'melody-gap'));
  assert.ok(recreated.cues.some((cue) => cue.kind === 'tempo-change'));
  assert.ok(recreated.cues.some((cue) => cue.kind === 'dynamic-change'));
  for (const point of recreated.focus) for (const id of point.noteIDs) assert.ok(ids.has(id));
  for (const cue of recreated.cues) {
    assert.ok(cue.start < cue.peak && cue.peak < cue.end);
    for (const id of cue.noteIDs) assert.ok(ids.has(id));
    if (cue.kind === 'tempo-change') assert.ok(piece.tempos[cue.tempoIndex!]);
    else assert.ok(cue.noteIDs.length > 0);
  }
  assert.equal(JSON.stringify(piece), before);
  assert.deepEqual(recreated, plan);
});

test('pedal-assisted short finger releases do not invent melodic rests or breaths', () => {
  const notes = [note('a', 1), note('b', 2), note('c', 3)];
  const normal = prepareExpression(fixture(notes));
  const shortFingers = prepareExpression(fixture(notes.map((n) => ({
    ...n, duration: .035, release: n.time + .035, physicalRelease: n.time + .035,
  }))));
  assert.equal(normal.cues.filter((cue) => cue.kind === 'melody-gap').length, 0);
  assert.deepEqual(shortFingers, normal);
  const withRest = prepareExpression(fixture([notes[0], note('after-rest', 5)]));
  const gap = withRest.cues.find((cue) => cue.kind === 'melody-gap')!;
  assert.deepEqual(gap.noteIDs, ['a', 'after-rest']);
  assert.ok(gap.start >= 2 && gap.peak < 5);
  assert.ok(sampleExpression(withRest, gap.peak).breath > .3);
});

test('a sustained upper voice retains gaze across accompaniment attacks and anticipates its next real target', () => {
  const first = note('melody-a', 1, 78, 4);
  const next = note('melody-b', 5, 69, 2);
  const bass = { ...note('bass', 3, 38), hand: 'left' as const, staff: 2 };
  const p = prepareExpression(fixture([first, bass, next]));
  assert.deepEqual(p.focus[1].noteIDs, ['melody-a']);
  assert.deepEqual(sampleExpression(p, 4.58).focus, p.focus[2].position);
  assert.notDeepEqual(p.focus[0].position, p.focus[2].position);
});


test('performing-hand reassignment cannot change known staff roles or steal a sustained melody', () => {
  const melody = note('melody', 1, 78, 4);
  const accompaniment = { ...note('accompaniment', 3, 62), hand: 'left' as const, staff: 2 };
  const next = note('next-melody', 6, 74);
  const original = fixture([melody, accompaniment, next]);
  const reassigned = fixture([melody, { ...accompaniment, hand: 'right' }, next]);
  assert.deepEqual(prepareExpression(reassigned), prepareExpression(original));
  assert.deepEqual(prepareExpression(reassigned).focus[1].noteIDs, ['melody']);
  // Real score property: physical hand labels do not change the notated musical role.
  const differentHands: Piece = { ...piece, notes: piece.notes.map((n) => ({
    ...n, hand: n.hand === 'left' ? 'right' : 'left',
  })) };
  assert.deepEqual(prepareExpression(differentHands), prepareExpression(piece));
});

test('right-hand melody fallback is used only when the piece lacks valid staff metadata', () => {
  const upper = { ...note('unknown-staff-upper', 1, 78, 4), staff: undefined };
  const lower = { ...note('unknown-staff-lower', 3, 38), staff: undefined, hand: 'left' as const };
  const missing = prepareExpression(fixture([upper, lower]));
  assert.deepEqual(missing.focus[1].noteIDs, ['unknown-staff-upper']);
  const knownLowerStaff = prepareExpression(fixture([
    { ...upper, staff: 2 }, { ...lower, staff: 2 },
  ]));
  assert.deepEqual(knownLowerStaff.focus[1].noteIDs, ['unknown-staff-lower']);
});

test('full-score samples and every event boundary remain finite, bounded and continuous', () => {
  const boundaries = [
    ...plan.focus.map((point) => point.time), plan.firstOnset, plan.tailStart, plan.duration,
    ...plan.cues.flatMap((cue) => [cue.start, cue.peak, cue.end]),
    ...plan.blinks.flatMap((blink) => [blink.start, blink.closed, blink.reopen, blink.end]),
  ];
  for (let time = 0; time <= piece.duration; time += 1 / 120) {
    const frame = sampleExpression(plan, time);
    for (const value of Object.values(frame)) {
      if (typeof value === 'number') assert.ok(Number.isFinite(value));
      if (Array.isArray(value)) assert.ok(value.every(Number.isFinite));
    }
    for (const name of ['attention', 'energy', 'breath', 'blink'] as const)
      assert.ok(frame[name] >= 0 && frame[name] <= 1, name);
    for (const name of ['pelvisRise', 'spinePitch', 'chestPitch', 'chestRoll', 'brow', 'jaw'] as const)
      assert.ok(Math.abs(frame[name]) <= expressionLimits[name] + 1e-12, name);
  }
  for (const boundary of boundaries.filter((time) => time > 1e-4 && time < piece.duration - 1e-4)) {
    const a = sampleExpression(plan, boundary - 1e-5), b = sampleExpression(plan, boundary + 1e-5);
    for (const name of ['pelvisRise', 'spinePitch', 'chestPitch', 'chestRoll', 'brow', 'jaw'] as const)
      assert.ok(Math.abs(a[name] - b[name]) < 1e-5, name + '@' + boundary);
    assert.ok(Math.abs(a.blink - b.blink) < .001);
    assert.ok(new Vector3(...a.focus!).distanceTo(new Vector3(...b.focus!)) < .0001);
  }
});

test('blinks occur only in verified attack-free cue intervals, with no recurring idle timer', () => {
  assert.ok(plan.blinks.length > 5);
  for (const blink of plan.blinks) {
    assert.ok(plan.cues[blink.cueIndex]);
    assert.ok(blink.start < blink.closed && blink.closed < blink.reopen && blink.reopen < blink.end);
    assert.equal(piece.notes.filter((note) => blink.start <= note.time && note.time <= blink.end).length, 0);
  }
  const held = prepareExpression(fixture([note('long-hold', 1, 60, 35)]));
  assert.equal(held.cues.length, 1);
  for (const seconds of [5, 10, 17, 23, 31])
    assert.deepEqual(sampleExpression(held, seconds), sampleExpression(held, 5));
  const none = prepareExpression(fixture([]));
  for (const seconds of [0, 1, 10, 39]) assert.deepEqual(sampleExpression(none, seconds), sampleExpression(none, 0));
});

test('velocity and actual tempo transitions change effort smoothly without a beat oscillator', () => {
  const quiet = prepareExpression(fixture([{ ...note('quiet', 1, 60, 35), velocity: .2 }]));
  const loud = prepareExpression(fixture([{ ...note('loud', 1, 60, 35), velocity: .8 }]));
  assert.ok(sampleExpression(loud, 10).energy > sampleExpression(quiet, 10).energy);
  assert.ok(sampleExpression(loud, 10).brow > sampleExpression(quiet, 10).brow);
  const slowing = prepareExpression(fixture([note('held', 1, 60, 35)], {
    tempos: [{ time: 1, bpm: 72 }, { time: 8, bpm: 72, endTime: 10, endBPM: 56 }],
  }));
  const cue = slowing.cues.find((cue) => cue.kind === 'tempo-change')!;
  const at = sampleExpression(slowing, cue.peak);
  assert.ok(at.tempoChange < 0 && at.breath > 0);
  assert.equal(sampleExpression(slowing, cue.end + 1).tempoChange, 0);
  assert.equal(sampleExpression(slowing, 4).tempoChange, 0);
});

test('seek, repeat, pause and every supported rate produce the same pose for the same presentation time', () => {
  const times = [0, .4, .75, 17.6, 59.44887955182074, 110.3, 197.5, piece.duration];
  const expected = times.map((time) => sampleExpression(plan, time));
  for (const rate of [.5, .75, 1, 1.25]) {
    const timeline = new PerformanceTimeline(piece.duration);
    timeline.setRate(rate, 0);
    timeline.play(1);
    for (const index of [7, 3, 5, 1, 6, 0, 4, 2]) {
      timeline.seek(times[index], 100 + index);
      assert.deepEqual(sampleExpression(plan, timeline.presentationPosition(100 + index)), expected[index]);
    }
    timeline.pause(120, true);
    const frame = sampleExpression(plan, timeline.presentationPosition(120));
    assert.deepEqual(sampleExpression(plan, timeline.presentationPosition(180)), frame);
  }
});

test('invalid time and unsupported geometry cannot produce NaN motion or silently invent key positions', () => {
  for (const time of [-1, NaN, Infinity, -Infinity, piece.duration + 1]) {
    const frame = sampleExpression(plan, time);
    assert.equal(frame.focus, undefined);
    assert.equal(frame.attention, 0);
    assert.equal(frame.blink, 0);
  }
  const p = prepareExpression(fixture([note('outside-keyboard', 1, 120), { ...note('bad-time', 2), time: NaN }]));
  assert.deepEqual(p.ignoredNoteIDs, ['outside-keyboard', 'bad-time']);
  assert.equal(sampleExpression(p, 3).focus, undefined);
});

async function actualPerformer() {
  const raw = await readFile(new URL('../../public/assets/r1/performer.glb', import.meta.url));
  const jsonLength = raw.readUInt32LE(12);
  const document = JSON.parse(raw.subarray(20, 20 + jsonLength).toString());
  // Keep the actual skins, skeleton, geometry, and morphs; only image-dependent materials are omitted.
  document.materials = (document.materials ?? []).map((material: { name?: string }) => ({ name: material.name }));
  delete document.images; delete document.textures; delete document.samplers;
  const json = Buffer.from(JSON.stringify(document));
  const padded = Buffer.alloc(Math.ceil(json.length / 4) * 4, 32);
  json.copy(padded);
  const binary = raw.subarray(20 + jsonLength);
  const header = Buffer.alloc(20);
  header.writeUInt32LE(0x46546c67, 0); header.writeUInt32LE(2, 4);
  header.writeUInt32LE(20 + padded.length + binary.length, 8);
  header.writeUInt32LE(padded.length, 12); header.writeUInt32LE(0x4e4f534a, 16);
  const result = Buffer.concat([header, padded, binary]);
  const buffer = result.buffer.slice(result.byteOffset, result.byteOffset + result.byteLength);
  return (await new GLTFLoader().parseAsync(buffer, '')).scene;
}

test('actual performer rig applies bounded head/eye/face motion without changing limb local transforms or pelvic X', async () => {
  const actor = await actualPerformer();
  const expression = new ExpressionMotion(actor, piece);
  const immutable = new Map<Object3D, number[]>();
  const rotationRest = new Map<Object3D, Quaternion>();
  actor.traverse((node) => {
    if (/^(upperarm|forearm|hand|thumb|index|middle|ring|little|thigh|shin|foot)_/.test(node.name))
      immutable.set(node, [...node.position, ...node.quaternion, ...node.scale]);
    if (/^(neck|head|eye_[lr])$/.test(node.name)) rotationRest.set(node, node.quaternion.clone().normalize());
  });
  assert.ok(immutable.size > 30);
  const pelvis = actor.getObjectByName('pelvis')!;
  pelvis.position.x = .083; // Preserve the motion solver's independently derived lateral reach.
  const snapshots: number[][] = [];
  for (const time of [18.6, 59.8, 5, 150, 18.6]) {
    expression.pose(time);
    actor.getObjectByName('spine')!.rotateX(-.2); // Actual assembly runs the reach solve between the two phases.
    for (const [node, rest] of rotationRest) node.quaternion.copy(rest);
    actor.updateMatrixWorld(true);
    const target = new Vector3(...sampleExpression(plan, time).focus!);
    const eyes = ['eye_l', 'eye_r'].map((name) => actor.getObjectByName(name)!);
    const gazeError = (eye: Object3D) => new Vector3(0, 1, 0)
      .applyQuaternion(eye.getWorldQuaternion(new Quaternion())).angleTo(
        target.clone().sub(eye.getWorldPosition(new Vector3())));
    const beforeGaze = eyes.map(gazeError);
    expression.look(time);
    eyes.forEach((eye, index) => assert.ok(gazeError(eye) < beforeGaze[index],
      eye.name + ' must turn its real +Y optical axis toward the same target'));
    assert.equal(pelvis.position.x, .083);
    for (const [node, transform] of immutable)
      assert.deepEqual([...node.position, ...node.quaternion, ...node.scale], transform, node.name);
    for (const [node, rest] of rotationRest) {
      const limit = node.name === 'neck' ? expressionLimits.neckAngle
        : node.name === 'head' ? expressionLimits.headAngle : expressionLimits.eyeAngle;
      assert.ok(node.quaternion.angleTo(rest) <= limit + 1e-7,
        node.name + ': ' + node.quaternion.angleTo(rest) + ' > ' + limit);
      assert.ok(Math.abs(node.quaternion.length() - 1) < 1e-7);
    }
    actor.traverse((node) => {
      const mesh = node as Mesh;
      if (!mesh.morphTargetInfluences) return;
      assert.ok(mesh.morphTargetInfluences.every((value) => value >= 0 && value <= 1));
    });
    snapshots.push([...rotationRest.keys()].flatMap((node) => node.quaternion.toArray()));
  }
  assert.deepEqual(snapshots[0], snapshots.at(-1));
  assert.notDeepEqual(snapshots[0], snapshots[1]);
});

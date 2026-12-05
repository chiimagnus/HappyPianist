import test from 'node:test';
import assert from 'node:assert/strict';
import { Matrix4, Quaternion, Vector3 } from 'three';
import { measureObservedJointMotion, type ObservedMotion } from './observed-motion.ts';

const matrix = (degrees: number, position = [0, 0, 0]) => new Matrix4().compose(
  new Vector3().fromArray(position), new Quaternion().setFromAxisAngle(new Vector3(0, 0, 1), degrees * Math.PI / 180),
  new Vector3(1, 1, 1));
const near = (actual: number, expected: number, tolerance = 1e-6) =>
  assert.ok(Math.abs(actual - expected) <= tolerance, `${actual} != ${expected}`);

// Synthetic matrices check measurement arithmetic, not an actual performer or anatomical envelope.
function fixture(bones: { name: string; parent: string }[], rows: {
  wallMS: number; music?: number; rate?: number; playing?: boolean; poses: Record<string, Matrix4>;
}[]): ObservedMotion {
  const channels = ['elapsedWallMS', 'musicSeconds', 'rate', 'playing', 'pedalDepth', 'renderFrame', 'cameraFov',
    ...bones.flatMap(bone => Array.from({ length: 16 }, (_, i) => bone.name + '.worldMatrix.' + i))];
  const columns = new Map(channels.map((name, i) => [name, i]));
  const values = new Float32Array(rows.length * channels.length);
  rows.forEach((row, index) => {
    const offset = index * channels.length;
    values.set([row.wallMS, row.music ?? row.wallMS / 1000, row.rate ?? 1, Number(row.playing ?? true), 0, index, 40], offset);
    bones.forEach((bone, i) => values.set(row.poses[bone.name].elements, offset + 7 + i * 16));
  });
  return {
    metadata: { frames: rows.length, stride: channels.length, bytes: values.byteLength, type: 'Float32', littleEndian: true,
      channels, bones, meshes: [], keys: [], sustain: 'sustain',
      provenance: { immutableSnapshot: false, manifestSHA256: '', stage: null, entry: '' } },
    values, columns, scalar: (frame, name) => values[frame * channels.length + columns.get(name)!],
    hashes: { metadata: 'synthetic-measurement-fixture', poses: 'synthetic-measurement-fixture' },
  };
}

const rootBone = [{ name: 'root', parent: 'armature' }];

test('recorded joint motion separates parent rotation from local joint rotation', () => {
  const start = matrix(0), end = matrix(90), child = matrix(0, [1, 0, 0]);
  const recording = fixture([...rootBone, { name: 'child', parent: 'root' }], [
    { wallMS: 0, poses: { root: start, child: start.clone().multiply(child) } },
    { wallMS: 500, poses: { root: end, child: end.clone().multiply(child) } },
  ]);
  const result = measureObservedJointMotion(recording);
  const root = result.joints[0], joint = result.joints[1];
  assert.equal(root.rotationBasis, 'world-parent-unrecorded');
  assert.equal(joint.rotationBasis, 'recorded-parent-local');
  near(root.maximumAngularStep!.radians, Math.PI / 2);
  near(root.maximumAngularSpeed!.radiansPerSecond, Math.PI);
  near(joint.maximumAngularStep!.radians, 0);
  near(joint.maximumWorldSpeed!.metersPerSecond, Math.sqrt(2) / .5);
  assert.equal(result.adjacentPairs, 1);
});

test('recorded rotations use the short quaternion arc across the angle wrap', () => {
  const result = measureObservedJointMotion(fixture(rootBone, [
    { wallMS: 100, poses: { root: matrix(179) } },
    { wallMS: 350, poses: { root: matrix(-179) } },
  ]));
  near(result.joints[0].maximumAngularStep!.radians, 2 * Math.PI / 180);
  near(result.joints[0].maximumAngularSpeed!.radiansPerSecond, 8 * Math.PI / 180);
});

test('rate changes and seek-sized clock changes are retained with wall-time measurements', () => {
  const result = measureObservedJointMotion(fixture(rootBone, [
    { wallMS: 10, music: 1, rate: .5, playing: true, poses: { root: matrix(0) } },
    { wallMS: 260, music: 100, rate: 2, playing: false, poses: { root: matrix(45, [0, 0, .5]) } },
  ]));
  const speed = result.joints[0].maximumAngularSpeed!;
  near(speed.radiansPerSecond, Math.PI);
  near(result.joints[0].maximumWorldSpeed!.metersPerSecond, 2);
  assert.equal(speed.previousMusicSeconds, 1);
  assert.equal(speed.musicSeconds, 100);
  assert.equal(speed.previousRate, .5);
  assert.equal(speed.rate, 2);
  assert.equal(speed.previousPlaying, true);
  assert.equal(speed.playing, false);
});

test('a bounded review retains actual frame numbers and does not bridge the omitted range', () => {
  const recording = fixture(rootBone, [0, 80, 90].map((degrees, index) => ({
    wallMS: index * 100, poses: { root: matrix(degrees) },
  })));
  const result = measureObservedJointMotion(recording, 1, 3);
  assert.deepEqual(result.frameRange, [1, 3]);
  assert.equal(result.adjacentPairs, 1);
  assert.equal(result.joints[0].maximumAngularStep!.previousFrame, 1);
  assert.equal(result.joints[0].maximumAngularStep!.frame, 2);
  near(result.joints[0].maximumAngularStep!.radians, 10 * Math.PI / 180);
  const single = measureObservedJointMotion(recording, 2, 3);
  assert.equal(single.adjacentPairs, 0);
  assert.equal(single.joints[0].maximumAngularSpeed, null);
});

test('invalid frame ranges, missing bone channels and non-increasing wall time fail explicitly', () => {
  const recording = fixture(rootBone, [
    { wallMS: 100, poses: { root: matrix(0) } }, { wallMS: 100, poses: { root: matrix(1) } },
  ]);
  assert.throws(() => measureObservedJointMotion(recording), /wall time/);
  assert.throws(() => measureObservedJointMotion(recording, -1, 1), /frame range/);
  assert.throws(() => measureObservedJointMotion(recording, 1, 1), /frame range/);
  recording.columns.delete('root.worldMatrix.15');
  assert.throws(() => measureObservedJointMotion(recording), /matrix channels/);
});

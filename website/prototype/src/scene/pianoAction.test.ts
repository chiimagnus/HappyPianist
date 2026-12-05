import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';
import { BatchedMesh, Matrix4, Mesh, Vector3 } from 'three';
import { loadReviewGLB } from '../../tools/r1-assets/glb-for-review.ts';
import { bindDamperAction, type DamperGeometry } from './pianoAction.ts';

const directory = process.env.HP_PIANO_ASSET_DIR ?? fileURLToPath(new URL('../../public/assets/r1', import.meta.url));
const geometry = JSON.parse(readFileSync(path.join(directory, 'piano-geometry.json'), 'utf8')).dampers as DamperGeometry;
const loaded = await loadReviewGLB(readFileSync(path.join(directory, 'piano.glb')));
const make = () => {
  const piano = loaded.scene.clone(true);
  const action = bindDamperAction(piano, geometry);
  const depths = new Float32Array(88);
  const rest = geometry.action.map((spec) => spec.restPosition[1]);
  const heights = () => geometry.action.map((spec, i) => piano.getObjectByName(spec.node)!.position.y - rest[i]);
  return { piano, action, depths, heights };
};
const close = (a: number, b: number, context: string) => assert.ok(Math.abs(a-b) < 1e-6, `${context}: ${a} != ${b}`);

test('all 69 actual dampers respond independently; high treble has no invented dampers', () => {
  const { action, depths, heights } = make();
  try {
    for (let midi = 21; midi <= 108; midi++) {
      depths.fill(0); depths[midi-21] = 1;
      action.update(depths, 0);
      heights().forEach((height, i) => close(height, midi === i+21 ? geometry.lift : 0, `key ${midi}, damper ${i+21}`));
    }
  } finally { action.dispose(); }
});

test('pedal and held key combine without double lift; seeking and repeated release leave no stale state', () => {
  const { action, depths, heights } = make();
  try {
    depths[60-21] = 1;
    action.update(depths, 1);
    heights().forEach((height) => close(height, geometry.lift, 'full pedal'));
    action.update(depths, 0);
    heights().forEach((height, i) => close(height, i === 60-21 ? geometry.lift : 0, 'pedal released, key held'));
    depths.fill(0);
    action.update(depths, 0);
    heights().forEach((height) => close(height, 0, 'restart'));
    for (const keyDepth of [0, .25, .5, .75, 1, .5, 0, 1, 0]) {
      depths[60-21] = keyDepth;
      action.update(depths, 0);
      close(heights()[60-21], geometry.lift*Math.max(0,(keyDepth-geometry.keyLiftStart)/(1-geometry.keyLiftStart)), 'lever travel');
    }
    depths.fill(0);
    action.update(depths, (geometry.pedalLiftStart+geometry.pedalLiftEnd)/2);
    heights().forEach((height) => close(height, geometry.lift/2, 'partial pedal'));
  } finally { action.dispose(); }
});

test('batched vertices exactly follow the real authored meshes and remain inside conservative bounds', () => {
  const { piano, action, depths } = make();
  const batches: BatchedMesh[] = [];
  piano.traverse((node) => { if ((node as BatchedMesh).isBatchedMesh) batches.push(node as BatchedMesh); });
  assert.equal(batches.length, 3);
  assert.equal(batches.reduce((sum, batch) => sum+batch.instanceCount, 0), 207);
  const instance = new Matrix4(), world = new Matrix4();
  const actual = new Vector3(), expected = new Vector3();
  let checked = 0;
  try {
    // A transformed root catches accidental mixing of world and piano-local matrices.
    piano.position.set(.3, .2, -.4); piano.rotation.y = .31;
    for (const sustain of [0, .52, 1, 0]) {
      depths.forEach((_, i) => { depths[i] = (i%5)/4; });
      action.update(depths, sustain);
      piano.updateWorldMatrix(true, true);
      for (const batch of batches) for (let id = 0; id < batch.instanceCount; id++) {
        const mesh = piano.getObjectByName(batch.userData.damperInstances[id].sourceMesh) as Mesh;
        const range = batch.getGeometryRangeAt(batch.getGeometryIdAt(id), { vertexStart: 0, vertexCount: 0, reservedVertexCount: 0, indexStart: 0, indexCount: 0, reservedIndexCount: 0, start: 0, count: 0 });
        assert.ok(range);
        batch.getMatrixAt(id, instance);
        world.multiplyMatrices(batch.matrixWorld, instance);
        const source = mesh.geometry.attributes.position;
        for (let vertex = 0; vertex < source.count; vertex++) {
          actual.fromBufferAttribute(batch.geometry.attributes.position, range.vertexStart+vertex).applyMatrix4(world);
          expected.fromBufferAttribute(source, vertex).applyMatrix4(mesh.matrixWorld);
          assert.ok(actual.distanceTo(expected) < 1e-6, 'batched geometry deviates from actual damper');
          actual.fromBufferAttribute(batch.geometry.attributes.position, range.vertexStart+vertex).applyMatrix4(instance);
          assert.ok(batch.boundingBox!.clone().expandByScalar(1e-7).containsPoint(actual), 'moving surface escaped its render bounds');
          checked++;
        }
      }
    }
    assert.ok(checked > 10000);
  } finally { action.dispose(); }
  assert.ok(batches.every((batch) => batch.parent === null));
  piano.position.set(0,0,0); piano.rotation.set(0,0,0);
  const rebound = bindDamperAction(piano, geometry);
  rebound.update(new Float32Array(88), 0);
  rebound.dispose();
});

test('real damper head envelopes remain separate throughout independent vertical lifts', () => {
  loaded.scene.updateMatrixWorld(true);
  const heads = geometry.action.map((spec) => {
    let head: Mesh | undefined;
    loaded.scene.getObjectByName(spec.node)!.traverse((node) => {
      const mesh = node as Mesh;
      if (mesh.isMesh && !Array.isArray(mesh.material) && mesh.material.name === 'Ebony') head = mesh;
    });
    assert.ok(head);
    head.geometry.computeBoundingBox();
    const box = head.geometry.boundingBox!;
    return { midi: spec.midi, center: box.getCenter(new Vector3()).applyMatrix4(head.matrixWorld),
      half: box.getSize(new Vector3()).multiplyScalar(.5),
      axes: [new Vector3(1,0,0).transformDirection(head.matrixWorld), new Vector3(0,0,1).transformDirection(head.matrixWorld)] };
  });
  for (let i = 0; i < heads.length; i++) for (let j = 0; j < i; j++) {
    const a = heads[i], b = heads[j], delta = a.center.clone().sub(b.center);
    const separation = Math.max(...[...a.axes,...b.axes].map((axis) => Math.abs(delta.dot(axis)) -
      [a,b].reduce((sum, head) => sum + Math.abs(axis.dot(head.axes[0]))*head.half.x + Math.abs(axis.dot(head.axes[1]))*head.half.z, 0)));
    assert.ok(separation >= .0002, `head ${a.midi}/${b.midi} has ${separation*1000} mm horizontal clearance`);
  }
});

test('missing/wrong mechanism identities and nonfinite motion fail explicitly', () => {
  for (const mutate of [
    (input: DamperGeometry) => { input.action.pop(); },
    (input: DamperGeometry) => { input.action[0].midi = 22; },
    (input: DamperGeometry) => { input.action[1].node = input.action[0].node; },
    (input: DamperGeometry) => { input.action[0].restPosition[1] += .001; },
    (input: DamperGeometry) => { input.action[0].rotationY += .1; },
    (input: DamperGeometry) => { input.pedalLiftEnd = input.pedalLiftStart; },
    (input: DamperGeometry) => { input.lift = Number.NaN; },
  ]) {
    const input = structuredClone(geometry); mutate(input);
    assert.throws(() => bindDamperAction(loaded.scene.clone(true), input));
  }
  const missing = loaded.scene.clone(true);
  missing.getObjectByName('damper_60')!.removeFromParent();
  assert.throws(() => bindDamperAction(missing, geometry));
  const { action, depths } = make();
  try {
    assert.throws(() => action.update(new Float32Array(87), 0));
    assert.throws(() => action.update(depths, Number.NaN));
    depths[0] = Number.NaN;
    assert.throws(() => action.update(depths, 0));
  } finally { action.dispose(); }
});

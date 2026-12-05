import { readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { Matrix4, PerspectiveCamera, Quaternion, Vector3, type Mesh, type Object3D, type SkinnedMesh } from 'three';
import type { KeyMotionPlan } from '../../src/scene/motion.ts';

export const sha256 = (bytes: Buffer | string) => createHash('sha256').update(bytes).digest('hex');
const timingChannels = ['elapsedWallMS', 'musicSeconds', 'rate', 'playing', 'pedalDepth', 'renderFrame', 'cameraFov'];
interface RecordedMesh {
  name: string; bindMatrix: number[]; bindMatrixInverse: number[];
  bones: string[]; boneInverses: number[][];
}
interface RecordedMetadata {
  frames: number; stride: number; bytes: number; type: string; littleEndian: boolean;
  channels: string[]; bones: { name: string; parent: string }[];
  meshes: RecordedMesh[]; keys: { name: string; midi: number }[]; sustain: string;
  provenance: { immutableSnapshot: boolean; manifestSHA256: string; stage: unknown; entry: string };
  [key: string]: unknown;
}

/** Read actual submitted frames; never synthesizes a pose from the music time. */
export async function readObservedMotion(metadataPath: string, dataPath: string) {
  const [metadataBytes, bytes] = await Promise.all([readFile(metadataPath), readFile(dataPath)]);
  const metadata = JSON.parse(metadataBytes.toString()) as RecordedMetadata;
  if (!Number.isInteger(metadata.frames) || metadata.frames < 1 || metadata.frames > 16000
    || !Number.isInteger(metadata.stride) || metadata.stride < 1 || metadata.stride > 10000
    || metadata.type !== 'Float32' || typeof metadata.littleEndian !== 'boolean'
    || metadata.bytes !== bytes.length || bytes.length !== metadata.frames * metadata.stride * 4
    || !Array.isArray(metadata.channels) || metadata.channels.length !== metadata.stride
    || metadata.channels.some(name => typeof name !== 'string') || new Set(metadata.channels).size !== metadata.stride
    || !Array.isArray(metadata.bones) || !metadata.bones.length
    || metadata.bones.some(bone => !bone || typeof bone.name !== 'string' || !bone.name || typeof bone.parent !== 'string')
    || !Array.isArray(metadata.meshes) || metadata.meshes.some(mesh => !mesh || typeof mesh.name !== 'string'
      || !mesh.name || !Array.isArray(mesh.bones) || !Array.isArray(mesh.boneInverses))
    || !Array.isArray(metadata.keys) || metadata.keys.length !== 88
    || metadata.keys.some(key => !key || typeof key.name !== 'string' || !key.name || !Number.isInteger(key.midi))
    || typeof metadata.sustain !== 'string' || !metadata.sustain)
    throw new Error('Invalid or incomplete observed-frame metadata.');
  const values = new Float32Array(metadata.frames * metadata.stride);
  for (let i = 0; i < values.length; i++) {
    values[i] = metadata.littleEndian ? bytes.readFloatLE(i * 4) : bytes.readFloatBE(i * 4);
    if (!Number.isFinite(values[i])) throw new Error('A recorded frame contains a nonfinite value.');
  }
  const columns = new Map(metadata.channels.map((name, index) => [name, index]));
  if (timingChannels.some(name => !columns.has(name))) throw new Error('Missing observed timing channels.');
  const scalar = (frame: number, name: string) => values[frame * metadata.stride + columns.get(name)!];
  for (let frame = 0; frame < metadata.frames; frame++) {
    if (scalar(frame, 'rate') <= 0 || scalar(frame, 'musicSeconds') < 0
      || scalar(frame, 'elapsedWallMS') < 0 || !Number.isInteger(scalar(frame, 'renderFrame'))
      || scalar(frame, 'renderFrame') < 0 || scalar(frame, 'cameraFov') <= 0 || scalar(frame, 'cameraFov') >= 180
      || ![0, 1].includes(scalar(frame, 'playing'))
      || scalar(frame, 'pedalDepth') < 0 || scalar(frame, 'pedalDepth') > 1
      || frame > 0 && (scalar(frame, 'elapsedWallMS') <= scalar(frame - 1, 'elapsedWallMS')
        || scalar(frame, 'renderFrame') <= scalar(frame - 1, 'renderFrame')))
      throw new Error('Observed timing/frame order is invalid.');
  }
  return { metadata, values, columns, scalar, hashes: {
    metadata: sha256(metadataBytes), poses: sha256(bytes),
  } };
}

export type ObservedMotion = Awaited<ReturnType<typeof readObservedMotion>>;

/** Inspect release-end witnesses too; this closed contact window does not mean continued finger occupancy. */
export function observedContactIDs(time: number, gates: KeyMotionPlan) {
  return new Set([...gates].filter(([, gate]) => gate.pressStart <= time && time <= gate.releaseEnd).map(([id]) => id));
}

function requireObservedAffine(matrix: Matrix4) {
  const e = matrix.elements;
  if (Math.abs(e[3]) > 1e-6 || Math.abs(e[7]) > 1e-6 || Math.abs(e[11]) > 1e-6
    || Math.abs(e[15] - 1) > 1e-6 || Math.abs(matrix.determinant()) < 1e-10)
    throw new Error('A recorded world matrix is not a finite affine transform.');
}

/** Adjacent submitted-frame measurements, including transport changes; not continuous speed bounds. */
export function measureObservedJointMotion(recording: ObservedMotion, first = 0, last = recording.metadata.frames) {
  const { metadata, values, columns, scalar } = recording;
  if (!Number.isInteger(first) || !Number.isInteger(last) || first < 0 || first >= last || last > metadata.frames)
    throw new Error('Invalid observed joint-motion frame range.');
  const pairContext = (previousFrame: number, frame: number) => ({
    previousFrame, frame, previousWallMS: scalar(previousFrame, 'elapsedWallMS'), wallMS: scalar(frame, 'elapsedWallMS'),
    previousMusicSeconds: scalar(previousFrame, 'musicSeconds'), musicSeconds: scalar(frame, 'musicSeconds'),
    previousPlaying: Boolean(scalar(previousFrame, 'playing')), playing: Boolean(scalar(frame, 'playing')),
    previousRate: scalar(previousFrame, 'rate'), rate: scalar(frame, 'rate'),
  });
  type Pair = ReturnType<typeof pairContext>;
  const joints = metadata.bones.map(bone => {
    const offset = columns.get(bone.name + '.worldMatrix.0');
    if (offset === undefined || Array.from({ length: 16 }, (_, index) =>
      columns.get(bone.name + '.worldMatrix.' + index) === offset + index).includes(false))
      throw new Error('Incomplete recorded bone matrix channels: ' + bone.name);
    return { ...bone, offset, world: new Matrix4(), previousRotation: new Quaternion(), previousPosition: new Vector3(),
      maximumAngularStep: null as (Pair & { radians: number }) | null,
      maximumAngularSpeed: null as (Pair & { radiansPerSecond: number }) | null,
      maximumWorldStep: null as (Pair & { millimeters: number }) | null,
      maximumWorldSpeed: null as (Pair & { metersPerSecond: number }) | null };
  });
  const byName = new Map(joints.map(joint => [joint.name, joint]));
  const local = new Matrix4(), rotation = new Quaternion(), position = new Vector3(), scale = new Vector3();
  const unusedPosition = new Vector3();
  for (let frame = first; frame < last; frame++) {
    for (const joint of joints) {
      joint.world.fromArray(values, frame * metadata.stride + joint.offset);
      requireObservedAffine(joint.world);
    }
    const seconds = frame > first ? (scalar(frame, 'elapsedWallMS') - scalar(frame - 1, 'elapsedWallMS')) / 1000 : 0;
    if (frame > first && (!Number.isFinite(seconds) || seconds <= 0))
      throw new Error('Observed joint-motion wall time must strictly increase.');
    for (const joint of joints) {
      const parent = byName.get(joint.parent);
      if (parent) local.copy(parent.world).invert().multiply(joint.world); else local.copy(joint.world);
      local.decompose(unusedPosition, rotation, scale); rotation.normalize();
      position.setFromMatrixPosition(joint.world);
      if (frame > first) {
        const radians = joint.previousRotation.angleTo(rotation), distance = joint.previousPosition.distanceTo(position);
        const context = pairContext(frame - 1, frame);
        if (!joint.maximumAngularStep || radians > joint.maximumAngularStep.radians)
          joint.maximumAngularStep = { ...context, radians };
        if (!joint.maximumAngularSpeed || radians / seconds > joint.maximumAngularSpeed.radiansPerSecond)
          joint.maximumAngularSpeed = { ...context, radiansPerSecond: radians / seconds };
        if (!joint.maximumWorldStep || distance * 1000 > joint.maximumWorldStep.millimeters)
          joint.maximumWorldStep = { ...context, millimeters: distance * 1000 };
        if (!joint.maximumWorldSpeed || distance / seconds > joint.maximumWorldSpeed.metersPerSecond)
          joint.maximumWorldSpeed = { ...context, metersPerSecond: distance / seconds };
      }
      joint.previousRotation.copy(rotation); joint.previousPosition.copy(position);
    }
  }
  return { frameRange: [first, last], adjacentPairs: last - first - 1,
    method: 'Quaternion short-arc angles use recorded parent-local matrices where available; root bones with unrecorded parents use world rotations. Translation uses actual world positions. Speeds divide adjacent differences by recorded wall time. No recorded adjacent pair or transport change within frameRange is omitted.',
    limitations: 'Finite differences of submitted Float32 frames are not instantaneous maxima, continuous motion bounds, anatomical limits or physical display measurements. Inspect the recorded music time, playing state and rate at each maximum before treating a transport change as an animation defect.',
    joints: joints.map(joint => ({ name: joint.name, parent: joint.parent,
      rotationBasis: byName.has(joint.parent) ? 'recorded-parent-local' : 'world-parent-unrecorded',
      maximumAngularStep: joint.maximumAngularStep, maximumAngularSpeed: joint.maximumAngularSpeed,
      maximumWorldStep: joint.maximumWorldStep, maximumWorldSpeed: joint.maximumWorldSpeed })),
  };
}
function nearMatrix(actual: Matrix4, expected: number[], tolerance = 1e-6) {
  return Array.isArray(expected) && expected.length === 16
    && actual.elements.every((value, i) => Number.isFinite(expected[i]) && Math.abs(value - expected[i]) <= tolerance);
}

function requireSameNames(expected: string[], recorded: string[], subject: string) {
  const wanted = new Set(expected), supplied = new Set(recorded);
  if (wanted.size !== expected.length || supplied.size !== recorded.length
    || expected.some(name => !name) || recorded.some(name => !name)
    || expected.some(name => !supplied.has(name)) || recorded.some(name => !wanted.has(name)))
    throw new Error('Observed coverage does not match the complete ' + subject + '.');
}

/** Rebuild local transforms from complete recorded world matrices; omitted channels never fall back to rest. */
export function bindObservedReplay(recording: ObservedMotion, character: Object3D, piano: Object3D,
  geometry: { keys: ReadonlyArray<{ node: string; midi: number }>; sustain: { node: string } }) {
  const { metadata, values, columns } = recording;
  if (!geometry || geometry.keys.length !== 88 || new Set(geometry.keys.map(key => key.midi)).size !== 88
    || geometry.keys.some(key => !Number.isInteger(key.midi) || key.midi < 21 || key.midi > 108))
    throw new Error('The actual complete 88-key geometry is required for observed replay.');
  character.updateMatrixWorld(true); piano.updateMatrixWorld(true);
  const all = new Map<string, Object3D>();
  for (const root of [character, piano]) root.traverse(object => {
    if (object.name && all.has(object.name)) throw new Error('Ambiguous GLB object name: ' + object.name);
    if (object.name) all.set(object.name, object);
  });
  const actualBones: string[] = [], actualMeshes: SkinnedMesh[] = [];
  const actualMorphs: { mesh: Mesh; index: number; channel: string }[] = [];
  character.traverse(object => {
    if ((object as any).isBone) actualBones.push(object.name);
    if ((object as SkinnedMesh).isSkinnedMesh) actualMeshes.push(object as SkinnedMesh);
    const mesh = object as Mesh;
    if (!mesh.morphTargetInfluences?.length) return;
    const targets = Object.entries(mesh.morphTargetDictionary ?? {});
    if (targets.length !== mesh.morphTargetInfluences.length || new Set(targets.map(([, index]) => index)).size !== targets.length
      || targets.some(([, index]) => !Number.isInteger(index) || index < 0 || index >= mesh.morphTargetInfluences!.length))
      throw new Error('The GLB has incomplete morph target identities: ' + mesh.name);
    for (const [name, index] of targets) actualMorphs.push({ mesh, index, channel: mesh.name + '.morph.' + index + '.' + name });
  });
  requireSameNames(actualBones, metadata.bones.map(bone => bone.name), 'GLB bone set');
  requireSameNames(actualMeshes.map(mesh => mesh.name), metadata.meshes.map(mesh => mesh.name), 'GLB skin set');
  requireSameNames(geometry.keys.map(key => key.node), metadata.keys.map(key => key.name), 'piano key set');
  const keyIdentity = new Map(geometry.keys.map(key => [key.node, key.midi]));
  if (metadata.keys.some(key => keyIdentity.get(key.name) !== key.midi) || metadata.sustain !== geometry.sustain.node)
    throw new Error('Recorded key or sustain identity does not match the actual piano geometry.');
  const boneNames = new Set(actualBones);
  if (actualMeshes.some(mesh => mesh.skeleton.bones.some(bone => !boneNames.has(bone.name))))
    throw new Error('A skin references an unrecorded bone outside the performer.');
  const camera = new PerspectiveCamera(); camera.name = 'camera';
  if (all.has(camera.name)) throw new Error('The recorded camera identity conflicts with a GLB object.');
  all.set(camera.name, camera);
  for (const bone of metadata.bones) {
    const actual = all.get(bone.name);
    if (!actual || !(actual as any).isBone || actual.parent?.name !== bone.parent)
      throw new Error('Recorded bone topology does not match the GLB: ' + bone.name);
  }
  for (const mesh of metadata.meshes) {
    const actual = all.get(mesh.name) as SkinnedMesh | undefined;
    if (!actual?.isSkinnedMesh || !nearMatrix(actual.bindMatrix, mesh.bindMatrix)
      || !nearMatrix(actual.bindMatrixInverse, mesh.bindMatrixInverse)
      || actual.skeleton.bones.map(bone => bone.name).join('|') !== mesh.bones.join('|')
      || actual.skeleton.boneInverses.length !== mesh.boneInverses.length
      || actual.skeleton.boneInverses.some((matrix, index) => !nearMatrix(matrix, mesh.boneInverses[index])))
      throw new Error('Recorded skin binding does not match the GLB: ' + mesh.name);
  }
  const names = [camera.name, ...metadata.bones.map(b => b.name), ...metadata.meshes.map(m => m.name),
    ...metadata.keys.map(k => k.name), metadata.sustain];
  if (new Set(names).size !== names.length) throw new Error('Duplicate observed object identity.');
  const expectedChannels = [...timingChannels,
    ...names.flatMap(name => Array.from({ length: 16 }, (_, index) => name + '.worldMatrix.' + index)),
    ...actualMorphs.map(morph => morph.channel)];
  requireSameNames(expectedChannels, metadata.channels, 'captured matrix and morph channel set');
  const entries = names.map(name => {
    const object = all.get(name);
    const offset = columns.get(name + '.worldMatrix.0');
    if (!object || offset === undefined || Array.from({ length: 16 }, (_, i) =>
      columns.get(name + '.worldMatrix.' + i) === offset + i).includes(false))
      throw new Error('Missing or reordered recorded matrix: ' + name);
    return { object, offset, desired: new Matrix4() };
  });
  const desiredWorld = new Map(entries.map(entry => [entry.object, entry.desired]));
  const morphs = actualMorphs.map(({ mesh, index, channel }) => ({ mesh, index, offset: columns.get(channel)! }));
  const inverse = new Matrix4();
  return (frame: number) => {
    if (!Number.isInteger(frame) || frame < 0 || frame >= metadata.frames) throw new Error('Observed frame index is out of range.');
    const offset = frame * metadata.stride;
    for (const entry of entries) {
      entry.desired.fromArray(values, offset + entry.offset);
      requireObservedAffine(entry.desired);
    }
    for (const { object, desired } of entries) {
      const parent = object.parent && (desiredWorld.get(object.parent) ?? object.parent.matrixWorld);
      object.matrixAutoUpdate = false;
      object.matrix.copy(parent ? inverse.copy(parent).invert().multiply(desired) : desired);
      object.matrix.decompose(object.position, object.quaternion, object.scale);
      object.matrixWorldNeedsUpdate = true;
    }
    for (const { mesh, index, offset: channel } of morphs) mesh.morphTargetInfluences![index] = values[offset + channel];
    character.updateMatrixWorld(true); piano.updateMatrixWorld(true); camera.updateMatrixWorld(true);
    camera.fov = recording.scalar(frame, 'cameraFov'); camera.updateProjectionMatrix();
    let maximumMatrixResidual = 0;
    for (const { object, desired } of entries) {
      for (let i = 0; i < 16; i++) maximumMatrixResidual = Math.max(maximumMatrixResidual,
        Math.abs(object.matrixWorld.elements[i] - desired.elements[i]));
    }
    if (maximumMatrixResidual > 1e-6) throw new Error('World-matrix replay diverged from the captured frame.');
    for (const mesh of metadata.meshes) (all.get(mesh.name) as SkinnedMesh).skeleton.update();
    return { frame, time: recording.scalar(frame, 'musicSeconds'), wallMS: recording.scalar(frame, 'elapsedWallMS'),
      rate: recording.scalar(frame, 'rate'), playing: Boolean(recording.scalar(frame, 'playing')),
      pedal: recording.scalar(frame, 'pedalDepth'), renderFrame: recording.scalar(frame, 'renderFrame'),
      cameraFov: camera.fov, cameraWorldMatrix: camera.matrixWorld.toArray(), maximumMatrixResidual };
  };
}

/** Capture the actual runtime pose from an immutable prototype checkout, without a browser. */
import { readFile, writeFile, readdir } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { createRequire } from 'node:module';
import { resolve, relative } from 'node:path';
import { parseArgs } from 'node:util';

const { values } = parseArgs({ options: {
  project: { type: 'string' }, output: { type: 'string' }, times: { type: 'string' },
} });
if (!values.project || !values.output || !values.times)
  throw new Error('Use --project /path/to/frozen-prototype --times 60.1,62.1 --output /path/to/poses.json');
const cwd = resolve(values.project);
const times = values.times.split(',').map(Number);
if (!times.length || times.some((time) => !Number.isFinite(time) || time < 0))
  throw new Error('Times must be nonnegative finite music seconds.');
const require = createRequire(resolve(cwd, 'package.json'));
const { createServer } = await import(require.resolve('vite'));
const { GLTFLoader } = await import(require.resolve('three/addons/loaders/GLTFLoader.js'));
const { clone } = await import(require.resolve('three/addons/utils/SkeletonUtils.js'));
const { Quaternion, Vector3 } = await import(resolve(cwd, 'node_modules/three/build/three.module.js'));
const digest = (bytes) => createHash('sha256').update(bytes).digest('hex');
async function sourceFiles(directory) {
  const result = [];
  for (const entry of await readdir(directory, { withFileTypes: true })) {
    const path = resolve(directory, entry.name);
    if (entry.isDirectory()) result.push(...await sourceFiles(path));
    else if (entry.isFile() && /\.(?:ts|tsx|js|mjs|json)$/.test(entry.name)) result.push(relative(cwd, path));
  }
  return result;
}
const files = [...await sourceFiles(resolve(cwd, 'src')),
  'public/assets/r1/performer.glb', 'public/assets/r1/performer-rig.json',
  'public/assets/r1/recital-motion.json'].sort();
const snapshots = new Map(await Promise.all(files.map(async (file) => [file, await readFile(resolve(cwd, file))])));
const hashes = Object.fromEntries([...snapshots].map(([file, bytes]) => [file, digest(bytes)]));

// Node has no browser image decoder. Strip optical references only; all actual
// mesh, skin, transforms and animation data stay unchanged for the LBS capture.
function withoutTextures(bytes) {
  const length = bytes.readUInt32LE(12);
  const document = JSON.parse(bytes.subarray(20, 20 + length).toString());
  const clean = (value) => {
    if (!value || typeof value !== 'object') return;
    for (const key of Object.keys(value)) {
      if (/Texture$/.test(key)) delete value[key]; else clean(value[key]);
    }
  };
  for (const material of document.materials ?? []) clean(material);
  delete document.images; delete document.textures; delete document.samplers;
  const encoded = Buffer.from(JSON.stringify(document));
  const padded = Buffer.alloc(Math.ceil(encoded.length / 4) * 4, 0x20); encoded.copy(padded);
  const binary = bytes.subarray(20 + length);
  const header = Buffer.alloc(20);
  header.writeUInt32LE(0x46546c67, 0); header.writeUInt32LE(2, 4);
  header.writeUInt32LE(20 + padded.length + binary.length, 8);
  header.writeUInt32LE(padded.length, 12); header.writeUInt32LE(0x4e4f534a, 16);
  const buffer = Buffer.concat([header, padded, binary]);
  return buffer.buffer.slice(buffer.byteOffset, buffer.byteOffset + buffer.byteLength);
}
const server = await createServer({ root: cwd, logLevel: 'error',
  server: { middlewareMode: true, hmr: { port: 0, host: '127.0.0.1' }, watch: null }, appType: 'custom' });
try {
  const motion = await server.ssrLoadModule('/src/scene/motion.ts');
  const lower = await server.ssrLoadModule('/src/scene/lowerBody.ts');
  const music = await server.ssrLoadModule('/src/music.ts');
  const piece = music.pieces[0];
  const clip = JSON.parse(snapshots.get('public/assets/r1/recital-motion.json').toString());
  const rigData = JSON.parse(snapshots.get('public/assets/r1/performer-rig.json').toString());
  await motion.validateRecitalMotion(piece, hashes['public/assets/r1/performer.glb'], clip);
  if (clip.hashes.rig !== hashes['public/assets/r1/performer-rig.json'])
    throw new Error('Frozen rig metadata does not match the prepared motion.');
  const { scene: source } = await new GLTFLoader().parseAsync(
    withoutTextures(snapshots.get('public/assets/r1/performer.glb')), '');
  const frames = [];
  for (const time of times) {
    const root = clone(source); root.updateMatrixWorld(true);
    const rig = root.getObjectByName('PerformerRig');
    const capture = () => Object.fromEntries(Object.keys(rigData.bones).map((name) => {
      const node = root.getObjectByName(name);
      if (!node) throw new Error('Missing bone ' + name);
      return [name, { position: node.position.toArray(), quaternion: node.quaternion.toArray(),
        scale: node.scale.toArray(), worldMatrix: node.matrixWorld.toArray(),
        relativeToRig: rig.matrixWorld.clone().invert().multiply(node.matrixWorld).toArray() }];
    }));
    const bind = capture();
    const recital = new motion.RecitalMotion(root, piece, clip);
    const body = new lower.LowerBodyMotion(root);
    const depth = lower.pedalDepth(piece.pedals, time);
    recital.pose(time, depth); body.pose(depth); root.updateMatrixWorld(true);
    const bones = capture();
    for (const [name, bone] of Object.entries(bones)) {
      bone.bindQuaternion = bind[name].quaternion;
      bone.deltaQuaternion = new Quaternion().fromArray(bind[name].quaternion).invert()
        .multiply(new Quaternion().fromArray(bone.quaternion)).toArray();
    }
    const meshes = []; const morphs = {};
    root.traverse((mesh) => {
      if (mesh.morphTargetDictionary && mesh.morphTargetInfluences) {
        let owner = mesh;
        while (owner && !['Performer_Skin', 'Performer_Brow_l', 'Performer_Brow_r'].includes(owner.name)) owner = owner.parent;
        if (owner) {
          const target = morphs[owner.name] ??= {};
          for (const [name, index] of Object.entries(mesh.morphTargetDictionary)) {
            const value = mesh.morphTargetInfluences[index];
            if (name in target && Math.abs(target[name] - value) > 1e-8) throw new Error('Facial primitive morph mismatch');
            target[name] = value;
          }
        }
      }
      if (!mesh.isSkinnedMesh || mesh.geometry.attributes.position.count < 1000) return;
      let parent = mesh;
      while (parent && !['Performer_Hand_l', 'Performer_Hand_r'].includes(parent.name)) parent = parent.parent;
      if (!parent) return;
      mesh.skeleton.update();
      const samples = []; const attribute = mesh.geometry.attributes.position;
      const indices = new Set([0, 330, 331, 2887,
        ...Array.from({ length: 36 }, (_, i) => Math.floor(i * (attribute.count - 1) / 35))].filter((i) => i < attribute.count));
      for (const index of indices) samples.push({ index,
        rest: new Vector3().fromBufferAttribute(attribute, index).toArray(),
        posed: mesh.getVertexPosition(index, new Vector3()).applyMatrix4(mesh.matrixWorld).toArray() });
      meshes.push({ name: mesh.name, object: parent.name, samples });
    });
    frames.push({ time, pedalDepth: depth, rigWorldMatrix: rig.matrixWorld.toArray(), bind, bones, meshes, morphs });
  }
  for (const file of files) if (digest(await readFile(resolve(cwd, file))) !== hashes[file])
    throw new Error('Frozen source changed during capture: ' + file);
  const result = { source: cwd, hashes, coordinateSystem: 'glTF metres Y-up; matrices column-major',
    scope: 'Actual RecitalMotion then LowerBodyMotion at pedalDepth; full bones, facial morphs and real LBS hand samples', frames };
  await writeFile(resolve(values.output), JSON.stringify(result, null, 2) + '\n');
  console.log(JSON.stringify({ output: resolve(values.output), sourceFiles: files.length,
    frames: frames.map((frame) => ({ time: frame.time, bones: Object.keys(frame.bones).length,
      handSamples: frame.meshes.reduce((sum, mesh) => sum + mesh.samples.length, 0) })) }, null, 2));
} finally {
  await server.close();
}

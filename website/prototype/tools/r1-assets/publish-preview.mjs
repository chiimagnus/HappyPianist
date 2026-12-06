// Publish a complete, same-model experimental performance; never reuse an obsolete track.
import { createHash } from 'node:crypto';
import { readFile, rename, rm, writeFile } from 'node:fs/promises';
import { basename, dirname, resolve } from 'node:path';
import { loadReviewGLB } from './glb-for-review.ts';
import { prepareEndpointPreview } from './prepare-endpoint-preview.mjs';

const [input, ...extra] = process.argv.slice(2);
if (!input || extra.length) throw new Error('Usage: node tools/r1-assets/publish-preview.mjs <frozen-performer.glb>');
const source = resolve(input);
const [bytes, rigBytes, blendBytes] = await Promise.all(['performer.glb', 'performer-rig.json', 'performer.blend']
  .map(name => readFile(resolve(dirname(source), name))));
const rig = JSON.parse(rigBytes);
const { scene } = await loadReviewGLB(bytes);
let skin = false;
scene.traverse(node => { if (node.isSkinnedMesh && node.skeleton.bones.length) skin = true; });
if (!skin || !scene.getObjectByName('PerformerRig') || !Object.keys(rig.bones ?? {}).length
  || Object.keys(rig.bones).some(name => !scene.getObjectByName(name))) throw new Error('Performer and rig do not match.');
const digest = value => createHash('sha256').update(value).digest('hex');
const sha256 = digest(bytes);
const label = basename(dirname(source));
const preview = await prepareEndpointPreview(scene, sha256, label);
preview.rig = digest(rigBytes);
preview.blend = digest(blendBytes);
const destination = new URL('../../public/assets/r1/', import.meta.url);
const files = [
  [new URL('performer.glb', destination), bytes],
  [new URL('performer-rig.json', destination), rigBytes],
  [new URL('recital-motion.json', destination), JSON.stringify(preview) + '\n'],
  [new URL('performer.blend', import.meta.url), blendBytes],
].map(([path, data]) => ({ path, data, temporary: new URL(path.href + '.' + process.pid + '.tmp') }));
try {
  await Promise.all(files.map(({ temporary, data }) => writeFile(temporary, data)));
  // Publish only after the new model's entire track has been computed.
  // The reader checks the exact model digest, so a refresh during replacement cannot mix versions.
  for (const { path, temporary } of files) await rename(temporary, path);
  await rm(new URL('performer-preview.png', destination), { force: true });
  console.log(JSON.stringify({ label, sha256, bytes: bytes.length, rigBones: Object.keys(rig.bones).length,
    frames: preview.hands.map(hand => [hand.side, hand.frames.length]) }));
} finally {
  await Promise.all(files.map(({ temporary }) => rm(temporary, { force: true })));
}

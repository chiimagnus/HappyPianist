// Publish one frozen development candidate without changing shared performance inputs.
import { createHash } from 'node:crypto';
import { mkdir, readFile, readdir, rename, rm, writeFile } from 'node:fs/promises';
import { basename, dirname, resolve } from 'node:path';
import { loadReviewGLB } from './glb-for-review.ts';

const directory = new URL('../../.build/r1-current-preview/', import.meta.url);
const [input, ...extra] = process.argv.slice(2);
if (!input || extra.length) throw new Error('Usage: node tools/r1-assets/publish-preview.mjs <frozen-performer.glb|--clear>');
await mkdir(directory, { recursive: true });
const current = new URL('current.json', directory);
if (input === '--clear') {
  await rm(current, { force: true });
  for (const name of await readdir(directory))
    if (/^[a-f0-9]{64}\.glb$/.test(name)) await rm(new URL(name, directory));
} else {
  const path = resolve(input);
  const bytes = await readFile(path);
  const asset = await loadReviewGLB(bytes);
  let skin = false;
  asset.scene.traverse(node => { if (node.isSkinnedMesh && node.skeleton.bones.length) skin = true; });
  if (!skin || !asset.scene.getObjectByName('PerformerRig')) throw new Error('Missing performer skeleton.');
  const sha256 = createHash('sha256').update(bytes).digest('hex');
  const label = basename(dirname(path));
  const model = new URL(sha256 + '.glb', directory);
  const temporary = new URL('.' + process.pid + '.glb', directory);
  const metadata = new URL('.' + process.pid + '.json', directory);
  try {
    await writeFile(temporary, bytes);
    await rename(temporary, model);
    await writeFile(metadata, JSON.stringify({ label, sha256 }) + '\n');
    await rename(metadata, current);
    for (const name of await readdir(directory))
      if (/^[a-f0-9]{64}\.glb$/.test(name) && name !== sha256 + '.glb') await rm(new URL(name, directory));
    console.log(JSON.stringify({ label, sha256, bytes: bytes.length }));
  } finally {
    await rm(temporary, { force: true });
    await rm(metadata, { force: true });
  }
}

// Publish the actual latest solver checkpoint. No additional motion solve.
import { createHash } from 'node:crypto';
import { readFile, rename, rm, writeFile } from 'node:fs/promises';
import { basename, dirname, relative, resolve } from 'node:path';
import { loadReviewGLB } from './glb-for-review.ts';
import { CompletePerformerPose } from '../../src/scene/completePerformerPose.ts';

const [input, performerDir, pianoDir, ...extra] = process.argv.slice(2);
if (!input || !performerDir || !pianoDir || extra.length) throw new Error(
  'Usage: node tools/r1-assets/publish-preview.mjs <whole-body checkpoint/result.json> <performer source dir> <piano source dir>');
const source = resolve(input), work = dirname(dirname(source));
const digest = value => createHash('sha256').update(value).digest('hex');
const reportBytes = await readFile(source);
const report = JSON.parse(reportBytes), phase = report.phases?.at(-1);
if (!phase || !Array.isArray(phase.frames) || phase.frames.length < 2
  || phase.frames[0].time !== report.range[0] || phase.frames.at(-1).time !== report.range[1])
  throw new Error('No complete recorded solver window is available.');
async function inputBytes(key, path = resolve(work, key)) {
  const bytes = await readFile(path);
  if (digest(bytes) !== report.hashes[key]) throw new Error('Checkpoint input differs: ' + key);
  return bytes;
}
const performerKeys = Object.keys(report.hashes).filter(key => /^inputs\/(?:[^/]+\/)?performer\.glb$/.test(key));
if (performerKeys.length !== 1) throw new Error('Checkpoint must identify exactly one performer.');
const performerKey = performerKeys[0];
const [performer, rigBytes, piano, geometry, performance, blend, manifestBytes] = await Promise.all([
  inputBytes(performerKey, resolve(performerDir, 'performer.glb')),
  inputBytes(dirname(performerKey) + '/performer-rig.json', resolve(performerDir, 'performer-rig.json')),
  inputBytes('inputs/piano.glb', resolve(pianoDir, 'piano.glb')),
  inputBytes('inputs/piano-geometry.json', resolve(pianoDir, 'piano-geometry.json')),
  inputBytes('inputs/performance.json'),
  readFile(resolve(performerDir, 'performer.blend')),
  readFile(resolve(pianoDir, 'piano-manifest.json')),
]);
if (JSON.parse(manifestBytes).sha256 !== digest(piano)) throw new Error('Piano manifest does not match the checkpoint.');
const { scene } = await loadReviewGLB(performer);
const rig = JSON.parse(rigBytes);
const pose = new CompletePerformerPose(scene, Object.keys(rig.bones));
for (const frame of phase.frames) pose.validate(frame);
pose.sample(phase.frames, report.range[0]);
pose.sample(phase.frames, report.range[1]);
const study = {
  kind: 'whole-body-study', label: basename(dirname(source)),
  hashes: { performer: digest(performer), rig: digest(rigBytes), piano: digest(piano),
    geometry: digest(geometry), performance: digest(performance) },
  range: report.range, binding: pose.binding, frames: phase.frames, piece: JSON.parse(performance),
  source: { report: relative(resolve(import.meta.dirname, '../../../..'), source), sha256: digest(reportBytes),
    evaluations: phase.total, contactMM: phase.contactMM, pianoMM: phase.pianoMM,
    passesCollocation: phase.inspection.passesCollocation },
};
const destination = new URL('../../public/assets/r1/', import.meta.url);
const files = [
  [new URL('performer.glb', destination), performer],
  [new URL('performer-rig.json', destination), rigBytes],
  [new URL('piano.glb', destination), piano],
  [new URL('piano-geometry.json', destination), geometry],
  [new URL('piano-manifest.json', destination), manifestBytes],
  [new URL('performer.blend', import.meta.url), blend],
  [new URL('recital-motion.json', destination), JSON.stringify(study) + '\n'],
].map(([path, data]) => ({ path, data, temporary: new URL(path.href + '.' + process.pid + '.tmp') }));
try {
  await Promise.all(files.map(({ temporary, data }) => writeFile(temporary, data)));
  for (const { path, temporary } of files) await rename(temporary, path);
  console.log(JSON.stringify({ label: study.label, hashes: study.hashes, range: study.range,
    frames: study.frames.length, joints: pose.joints.length, source: study.source }));
} finally {
  await Promise.all(files.map(({ temporary }) => rm(temporary, { force: true })));
}

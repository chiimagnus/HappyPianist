/** Inspect recorded Helium matrices with the same surface checks used by the offline motion review. */
import { readFile, writeFile, stat } from 'node:fs/promises';
import { resolve } from 'node:path';
import { createServer } from 'vite';
import { Quaternion, Vector3, Matrix4, REVISION, type Object3D } from 'three';
import { loadReviewGLB } from './glb-for-review.ts';
import { readObservedMotion, bindObservedReplay, measureObservedJointMotion, observedContactIDs, sha256 } from './observed-motion.ts';
import { HandFrameReviewer, measurementDefinitions } from './hand-frame-review.ts';

const option = (name: string) => process.argv.find(value => value.startsWith('--' + name + '='))?.slice(name.length + 3);
const prefix = option('recording'), snapshot = option('snapshot'), output = option('report');
if (!prefix || !snapshot || !output) throw new Error('Usage: node tools/r1-assets/review-observed-motion.ts --recording=path.webm.motion --snapshot=frozen-project --report=result.json [--frames=start:end]');
const recording = await readObservedMotion(resolve(prefix + '.json'), resolve(prefix + '.f32'));
const snapshotRoot = resolve(snapshot);
const manifestBytes = await readFile(resolve(snapshotRoot, 'review-source.json'));
const manifest = JSON.parse(manifestBytes.toString()) as Record<string, string>;
const provenance = recording.metadata.provenance;
if (!provenance?.immutableSnapshot || provenance.manifestSHA256 !== sha256(manifestBytes))
  throw new Error('The recording does not belong to this frozen source manifest.');
const capturedFiles = ['public/assets/r1/performer.glb', 'public/assets/r1/piano.glb',
  'public/assets/r1/piano-geometry.json', 'public/assets/r1/recital-motion.json',
  'src/data/satie-gymnopedie-1.json', 'src/scene/motion.ts', 'src/music.ts', 'package.json', 'package-lock.json'];
// Keep historical captures limited to their real source set; never invent a newer dependency hash.
for (const file of ['src/scene/expression.ts', 'src/scene/handSelfContact.ts', 'src/scene/handSurfaces.ts']) {
  const present = await stat(resolve(snapshotRoot, file)).catch((error: NodeJS.ErrnoException) => {
    if (error.code === 'ENOENT') return null;
    throw error;
  });
  if (manifest[file] || present) capturedFiles.push(file);
}
const captured = new Map<string, Buffer>();
for (const file of capturedFiles) {
  const bytes = await readFile(resolve(snapshotRoot, file));
  if (!manifest[file] || sha256(bytes) !== manifest[file]) throw new Error('Recorded asset/source identity changed: ' + file);
  captured.set(file, bytes);
}
const sources = ['tools/r1-assets/review-observed-motion.ts', 'tools/r1-assets/observed-motion.ts',
  'tools/r1-assets/glb-for-review.ts', 'tools/r1-assets/hand-frame-review.ts',
  'tools/r1-assets/piano-surface-review.ts', 'src/scene/pianoCollision.ts', 'src/scene/triangleDepth.ts', 'src/scene/handContact.ts', 'src/scene/handSelfContact.ts', 'src/scene/handSurfaces.ts',
  'src/scene/motion.ts', 'src/scene/expression.ts', 'src/music.ts', 'src/data/satie-gymnopedie-1.json',
  'public/assets/r1/recital-motion.json', 'public/assets/r1/piano-geometry.json', 'package.json', 'package-lock.json'];
const inspectionSources = new Map<string, Buffer>();
for (const file of sources) inspectionSources.set(file, await readFile(resolve(file)));
const outputPath = resolve(output);
const outputStat = await stat(outputPath).catch((error: NodeJS.ErrnoException) => {
  if (error.code === 'ENOENT') return null;
  throw error;
});
for (const file of [resolve(prefix + '.json'), resolve(prefix + '.f32'), resolve(snapshotRoot, 'review-source.json'),
  ...capturedFiles.map(file => resolve(snapshotRoot, file)), ...sources.map(file => resolve(file))]) {
  const input = await stat(file);
  if (file === outputPath || outputStat && input.dev === outputStat.dev && input.ino === outputStat.ino)
    throw new Error('The observed review report must not replace an input: ' + file);
}
const piece = JSON.parse(captured.get('src/data/satie-gymnopedie-1.json')!.toString());
const geometry = JSON.parse(captured.get('public/assets/r1/piano-geometry.json')!.toString());
let first = 0, last = recording.metadata.frames;
if (option('frames')) {
  const range = option('frames')!.split(':').map(Number);
  if (range.length !== 2 || range.some(value => !Number.isInteger(value)) || range[0] < 0
    || range[1] > last || range[0] >= range[1]) throw new Error('Invalid observed frame range.');
  [first, last] = range;
}
const vite = await createServer({ logLevel: 'error', server: { middlewareMode: true, hmr: false, ws: false, watch: null }, appType: 'custom' });
try {
  const [bindings, calibration, capturedMotion] = await Promise.all([
    vite.ssrLoadModule('/src/scene/motion.ts'), vite.ssrLoadModule('/src/scene/handContact.ts'),
    vite.ssrLoadModule('/@fs' + resolve(snapshotRoot, 'src/scene/motion.ts')),
  ]);
  const [{ scene: character }, { scene: piano }] = await Promise.all([
    loadReviewGLB(captured.get('public/assets/r1/performer.glb')!),
    loadReviewGLB(captured.get('public/assets/r1/piano.glb')!),
  ]);
  character.name = 'RecitalPerformer'; piano.name = 'PianoAssembly';
  character.updateMatrixWorld(true); piano.updateMatrixWorld(true);
  const { hands, missing } = bindings.readHandBindings(character, piece.notes);
  if (missing.length) throw new Error('Unbound recorded hand: ' + missing.join(', '));
  const rest = new Map<Object3D, { q: Quaternion; p: Vector3 }>();
  character.traverse(object => rest.set(object, { q: object.quaternion.clone(), p: object.position.clone() }));
  calibration.calibrateHandSurfaces(character, hands);
  const reviewer = new HandFrameReviewer({ piano, geometry, hands, rest });
  const apply = bindObservedReplay(recording, character, piano, geometry);
  const observedJointMotion = measureObservedJointMotion(recording, first, last);
  const gates = capturedMotion.prepareKeyMotion(piece.notes);
  const keyRest = geometry.keys.map((key: any) => ({
    key, node: piano.getObjectByName(key.node)!,
    inverse: piano.getObjectByName(key.node)!.matrixWorld.clone().invert(),
  }));
  const rows: any[] = [];
  let maximumMatrixResidual = 0, maximumKeyDepthDifference = 0, missingActiveContacts = 0;
  let maximumActiveGapMM = 0, maximumPositivePenetrationMM = 0, framesWithDeepPenetration = 0;
  let framesWithFingerIntersections = 0, activeContacts = 0;
  let maximumSampledSurfacePenetrationMM = 0, maximumCompleteSurfacePenetrationMM = 0, framesWithSurfaceCrossings = 0, framesWithUnresolvedSurfaceCrossings = 0;
  const relative = new Matrix4();
  for (let frame = first; frame < last; frame++) {
    const observed = apply(frame);
    maximumMatrixResidual = Math.max(maximumMatrixResidual, observed.maximumMatrixResidual);
    const keyDifferences = [];
    for (const { key, node, inverse } of keyRest) {
      relative.copy(inverse).multiply(node.matrixWorld);
      const actual = Math.atan2(relative.elements[6], relative.elements[5]) / key.maxAngle;
      const expected = Math.max(0, ...piece.notes.filter((note: any) => note.midi === key.midi).map((note: any) =>
        capturedMotion.keyDepression(note, observed.time, gates.get(capturedMotion.noteIdentity(note)))));
      const difference = Math.abs(actual - expected);
      maximumKeyDepthDifference = Math.max(maximumKeyDepthDifference, difference);
      if (difference > .002) keyDifferences.push({ midi: key.midi, actual, expected, difference });
    }
    const handResults = [], contactIDs = observedContactIDs(observed.time, gates);
    for (const side of ['left', 'right'] as const) {
      const notes = piece.notes.filter((note: any) => {
        const id = capturedMotion.noteIdentity(note);
        if (!gates.has(id)) throw new Error('A recorded note has no mechanical timing identity: ' + id);
        return note.hand === side && contactIDs.has(id);
      });
      const result = reviewer.evaluate(side, notes.map((note: any) => ({
        note, active: true, depth: capturedMotion.keyDepression(note, observed.time, gates.get(capturedMotion.noteIdentity(note))),
      })));
      activeContacts += result.digits.length;
      for (const contact of result.digits) {
        if (!contact.realCapContact) missingActiveContacts++;
        else maximumActiveGapMM = Math.max(maximumActiveGapMM, Math.abs(contact.realCapContact.gapMM));
      }
      maximumPositivePenetrationMM = Math.max(maximumPositivePenetrationMM, result.maximumPositivePenetrationMM);
      maximumSampledSurfacePenetrationMM = Math.max(maximumSampledSurfacePenetrationMM,
        result.pianoSurfaceIntersections.maximumSampledInteriorDepthMM);
      maximumCompleteSurfacePenetrationMM = Math.max(maximumCompleteSurfacePenetrationMM,result.pianoSurfaceIntersections.maximumTriangleDepthMM);
      handResults.push(result);
    }
    if (handResults.some(result => result.fullHandCollisionCount > 0
      || result.pianoSurfaceIntersections.analyticDepthViolations > 0)) framesWithDeepPenetration++;
    if (handResults.some(result => result.pianoSurfaceIntersections.crossingPairs > 0)) framesWithSurfaceCrossings++;
    if (handResults.some(result => result.pianoSurfaceIntersections.unresolvedSkinTriangles.length > 0)) framesWithUnresolvedSurfaceCrossings++;
    if (handResults.some(result => result.selfIntersections.pairs > 0)) framesWithFingerIntersections++;
    rows.push({ ...observed, keyDifferences, hands: handResults });
  }
  const changed: string[] = [];
  for (const [file, bytes] of captured) if (sha256(await readFile(resolve(snapshotRoot, file))) !== sha256(bytes)) changed.push('snapshot/' + file);
  for (const [file, bytes] of inspectionSources) if (sha256(await readFile(resolve(file))) !== sha256(bytes)) changed.push(file);
  const report = {
    source: 'Actual Helium submitted world matrices and morph weights; no pose(time) or inferred hand trajectory is called.',
    recordingHashes: recording.hashes, manifestSHA256: sha256(manifestBytes), stage: provenance.stage,
    inspectionRuntime: { node: process.version, threeRevision: REVISION },
    inspectedSourceHashes: Object.fromEntries([...inspectionSources].map(([file, bytes]) => [file, sha256(bytes)])),
    capturedSourceHashes: Object.fromEntries(capturedFiles.map(file => [file, manifest[file]])),
    frameRange: [first, last], recordedFrames: recording.metadata.frames, inspectedFrames: rows.length,
    completeRecordingInspected: first === 0 && last === recording.metadata.frames,
    changedDuringRun: changed, measurementDefinitions: { ...measurementDefinitions,
      activeContacts: 'Per-frame occurrence requests selected from the captured mechanical window, including both attack-start and release-end even at depth zero. Shared finger/key boundaries retain both occurrences as required contacts; this is not half-open finger occupancy, observed successful contact or audible-note count. Paused poses remain inspectable.',
      temporal: 'Only the actual submitted frames in frameRange are inspected, using their recorded wall/music times. The capture is sampled at most 60 Hz. No synthetic 120 Hz, event-boundary or knot samples are added. observedJointMotion reports actual adjacent-frame finite differences, not continuous speed bounds.',
    },
    summary: { maximumMatrixResidual, maximumKeyDepthDifference, activeContacts, missingActiveContacts,
      maximumActiveGapMM, maximumPositivePenetrationMM, maximumSampledSurfacePenetrationMM, maximumCompleteSurfacePenetrationMM,
      framesWithDeepPenetration, framesWithSurfaceCrossings, framesWithUnresolvedSurfaceCrossings, framesWithFingerIntersections },
    limitations: [
      'Submitted frames are not physical display timestamps or acoustic output measurements.',
      'Music time was recorded as Float32. Key-depth comparisons allow 0.002 travel fraction for timestamp quantization; the raw maximum is reported.',
      'No planned target is synthesized; target-fit residuals are null.',
      'The shared surface reviewer defines its inspected domains. This report is not a professional musical, full-body, anatomical or Vision Pro acceptance.',
    ],
    observedJointMotion,
    rows,
  };
  if (changed.length) throw new Error('Inputs changed during observed-frame review: ' + changed.join(', '));
  await writeFile(resolve(output), JSON.stringify(report, null, 2) + '\n');
  console.log(JSON.stringify({ output: resolve(output), frameRange: report.frameRange, summary: report.summary }));
} finally { await vite.close(); }

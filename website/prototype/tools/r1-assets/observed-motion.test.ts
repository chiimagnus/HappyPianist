import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile, writeFile, mkdtemp, mkdir, rm } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createServer } from 'vite';
import { Matrix3, Matrix4, Quaternion, Vector3, type Object3D } from 'three';
import { measureObservedJointMotion, observedContactIDs, sha256, type ObservedMotion } from './observed-motion.ts';
import { loadReviewGLB } from './glb-for-review.ts';
import { HandFrameReviewer } from './hand-frame-review.ts';
import type { ContactNote } from '../../src/scene/motion.ts';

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

test('observed requests keep every occurrence at shared zero-depth mechanical boundaries', async (t) => {
  const server = await createServer({ logLevel: 'silent',
    server: { middlewareMode: true, ws: false, hmr: false, watch: null }, appType: 'custom' });
  try {
    const motion = await server.ssrLoadModule('/src/scene/motion.ts') as typeof import('../../src/scene/motion.ts');
    const notes: ContactNote[] = (['left', 'right'] as const).flatMap(hand => {
      const midi = hand === 'left' ? 48 : 60, id = 'repeated-source-' + hand;
      return [
        { id, occurrenceID: 'first-' + hand, hand, finger: 2, midi, velocity: .6,
          attackStart: .875, time: 1, release: 1.125, releaseEnd: 1.25, duration: .125 },
        { id, occurrenceID: 'second-' + hand, hand, finger: 2, midi, velocity: .6,
          attackStart: 1.25, time: 1.375, release: 1.625, releaseEnd: 1.75, duration: .25 },
        { id: 'held-' + hand, hand, finger: 3, midi: midi + 4, velocity: .6,
          attackStart: .75, time: .875, release: 1.5, releaseEnd: 1.625, duration: .625 },
      ];
    });
    const gates = motion.prepareKeyMotion(notes);
    await t.test('selection uses explicit gates and includes exact release-end without extending occupancy', () => {
      for (const side of ['left', 'right'] as const) {
        for (const event of motion.handMechanicalEvents(notes, side, gates)) {
          const selected = observedContactIDs(event.time, gates);
          assert.deepEqual(notes.filter(note => note.hand === side && selected.has(motion.noteIdentity(note)))
            .map(motion.noteIdentity).sort(), event.contactIDs);
        }
        const first = 'first-' + side, second = 'second-' + side;
        assert.equal(observedContactIDs(.875 - 1e-9, gates).has(first), false);
        assert.equal(observedContactIDs(.875, gates).has(first), true);
        assert.equal(observedContactIDs(1.25 - 1e-9, gates).has(second), false);
        assert.equal(observedContactIDs(1.25, gates).has(first), true);
        assert.equal(observedContactIDs(1.25, gates).has(second), true);
        assert.equal(observedContactIDs(1.25 + 1e-9, gates).has(first), false);
        assert.equal(observedContactIDs(1.75, gates).has(second), true);
        assert.equal(observedContactIDs(1.75 + 1e-9, gates).has(second), false);
      }
      assert.equal(observedContactIDs(.7, gates).size, 0);
      assert.equal(observedContactIDs(1.8, gates).size, 0);
    });
    await t.test('actual GLB review preserves both IDs, zero depth, required contact and the held finger', async () => {
      // Real meshes test request/measurement identity only; the invented score and bind pose do not prove a recital.
      const [{ scene: character }, { scene: piano }, calibration] = await Promise.all([
        loadReviewGLB(await readFile(new URL('../../public/assets/r1/performer.glb', import.meta.url))),
        loadReviewGLB(await readFile(new URL('../../public/assets/r1/piano.glb', import.meta.url))),
        server.ssrLoadModule('/src/scene/handContact.ts') as Promise<typeof import('../../src/scene/handContact.ts')>,
      ]);
      character.updateMatrixWorld(true); piano.updateMatrixWorld(true);
      const { hands, missing } = motion.readHandBindings(character, notes);
      assert.deepEqual(missing, []);
      const rest = new Map<Object3D, { q: Quaternion; p: Vector3 }>();
      character.traverse(node => rest.set(node, { q: node.quaternion.clone(), p: node.position.clone() }));
      calibration.calibrateHandSurfaces(character, hands);
      const reviewer = new HandFrameReviewer({ piano, geometry: motion.pianoGeometry, hands, rest });
      const time = 1.25, selected = observedContactIDs(time, gates);
      for (const side of ['left', 'right'] as const) {
        const own = notes.filter(note => note.hand === side && selected.has(motion.noteIdentity(note)));
        const result = reviewer.evaluate(side, own.map(note => ({
          note, active: true, depth: motion.keyDepression(note, time, gates.get(motion.noteIdentity(note))),
        })));
        assert.deepEqual(result.digits.map(digit => digit.id), own.map(motion.noteIdentity));
        const repeated = result.digits.filter(digit => digit.finger === 2);
        assert.equal(repeated.length, 2);
        assert.deepEqual(repeated.map(digit => digit.depth), [0, 0]);
        assert.ok(repeated.every(digit => digit.active));
        assert.equal(repeated[0].joints.length, 3);
        assert.ok(repeated[0].joints.flat().every(Number.isFinite));
        assert.deepEqual(repeated[0].joints, repeated[1].joints);
        assert.equal(result.digits.find(digit => digit.id === 'held-' + side)?.depth, 1);
      }
    });
    await t.test('missing discrete support stays null while actual GLB cap and surface checks remain identical', async () => {
      // Reposition actual meshes to inspect measurement semantics; this is not a recital pose.
      const [{ scene: character }, { scene: piano }, calibration] = await Promise.all([
        loadReviewGLB(await readFile(new URL('../../public/assets/r1/performer.glb', import.meta.url))),
        loadReviewGLB(await readFile(new URL('../../public/assets/r1/piano.glb', import.meta.url))),
        server.ssrLoadModule('/src/scene/handContact.ts') as Promise<typeof import('../../src/scene/handContact.ts')>,
      ]);
      character.updateMatrixWorld(true); piano.updateMatrixWorld(true);
      const { hands, missing } = motion.readHandBindings(character, notes);
      assert.deepEqual(missing, []);
      const rest = new Map<Object3D, { q: Quaternion; p: Vector3 }>();
      character.traverse(node => rest.set(node, { q: node.quaternion.clone(), p: node.position.clone() }));
      calibration.calibrateHandSurfaces(character, hands);
      const reviewer = new HandFrameReviewer({ piano, geometry: motion.pianoGeometry, hands, rest });
      for (const side of ['left', 'right'] as const) {
        const hand = hands.find(hand => hand.side === side)!;
        const note = notes.find(note => note.hand === side)!;
        const digit = hand.digits.find(digit => digit.number === note.finger)!;
        const key = motion.keys.get(note.midi)!, keyNode = piano.getObjectByName(key.node)!;
        const mesh = digit.surface!.mesh;
        for (const depth of [0, 1]) {
          keyNode.rotation.x = key.maxAngle * depth; piano.updateMatrixWorld(true);
          const normal = digit.normalLocal.clone().applyNormalMatrix(new Matrix3().getNormalMatrix(mesh.matrixWorld.clone()
            .multiply(mesh.bindMatrixInverse).multiply(digit.bones[2].matrixWorld)));
          character.quaternion.premultiply(new Quaternion().setFromUnitVectors(normal, new Vector3(0,-1,0)));
          character.updateMatrixWorld(true); mesh.skeleton.update();
          const skin = mesh.getVertexPosition(digit.surface!.index,new Vector3()).applyMatrix4(mesh.matrixWorld);
          character.position.add(motion.keyContact(key,depth).sub(skin));
          character.updateMatrixWorld(true); mesh.skeleton.update();
          const request = { note, active: true, depth };
          const first = reviewer.evaluate(side,[request]).digits[0].realCapContact;
          assert.ok(first,'the actual finite key has a classified volar contact candidate');
          character.position.y -= first.gapMM / 1000;
          character.updateMatrixWorld(true); mesh.skeleton.update();
          const settled = reviewer.evaluate(side,[request]).digits[0].realCapContact;
          assert.ok(settled && Math.abs(settled.gapMM)<.001);
          const target = new Vector3().fromArray(settled.cap);
          const explicit = reviewer.evaluate(side,[{...request,target,surfaceIndex:settled.index}]);
          const absent = reviewer.evaluate(side,[{...request,target}]);
          const a=explicit.digits[0],b=absent.digits[0];
          assert.equal(a.supportIndex,settled.index);
          assert.ok(a.supportResidualMM!==null && a.supportResidualMM<.001);
          for(const key of ['supportIndex','supportResidualMM','supportPosition','supportLocalNormal','supportWorldNormal'] as const)
            assert.equal(b[key],null,'no missing-index fallback: '+key);
          assert.deepEqual(b.realCapContact,a.realCapContact);
          assert.equal(b.actualSurfaceMM,a.actualSurfaceMM);
          assert.ok(b.actualSurfaceMM!==null && b.actualSurfaceMM<.001);
          assert.equal(absent.maximumPositivePenetrationMM,explicit.maximumPositivePenetrationMM);
          assert.deepEqual(absent.pianoSurfaceIntersections,explicit.pianoSurfaceIntersections);
          assert.deepEqual(absent.selfIntersections,explicit.selfIntersections);
        }
      }
    });
  } finally { await server.close(); }
});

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

for(const key of ['src/scene/handSelfContact.ts','src/scene/handSurfaces.ts'])test('observed source preflight preserves old captures and verifies '+key, async t => {
  const project=fileURLToPath(new URL('../../',import.meta.url));
  const required=['public/assets/r1/performer.glb','public/assets/r1/piano.glb','public/assets/r1/piano-geometry.json',
    'public/assets/r1/recital-motion.json','src/data/satie-gymnopedie-1.json','src/scene/motion.ts','src/music.ts','package.json','package-lock.json'];
  for(const mode of ['old-absent','captured','missing-hash','stale','deleted'])await t.test(mode,async()=>{
    const root=await mkdtemp(join(tmpdir(),'hp-observed-self-source-'));
    try {
      // Only source preflight is exercised: synthetic matrices/assets must stop at the intentional output-alias guard.
      const manifest:Record<string,string>={},files=[...required,...(mode==='old-absent'?[]:[key])];
      for(const file of files){const bytes=Buffer.from('identity-contract fixture '+file);await mkdir(dirname(join(root,file)),{recursive:true});await writeFile(join(root,file),bytes);manifest[file]=sha256(bytes);}
      if(mode==='missing-hash')delete manifest[key];
      if(mode==='stale')await writeFile(join(root,key),'changed evaluator');
      if(mode==='deleted')await rm(join(root,key));
      const manifestBytes=Buffer.from(JSON.stringify(manifest));await writeFile(join(root,'review-source.json'),manifestBytes);
      const recording=fixture(rootBone,[{wallMS:0,poses:{root:matrix(0)}}]);
      recording.metadata.keys=Array.from({length:88},(_,i)=>({name:'key-'+i,midi:i+21}));
      recording.metadata.provenance={immutableSnapshot:true,manifestSHA256:sha256(manifestBytes),stage:null,entry:''};
      const prefix=join(root,'recording'),metadata=Buffer.from(JSON.stringify(recording.metadata));
      await writeFile(prefix+'.json',metadata);await writeFile(prefix+'.f32',Buffer.from(recording.values.buffer));
      const result=spawnSync(process.execPath,['tools/r1-assets/review-observed-motion.ts','--recording='+prefix,'--snapshot='+root,'--report='+prefix+'.json'],{cwd:project,encoding:'utf8',timeout:15000});
      assert.equal(result.error,undefined);assert.notEqual(result.status,0);
      if(mode==='old-absent'||mode==='captured')assert.match(result.stderr,/observed review report must not replace an input/);
      else {assert.ok(result.stderr.includes(key));assert.doesNotMatch(result.stderr,/observed review report must not replace an input/);}
      assert.deepEqual(await readFile(prefix+'.json'),metadata,'source failure must preserve the recording');
    }finally{await rm(root,{recursive:true,force:true});}
  });
});

for(const key of ['src/scene/handSelfContact.ts','src/scene/handSurfaces.ts'])test('normal snapshot recursion and recorder manifest validation include '+key+' without browser access',async()=>{
  const project=fileURLToPath(new URL('../../',import.meta.url)),root=await mkdtemp(join(tmpdir(),'hp-snapshot-self-source-'));
  try {
    const files=new Map<string,Buffer>([
      [key,await readFile(join(project,key))],
      ['src/data/satie-gymnopedie-1.json',Buffer.from(JSON.stringify({id:'identity-fixture',duration:1,notes:[{attackStart:0,releaseEnd:1}]}))],
      ['tools/audio-probe.js',Buffer.from('// not executed')],['tools/live-motion-probe.js',Buffer.from('// not executed')],
      ...['performer.glb','piano.glb','piano-geometry.json','recital-motion.json'].map(name=>['public/assets/r1/'+name,Buffer.from('identity fixture '+name)] as [string,Buffer]),
    ]);
    for(const [file,bytes] of files){await mkdir(dirname(join(root,file)),{recursive:true});await writeFile(join(root,file),bytes);}
    const code='import importlib.util,json,pathlib,sys; spec=importlib.util.spec_from_file_location("snapshot",sys.argv[1]); module=importlib.util.module_from_spec(spec); spec.loader.exec_module(module); print(json.dumps(module.fingerprint(pathlib.Path(sys.argv[2]),module.NAMES)))';
    const result=spawnSync('python3',['-c',code,join(project,'tools/review-snapshot.py'),root],{encoding:'utf8',timeout:10000});
    assert.equal(result.status,0,result.stderr);const manifest=JSON.parse(result.stdout);
    assert.equal(manifest[key],sha256(files.get(key)!));await writeFile(join(root,'review-source.json'),JSON.stringify(manifest));
    await mkdir(join(root,'dist/assets/r1'),{recursive:true});
    await writeFile(join(root,'dist/index.html'),'<script src="/assets/identity-fixture.js"></script>');
    await writeFile(join(root,'dist/assets/identity-fixture.js'),'// identity-only fixture, never run');
    for(const [file,bytes] of files)if(file.startsWith('public/'))await writeFile(join(root,'dist',file.slice(7)),bytes);
    const {readSnapshot}=await import('../record-helium-performance.mjs');
    assert.equal((await readSnapshot(root)).provenance.sourceFileCount,Object.keys(manifest).length);
    await writeFile(join(root,key),'changed after capture');
    await assert.rejects(readSnapshot(root),(error:Error)=>error.message.includes('Frozen source changed: '+key));
  }finally{await rm(root,{recursive:true,force:true});}
});

/** Independent offline inspection of the actual exported skin, score and piano.
 * Run: node tools/r1-assets/review-motion.ts
 * Textures alone are removed for Node; meshes, morphs, weights and bind matrices remain unchanged.
 * A report is evidence for inspection, not a claim of anatomical or pedagogical certification.
 */
import { readFile, writeFile } from 'node:fs/promises';
import { renameSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { cpus, platform, arch } from 'node:os';
import { resolve } from 'node:path';
import { createServer } from 'vite';
import { loadReviewGLB } from './glb-for-review.ts';
import { Quaternion, Vector3, type Object3D, type SkinnedMesh } from 'three';
import { HandFrameReviewer, measurementDefinitions } from './hand-frame-review.ts';
import { createReviewArray, writeReviewJSON, type ReviewArray } from './stream-review.ts';

function saveCheckpoint(file:string,value:unknown) {
  const temporary=file+'.'+process.pid+'.tmp';
  writeFileSync(temporary,JSON.stringify(value)+'\n');
  renameSync(temporary,file);
}
function timingSummary(values:number[]) {
  const sorted=[...values].sort((a,b)=>a-b);
  const at=(fraction:number)=>sorted[Math.min(sorted.length-1,Math.floor(sorted.length*fraction))]??0;
  return {samples:sorted.length,p50:at(.5),p95:at(.95),max:sorted.at(-1)??0};
}
function quaternionAngleDegrees(first:Quaternion,second:Quaternion) {
  const delta=first.clone().normalize().conjugate().multiply(second.clone().normalize()).normalize();
  return 2*Math.atan2(Math.hypot(delta.x,delta.y,delta.z),Math.abs(delta.w))*180/Math.PI;
}
function reviewTemporal(motion:any,piece:any,contract:any,fingerSpeed:number,gates:Map<string,any>,identity:(note:any)=>string) {
  const release=(note:any)=>note.release??note.time+note.duration;
  const first=0,last=piece.duration;
  const boundaries=piece.notes.flatMap((note:any)=>[
    {time:gates.get(identity(note))!.pressStart,kind:'prepare-to-press',id:identity(note),hand:note.hand},
    {time:note.time,kind:'strike-to-held',id:identity(note),hand:note.hand},
    {time:release(note),kind:'held-to-release',id:identity(note),hand:note.hand},
    {time:gates.get(identity(note))!.releaseEnd,kind:'release-to-transfer',id:identity(note),hand:note.hand},
  ]);
  const closest=(time:number,hand:string)=>{
    let best:any=null;
    for(const entry of boundaries)if(entry.hand===hand&&(!best||Math.abs(entry.time-time)<Math.abs(best.time-time)))best=entry;
    return best?{...best,offsetSeconds:time-best.time}:null;
  };
  const rates=[],violations:any[]=[];
  for(const rate of [1,contract.maximumPlaybackRate]) {
    const times=new Set<number>([first,last]);
    for(let i=0;i<=Math.ceil((last-first)*120/rate);i++)times.add(Math.min(last,first+i*rate/120));
    for(const entry of boundaries)for(const offset of [-.0001,0,.0001])if(entry.time+offset>=first&&entry.time+offset<=last)times.add(entry.time+offset);
    for(const hand of motion.hands)for(const frame of hand.frames)for(const offset of [-.00001,0,.00001])
      if(frame.time+offset>=first&&frame.time+offset<=last)times.add(frame.time+offset);
    const ordered=[...times].sort((a,b)=>a-b).filter((time,index,array)=>index===0||time-array[index-1]>1e-8);
    const maximum=()=>({value:0,at:null as any});
    const wristSpeed=maximum(),wristAngularSpeed=maximum(),wristStepMM=maximum(),wristQuaternionStepDegrees=maximum();
    const jointAngularSpeed=maximum(),fingerAngularSpeed=maximum(),jointQuaternionStepDegrees=maximum(),elbowSpeed=maximum(),armAxisDegrees=maximum();
    const previous=new Map<string,any>(),poseMS:number[]=[];
    const update=(metric:any,value:number,at:any)=>{if(value>metric.value){metric.value=value;metric.at=at;}};
    for(const time of ordered) {
      const began=performance.now();motion.pose(time);poseMS.push(performance.now()-began);
      for(const hand of motion.hands) {
        const wrist=hand.wrist.getWorldPosition(new Vector3()),rotation=hand.wrist.getWorldQuaternion(new Quaternion());
        const elbow=hand.forearm.getWorldPosition(new Vector3());
        const bones=[hand.upper,hand.forearm,hand.wrist,...hand.digits.flatMap((digit:any)=>digit.bones)];
        const local=bones.map((bone:Object3D)=>bone.quaternion.clone()),before=previous.get(hand.side);
        update(armAxisDegrees,wrist.clone().sub(elbow).normalize().angleTo(new Vector3(0,1,0).applyQuaternion(rotation))*180/Math.PI,
          {time,hand:hand.side,boundary:closest(time,hand.side)});
        if(before&&time>before.time+1e-9) {
          const dt=(time-before.time)/rate,step=wrist.distanceTo(before.wrist),angle=quaternionAngleDegrees(before.rotation,rotation);
          const at={time,musicDeltaSeconds:time-before.time,wallDeltaSeconds:dt,hand:hand.side,boundary:closest(time,hand.side)};
          update(wristSpeed,step/dt,at);update(wristStepMM,step*1000,at);
          update(wristAngularSpeed,angle/dt,at);update(wristQuaternionStepDegrees,angle,at);
          update(elbowSpeed,elbow.distanceTo(before.elbow)/dt,at);
          local.forEach((q:Quaternion,i:number)=>{
            const delta=quaternionAngleDegrees(before.local[i],q),detail={...at,bone:bones[i].name};
            update(jointAngularSpeed,delta/dt,detail);if(i>=3)update(fingerAngularSpeed,delta/dt,detail);update(jointQuaternionStepDegrees,delta,detail);
          });
        }
        previous.set(hand.side,{time,wrist,rotation,elbow,local});
      }
    }
    for(const [kind,metric,limit,conversion]of [
      ['wrist-linear',wristSpeed,contract.maximumLinearMetersPerSecond,1],
      ['wrist-angular',wristAngularSpeed,contract.maximumAngularRadiansPerSecond,Math.PI/180],
      ['finger-angular',fingerAngularSpeed,fingerSpeed,Math.PI/180],
    ] as const)if(!Number.isFinite(metric.value)||metric.value*conversion>limit+1e-7)
      violations.push({rate,kind,observed:metric.value*conversion,limit,at:metric.at,unit:kind==='wrist-linear'?'m/wall-second':'rad/wall-second'});
    rates.push({rate,frames:ordered.length,range:[first,last],wristSpeed,wristAngularSpeed,wristStepMM,wristQuaternionStepDegrees,
      jointAngularSpeed,fingerAngularSpeed,jointQuaternionStepDegrees,elbowSpeed,armAxisDegrees,poseMS:timingSummary(poseMS)});
  }
  return {hz:120,units:{speed:'metres per playback wall second',angularSpeed:'degrees per playback wall second',step:'millimetres or degrees as labelled'},rates,violations};
}


type FrameAssessment = ReturnType<HandFrameReviewer['evaluate']>;
interface EndpointSample {
  hand:string;time:number;events:{kind:string;occurrenceID:string}[];occupiedIDs:string[];ids:string[];
  depths:Record<string,number>;fingerParameters:number[]|null;
  actualWrist:number[];actualRotation:number[];wristResidualMM:number|null;evaluation:FrameAssessment;
}
function endpointEvidence(row:EndpointSample) {
  const contacts=row.evaluation.digits.filter(digit=>row.ids.includes(digit.id)).map(digit=>({
    id:digit.id,midi:digit.midi,finger:digit.finger,depth:row.depths[digit.id],capGapMM:digit.realCapContact?.gapMM??null,
    targetSurfaceMM:digit.actualSurfaceMM??null,volarNormal:digit.realCapContact?.normal??null,
  }));
  return {hand:row.hand,time:row.time,events:row.events,occupiedIDs:row.occupiedIDs,contactIDs:row.ids,
    fingerParameters:row.fingerParameters,actualWrist:row.actualWrist,actualRotation:row.actualRotation,wristResidualMM:row.wristResidualMM,contacts,
    maxPositivePenetrationMM:row.evaluation.maximumPositivePenetrationMM,
    maxSurfaceWitnessDepthMM:row.evaluation.pianoSurfaceIntersections.maximumSampledInteriorDepthMM,
    unresolvedSurfaceTriangles:row.evaluation.pianoSurfaceIntersections.unresolvedSkinTriangles.length,
    fingerIntersectionPairs:row.evaluation.selfIntersections.pairs};
}
type EndpointEvidence = ReturnType<typeof endpointEvidence>;
function endpointFailed(row:EndpointEvidence) {
  return row.wristResidualMM===null||!Number.isFinite(row.wristResidualMM)||row.wristResidualMM>.05
    ||![row.maxPositivePenetrationMM,row.maxSurfaceWitnessDepthMM].every(value=>Number.isFinite(value)&&value>=0&&value<=.5)
    ||row.unresolvedSurfaceTriangles>0||row.fingerIntersectionPairs>0
    ||JSON.stringify(row.contacts.map(contact=>contact.id).sort())!==JSON.stringify([...row.contactIDs].sort())
    ||row.contacts.some(contact=>!Number.isFinite(contact.depth)||contact.depth<0||contact.depth>1
      ||contact.capGapMM===null||!Number.isFinite(contact.capGapMM)||Math.abs(contact.capGapMM)>.5
      ||contact.targetSurfaceMM===null||!Number.isFinite(contact.targetSurfaceMM)||contact.targetSurfaceMM<0||contact.targetSurfaceMM>.5);
}
function wristTracksFrom(rows:EndpointEvidence[],sides:string[]) {
  return sides.map(hand=>({hand,samples:rows.filter(row=>row.hand===hand).sort((a,b)=>a.time-b.time).map(row=>({
    time:row.time,events:row.events,occupiedIDs:row.occupiedIDs,contactIDs:row.contactIDs,
    position:row.actualWrist,rotation:row.actualRotation,fingerParameters:row.fingerParameters,
    contacts:row.contacts.map(({id,midi,finger,depth})=>({id,midi,finger,depth})),
  }))}));
}

function endpointValidationFrom(rows:EndpointEvidence[],scope:string,contract:any,measureEventMotion?:any) {
  const eventMotionFailures:any[]=[];
  if(measureEventMotion)for(const hand of ['left','right']) {
    const ordered=rows.filter(row=>row.hand===hand).sort((a,b)=>a.time-b.time);
    const pose=(row:EndpointEvidence)=>{
      if(row.fingerParameters?.length!==25||!row.fingerParameters.every(Number.isFinite))throw new Error('Missing verified event finger parameters.');
      return {parameters:[0,0,0,0,0,0,...row.fingerParameters],position:new Vector3().fromArray(row.actualWrist),rotation:new Quaternion().fromArray(row.actualRotation)};
    };
    for(let index=1;index<ordered.length;index++) {
      const before=ordered[index-1],after=ordered[index];
      const motion=measureEventMotion(pose(before),pose(after),hand==='left',after.time-before.time,before.occupiedIDs.length===0);
      if(!motion.speedValid)eventMotionFailures.push({hand,from:before.time,to:after.time,reason:'event-motion-limit',...motion});
    }
  }
  return {kind:measureEventMotion?'actual-glb-mechanical-events':'actual-runtime-mechanical-events',scope,motionContract:contract,
    thresholdsMM:{capGap:.5,targetSurface:.5,penetration:.5,wrist:.05},
    failureCount:rows.filter(endpointFailed).length+eventMotionFailures.length,eventMotionFailures,rows};
}

function assessmentFailures(row:FrameAssessment) {
  const active=row.digits.filter(digit=>digit.active),surface=row.pianoSurfaceIntersections;
  return [
    ...(active.some(digit=>!digit.realCapContact)?['missing-volar-contact']:[]),
    ...(active.some(digit=>digit.realCapContact&&(!Number.isFinite(digit.realCapContact.gapMM)||Math.abs(digit.realCapContact.gapMM)>.5))?['volar-gap']:[]),
    ...(active.some(digit=>digit.actualSurfaceMM===null||!Number.isFinite(digit.actualSurfaceMM)||digit.actualSurfaceMM>.5)?['target-surface-gap']:[]),
    ...(row.maximumPositivePenetrationMM>.5?['skin-vertex-inside-piano']:[]),
    ...(surface.maximumSampledInteriorDepthMM>.5?['skin-face-inside-piano']:[]),
    ...(surface.unresolvedSkinTriangles.length?['unresolved-surface-crossing']:[]),
    ...(row.selfIntersections.pairs?['finger-surface-intersection']:[]),
  ];
}

const cwd = process.cwd();
const path = (file: string) => resolve(cwd, file);
const digest = (bytes: Buffer | string) => createHash('sha256').update(bytes).digest('hex');
const reportPath = process.argv.find((arg) => arg.startsWith('--report='))?.slice(9) ?? '/tmp/happypianist-r1-motion-review.json';
const performerDirectory = process.argv.find((arg) => arg.startsWith('--performer-dir='))?.slice(16);
const clipOverride = process.argv.find((arg) => arg.startsWith('--clip='))?.slice(7);
const inputPath = (file: string) => file.endsWith('/recital-motion.json') && clipOverride ? resolve(clipOverride) : performerDirectory && (file.endsWith('/performer.glb') || file.endsWith('/performer-rig.json') || file.endsWith('/recital-motion.json'))
  ? resolve(performerDirectory, file.split('/').at(-1)!) : path(file);
const preparing = process.argv.includes('--prepare');
const endpointsOnly=process.argv.includes('--endpoints-only');
const endpointReview=process.argv.find(arg=>arg.startsWith('--review-endpoints='))?.slice(19);
const endpointRefinement=process.argv.find(arg=>arg.startsWith('--refine-endpoints='))?.slice(19);
const endpointSeed=process.argv.find(arg=>arg.startsWith('--seed-endpoints='))?.slice(17);
if(endpointRefinement&&endpointSeed)throw new Error('Choose --refine-endpoints or --seed-endpoints, not both.');
if(endpointRefinement&&(!preparing||!endpointsOnly))throw new Error('Strict endpoint refinement requires --prepare --endpoints-only.');
if(endpointSeed&&!preparing)throw new Error('Endpoint parameter seeds require --prepare and are always re-solved.');
const endpointHand=process.argv.find(arg=>arg.startsWith('--endpoint-hand='))?.slice(16);
const endpointWindow=process.argv.find(arg=>arg.startsWith('--endpoint-window='))?.slice(18);
if(endpointsOnly&&!preparing)throw new Error('--endpoints-only requires --prepare.');
if((endpointHand||endpointWindow)&&!endpointsOnly)throw new Error('Endpoint subsets cannot produce a runtime clip.');
if(endpointHand&&!['left','right'].includes(endpointHand))throw new Error('Invalid endpoint hand.');
const endpointRange=endpointWindow?.split(':').map(Number);
if(process.argv.some(arg=>arg==='--seed-previous-wrist'||arg.startsWith('--previous-wrist-radius=')))throw new Error('Previous-event initialization is now part of the mechanical-event planner.');
if(endpointRange&&(endpointRange.length!==2||!endpointRange.every(Number.isFinite)||endpointRange[0]>endpointRange[1]))throw new Error('Invalid endpoint window.');
const strikeIntermediates=process.argv.includes('--strike-intermediates');
if(strikeIntermediates&&!endpointReview)throw new Error('--strike-intermediates requires --review-endpoints.');
for(const flag of ['--trial-fingering','--study-cases','--all-cases'])if(process.argv.includes(flag))
  throw new Error(flag+' is obsolete; use an explicit performance input, --study-window, or --cases=id1,id2.');
const requestedCases=process.argv.find(arg=>arg.startsWith('--cases='))?.slice(8).split(',');
if(requestedCases?.some(id=>!id))throw new Error('Empty case occurrence ID.');
const studyWindow=process.argv.find(arg=>arg.startsWith('--study-window='))?.slice(15);
const pieceFile=process.argv.find(arg=>arg.startsWith('--piece-file='))?.slice(13);

if(preparing&&!clipOverride)throw new Error('Offline preparation requires an explicit --clip candidate output; promotion follows independent review.');
const start = performance.now();
const files = ['src/music.ts', 'src/scene/expression.ts', 'src/scene/motion.ts', 'src/scene/handContact.ts', 'src/scene/pianoCollision.ts', 'src/scene/lowerBody.ts', 'src/scene/PianoScene.tsx', 'src/data/satie-gymnopedie-1.json',
  'public/assets/r1/performer.glb', 'public/assets/r1/performer-rig.json', 'public/assets/r1/piano.glb', 'public/assets/r1/piano-geometry.json',
  'tools/r1-assets/review-motion.ts', 'tools/r1-assets/hand-frame-review.ts', 'tools/r1-assets/piano-surface-review.ts', 'tools/r1-assets/glb-for-review.ts', 'tools/r1-assets/stream-review.ts', ...(pieceFile?[pieceFile]:[]), ...(endpointRefinement?[endpointRefinement]:[]), ...(endpointSeed?[endpointSeed]:[]), ...(endpointReview?[endpointReview]:preparing ? [] : ['public/assets/r1/recital-motion.json'])];
const snapshots = new Map(await Promise.all(files.map(async (file) => [file, await readFile(inputPath(file))] as const)));
const hashes = Object.fromEntries([...snapshots].map(([file, bytes]) => [file, digest(bytes)]));
const performanceSource={path:inputPath(pieceFile??'src/data/satie-gymnopedie-1.json'),sha256:hashes[pieceFile??'src/data/satie-gymnopedie-1.json']};

const vite = await createServer({ logLevel: 'error', server: { middlewareMode: true, ws:false, hmr:false, watch: null }, appType: 'custom' });
const reviewArrays:ReviewArray[]=[];
try {
  const motionModule = await vite.ssrLoadModule('/src/scene/motion.ts');
  const music = await vite.ssrLoadModule('/src/music.ts');
  for (const file of files.filter((file) => file.endsWith('.ts') || file.endsWith('.tsx') || file.endsWith('.json')))
    if (digest(await readFile(inputPath(file))) !== hashes[file]) throw new Error(file + ' changed while importing; repeat against a stable revision.');
  const [{ scene: character }, { scene: piano }] = await Promise.all([
    loadReviewGLB(snapshots.get('public/assets/r1/performer.glb')!), loadReviewGLB(snapshots.get('public/assets/r1/piano.glb')!),
  ]);
  const sourcePiece = pieceFile?{...music.pieces[0],...JSON.parse(snapshots.get(pieceFile)!.toString())}:music.pieces[0];
  music.assertPerformanceFacts(sourcePiece);
  const gates=motionModule.prepareKeyMotion(sourcePiece.notes);
  let piece=sourcePiece;
  if(studyWindow) {
    const [from,to]=studyWindow.split(':').map(Number);
    if(!Number.isFinite(from)||!Number.isFinite(to)||from>=to)throw new Error('Invalid --study-window start:end');
    piece={...piece,notes:piece.notes.filter((note:any)=>{const gate=gates.get(motionModule.noteIdentity(note));return gate.pressStart<=to&&gate.releaseEnd>=from;})};
  }
  const activeAt=(note:any,time:number)=>{const gate=gates.get(motionModule.noteIdentity(note));return time>=gate.pressStart&&time<=gate.releaseEnd;};
  const allCaseIDs=[...new Map(piece.notes.map((note:any)=>[note.hand+':'+note.time,motionModule.noteIdentity(note)])).values()] as string[];
  const caseIDs=requestedCases??allCaseIDs;
  if(caseIDs.some(id=>!piece.notes.some((note:any)=>motionModule.noteIdentity(note)===id)))throw new Error('Unknown case occurrence ID.');
  if(new Set(caseIDs.map(id=>{const note=piece.notes.find((entry:any)=>motionModule.noteIdentity(entry)===id);return note.hand+':'+note.time;})).size!==caseIDs.length)
    throw new Error('Cases must identify distinct hand/onset groups.');
  if(endpointReview) {
    const checkpoint=JSON.parse(snapshots.get(endpointReview)!.toString());
    const expected={performer:hashes['public/assets/r1/performer.glb'],rig:hashes['public/assets/r1/performer-rig.json'],
      performance:digest(JSON.stringify(piece.notes)),geometry:digest(JSON.stringify(JSON.parse(snapshots.get('public/assets/r1/piano-geometry.json')!.toString())))};
    if(checkpoint.kind!=='diagnostic-contact-endpoints'||checkpoint.version!==2||!Array.isArray(checkpoint.events))throw new Error('Invalid mechanical-event diagnostic.');
    for(const [key,value]of Object.entries(expected))if(checkpoint.hashes?.[key]!==value)throw new Error('Endpoint diagnostic identity mismatch: '+key);
    for(const key of ['src/music.ts','src/scene/motion.ts','src/scene/handContact.ts','src/scene/expression.ts','src/scene/pianoCollision.ts','tools/r1-assets/piano-surface-review.ts','public/assets/r1/piano.glb'])
      if(checkpoint.sourceHashes?.[key]!==hashes[key])throw new Error('Endpoint replay source changed: '+key);
    const {hands,missing}=motionModule.readHandBindings(character,piece.notes);
    if(missing.length)throw new Error('Incomplete endpoint rig: '+missing.join(', '));
    const {calibrateHandSurfaces,handTrajectory,fingerLocalRotations,measureEventMotion}=await vite.ssrLoadModule('/src/scene/handContact.ts');
    calibrateHandSurfaces(character,hands);
    const {ExpressionMotion}=await vite.ssrLoadModule('/src/scene/expression.ts');
    const rest=new Map<Object3D,{q:Quaternion;p:Vector3}>();character.traverse(node=>rest.set(node,{q:node.quaternion.clone(),p:node.position.clone()}));
    const wrists=hands.map((hand:any)=>({position:hand.wrist.getWorldPosition(new Vector3()),rotation:hand.rotation.clone()}));
    const expression=new ExpressionMotion(character,piece),geometry=JSON.parse(snapshots.get('public/assets/r1/piano-geometry.json')!.toString());
    const reviewer=new HandFrameReviewer({piano,geometry,hands,rest}),rows:any[]=[];
    const actualRows=createReviewArray(reportPath),renderFrames=createReviewArray(reportPath+'.poses.json');
    reviewArrays.push(actualRows,renderFrames);
    const rigData=JSON.parse(snapshots.get('public/assets/r1/performer-rig.json')!.toString()),rig=character.getObjectByName('PerformerRig');
    if(!rig)throw new Error('Missing performer armature for captured endpoint rendering.');
    const captureBones=()=>Object.fromEntries(Object.keys(rigData.bones).map(name=>{
      const node=character.getObjectByName(name);if(!node)throw new Error('Missing captured bone: '+name);
      return [name,{position:node.position.toArray(),quaternion:node.quaternion.toArray(),scale:node.scale.toArray(),
        worldMatrix:node.matrixWorld.toArray(),relativeToRig:rig.matrixWorld.clone().invert().multiply(node.matrixWorld).toArray()}];
    }));
    const bind=captureBones();
    const expectedEvents=new Map(hands.map((hand:any)=>{
      const events=motionModule.handMechanicalEvents(piece.notes,hand.side,gates);
      return [hand.side,events.length?events:[{time:0,events:[],occupiedIDs:[],contactIDs:[]}]];
    }));
    const selectedEvents=new Map(hands.map((hand:any)=>[hand.side,checkpoint.events.filter((event:any)=>event.hand===hand.side).sort((a:any,b:any)=>a.time-b.time)]));
    if(checkpoint.events.some((event:any)=>!selectedEvents.has(event.hand)))throw new Error('Unknown mechanical-event hand.');
    for(const hand of hands) {
      const selected=selectedEvents.get(hand.side) as any[],expected=expectedEvents.get(hand.side) as any[];
      for(const [index,event]of selected.entries()) {
        const source=expected.find(value=>value.time===event.time);
        if(!source||index&&selected[index-1].time>=event.time
          ||['events','occupiedIDs','contactIDs'].some(key=>JSON.stringify(event[key])!==JSON.stringify(source[key])))
          throw new Error('Mechanical event differs from the score: '+hand.side+' '+event.time);
      }
    }
    const completeEndpoints=checkpoint.stage==='endpoints'&&piece.notes.length===sourcePiece.notes.length&&hands.every((hand:any)=>
      (selectedEvents.get(hand.side) as any[]).length===(expectedEvents.get(hand.side) as any[]).length);
    const trajectories=new Map(hands.filter((hand:any)=>(selectedEvents.get(hand.side) as any[]).length).map((hand:any)=>[
      hand.side,handTrajectory(hand,(selectedEvents.get(hand.side) as any[]).map((event:any)=>({...event,pose:{
        parameters:event.pose.parameters,position:new Vector3().fromArray(event.pose.position),rotation:new Quaternion().fromArray(event.pose.rotation),
      }})),true)]));
    const pairedTrajectories=hands.every((hand:any)=>trajectories.has(hand.side))?hands.map((hand:any)=>trajectories.get(hand.side)):undefined;
    const endpointScope=completeEndpoints?'paired-planned-wrists':pairedTrajectories?'partial-paired-planned-wrists':'opposite-wrist-bind';
    const phases=Array.from({length:17},(_,index)=>index/16),boundaryMismatches:any[]=[];
    const scheduled:any[]=[];
    for(const hand of hands) {
      const events=selectedEvents.get(hand.side) as any[];
      for(const [index,event]of events.entries()) {
        scheduled.push({hand,event,time:event.time,phase:1,kind:'event'});
        if(strikeIntermediates&&index)for(const phase of phases.slice(1,-1))
          scheduled.push({hand,time:events[index-1].time+(event.time-events[index-1].time)*phase,phase,kind:'intermediate',
            before:events[index-1],after:event});
      }
    }
    for(const {hand,event,before,after,kind,phase,time} of scheduled) {
      const sample=(trajectories.get(hand.side) as (time:number)=>any)(time);
      const fingers=hand.digits.map((digit:any)=>fingerLocalRotations(digit.number,hand.side==='left',
        digit.bones.map((bone:Object3D)=>rest.get(bone)!.q),sample.parameters.slice(6+(digit.number-1)*5,11+(digit.number-1)*5)));
      const contactIDs=event?event.contactIDs:piece.notes.filter((note:any)=>note.hand===hand.side&&activeAt(note,time)).map((note:any)=>motionModule.noteIdentity(note)).sort();
      let pose=event?.pose;
      if(event) {
        if(!Array.isArray(pose.parameters)||pose.parameters.length!==31||!pose.parameters.every(Number.isFinite))throw new Error('Invalid mechanical-event parameters.');
        const jointRadians=Math.max(0,...fingers.flatMap((digit:Quaternion[],i:number)=>digit.map((q,j)=>
          motionModule.rotationDistance(q,new Quaternion().fromArray(pose.fingers[i][j])))));
        const positionMM=sample.position.distanceTo(new Vector3().fromArray(pose.position))*1000;
        const wristRadians=motionModule.rotationDistance(sample.rotation,new Quaternion().fromArray(pose.rotation));
        if(positionMM>1e-5||wristRadians>1e-7||jointRadians>1e-7)
          boundaryMismatches.push({hand:hand.side,time,positionMM,wristRadians,jointRadians});
        if(jointRadians>1e-7)throw new Error('Event parameters disagree with actual finger rotations: '+hand.side+' '+time);
      } else {
        const u=phase*phase*phase*(phase*(phase*6-15)+10),contacts:any[]=[];
        for(const id of contactIDs) {
          const note=piece.notes.find((value:any)=>motionModule.noteIdentity(value)===id);
          if(!before.contactIDs.includes(id)||!after.contactIDs.includes(id))throw new Error('Missing intermediate mechanical witness: '+id);
          const from=before.pose.contacts.find((value:any)=>value.finger===note.finger),to=after.pose.contacts.find((value:any)=>value.finger===note.finger);
          if(!from||!to)throw new Error('Missing intermediate finger surface: '+id);
          if(!contacts.some(contact=>contact.finger===note.finger))contacts.push({...((u<.5)?from:to),
            rest:from.rest.map((value:number,index:number)=>value+(to.rest[index]-value)*u)});
        }
        pose={parameters:sample.parameters,position:sample.position.toArray(),rotation:sample.rotation.toArray(),
          fingers:fingers.map((digit:Quaternion[])=>digit.map(q=>q.toArray())),contacts};
      }
      const pairedSamples=pairedTrajectories?.map((sample:any)=>sample(time));
      const targets=(pairedSamples??wrists)
        .map((value:any,index:number)=>hands[index]===hand?{position:new Vector3().fromArray(pose.position),rotation:new Quaternion().fromArray(pose.rotation)}:value);
      motionModule.poseUpperBody(character,hands,targets,rest,expression,time);
      for(const [index,current]of hands.entries())for(const digit of current.digits) {
        const rotations=current===hand?pose.fingers[digit.number-1].map((value:number[])=>new Quaternion().fromArray(value))
          :pairedSamples?fingerLocalRotations(digit.number,current.side==='left',digit.bones.map((bone:Object3D)=>rest.get(bone)!.q),
            pairedSamples[index].parameters.slice(6+(digit.number-1)*5,11+(digit.number-1)*5)):undefined;
        if(rotations)digit.bones.forEach((bone:Object3D,joint:number)=>bone.quaternion.copy(rotations[joint]));
      }
      character.updateMatrixWorld(true);
      for(const key of geometry.keys) {
        const depth=Math.max(0,...piece.notes.filter((note:any)=>note.midi===key.midi).map((note:any)=>motionModule.keyDepression(note,time)));
        const node=piano.getObjectByName(key.node);if(!node)throw new Error('Missing actual key: '+key.node);node.rotation.x=key.maxAngle*depth;
      }
      piano.updateMatrixWorld(true);
      const requests=contactIDs.map((id:string)=>{
        const note=piece.notes.find((value:any)=>motionModule.noteIdentity(value)===id);if(!note)throw new Error('Unknown endpoint occurrence: '+id);
        const contact=pose.contacts.find((value:any)=>value.finger===note.finger);if(!contact)throw new Error('Missing endpoint contact: '+id);
        const depth=motionModule.keyDepression(note,time),key=geometry.keys.find((value:any)=>value.midi===note.midi);
        return {note,depth,active:true,surfaceIndex:contact.surfaceIndex,
          target:motionModule.keyContact({...key,x:contact.rest[0],contactRest:contact.rest},depth)};
      });
      const began=performance.now(),evaluation=reviewer.evaluate(hand.side,requests),actualWrist=hand.wrist.getWorldPosition(new Vector3());
      const bones:any[]=[],meshes:any[]=[];
      character.traverse(node=>{
        if((node as any).isBone)bones.push({name:node.name,parent:node.parent?.name,position:node.position.toArray(),
          quaternion:node.quaternion.toArray(),scale:node.scale.toArray(),worldMatrix:node.matrixWorld.toArray()});
        if((node as any).isSkinnedMesh)meshes.push({name:node.name,worldMatrix:node.matrixWorld.toArray(),
          morphTargets:(node as any).morphTargetDictionary,morphValues:(node as any).morphTargetInfluences});
      });
      const pianoKeys=geometry.keys.map((key:any)=>{const node=piano.getObjectByName(key.node)!;
        return {midi:key.midi,node:key.node,depth:node.rotation.x/key.maxAngle,rotationX:node.rotation.x,worldMatrix:node.matrixWorld.toArray()};});
      const samples:any[]=[],morphs:Record<string,Record<string,number>>={};
      character.traverse(node=>{
        const mesh=node as SkinnedMesh;
        if(mesh.morphTargetDictionary&&mesh.morphTargetInfluences) {
          let owner:Object3D|null=node;
          while(owner&&!['Performer_Skin','Performer_Brow_l','Performer_Brow_r'].includes(owner.name))owner=owner.parent;
          if(owner)for(const [name,index]of Object.entries(mesh.morphTargetDictionary)) {
            const target=morphs[owner.name]??={},value=mesh.morphTargetInfluences[index];
            if(name in target&&Math.abs(target[name]-value)>1e-8)throw new Error('Facial primitive morph mismatch');target[name]=value;
          }
        }
        if(!mesh.isSkinnedMesh||mesh.geometry.attributes.position.count<1000)return;
        let owner:Object3D|null=mesh;while(owner&&!['Performer_Hand_l','Performer_Hand_r'].includes(owner.name))owner=owner.parent;
        if(!owner)return;mesh.skeleton.update();const attribute=mesh.geometry.attributes.position;
        const indices=new Set([...Array.from({length:36},(_,index)=>Math.floor(index*(attribute.count-1)/35)),
          ...(owner.name.endsWith(hand.side==='left'?'_l':'_r')?pose.contacts.map((contact:any)=>contact.surfaceIndex).filter(Number.isInteger):[])]);
        samples.push({name:mesh.name,object:owner.name,samples:[...indices].map((index:any)=>({index,
          rest:new Vector3().fromBufferAttribute(attribute,index).toArray(),posed:mesh.getVertexPosition(index,new Vector3()).applyMatrix4(mesh.matrixWorld).toArray()}))});
      });
      if(event||phase===.5)renderFrames.append({label:hand.side+'-'+time+'-'+kind,time,phase,kind,hand:hand.side,ids:contactIDs,
        rigWorldMatrix:rig.matrixWorld.toArray(),bind,bones:captureBones(),meshes:samples,morphs,pianoKeys});
      const row={hand:hand.side,time,phase,kind,ids:contactIDs,events:event?.events??[],
        occupiedIDs:event?.occupiedIDs??piece.notes.filter((note:any)=>note.hand===hand.side&&gates.get(motionModule.noteIdentity(note)).pressStart<=time&&time<gates.get(motionModule.noteIdentity(note)).releaseEnd).map((note:any)=>motionModule.noteIdentity(note)).sort(),
        depths:Object.fromEntries(requests.map((request:any)=>[motionModule.noteIdentity(request.note),request.depth])),fingerParameters:pose.parameters.slice(6),actualWrist:actualWrist.toArray(),
        actualRotation:hand.wrist.getWorldQuaternion(new Quaternion()).toArray(),requestedWrist:pose.position,
        actualPose:{coordinateSystem:'glTF metres, Y up; local bone TRS relative to the named actual parent',
          characterWorldMatrix:character.matrixWorld.toArray(),bones,meshes,pianoKeys},
        wristResidualMM:actualWrist.distanceTo(new Vector3().fromArray(pose.position))*1000,cpuMS:performance.now()-began,
        solver:event?{maxResidualMM:pose.maxResidualMM,wholeCollisionMM:pose.wholeCollisionMM,caseCollisionMM:pose.caseCollisionMM,armReachMM:pose.armReachMM}:null,evaluation};
      actualRows.append(row);
      const digitNames=new Set(hand.digits.flatMap((digit:any)=>digit.bones.map((bone:Object3D)=>bone.name)));
      rows.push({...row,actualPose:{bones:bones.filter(bone=>digitNames.has(bone.name)).map(bone=>({name:bone.name,quaternion:bone.quaternion}))}});
    }
    for(const file of files)if(digest(await readFile(inputPath(file)))!==hashes[file])throw new Error('Endpoint review input changed: '+file);
    const measuredRows=rows.map(row=>({...endpointEvidence(row),kind:row.kind}));
    const endpointRows=measuredRows.filter(row=>row.kind==='event');
    let intermediateStrikeValidation:any;
    if(strikeIntermediates) {
      const peak=(value=0)=>({value,at:null as any});
      const wristLinear=peak(),wristAngular=peak(),fingerAngular=peak(),fingerStepDegrees=peak();
      const update=(metric:any,value:number,at:any)=>{if(value>metric.value){metric.value=value;metric.at=at;}};
      for(const hand of hands) {
        const ordered=rows.filter(row=>row.hand===hand.side).sort((a,b)=>a.time-b.time)
          .filter((row,index,array)=>index===0||row.time-array[index-1].time>1e-9);
        for(let i=1;i<ordered.length;i++) {
          const before=ordered[i-1],after=ordered[i],wallSeconds=(after.time-before.time)/motionModule.wristMotionContract.maximumPlaybackRate;
          const at={hand:hand.side,from:before.time,to:after.time,wallSeconds};
          update(wristLinear,new Vector3().fromArray(before.actualWrist).distanceTo(new Vector3().fromArray(after.actualWrist))/wallSeconds,at);
          update(wristAngular,motionModule.rotationDistance(new Quaternion().fromArray(before.actualRotation),new Quaternion().fromArray(after.actualRotation))/wallSeconds,at);
          for(const digit of hand.digits)for(const bone of digit.bones) {
            const first=before.actualPose.bones.find((value:any)=>value.name===bone.name),second=after.actualPose.bones.find((value:any)=>value.name===bone.name);
            const radians=motionModule.rotationDistance(new Quaternion().fromArray(first.quaternion),new Quaternion().fromArray(second.quaternion));
            update(fingerAngular,radians/wallSeconds,{...at,bone:bone.name});update(fingerStepDegrees,radians*180/Math.PI,{...at,bone:bone.name});
          }
        }
      }
      intermediateStrikeValidation={kind:'prepared-mechanical-event-interpolation',fractions:phases,samples:measuredRows.length,
        scope:'Actual explicit attack, held, release and transfer intervals, using handTrajectory/keyDepression/fingerLocalRotations before continuation projection. Finite sampling is neither a baked runtime clip nor a continuous-time proof.',
        maximumPlaybackRate:motionModule.wristMotionContract.maximumPlaybackRate,boundaryMismatches,
        sampledMotion:{wristMetersPerWallSecond:wristLinear,wristRadiansPerWallSecond:wristAngular,fingerRadiansPerWallSecond:fingerAngular,fingerQuaternionStepDegrees:fingerStepDegrees},
        failureCount:measuredRows.filter(endpointFailed).length,rows:measuredRows};
    }
    const evidenceFiles=files.filter(file=>file!==endpointReview),evidenceHashes=Object.fromEntries(evidenceFiles.map(file=>[file,hashes[file]]));
    const endpointValidation=endpointValidationFrom(endpointRows,endpointScope,motionModule.wristMotionContract,measureEventMotion);
    endpointValidation.eventMotionFailures.push(...boundaryMismatches.map(value=>({...value,reason:'trajectory-boundary-mismatch'})));
    endpointValidation.failureCount+=boundaryMismatches.length;
    const wristTracks=wristTracksFrom(endpointRows,hands.map((hand:any)=>hand.side));
    await writeReviewJSON(reportPath,{kind:completeEndpoints?'endpoints':'diagnostic-endpoints',status:'not-continuous-motion-proof',
      endpointSource:{path:inputPath(endpointReview),sha256:hashes[endpointReview]},performanceSource,hashes:evidenceHashes,sourceHashes:evidenceHashes,
      inputPaths:Object.fromEntries(evidenceFiles.map(file=>[file,inputPath(file)])),changedDuringRun:[],scoreNotes:piece.notes.length,
      scope:completeEndpoints?'Actual complete endpoint skin and piano meshes using both planned wrist trajectories. Continuous motion and interpolation are not evaluated.'
        :pairedTrajectories?'Partial actual paired wrists and finger poses in the selected groups; not complete performance or continuous-motion evidence.'
        :'Partial diagnostic endpoints with the opposite wrist at bind; not complete performance evidence.',
      wristTracks,endpointValidation,intermediateStrikeValidation,plannedContinuity:checkpoint.plannedContinuity,measurementDefinitions,rows:actualRows});
    const posePacket=reportPath+'.poses.json';
    await writeReviewJSON(posePacket,{source:cwd,hashes,coordinateSystem:'glTF metres Y-up; matrices column-major',
      scope:pairedTrajectories?'Actual paired endpoint replay within selected groups; no continuous-motion validation. Keys are actual piano GLB transforms.'
        :'Actual diagnostic endpoint replay; opposite wrist at bind, no continuous-motion validation. Keys are actual piano GLB transforms.',frames:renderFrames});
    console.log(JSON.stringify({report:reportPath,posePacket,rows:rows.length,maxWristResidualMM:Math.max(...rows.map(row=>row.wristResidualMM))}));
    await vite.close();process.exit(0);
  }
  if (preparing) {
    const { prepareRecitalMotion } = await vite.ssrLoadModule('/src/scene/handContact.ts');
    const checkpointPath=resolve(clipOverride!)+'.endpoints.json';
    let clip:any;
    try {
    clip = prepareRecitalMotion(character, piece, {
      performer: hashes['public/assets/r1/performer.glb'], rig: hashes['public/assets/r1/performer-rig.json'],
      performance: digest(JSON.stringify(piece.notes)),
      geometry: digest(JSON.stringify(JSON.parse(snapshots.get('public/assets/r1/piano-geometry.json')!.toString()))),
    }, hashes, { wristMinY: Number(process.argv.find((arg) => arg.startsWith('--wrist-min='))?.slice(12) ?? .770),
      wristRange: process.argv.some((arg)=>arg.startsWith('--wrist-range=')) ? Number(process.argv.find((arg)=>arg.startsWith('--wrist-range='))!.slice(14)) : undefined,
      padNormalWeight: process.argv.includes('--without-normal') ? 0 : .012, skinSupport: true },piano,{
      endpointsOnly,
      refinement:endpointRefinement?{checkpoint:JSON.parse(snapshots.get(endpointRefinement)!.toString()),
        source:{path:inputPath(endpointRefinement),sha256:hashes[endpointRefinement]}}:undefined,
      parameterSeed:endpointSeed?{checkpoint:JSON.parse(snapshots.get(endpointSeed)!.toString()),
        source:{path:inputPath(endpointSeed),sha256:hashes[endpointSeed]}}:undefined,
      scope:endpointHand||endpointRange?{hand:endpointHand,from:endpointRange?.[0],to:endpointRange?.[1]}:undefined,
      onCheckpoint:(checkpoint:any)=>saveCheckpoint(checkpointPath,{...checkpoint,performanceSource,
        inputPaths:Object.fromEntries(files.map(file=>[file,inputPath(file)])),
        scopeMeaning:'Diagnostic endpoint parameters; not a runtime clip or completed skin/contact verification.'}),
    });
    } catch(error) {
      const observedHashes=Object.fromEntries(await Promise.all(files.map(async file=>[file,digest(await readFile(inputPath(file)))])));
      const failure={status:'preparation-aborted',checkpointPath,performanceSource,inputPaths:Object.fromEntries(files.map(file=>[file,inputPath(file)])),
        sourceHashes:hashes,observedHashes,inputsUnchanged:files.every(file=>hashes[file]===observedHashes[file]),
        error:{name:(error as Error).name,message:(error as Error).message,details:(error as any).details,context:(error as any).context}};
      await writeFile(checkpointPath+'.failure.json',JSON.stringify(failure,null,2)+'\n');
      throw error;
    }
    clip.performanceSource=performanceSource;
    if (studyWindow || pieceFile) clip.experiment = [
      pieceFile ? 'Explicit candidate performance input; production score unchanged.' : '',
      studyWindow ? 'Only notes overlapping diagnostic window '+studyWindow+'; not a complete performance track.' : '',
      'Score file unchanged.',
    ].filter(Boolean).join(' ');
    for (const file of files)
      if (digest(await readFile(inputPath(file))) !== hashes[file]) throw new Error(file + ' changed while preparing motion.');
    if(endpointsOnly) {
      console.log(JSON.stringify({checkpointPath,kind:clip.kind,events:clip.events.length,elapsedMS:clip.elapsedMS,
        plannedContinuityFailures:clip.plannedContinuity.length,hashes:clip.hashes}));
      await vite.close();process.exit(0);
    }
    const output = resolve(clipOverride!);
    await writeFile(output, JSON.stringify(clip) + '\n');
    console.log(JSON.stringify({ output, preparationMS: clip.preparationMS, hashes: clip.hashes, search: clip.search }));
    await vite.close(); process.exit(0);
  }
  const clip = JSON.parse(snapshots.get('public/assets/r1/recital-motion.json')!.toString());
  if(clip.hashes?.rig!==hashes['public/assets/r1/performer-rig.json'])throw new Error('Review rig identity differs from the baked clip.');
  for(const file of ['src/music.ts','src/scene/motion.ts','src/scene/handContact.ts','src/scene/expression.ts','src/scene/pianoCollision.ts',
    'src/scene/lowerBody.ts','src/scene/PianoScene.tsx','tools/r1-assets/piano-surface-review.ts','public/assets/r1/piano.glb'])
    if(clip.sourceHashes?.[file]!==hashes[file])throw new Error('Review source/asset differs from the baked clip: '+file);
  const verification = motionModule.validateRecitalMotion(piece, hashes['public/assets/r1/performer.glb'], clip);
  if (verification !== motionModule.validateRecitalMotion(piece, hashes['public/assets/r1/performer.glb'], clip))
    throw new Error('Recital validation promise is unstable.');
  let productionRejection:string|null=null;
  try { await verification; }
  catch(error) {
    if(!(error instanceof motionModule.RecitalMotionQualityError))throw error;
    productionRejection=(error as Error).message;
    console.info('Diagnostic-only clip; production rejected:',productionRejection);
  }
  const constructorStarted = performance.now();
  const motion = new motionModule.RecitalMotion(character, piece, clip);
  const constructorMS = performance.now() - constructorStarted;

  const poseTimesMS:number[]=[];
  const geometry=JSON.parse(snapshots.get('public/assets/r1/piano-geometry.json')!.toString());
  const keyNodes=new Map<number,Object3D>(geometry.keys.map((key:any)=>[key.midi,piano.getObjectByName(key.node)!]));
  const keyNotes=new Map<number,any[]>(geometry.keys.map((key:any)=>[key.midi,piece.notes.filter((note:any)=>note.midi===key.midi)]));
  const frameReview=new HandFrameReviewer({piano,geometry,hands:motion.hands,rest:motion.rest});
  type RuntimeAssessment=FrameAssessment&{actualRotation:number[];cpuMS:number};
  const evaluations=new Map<string,RuntimeAssessment>();
  const evaluateAt=(side:'left'|'right',time:number)=>{
    const identity=side+':'+time.toPrecision(17),cached=evaluations.get(identity);if(cached)return cached;
    const began=performance.now(),poseStarted=performance.now();motion.pose(time);poseTimesMS.push(performance.now()-poseStarted);
    for(const key of geometry.keys)keyNodes.get(key.midi)!.rotation.x=key.maxAngle*Math.max(0,
      ...keyNotes.get(key.midi)!.map(note=>motionModule.keyDepression(note,time)));
    piano.updateMatrixWorld(true);
    const notes=piece.notes.filter((note:any)=>note.hand===side&&activeAt(note,time));
    const evaluation=frameReview.evaluate(side,notes.map((note:any)=>{
      const depth=motionModule.keyDepression(note,time);
      return {note,depth,active:true,target:motion.contactAt(note,depth,time),surfaceIndex:motion.witnessAt(note,time).surfaceIndex};
    }));
    const hand=motion.hands.find((entry:any)=>entry.side===side);
    const result={...evaluation,actualRotation:hand.wrist.getWorldQuaternion(new Quaternion()).toArray(),cpuMS:performance.now()-began};
    evaluations.set(identity,result);return result;
  };
  const rows:Array<RuntimeAssessment&{id:string;kind:string;fraction:number;time:number;reasons:string[]}>=[],endpointRows:EndpointEvidence[]=[];
  for(const id of caseIDs) {
    const note=piece.notes.find((entry:any)=>motionModule.noteIdentity(entry)===id),hand=motion.hands.find((entry:any)=>entry.side===note.hand);
    const chord=piece.notes.filter((entry:any)=>entry.hand===note.hand&&entry.time===note.time);
    const sampleTimes=chord.flatMap((entry:any)=>{
      const gate=gates.get(motionModule.noteIdentity(entry));
      return [['press',gate.pressStart,entry.time],['release',gate.releaseStart,gate.releaseEnd]].flatMap(([kind,start,end])=>
        Array.from({length:17},(_,index)=>({kind,fraction:index/16,time:Number(start)+(Number(end)-Number(start))*index/16})));
    });
    for(const {kind,fraction,time}of sampleTimes) {
      const evaluation=evaluateAt(note.hand,time);
      rows.push({id,kind,fraction,time,reasons:assessmentFailures(evaluation),...evaluation});
    }
  }
  const selectedIDs=new Set(caseIDs.flatMap(id=>{
    const note=piece.notes.find((entry:any)=>motionModule.noteIdentity(entry)===id);
    return piece.notes.filter((entry:any)=>entry.hand===note.hand&&entry.time===note.time).map((entry:any)=>motionModule.noteIdentity(entry));
  }));
  for(const hand of motion.hands) {
    const events=motionModule.handMechanicalEvents(piece.notes,hand.side,gates);
    if(!events.length)events.push({time:0,events:[],occupiedIDs:[],contactIDs:[]});
    for(const event of events) {
      if(requestedCases&&event.events.length&&!event.events.some((entry:any)=>selectedIDs.has(entry.occurrenceID)))continue;
      const evaluation=evaluateAt(hand.side,event.time),frame=hand.frames.find((entry:any)=>Math.abs(entry.time-event.time)<1e-8);
      endpointRows.push(endpointEvidence({hand:hand.side,time:event.time,events:event.events,occupiedIDs:event.occupiedIDs,ids:event.contactIDs,
        depths:Object.fromEntries(event.contactIDs.map((id:string)=>[id,motionModule.keyDepression(piece.notes.find((note:any)=>motionModule.noteIdentity(note)===id),event.time,gates.get(id))])),
        fingerParameters:null,actualWrist:evaluation.wrist,actualRotation:evaluation.actualRotation,
        wristResidualMM:frame?new Vector3().fromArray(evaluation.wrist).distanceTo(frame.position)*1000:null,evaluation}));
    }
  }
  let betweenFrames:any=null;
  if(!requestedCases||process.argv.includes('--inter-knots')) {
    const began=performance.now(),checks:any[]=[],failures:any[]=[];let intervals=0;
    for(const hand of motion.hands) {
      const samples=new Map<number,{from:number;to:number;fraction:number}>();
      for(let i=1;i<hand.frames.length;i++) {
        const from=hand.frames[i-1].time,to=hand.frames[i].time;intervals++;
        for(const fraction of [0,.25,.5,.75,1])samples.set(from+(to-from)*fraction,{from,to,fraction});
      }
      for(const [time,interval]of [...samples].sort((a,b)=>a[0]-b[0])) {
        const row=evaluateAt(hand.side,time),surface=row.pianoSurfaceIntersections,reasons=assessmentFailures(row);
        checks.push({hand:hand.side,time,interval,ids:row.digits.map(digit=>digit.id),reasons,
          maxFiniteCapGapMM:Math.max(0,...row.digits.filter(digit=>digit.realCapContact).map(digit=>Math.abs(digit.realCapContact.gapMM))),
          maxTargetToSurfaceMM:Math.max(0,...row.digits.map(digit=>digit.actualSurfaceMM??0)),
          maxVertexPenetrationMM:row.maximumPositivePenetrationMM,maxSampledFacePenetrationMM:surface.maximumSampledInteriorDepthMM,
          crossingPairs:surface.crossingPairs,coplanarPairs:surface.coplanarPairs,selfIntersectionPairs:row.selfIntersections.pairs,
          wrist:row.wrist,forearmPalmDegrees:row.wristRelativeToForearm.actualAxisDegrees});
        if(reasons.length)failures.push({time,interval,reasons,...row});
      }
    }
    betweenFrames={intervals,samples:checks.length,failedSamples:failures.length,cpuMS:performance.now()-began,
      phaseFractions:[0,.25,.5,.75,1],toleranceMM:.5,
      scope:'Actual RecitalMotion lerp/slerp and complete GLB hand surfaces at every knot and quarter point, including held and transfers. Finite sampling is not a continuous-time collision proof.',checks,failures};
  }
  const temporal=reviewTemporal(motion,piece,motionModule.wristMotionContract,motionModule.fingerAngularSpeed,gates,motionModule.noteIdentity);
  for(const file of files)if(digest(await readFile(inputPath(file)))!==hashes[file])throw new Error(file+' changed during review.');
  const complete=piece.notes.length===sourcePiece.notes.length&&caseIDs.length===allCaseIDs.length&&betweenFrames!==null;
  const endpointValidation=endpointValidationFrom(endpointRows,'paired-planned-wrists',motionModule.wristMotionContract);
  const wristTracks=wristTracksFrom(endpointRows,motion.hands.map((hand:any)=>hand.side));
  const failedSamples=rows.filter(row=>row.reasons.length).length;
  const status=productionRejection||failedSamples||betweenFrames?.failedSamples||endpointValidation.failureCount||temporal.violations.length
    ?'diagnostic-failures':'sampled-motion-checked';
  await writeReviewJSON(reportPath,{kind:complete?'motion':'diagnostic-motion',status,scoreNotes:piece.notes.length,
    hashes,performanceSource,preparedSourceHashes:clip.sourceHashes,changedDuringRun:[],productionRejection,constructorMS,
    inputPaths:Object.fromEntries(files.map(file=>[file,inputPath(file)])),
    scope:'Actual paired runtime poses and complete hand/piano surface checks. Torso, clothing, feet, naturalness and continuous-time bounds require their separate evidence.',
    environment:{cpu:cpus()[0]?.model,logicalCPUs:cpus().length,platform:platform(),arch:arch(),node:process.version},
    measurementDefinitions,poseMS:timingSummary(poseTimesMS),reviewMS:timingSummary([...evaluations.values()].map(row=>row.cpuMS)),
    wristTracks,endpointValidation,temporal,betweenFrames,preparationFailures:clip.preparationFailures,rows});
  console.log(JSON.stringify({report:reportPath,kind:complete?'motion':'diagnostic-motion',status,constructorMS,
    cases:caseIDs.length,samples:rows.length,failedSamples,endpointFailures:endpointValidation.failureCount,
    betweenFrames:betweenFrames?{intervals:betweenFrames.intervals,samples:betweenFrames.samples,failedSamples:betweenFrames.failedSamples,cpuMS:betweenFrames.cpuMS}:null,
    temporal:temporal.rates.map(rate=>({rate:rate.rate,maximumWristSpeed:rate.wristSpeed,maximumJointSpeed:rate.jointAngularSpeed}))},null,2));
} finally { for(const array of reviewArrays)array.close();await vite.close(); }

import { Object3D, Quaternion, Vector3, MathUtils, type SkinnedMesh } from 'three';
import { ExpressionMotion } from './expression.ts';
import type { ContactSurfaceCheck, FingerKinematics } from './handContact.ts';
import preparedRecital from '../../public/assets/r1/recital-motion.json';
import geometry from '../../public/assets/r1/piano-geometry.json';
import { assertPerformanceFacts, type Hand, type NoteEvent, type Piece } from '../music.ts';

export const pianoGeometry = geometry;
export const keys = new Map(geometry.keys.map((key) => [key.midi, key]));
export const wristMotionContract=Object.freeze({kind:'wrist-quintic/v3',maximumPlaybackRate:1.25,
  maximumLinearMetersPerSecond:2.5,maximumAngularRadiansPerSecond:6,maximumFingerAngularRadiansPerSecond:12,
  commonWristRotationToleranceRadians:1e-4,commonWristPositionToleranceMeters:.00005,quinticPeakFactor:1.875} as const);

export function rotationDistance(from:Quaternion,to:Quaternion) {
  const delta=from.clone().normalize().conjugate().multiply(to.clone().normalize()).normalize();
  return 2*Math.atan2(Math.hypot(delta.x,delta.y,delta.z),Math.abs(delta.w));
}

export type Key = typeof geometry.keys[number];
export type ContactNote = NoteEvent & { finger?: number; release?: number; occurrenceID?: string };
export interface KeyMotionGate { pressStart: number; releaseStart: number; releaseEnd: number; }
export type KeyMotionPlan = ReadonlyMap<string, KeyMotionGate>;
export const noteIdentity = (note: ContactNote) => note.occurrenceID ?? note.id;
/** Mechanical timing is derived from the exported physical release, never from sustain. */
export function prepareKeyMotion(notes: readonly ContactNote[]): KeyMotionPlan {
  const ordered=[...notes].sort((a,b)=>a.time-b.time),gates=new Map<string,KeyMotionGate>();
  for(let i=0;i<ordered.length;i++) {
    const note=ordered[i],identity=noteIdentity(note);
    if(gates.has(identity))throw new Error('Duplicate mechanical occurrence: '+identity);
    const gate={pressStart:note.attackStart??note.time-.035,releaseStart:releaseOf(note),releaseEnd:note.releaseEnd??releaseOf(note)+.045};
    if(![note.time,gate.pressStart,gate.releaseStart,gate.releaseEnd].every(Number.isFinite)
      ||gate.pressStart>=note.time||gate.releaseStart<note.time||gate.releaseEnd<=gate.releaseStart)
      throw new Error('Invalid mechanical event timing: '+identity);
    for(let j=0;j<i;j++) {
      const prior=ordered[j];
      if(gates.get(noteIdentity(prior))!.releaseEnd<=gate.pressStart+1e-8)continue;
      if(prior.midi===note.midi||prior.hand===note.hand&&prior.finger!==undefined&&prior.finger===note.finger)
        throw new Error('Mechanical key/finger rearm overlaps: '+noteIdentity(prior)+' → '+identity);
    }
    gates.set(identity,gate);
  }
  return gates;
}
export const mechanicalEventKinds=['attack-start','attack-end','release-start','release-end'] as const;
export interface HandMechanicalEvent {
  time:number;
  events:{kind:typeof mechanicalEventKinds[number];occurrenceID:string}[];
  occupiedIDs:string[];
  contactIDs:string[];
}
/** Complete event boundaries retain released witnesses without occupying that finger after release-end. */
export function handMechanicalEvents(notes:readonly ContactNote[],hand:Hand,gates=prepareKeyMotion(notes)):HandMechanicalEvent[] {
  const own=notes.filter(note=>note.hand===hand),byTime=new Map<number,HandMechanicalEvent>();
  for(const note of own) {
    const occurrenceID=noteIdentity(note),gate=gates.get(occurrenceID);
    if(!gate)throw new Error('Missing mechanical gate: '+occurrenceID);
    [gate.pressStart,note.time,gate.releaseStart,gate.releaseEnd].forEach((time,index)=>{
      let entry=byTime.get(time);
      if(!entry){entry={time,events:[],occupiedIDs:[],contactIDs:[]};byTime.set(time,entry);}
      entry.events.push({kind:mechanicalEventKinds[index],occurrenceID});
    });
  }
  return [...byTime.values()].sort((a,b)=>a.time-b.time).map(entry=>{
    entry.events.sort((a,b)=>a.occurrenceID<b.occurrenceID?-1:a.occurrenceID>b.occurrenceID?1:
      mechanicalEventKinds.indexOf(a.kind)-mechanicalEventKinds.indexOf(b.kind));
    entry.occupiedIDs=own.filter(note=>{const gate=gates.get(noteIdentity(note))!;return gate.pressStart<=entry.time&&entry.time<gate.releaseEnd;})
      .map(noteIdentity).sort();
    entry.contactIDs=[...new Set([...entry.occupiedIDs,...entry.events.filter(event=>event.kind==='release-end').map(event=>event.occurrenceID)])].sort();
    return entry;
  });
}
const UP = new Vector3(0, 1, 0);
const fingers = ['thumb', 'index', 'middle', 'ring', 'little'] as const;
const smooth = (t: number) => { const x = MathUtils.clamp(t, 0, 1); return x * x * x * (x * (x * 6 - 15) + 10); };
const releaseOf = (note: ContactNote) => note.release ?? note.time + note.duration;

/** The hammer strike is at note.time; preparation precedes it, and pedal never holds a key down. */
export function keyDepression(note: ContactNote, time: number, gate?: KeyMotionGate): number {
  const start = gate?.pressStart ?? note.attackStart ?? note.time - .035;
  const release = gate?.releaseStart ?? releaseOf(note);
  const end = gate?.releaseEnd ?? note.releaseEnd ?? release + .045;
  if (time < start || time >= end) return 0;
  if (time < note.time) return smooth((time - start) / (note.time - start));
  if (time <= release) return 1;
  return 1 - smooth((time - release) / (end - release));
}

export function keyContact(key: Key, depth: number, output = new Vector3()): Vector3 {
  const a = key.maxAngle * MathUtils.clamp(depth, 0, 1);
  const y = key.contactRest[1] - key.pivot[1];
  const z = key.contactRest[2] - key.pivot[2];
  return output.set(key.x, key.pivot[1] + y * Math.cos(a) - z * Math.sin(a),
    key.pivot[2] + y * Math.sin(a) + z * Math.cos(a));
}

/** Analytic elbow/knee solution. Lengths remain invariant even when a target is unreachable. */
export function solveTwoLink(origin: Vector3, target: Vector3, pole: Vector3, lengthA: number, lengthB: number) {
  const direction = target.clone().sub(origin);
  const requested = direction.length();
  if (requested < 1e-8) direction.set(0, -1, 0); else direction.multiplyScalar(1 / requested);
  const distance = MathUtils.clamp(requested, Math.abs(lengthA - lengthB) + 0.00001, lengthA + lengthB - 0.00001);
  const along = (lengthA ** 2 - lengthB ** 2 + distance ** 2) / (2 * distance);
  const height = Math.sqrt(Math.max(0, lengthA ** 2 - along ** 2));
  const perpendicular = pole.clone().sub(origin).addScaledVector(direction, -pole.clone().sub(origin).dot(direction));
  if (perpendicular.lengthSq() < 1e-8) perpendicular.crossVectors(direction, new Vector3(0, 0, 1));
  if (perpendicular.lengthSq() < 1e-8) perpendicular.crossVectors(direction, new Vector3(1, 0, 0));
  perpendicular.normalize();
  return {
    joint: origin.clone().addScaledVector(direction, along).addScaledVector(perpendicular, height),
    end: origin.clone().addScaledVector(direction, distance),
    unreachable: Math.abs(requested - distance),
  };
}

function worldPosition(node: Object3D) { return node.getWorldPosition(new Vector3()); }
export function aim(node: Object3D, child: Object3D, target: Vector3) {
  const origin = worldPosition(node);
  const before = worldPosition(child).sub(origin).normalize();
  const after = target.clone().sub(origin).normalize();
  const world = node.getWorldQuaternion(new Quaternion());
  world.premultiply(new Quaternion().setFromUnitVectors(before, after));
  const parent = node.parent?.getWorldQuaternion(new Quaternion()) ?? new Quaternion();
  node.quaternion.copy(parent.invert().multiply(world));
  node.updateWorldMatrix(false, true);
}
export function worldRotation(node: Object3D, rotation: Quaternion) {
  const parent = node.parent?.getWorldQuaternion(new Quaternion()) ?? new Quaternion();
  node.quaternion.copy(parent.invert().multiply(rotation));
  node.updateWorldMatrix(false, true);
}

export interface Digit {
  number: number;
  bones: [Object3D, Object3D, Object3D];
  pad: Object3D;
  lengths: [number, number, number];
  baseOffset: Vector3;
  padOffset: Vector3;
  notes: ContactNote[];
  surface?: { mesh: SkinnedMesh; index: number };
  padLocal: Vector3;
  normalLocal: Vector3;
  tangentLocal: Vector3;
  padNormalDistance: number;
  padTangentLength: number;
  contactRotation: Quaternion;
  contactLocal: Vector3;
  contactOffset: Vector3;
  contactSurface?: { mesh: SkinnedMesh; index: number };
  kinematics?: FingerKinematics;
}
export interface WristPose { time:number; position:Vector3; rotation:Quaternion; yaw:number; }
export interface FrameContact { ids:string[]; midi:number; rest:number[]; surfaceIndex:number; }
export interface HandFrame { time:number; position:Vector3; rotation:Quaternion; fingers:Quaternion[][]; contacts:(FrameContact|null)[]; }
export interface HandRig {
  side: Hand;
  upper: Object3D;
  forearm: Object3D;
  wrist: Object3D;
  rotation: Quaternion;
  lengths: [number, number];
  digits: Digit[];
  track: WristPose[];
  frames: HandFrame[];
}
export interface ContactMeasurement {
  occurrenceID: string;
  hand: Hand;
  finger: number;
  midi: number;
  residualMM: number;
  surfaceResidualMM: number | null;
  penetrationMM: number | null;
  target: number[];
  pad: number[];
}


export interface PreparedRecital {
  version: 3;
  motionContract:typeof wristMotionContract;
  hashes: { performer:string; rig:string; performance:string; geometry:string };
  sourceHashes: Record<string,string>;
  preparationMS: number;
  performanceSource?: {path:string;sha256:string};
  search?: {wristMinY:number;wristRange?:number;padNormalWeight:number;skinSupport:true};
  preparationEvents?:{hand:Hand;time:number;events:HandMechanicalEvent['events'];occupiedIDs:string[];contactIDs:string[];cpuMS:number;residualMM:number}[];
  collisionDomain?:{staticProjectedTriangles:number;keyProjectedTriangles:number;keyCount:number;surfaceEvidence?:{checks:number;addedWitnesses:number;maximumWitnessFKResidualMM:number};skinFKProofKind?:'selected-mechanical-events';
    skinFKProof?:{hand:Hand;time:number;events:HandMechanicalEvent['events'];contactIDs:string[];maxMM:number;wristResidualMM?:number;skinVertices?:number}[];handSkinVertices:{hand:Hand;count:number}[]};
  preparationFailures: {hand:Hand;time:number;ids:string[];residualMM:number;idleCollisionMM?:number;collisions:unknown[];surfaceCheck?:ContactSurfaceCheck}[];
  hands: {
    side:Hand;
    track:{time:number;position:number[];rotation:number[];yaw:number}[];
    frames:{time:number;position:number[];rotation:number[];fingers:number[][][];contacts:(FrameContact|null)[]}[];
    digits:{number:number;normalLocal:number[];surface:{mesh:string;index:number}}[];
  }[];
}

const defaultRecital = preparedRecital as unknown as PreparedRecital;

function assertPreparedRecital(clip:PreparedRecital) {
  const invalid=()=>{throw new Error('动作轨道不完整或版本过旧，请重新生成 v3 完整手部时间轨道。');};
  const vector=(value:unknown,size:number)=>Array.isArray(value)&&value.length===size&&value.every(Number.isFinite);
  const quaternion=(value:unknown)=>vector(value,4)&&Math.abs((value as number[]).reduce((sum,v)=>sum+v*v,0)-1)<.001;
  const rotations=(value:unknown)=>Array.isArray(value)&&value.length===3&&value.every(quaternion);
  const vertex=(value:unknown)=>Number.isInteger(value)&&(value as number)>=0;
  if(clip?.version!==3||clip.search?.skinSupport!==true||!Array.isArray(clip.hands)||clip.hands.length!==2)invalid();
  if(!clip.motionContract||Object.entries(wristMotionContract).some(([key,value])=>(clip.motionContract as Record<string,unknown>)[key]!==value))invalid();
  const nonnegative=(value:unknown)=>typeof value==='number'&&Number.isFinite(value)&&value>=0;
  if(!Array.isArray(clip.preparationFailures))invalid();
  for(const failure of clip.preparationFailures) {
    if(!failure||!['left','right'].includes(failure.hand)||!nonnegative(failure.time)||!nonnegative(failure.residualMM)
      ||!Array.isArray(failure.ids)||!failure.ids.every(id=>typeof id==='string'&&id.length>0)
      ||!Array.isArray(failure.collisions)||(failure.idleCollisionMM!==undefined&&!nonnegative(failure.idleCollisionMM)))invalid();
    for(const hit of failure.collisions) {
      const value=hit as {ownMM?:number;neighborMM?:number;vertex?:number;midi?:number};
      if(!value||!nonnegative(value.ownMM)||!nonnegative(value.neighborMM)||!Number.isInteger(value.vertex)||!Number.isInteger(value.midi))invalid();
    }
  }
  for(const side of ['left','right']) {
    const hand=clip.hands.find(entry=>entry.side===side);
    if(!hand||!Array.isArray(hand.track)||!Array.isArray(hand.frames)||!hand.frames.length
      ||!Array.isArray(hand.digits)||hand.digits.length!==5)invalid();
    let previous=-Infinity;
    for(const frame of hand!.track) {
      if(!Number.isFinite(frame.time)||frame.time<=previous||!vector(frame.position,3)||!quaternion(frame.rotation)
        ||!Number.isFinite(frame.yaw))invalid();
      previous=frame.time;
    }
    previous=-Infinity;
    for(const frame of hand!.frames) {
      if(!Number.isFinite(frame.time)||frame.time<=previous||!vector(frame.position,3)||!quaternion(frame.rotation)
        ||!Array.isArray(frame.fingers)||frame.fingers.length!==5||!frame.fingers.every(rotations)
        ||!Array.isArray(frame.contacts)||frame.contacts.length!==5)invalid();
      for(const contact of frame.contacts)if(contact && (!Array.isArray(contact.ids)||!contact.ids.length
        ||contact.ids.some(id=>typeof id!=='string'||!id)||new Set(contact.ids).size!==contact.ids.length
        ||!Number.isInteger(contact.midi)||!vector(contact.rest,3)||!vertex(contact.surfaceIndex)))invalid();
      previous=frame.time;
    }
    for(let number=1;number<=5;number++) {
      const digit=hand!.digits.find(entry=>entry.number===number);
      if(!digit||!vector(digit.normalLocal,3)||!digit.surface||typeof digit.surface.mesh!=='string'||!vertex(digit.surface.index))invalid();
    }
  }
}

const validation = new WeakMap<Piece, WeakMap<PreparedRecital, Map<string, Promise<void>>>>();

/** A diagnostic tool may inspect a blocked clip only after its identity and shape have been checked. */
export class RecitalMotionQualityError extends Error {
  constructor(message:string) { super(message);this.name='RecitalMotionQualityError'; }
}
export const fingerAngularSpeed=wristMotionContract.maximumFingerAngularRadiansPerSecond;
export function interpolatedAngularTravel(from:Quaternion,to:Quaternion) {
  const angle=rotationDistance(from,to),dot=Math.abs(from.dot(to)),a=from.lengthSq(),b=to.lengthSq();
  // ponytail: Three 0.186 的 slerp 在 |dot| >= .9995 时使用 nlerp；依赖升级须复核真实峰值。
  // 保留既有四元数精度容差，按实际插值向量的最小长度计算，不把近似单位长度当成严格单位长度。
  if(dot>=.9995) {
    const difference=a+b-2*dot,u=difference>0?MathUtils.clamp((a-dot)/difference,0,1):0;
    const minimum=a*(1-u)**2+2*dot*u*(1-u)+b*u*u;
    return 2*Math.sqrt(a*b)*Math.sin(angle/2)/minimum;
  }
  const theta=Math.acos(dot),sine=Math.sin(theta);
  const c=(b+dot*dot*(a-2))/(sine*sine),cross=dot*(1-a)/sine;
  const minimumAt=(Math.atan2(2*cross,a-c)+Math.PI)/2;
  let minimum=Math.min(a,b);
  if(minimumAt<=theta)minimum=Math.min(minimum,(a+c-Math.hypot(a-c,2*cross))/2);
  return 2*theta*Math.sqrt(a*b)*Math.sin(angle/2)/(sine*minimum);
}
function assertRecitalQuality(clip:PreparedRecital,piece:Piece) {
  const gates=prepareKeyMotion(piece.notes);
  if(piece.notes.some(note=>(gates.get(noteIdentity(note))!.releaseEnd>piece.duration+1e-8)
    ||(note.soundOff??releaseOf(note))>piece.duration+1e-8))
    throw new RecitalMotionQualityError('演出时长没有覆盖完整松键和声音结束。');
  if(clip.preparationFailures.length)
    throw new RecitalMotionQualityError('动作轨道仍有 '+clip.preparationFailures.length+' 个已知接触或碰撞失败，不能用于正式播放。');
  for(const hand of clip.hands)for(let index=1;index<hand.frames.length;index++) {
    const before=hand.frames[index-1],after=hand.frames[index];
    const seconds=(after.time-before.time)/wristMotionContract.maximumPlaybackRate;
    const distance=new Vector3().fromArray(before.position).distanceTo(new Vector3().fromArray(after.position));
    const linearSpeed=distance/seconds;
    if(!Number.isFinite(linearSpeed)||linearSpeed>wristMotionContract.maximumLinearMetersPerSecond+1e-8)
      throw new RecitalMotionQualityError('手腕位移速度超过动作合同，不能用于正式播放：'+hand.side+' '+before.time+'–'+after.time);
    const from=new Quaternion().fromArray(before.rotation),to=new Quaternion().fromArray(after.rotation);
    const angularSpeed=interpolatedAngularTravel(from,to)/seconds;
    if(!Number.isFinite(angularSpeed)||angularSpeed>wristMotionContract.maximumAngularRadiansPerSecond+1e-8)
      throw new RecitalMotionQualityError('手腕旋转速度超过动作合同，不能用于正式播放：'+hand.side+' '+before.time+'–'+after.time);
    for(let finger=0;finger<5;finger++)for(let joint=0;joint<3;joint++) {
      const first=new Quaternion().fromArray(before.fingers[finger][joint]),last=new Quaternion().fromArray(after.fingers[finger][joint]);
      const speed=interpolatedAngularTravel(first,last)/seconds;
      if(!Number.isFinite(speed)||speed>fingerAngularSpeed+1e-8)
        throw new RecitalMotionQualityError('指关节旋转速度超过动作合同，不能用于正式播放：'+hand.side+' '+(finger+1)+'/'+(joint+1)+' '+before.time+'–'+after.time);
    }
  }
  const domain=clip.collisionDomain,proofs=domain?.skinFKProof;
  if(domain?.skinFKProofKind!=='selected-mechanical-events'||!Array.isArray(proofs)||domain.keyCount!==88
    ||!Array.isArray(domain.handSkinVertices)||domain.handSkinVertices.length!==2)
    throw new RecitalMotionQualityError('动作轨道缺少完整机械事件的实际蒙皮核验，请重新生成。');
  for(const hand of clip.hands) {
    const expected=handMechanicalEvents(piece.notes,hand.side,gates);
    if(!expected.length)expected.push({time:0,events:[],occupiedIDs:[],contactIDs:[]});
    const selected=proofs.filter(proof=>proof.hand===hand.side);
    if(hand.track.length!==expected.length||selected.length!==expected.length
      ||Math.abs(hand.frames[0].time)>1e-8||Math.abs(hand.frames.at(-1)!.time-piece.duration)>1e-8)
      throw new RecitalMotionQualityError('动作轨道未完整覆盖双手事件与演出时长。');
    for(const event of expected) {
      const matches=selected.filter(proof=>Math.abs(proof.time-event.time)<1e-8);
      const frame=hand.frames.find(frame=>Math.abs(frame.time-event.time)<1e-8);
      if(matches.length!==1||!hand.track.some(frame=>Math.abs(frame.time-event.time)<1e-8)||!frame
        ||JSON.stringify(matches[0].events)!==JSON.stringify(event.events)
        ||JSON.stringify(matches[0].contactIDs)!==JSON.stringify(event.contactIDs)
        ||JSON.stringify(frame.contacts.flatMap(contact=>contact?.ids??[]).sort())!==JSON.stringify(event.contactIDs))
        throw new RecitalMotionQualityError('动作轨道遗漏或替换了逐音触键、持音或松键证据。');
    }
  }
  for(const proof of proofs) {
    const count=domain.handSkinVertices.find(entry=>entry.hand===proof.hand)?.count;
    const reach=proof.wristResidualMM??NaN;
    if(!['left','right'].includes(proof.hand)||!Number.isFinite(proof.time)||!Number.isFinite(proof.maxMM)||proof.maxMM<0||proof.maxMM>.001
      ||!Number.isFinite(reach)||reach<0||reach>.05
      ||!Number.isInteger(count)||!count||proof.skinVertices!==count)
      throw new RecitalMotionQualityError('实际蒙皮或手腕可达性核验未通过，不能用于正式播放。');
  }
}

/** Stable promise for React Suspense; both success and rejection belong to these exact inputs. */
export function validateRecitalMotion(piece: Piece, performerSHA: string, clip = defaultRecital): Promise<void> {
  let clips = validation.get(piece);
  if (!clips) { clips = new WeakMap(); validation.set(piece, clips); }
  let assets = clips.get(clip);
  if (!assets) { assets = new Map(); clips.set(clip, assets); }
  let result = assets.get(performerSHA);
  if (!result) {
    result = (async () => {
      const digest = async (value: unknown) => Array.from(new Uint8Array(
        await crypto.subtle.digest('SHA-256', new TextEncoder().encode(JSON.stringify(value)))))
        .map((byte) => byte.toString(16).padStart(2, '0')).join('');
      assertPerformanceFacts(piece);
      assertPreparedRecital(clip);
      if (clip.hashes.performer !== performerSHA)
        throw new Error('演奏者资源与预计算动作不匹配，请重新生成动作。');
      const [performance, keyboard] = await Promise.all([digest(piece.notes), digest(pianoGeometry)]);
      if (clip.hashes.performance !== performance || clip.hashes.geometry !== keyboard)
        throw new Error('曲谱或钢琴几何已更改，请重新生成动作。');
      assertRecitalQuality(clip,piece);
    })();
    assets.set(performerSHA, result);
  }
  return result;
}

/** Bind named joints only. Skin calibration and contact optimisation run in the offline tool. */
export function readHandBindings(root: Object3D, notes: ContactNote[]) {
  const hands: HandRig[] = [], missing: string[] = [];
  root.updateMatrixWorld(true);
  for (const side of ['left', 'right'] as const) {
    const suffix = side === 'left' ? 'l' : 'r';
    const upper = root.getObjectByName('upperarm_' + suffix);
    const forearm = root.getObjectByName('forearm_' + suffix);
    const wrist = root.getObjectByName('hand_' + suffix);
    if (!upper || !forearm || !wrist) { missing.push(side + ' arm'); continue; }
    const origin = worldPosition(wrist), rotation = wrist.getWorldQuaternion(new Quaternion());
    const hand: HandRig = { side, upper, forearm, wrist, rotation, digits: [], track: [], frames: [],
      lengths: [worldPosition(upper).distanceTo(worldPosition(forearm)), worldPosition(forearm).distanceTo(origin)] };
    for (const [i, name] of fingers.entries()) {
      const nodes = [1, 2, 3].map((n) => root.getObjectByName(name + '_' + n + '_' + suffix));
      const pad = root.getObjectByName(name + '_tip_' + suffix);
      if (nodes.some((node) => !node) || !pad) { missing.push(name + '_' + suffix); continue; }
      const bones = nodes as [Object3D, Object3D, Object3D], positions = [...bones, pad].map(worldPosition);
      hand.digits.push({ number: i + 1, bones, pad,
        lengths: [positions[0].distanceTo(positions[1]), positions[1].distanceTo(positions[2]), positions[2].distanceTo(positions[3])],
        baseOffset: positions[0].clone().sub(origin), padOffset: positions[3].clone().sub(origin),
        notes: notes.filter((note) => note.hand === side && note.finger === i + 1).sort((a, b) => a.time - b.time),
        padLocal: pad.position.clone(), normalLocal: new Vector3(0, 0, -1), tangentLocal: new Vector3(),
        padNormalDistance: 0, padTangentLength: 0, contactRotation: new Quaternion(),
        contactLocal: pad.position.clone(), contactOffset: new Vector3(),
      });
    }
    hands.push(hand);
  }
  return { hands, missing };
}

/** Shared body and arm FK keeps forearm-weighted hand skin identical in preparation and playback. */
export function poseUpperBody(root:Object3D,hands:HandRig[],
  wrists:{position:Vector3;rotation:Quaternion}[],rest:ReadonlyMap<Object3D,{q:Quaternion;p:Vector3}>,
  expression:ExpressionMotion,time:number) {
  const pelvis=root.getObjectByName('pelvis'),spine=root.getObjectByName('spine');
    for (const [node, state] of rest) { node.quaternion.copy(state.q); node.position.copy(state.p); }
    const center = wrists.reduce((sum, wrist) => sum + wrist.position.x, 0) / Math.max(1, wrists.length);
    if (pelvis) {
      pelvis.position.x += MathUtils.clamp(center * 0.23, -0.13, 0.13);

    }
    expression.pose(time);
    if (spine) {
      spine.rotateZ(MathUtils.clamp(-center * .12, -.065, .065));
      const baseRotation = spine.quaternion.clone();
      const reaches = (lean: number) => {
        spine!.quaternion.copy(baseRotation); spine!.rotateX(-lean);
        root.updateMatrixWorld(true);
        return hands.every((hand, index) => worldPosition(hand.upper).distanceTo(wrists[index].position)
          <= hand.lengths[0] + hand.lengths[1] - .012);
      };
      let low = .02, high = .42;
      if (reaches(low)) high = low;
      else for (let iteration = 0; iteration < 10; iteration++) {
        const middle = (low + high) * .5;
        if (reaches(middle)) high = middle; else low = middle;
      }
      reaches(high);
    }
    expression.look(time);
    root.updateMatrixWorld(true);
    hands.forEach((hand, i) => {
      const origin = worldPosition(hand.upper);
      const palmForward = UP.clone().applyQuaternion(wrists[i].rotation);
      const palmPole = wrists[i].position.clone().addScaledVector(palmForward, -hand.lengths[1]);
      const pole = worldPosition(hand.forearm).lerp(palmPole, .15);
      const elbow = solveTwoLink(origin, wrists[i].position, pole, ...hand.lengths);
      aim(hand.upper, hand.forearm, elbow.joint);
      aim(hand.forearm, hand.wrist, elbow.end);
      const axis=hand.wrist.position.clone().multiply(hand.forearm.scale);
      if(axis.lengthSq()<1e-14)throw new Error('Invalid forearm rotation axis.');
      axis.normalize();
      const delta=hand.forearm.getWorldQuaternion(new Quaternion()).invert().multiply(wrists[i].rotation)
        .multiply(rest.get(hand.wrist)!.q.clone().invert()).normalize();
      const axial=delta.x*axis.x+delta.y*axis.y+delta.z*axis.z;
      const twist=new Quaternion(axis.x*axial,axis.y*axial,axis.z*axial,delta.w);
      if(twist.lengthSq()<1e-14)throw new Error('Forearm roll is indeterminate at a 180 degree wrist swing.');
      twist.normalize();if(twist.w<0)twist.set(-twist.x,-twist.y,-twist.z,-twist.w);
      hand.forearm.quaternion.multiply(twist).normalize();hand.forearm.updateWorldMatrix(false,true);
      worldRotation(hand.wrist, wrists[i].rotation);
    });
  root.updateMatrixWorld(true);
}

/** A single deterministic pose function: seek, pause and rate all sample the same music seconds. */
export class RecitalMotion {
  readonly root:Object3D;
  readonly hands:HandRig[]=[];
  readonly missing:string[]=[];
  private rest=new Map<Object3D,{q:Quaternion;p:Vector3}>();
  private notes:ContactNote[];
  private readonly expression:ExpressionMotion;
  readonly gates:KeyMotionPlan;
  private lastTime=0;

  constructor(root:Object3D,piece:Piece,clip:PreparedRecital=defaultRecital) {
    assertPreparedRecital(clip);
    this.root=root;this.notes=piece.notes as ContactNote[];this.gates=prepareKeyMotion(this.notes);
    root.updateMatrixWorld(true);
    root.traverse(node=>this.rest.set(node,{q:node.quaternion.clone(),p:node.position.clone()}));
    this.expression=new ExpressionMotion(root,piece);
    const bindings=readHandBindings(root,this.notes);this.missing.push(...bindings.missing);
    const identities=new Map(this.notes.map(note=>[noteIdentity(note),note])),covered=new Set<string>();
    for(const hand of bindings.hands) {
      const source=clip.hands.find(entry=>entry.side===hand.side)!;
      hand.track=source.track.map(frame=>({...frame,position:new Vector3().fromArray(frame.position),rotation:new Quaternion().fromArray(frame.rotation)}));
      if(Math.abs(source.frames[0].time)>1e-8||Math.abs(source.frames.at(-1)!.time-piece.duration)>1e-8)
        throw new Error('完整手部时间轨道未覆盖演出时长。');
      hand.frames=source.frames.map(frame=>({...frame,position:new Vector3().fromArray(frame.position),rotation:new Quaternion().fromArray(frame.rotation),
        fingers:frame.fingers.map(digit=>digit.map(q=>new Quaternion().fromArray(q)))}));
      for(const digit of hand.digits) {
        const data=source.digits.find(entry=>entry.number===digit.number)!;
        const mesh=root.getObjectByName(data.surface.mesh) as SkinnedMesh|undefined;
        if(!mesh?.isSkinnedMesh||data.surface.index>=mesh.geometry.attributes.position.count)
          throw new Error('预计算指腹与演奏者网格不匹配。');
        digit.normalLocal.fromArray(data.normalLocal);
        digit.surface=digit.contactSurface={mesh,index:data.surface.index};
        for(const frame of hand.frames) {
          const contact=frame.contacts[digit.number-1];if(!contact)continue;
          for(const id of contact.ids) {
            const note=identities.get(id),gate=this.gates.get(id);
            if(!note||!gate||note.hand!==hand.side||note.finger!==digit.number||note.midi!==contact.midi
              ||frame.time<gate.pressStart-1e-7||frame.time>gate.releaseEnd+1e-7
              ||contact.surfaceIndex>=mesh.geometry.attributes.position.count)
              throw new Error('时间轨道的音符、演奏手指、接触时段或皮肤顶点不匹配。');
            covered.add(id);
          }
        }
      }
      this.hands.push(hand);
    }
    if(this.notes.some(note=>!covered.has(noteIdentity(note))))throw new Error('完整手部时间轨道遗漏演奏音符。');
  }

  private frameInterval(hand:HandRig,time:number) {
    const frames=hand.frames;let low=0,high=frames.length-1;
    while(low<high){const middle=Math.floor((low+high)/2);if(frames[middle].time<time)low=middle+1;else high=middle;}
    const right=frames[low],left=frames[Math.max(0,low-1)];
    const u=right.time>left.time?MathUtils.clamp((time-left.time)/(right.time-left.time),0,1):0;
    return {left,right,u};
  }

  private sampleHand(hand:HandRig,time:number):HandFrame {
    const {left,right,u}=this.frameInterval(hand,time);
    return {time,position:left.position.clone().lerp(right.position,u),rotation:left.rotation.clone().slerp(right.rotation,u),
      fingers:left.fingers.map((digit,i)=>digit.map((q,j)=>q.clone().slerp(right.fingers[i][j],u))),
      contacts:u<.5?left.contacts:right.contacts};
  }

  witnessAt(note:ContactNote,time=this.lastTime) {
    const hand=this.hands.find(entry=>entry.side===note.hand)!;
    const {left,right,u}=this.frameInterval(hand,time),identity=noteIdentity(note),index=note.finger!-1;
    const a=left.contacts[index]?.ids.includes(identity)?left.contacts[index]:null;
    const b=right.contacts[index]?.ids.includes(identity)?right.contacts[index]:null;
    const contact=u<.5?(a??b):(b??a);
    if(!contact)throw new Error('时间轨道遗漏当前接触：'+identity+' at '+time);
    return {...contact,rest:a&&b?a.rest.map((value,i)=>MathUtils.lerp(value,b.rest[i],u)):contact.rest};
  }

  contactAt(note:ContactNote,depth:number,time=this.lastTime) {
    const key=keys.get(note.midi)!,rest=this.witnessAt(note,time).rest;
    const angle=key.maxAngle*MathUtils.clamp(depth,0,1),y=rest[1]-key.pivot[1],z=rest[2]-key.pivot[2];
    return new Vector3(rest[0],key.pivot[1]+y*Math.cos(angle)-z*Math.sin(angle),key.pivot[2]+y*Math.sin(angle)+z*Math.cos(angle));
  }
  pose(time: number, _pedal = 0) {
    if (!Number.isFinite(time)) return;
    this.lastTime = time;
    const wrists = this.hands.map((hand) => this.sampleHand(hand, time));
    poseUpperBody(this.root,this.hands,wrists,this.rest,this.expression,time);
    this.hands.forEach((hand,i)=>{
      for(const digit of hand.digits)for(let joint=0;joint<3;joint++)
        digit.bones[joint].quaternion.copy(wrists[i].fingers[digit.number-1][joint]);
    });
    this.root.updateMatrixWorld(true);
  }

  measureContacts(time=this.lastTime):ContactMeasurement[] {
    const output:ContactMeasurement[]=[];this.root.updateMatrixWorld(true);
    for(const hand of this.hands)for(const digit of hand.digits)for(const note of digit.notes) {
      const gate=this.gates.get(noteIdentity(note))!;
      if(time<gate.pressStart||time>gate.releaseEnd)continue;
      const target=this.contactAt(note,keyDepression(note,time,gate),time),pad=worldPosition(digit.pad),witness=this.witnessAt(note,time);
      const mesh=digit.surface!.mesh;mesh.skeleton.update();
      const surface=mesh.getVertexPosition(witness.surfaceIndex,new Vector3()).applyMatrix4(mesh.matrixWorld);
      output.push({occurrenceID:noteIdentity(note),hand:hand.side,finger:digit.number,midi:note.midi,
        residualMM:pad.distanceTo(target)*1000,surfaceResidualMM:surface.distanceTo(target)*1000,
        penetrationMM:Math.max(0,target.y-surface.y)*1000,target:target.toArray(),pad:pad.toArray()});
    }
    return output;
  }
}

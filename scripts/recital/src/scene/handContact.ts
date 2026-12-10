import { Euler, MathUtils, Matrix3, Matrix4, Mesh, Quaternion, Triangle, Vector3, type Object3D, type SkinnedMesh } from 'three';
import { readHandBindings, poseUpperBody, solveTwoLink, prepareKeyMotion, handMechanicalEvents, keyDepression, keyContact, keys, noteIdentity, rotationDistance, interpolatedAngularTravel, wristMotionContract, fingerAngularSpeed, handFrameInterval, interpolateHandFrame, frameContactWitness, type HandFrame, type HandFrameInterval, type Key, type KeyMotionPlan, type HandMechanicalEvent, type ContactNote, type Digit, type PreparedRecital } from './motion.ts';
import type { Hand, Piece } from '../music.ts';
import { ExpressionMotion } from './expression.ts';
import {PianoCollision,pianoPenetrationLimitMM,pianoContactLimitMM} from './pianoCollision.ts';
import { PianoSurfaceReviewer } from '../../tools/r1-assets/piano-surface-review.ts';
import { HandFrameReviewer, assessmentFailures } from '../../tools/r1-assets/hand-frame-review.ts';
import { actualFingerIntersections, fingerSelfPatches, selfSeparationResidual, type FingerSurfaceIntersection } from './handSelfContact.ts';
import { completeHandSurface, type HandSurfaceCollection } from './handSurfaces.ts';

export interface FingerKinematics {
  number: number;
  positions: [Vector3, Vector3, Vector3];
  rotations: [Quaternion, Quaternion, Quaternion];
  scales: [Vector3, Vector3, Vector3];
  pad: Vector3;
  normal: Vector3;
  hingeMax: [number, number];
  surface?: { contact: { local: Vector3; normal: Vector3; index: number }[]; hull: Vector3[];
    skin: { index: number; influences: { finger: number; joint: number; local: Vector3; weight: number }[] }[] };
}
export interface SkinSample {index:number;owner:number;skinMatrix?:Matrix4;influences:{finger:number;joint:number;local:Vector3;weight:number}[];surfaceWitness?:SkinSurfaceWitness;}
interface SkinSurfaceWitness {
  mesh:string;triangle:number;vertices:number[];barycentric:number[];hand:Hand;phase:number;time:number;
  observedPoint:number[];midi:number;upwardExitMM:number;source?:ReturnType<HandSurfaceCollection['triangleSource']>;
}
interface SelfSkinPatch {
  id:string;fingers:[number,number];
  pairs:{a:SkinSample[];b:SkinSample[];triangles:[number,number]}[];
}
export interface ContactSelfCheck {
  pairs:number;witnessPairs:number;maxLineMM:number;constraintsChanged:boolean;addedPairs:number;removedPairs:number;
  witnessFKResidualMM:number;skinVertices:number;
  history:{pairs:number;previousRows:number;rows:number;addedPairs:number;removedPairs:number;changed:boolean;witnessFKResidualMM:number}[];
  patches:{id:string;fingers:[number,number];triangles:[number,number][]}[];
}
export interface ContactSurfaceCheck {
  hand:Hand;phase:number;time:number;mesh:string;passed:boolean;crossingPairs:number;
  maximumUpwardExitMM:number;unresolvedTriangles:number[];addedWitnesses:number;
  witnessFKResidualMM:number;witnesses:SkinSurfaceWitness[];selfIntersections?:ContactSelfCheck;
}
interface ContactDomain {
  skin:SkinSample[];piano:PianoCollision;selfPatches?:SelfSkinPatch[];
  forearm:(position:Vector3,rotation:Quaternion,phase:number)=>{matrix:Matrix4;wristMatrix:Matrix4;skinMatrix:Matrix4;actualWrist:Vector3};
  depths:(phase:number)=>ReadonlyMap<number,number>;
  inspect?:(pose:ContactSolution,phase:number)=>ContactSurfaceCheck;
}
export interface ContactSearch { domain?:ContactDomain; preferredParameters?:number[]; next?:{seconds:number;parameters:number[];position:Vector3;rotation:Quaternion;actualPosition?:Vector3;actualRotation?:Quaternion;fingers:Quaternion[][]}; previous?:{parameters:number[];seconds:number;planned:number[];actualPosition?:Vector3;actualRotation?:Quaternion;fingers?:Quaternion[][];quintic?:boolean;lift?:boolean}; wristBounds?:number[][]; wristMinY?: number; wristRange?: number; padNormalWeight?: number; skinSupport?: boolean; collisionWeight?: number; continuation?: boolean; }
export interface FingerTarget { finger: FingerKinematics; key: Key; x: number; depth?:number; upDepth?:number; downDepth?:number; }
export interface ContactSolution {
  position: Vector3;
  rotation: Quaternion;
  actualPosition?: Vector3;
  actualRotation?: Quaternion;
  yaw: number;
  parameters: number[];
  fingers: { number: number; rotations: Quaternion[]; contactRest: Vector3; residualMM: number; surfaceIndex?: number;
    normalDot?:number;capContactValid?:boolean;collision?: {ownMM:number;neighborMM:number;vertex:number;midi:number;surfaceWitness?:SkinSurfaceWitness} }[];
  maxResidualMM: number;
  selfConstraintMM?:number;
  surfaceCheck?:ContactSurfaceCheck;
  feasibilityResidual?: number[];
  allRotations?: Quaternion[][];
  fingerFlexions?: number[][];
  fingerPostureCost?: number;
  idleCollisionMM?: number;
  pianoDepthAccepted?:boolean;wholeCollisionMM?:number;caseCollisionMM?:number;forearmAngle?:number;armReachMM?:number;jointAngularSpeed?:number;wristLinearSpeed?:number;wristAngularSpeed?:number;motionValid?:boolean;
}

interface ParameterContinuityDomain {
  kind:'parameter';dimension:number;seconds:number;speed:number;previous:number;requested:number;
  requestedBounds:number[];permittedBounds:number[];intersection:number[];
}
interface NextParameterContinuityDomain {
  kind:'next-parameter'|'next-hinge';dimension:number;seconds:number;speed:number;nextParameter:number;
  requestedBounds:number[];permittedBounds?:number[];intersection?:number[];
}
interface WristContinuityDomain {
  kind:'wrist-linear'|'wrist-angular';seconds:number;wallSeconds:number;speed:number;observedSpeed:number;distance:number;from:number[];to:number[];
}
interface EventMotionDomain {
  kind:'event-linear'|'event-angular'|'event-finger';hand:Hand;time:number;previousTime:number;
  seconds:number;speed:number;observedSpeed:number;liftHeight:number;finger?:number;joint?:number;
}
interface ContactBoundaryDomain {kind:'contact-boundary';hand:Hand;time:number;ids:string[];finger:number;midis:number[];}
interface EventPoseDomain {
  kind:'event-pose';hand:Hand;time:number;ids:string[];stage:string;
  residualMM:number;wholeCollisionMM:number;armReachMM:number;jointAngularSpeed:number;surfaceCheck?:ContactSurfaceCheck;
  naturalCost:number;forearmAngle?:number;fingerFlexions?:number[][];fingerPostureCost?:number;
}
type ContinuityDomain=ParameterContinuityDomain|NextParameterContinuityDomain|WristContinuityDomain|EventMotionDomain|ContactBoundaryDomain|EventPoseDomain|BakedFrameDomain;

type WristPose=Pick<ContactSolution,'position'|'rotation'|'actualPosition'|'actualRotation'>;

/** Requested interpolation and observed world endpoints each keep the original speed budget. */
function wristMotionExtents(from:WristPose,to:WristPose,liftHeight=0) {
  const measured=[from.actualPosition,from.actualRotation,to.actualPosition,to.actualRotation];
  if(measured.some(Boolean)&&!measured.every(Boolean))throw new Error('Wrist motion requires complete measured world wrist endpoints.');
  for(const pose of [from,to])if(pose.actualPosition&&pose.actualRotation) {
    const norm=pose.actualRotation.lengthSq();
    if(!pose.actualPosition.toArray().every(Number.isFinite)||!pose.actualRotation.toArray().every(Number.isFinite)
      ||!Number.isFinite(norm)||norm<=0)throw new Error('Wrist motion requires finite measured world wrist endpoints and nonzero rotations.');
  }
  const displacement=to.position.clone().sub(from.position);
  const actualDisplacement=(to.actualPosition??to.position).clone().sub(from.actualPosition??from.position);
  const travel=(delta:Vector3)=>Math.hypot(delta.x,delta.z,Math.abs(delta.y)+Math.PI*liftHeight);
  const requestedLinearTravel=travel(displacement),actualLinearTravel=travel(actualDisplacement);
  const requestedAngularTravel=interpolatedAngularTravel(from.rotation,to.rotation);
  const actualAngularTravel=interpolatedAngularTravel(from.actualRotation??from.rotation,to.actualRotation??to.rotation);
  if(![requestedLinearTravel,actualLinearTravel,requestedAngularTravel,actualAngularTravel].every(Number.isFinite))
    throw new Error('Wrist motion produced non-finite wrist travel.');
  return {linearTravel:Math.max(requestedLinearTravel,actualLinearTravel),angularTravel:Math.max(requestedAngularTravel,actualAngularTravel),
    requestedLinearTravel,actualLinearTravel,requestedAngularTravel,actualAngularTravel};
}

export function wristContinuityViolation(from:WristPose,to:WristPose,seconds:number):WristContinuityDomain|undefined {
  if(!Number.isFinite(seconds)||seconds<=0)throw new Error('Wrist continuity requires increasing finite music time.');
  const wallSeconds=seconds/wristMotionContract.maximumPlaybackRate;
  const {linearTravel:distance,angularTravel:angle}=wristMotionExtents(from,to);
  if(distance/wallSeconds>wristMotionContract.maximumLinearMetersPerSecond+1e-8)return {kind:'wrist-linear',seconds,wallSeconds,
    speed:wristMotionContract.maximumLinearMetersPerSecond,observedSpeed:distance/wallSeconds,distance,from:from.position.toArray(),to:to.position.toArray()};
  if(angle/wallSeconds>wristMotionContract.maximumAngularRadiansPerSecond+1e-8)return {kind:'wrist-angular',seconds,wallSeconds,
    speed:wristMotionContract.maximumAngularRadiansPerSecond,observedSpeed:angle/wallSeconds,distance:angle,from:from.rotation.toArray(),to:to.rotation.toArray()};
}
export class ContactContinuityError extends Error {
  details:ContinuityDomain;
  context?:{hand:Hand;time:number;previousTime:number;ids:string[];previousParameters:number[];plannedParameters:number[];recovery?:{from:number;to:number;attempts:number[];rejection:unknown}};
  constructor(details:ContinuityDomain) {
    super('No continuous motion neighbourhood: '+(details.kind==='parameter'?details.dimension:details.kind)+' '+('seconds' in details?details.seconds:details.time));
    this.name='ContactContinuityError';this.details=details;
  }
}
const preferredForearmPalmAngle=.45;
interface DiagnosticPose {
  parameters:number[];position:number[];rotation:number[];actualPosition?:number[];actualRotation?:number[];fingers:number[][][];
  contacts:{finger:number;rest:number[];surfaceIndex?:number;residualMM:number;normalDot?:number;capContactValid?:boolean;collision?:ContactSolution['fingers'][number]['collision']}[];
  maxResidualMM:number;selfConstraintMM?:number;wholeCollisionMM?:number;caseCollisionMM?:number;idleCollisionMM?:number;armReachMM?:number;forearmAngle?:number;surfaceCheck?:ContactSurfaceCheck;
  fingerFlexions?:number[][];fingerPostureCost?:number;naturalCost:number;
}
export interface DiagnosticEndpoints {
  version:2;kind:'diagnostic-contact-endpoints';stage:'events'|'endpoints';
  hashes:PreparedRecital['hashes'];sourceHashes:Record<string,string>;search:PreparedRecital['search'];
  elapsedMS:number;scope?:{hand?:Hand;from?:number;to?:number};wristSeedPolicy:'previous-event';
  searchMode?:'local-refinement'|'parameter-seed';refinementSource?:{path:string;sha256:string};
  parameterSeedSource?:{path:string;sha256:string;hashes:PreparedRecital['hashes'];sourceHashes:Record<string,string>};
  events:(HandMechanicalEvent&{hand:Hand;pose:DiagnosticPose;candidates?:EventPoseCandidate[];intervalMotion?:ReturnType<typeof measureEventMotion>;violations?:ContinuityDomain[]})[];
  preparationEvents:NonNullable<PreparedRecital['preparationEvents']>;
  preparationAttempts:{hand:Hand;time:number;kind:string;feasible:boolean;accepted:boolean;naturalCost:number;forearmAngle?:number;
    fingerFlexions?:number[][];fingerPostureCost?:number;residualMM:number;wholeCollisionMM:number;armReachMM:number;surfaceCheck?:ContactSurfaceCheck;motion?:ReturnType<typeof measureEventMotion>}[];
  plannedContinuity:{hand:Hand;time:number;previousTime:number;previousParameters:number[];plannedParameters:number[];violations:ContinuityDomain[]}[];
}
export interface PreparationDiagnostics {
  onCheckpoint?:(checkpoint:DiagnosticEndpoints)=>void;
  endpointsOnly?:boolean;scope?:{hand?:Hand;from?:number;to?:number};
  refinement?:{checkpoint:DiagnosticEndpoints;source:{path:string;sha256:string}};
  parameterSeed?:{checkpoint:DiagnosticEndpoints;source:{path:string;sha256:string}};
}
const diagnosticPose=(pose:ContactSolution):DiagnosticPose=>({
  parameters:[...pose.parameters],position:pose.position.toArray(),rotation:pose.rotation.toArray(),
  actualPosition:pose.actualPosition?.toArray(),actualRotation:pose.actualRotation?.toArray(),
  fingers:pose.allRotations!.map(digit=>digit.map(rotation=>rotation.toArray())),
  contacts:pose.fingers.map(finger=>({finger:finger.number,rest:finger.contactRest.toArray(),surfaceIndex:finger.surfaceIndex,
    residualMM:finger.residualMM,normalDot:finger.normalDot,capContactValid:finger.capContactValid,collision:finger.collision})),
  surfaceCheck:pose.surfaceCheck,selfConstraintMM:pose.selfConstraintMM,
  maxResidualMM:pose.maxResidualMM,wholeCollisionMM:pose.wholeCollisionMM,caseCollisionMM:pose.caseCollisionMM,
  idleCollisionMM:pose.idleCollisionMM,armReachMM:pose.armReachMM,forearmAngle:pose.forearmAngle,
  fingerFlexions:pose.fingerFlexions,fingerPostureCost:pose.fingerPostureCost,naturalCost:postureCost(pose),
});

const X = new Vector3(1, 0, 0), Y = new Vector3(0, 1, 0), Z = new Vector3(0, 0, 1);
const rotationX = (angle: number) => new Quaternion().setFromAxisAngle(X, angle);
const rotationY = (angle: number) => new Quaternion().setFromAxisAngle(Y, angle);
const rotationZ = (angle: number) => new Quaternion().setFromAxisAngle(Z, angle);
const clamp = MathUtils.clamp;
const SCALE = new Vector3(1, 1, 1);

function fingerFrames(finger: FingerKinematics, wrist: Matrix4, local: Quaternion[]) {
  const matrix=wrist.clone(),matrices:Matrix4[]=[];
  for(let joint=0;joint<3;joint++) {
    matrix.multiply(new Matrix4().compose(finger.positions[joint],local[joint],finger.scales[joint]));
    matrices.push(matrix.clone());
  }
  matrices[3]=wrist;
  return matrices;
}

function skinPoint(sample: Pick<SkinSample,'influences'|'skinMatrix'>, frames: Map<number, Matrix4[]>, output: Vector3, skinMatrix:Matrix4) {
  let x=0,y=0,z=0;
  for(const {finger,joint,local:p,weight:w} of sample.influences) {
    const e=frames.get(finger)![joint].elements;
    x+=(e[0]*p.x+e[4]*p.y+e[8]*p.z+e[12])*w;
    y+=(e[1]*p.x+e[5]*p.y+e[9]*p.z+e[13])*w;
    z+=(e[2]*p.x+e[6]*p.y+e[10]*p.z+e[14])*w;
  }
  return output.set(x,y,z).applyMatrix4(sample.skinMatrix??skinMatrix);
}

/** Small damped least-squares solve. This prepares keyframes once; playback never calls it. */
function linearSolve(coefficients: number[][], values: number[]) {
  const count = values.length, matrix = coefficients.map((row, i) => [...row, values[i]]);
  for (let column = 0; column < count; column++) {
    let pivot = column;
    for (let row = column + 1; row < count; row++)
      if (Math.abs(matrix[row][column]) > Math.abs(matrix[pivot][column])) pivot = row;
    [matrix[column], matrix[pivot]] = [matrix[pivot], matrix[column]];
    const divisor = matrix[column][column];
    if (Math.abs(divisor) < 1e-14) return Array(count).fill(0) as number[];
    for (let i = column; i <= count; i++) matrix[column][i] /= divisor;
    for (let row = 0; row < count; row++) if (row !== column) {
      const factor = matrix[row][column];
      for (let i = column; i <= count; i++) matrix[row][i] -= factor * matrix[column][i];
    }
  }
  return matrix.map((row) => row[count]);
}

/** Signed shaft flexion in the real palm and hinge frames; zero means straight, not bind. */
export function fingerJointFlexions(finger:FingerKinematics,local:readonly Quaternion[]) {
  const first=local[0].clone().normalize(),second=first.clone().multiply(local[1]).normalize(),third=second.clone().multiply(local[2]).normalize();
  const proximal=finger.positions[1].clone().normalize().applyQuaternion(first);
  const middle=finger.positions[2].clone().normalize().applyQuaternion(second),distal=Y.clone().applyQuaternion(third);
  const bend=(a:Vector3,b:Vector3,rotation:Quaternion)=>-Math.atan2(a.clone().cross(b).dot(X.clone().applyQuaternion(rotation)),a.dot(b));
  return [-Math.atan2(proximal.z,Math.hypot(proximal.x,proximal.y)),bend(proximal,middle,second),bend(middle,distal,third)];
}

/** Engineering preference for a distributed arch, not an anatomical limit or measured technique. */
export function fingerPosture(finger:FingerKinematics,local:readonly Quaternion[],reference=fingerJointFlexions(finger,finger.rotations)) {
  const flexion=fingerJointFlexions(finger,local),[mcp,pip,dip]=flexion;
  // The thumb's first slot is CMC: its opposition must not be treated as a finger MCP hinge.
  const arch=finger.number===1?[dip-.65*pip]:[pip-mcp,dip-.65*pip];
  const relaxed=flexion.map((value,index)=>value-reference[index]);
  return {flexion,residual:[...arch.map(value=>value*.004),...relaxed.map(value=>value*.001)],
    cost:Math.max(...arch.map(value=>(value/.45)**2))+.15*relaxed.reduce((sum,value)=>sum+(value/.9)**2,0)};
}

export function fingerLocalRotations(number:number,left:boolean,bind:readonly Quaternion[],angles:readonly number[]) {
  const opposition=angles[2],opening=.5-.5*Math.max(0,left?-opposition:opposition);
  const abduction=number===1?clamp(angles[1],left?-opening:-.4,left?.4:opening):angles[1];
  return [bind[0].clone().multiply(rotationZ(abduction)).multiply(rotationY(opposition)).multiply(rotationX(angles[0])),
    bind[1].clone().multiply(rotationX(angles[3])),bind[2].clone().multiply(rotationX(angles[4]))];
}

type SkinSupport=NonNullable<FingerKinematics['surface']>['contact'][number];
const contactLimitMM=pianoContactLimitMM,penetrationLimitMM=pianoPenetrationLimitMM,armReachLimitMM=.05,normalLimit=-.2,normalTolerance=1e-8,motionTolerance=1e-8;
const restorationInsetMM=.001;
/** Open gates need an interior restoration target. This 1 µm numerical inset is applied only to rejected values;
 * every value in the original accepted interval has exactly zero hard cost.
 */
const strictRestoration=(value:number,limit:number)=>value<limit?0:value-(limit-restorationInsetMM);
const normalRestoration=(keyDot:number,worldY?:number)=>Math.max(keyDot>normalLimit+normalTolerance?keyDot-normalLimit:0,
  worldY!==undefined&&worldY>normalLimit?worldY-normalLimit+normalTolerance:0);
/** Continuous recovery cost; the covered witness and every final contact gate remain separate. */
function finiteKeyApproach(candidates:readonly SkinSupport[],matrix:Matrix4,key:Key,depth:number,piano:PianoCollision,normalWeight:number) {
  const direction=new Vector3(0,Math.cos(key.maxAngle*depth),Math.sin(key.maxAngle*depth)),point=new Vector3(),normal=new Vector3();
  const normalMatrix=new Matrix3().getNormalMatrix(matrix),recovery={closest:new Vector3(),footprint:new Vector3()};
  let minimum=Infinity,components:number[]|undefined;
  for(const candidate of candidates) {
    point.copy(candidate.local).applyMatrix4(matrix);normal.copy(candidate.normal).applyNormalMatrix(normalMatrix);
    const {distanceSquared,footprintSquared}=piano.contactRegionDistance(key.midi,point,depth,(contactLimitMM-restorationInsetMM)/1000,1e-6,recovery);
    const normalPenalty=normalRestoration(normal.dot(direction),normal.y)*normalWeight;
    const squared=distanceSquared+footprintSquared+normalPenalty*normalPenalty;
    // Preserve the exact support selection and squared objective. Separate geometric rows retain
    // independent recovery directions in Gauss–Newton instead of one norm's rank-one curvature.
    if(squared<minimum) {
      minimum=squared;recovery.closest.sub(point);
      components=[...recovery.closest.toArray(),normalPenalty,recovery.footprint.x,recovery.footprint.z];
    }
  }
  if(!components)throw new Error('Missing finite key-contact restoration support.');
  return components;
}
export function finiteKeySupport(candidates:readonly SkinSupport[],matrix:Matrix4,key:Key,depth:number,piano:PianoCollision) {
  const c=Math.cos(key.maxAngle*depth),s=Math.sin(key.maxAngle*depth);
  const direction=new Vector3(0,c,s),point=new Vector3(),target=new Vector3();
  const normalMatrix=new Matrix3().getNormalMatrix(matrix),normal=new Vector3();
  let nearest:SkinSupport|undefined,approach:SkinSupport|undefined,unchecked:SkinSupport|undefined;
  let nearestDistance=Infinity,approachDistance=Infinity,uncheckedDistance=Infinity;
  for(const candidate of candidates) {
    point.copy(candidate.local).applyMatrix4(matrix);
    const distance=piano.closestKeyTop(key.midi,point,depth,target);
    if(distance<uncheckedDistance){uncheckedDistance=distance;unchecked=candidate;}
    normal.copy(candidate.normal).applyNormalMatrix(normalMatrix);
    if(normal.dot(direction)>normalLimit+normalTolerance||normal.y>normalLimit)continue;
    if(distance<approachDistance){approachDistance=distance;approach=candidate;}
    if(!piano.keySurfaceContact(key.midi,point,depth,target))continue;
    const gap=(point.y-target.y)**2;
    if(gap<nearestDistance){nearestDistance=gap;nearest=candidate;}
  }
  return nearest??approach??unchecked;
}

/** Angular travel bounds per unit interpolation progress for the actual Rz·Ry·Rx path.
 * Thumb opposition changes its abduction clamp, so each affine segment is checked separately. */
export function fingerStrokeBounds(number:number,left:boolean,from:readonly number[],to:readonly number[]):number[] {
  const dc=to[0]-from[0],dz=to[1]-from[1],db=to[2]-from[2],cuts=[0,1];
  const thumbLimits=(u:number)=>{
    const b=from[2]+db*u,sign=left?-1:1,active=sign*b>0;
    const opening=.5-.5*Math.max(0,sign*b),slope=active?-.5*sign*db:0;
    return {low:left?-opening:-.4,high:left?.4:opening,lowSlope:left?-slope:0,highSlope:left?0:slope};
  };
  if(number===1&&db!==0) {
    const zero=-from[2]/db;if(zero>0&&zero<1)cuts.push(zero);
  }
  cuts.sort((a,b)=>a-b);
  const initialCuts=[...cuts];
  if(number===1)for(const [index,begin]of initialCuts.entries()) {
    const end=initialCuts[index+1];if(end===undefined)continue;
    const middle=(begin+end)/2,limits=thumbLimits(middle);
    for(const [value,slope]of [[limits.low,limits.lowSlope],[limits.high,limits.highSlope]])if(dz!==slope) {
      const crossing=(value-slope*middle-from[1])/(dz-slope);
      if(crossing>begin+1e-12&&crossing<end-1e-12)cuts.push(crossing);
    }
  }
  const ordered=[...new Set(cuts)].sort((a,b)=>a-b);let maximum=0;
  for(let i=1;i<ordered.length;i++) {
    const begin=ordered[i-1],end=ordered[i],middle=(begin+end)/2,limits=thumbLimits(middle),z=from[1]+dz*middle;
    const da=number!==1?dz:z<limits.low?limits.lowSlope:z>limits.high?limits.highSlope:dz;
    const low=Math.min(from[2]+db*begin,from[2]+db*end),high=Math.max(from[2]+db*begin,from[2]+db*end);
    const sines=[Math.sin(low),Math.sin(high)];
    for(let k=Math.ceil((low-Math.PI/2)/Math.PI);Math.PI/2+k*Math.PI<=high;k++)sines.push(Math.sin(Math.PI/2+k*Math.PI));
    maximum=Math.max(maximum,...sines.map(sine=>Math.sqrt(Math.max(0,da*da+db*db+dc*dc-2*da*dc*sine))));
  }
  return [maximum,Math.abs(to[3]-from[3]),Math.abs(to[4]-from[4])];
}

export function measureEventMotion(from:WristPose&Pick<ContactSolution,'parameters'>,
  to:WristPose&Pick<ContactSolution,'parameters'>,left:boolean,seconds:number,free=false) {
  if(!Number.isFinite(seconds)||seconds<=0)throw new Error('Mechanical events require increasing finite music time.');
  const factor=wristMotionContract.quinticPeakFactor*wristMotionContract.maximumPlaybackRate/seconds;
  const displacement=to.position.clone().sub(from.position),distanceMeters=displacement.length(),liftHeight=free?Math.min(.028,.15*distanceMeters):0;
  const wrist=wristMotionExtents(from,to,liftHeight),{linearTravel,angularTravel}=wrist;
  const angleRadians=rotationDistance(from.rotation,to.rotation);
  const fingerBounds=Array.from({length:5},(_,index)=>fingerStrokeBounds(index+1,left,
    from.parameters.slice(6+index*5,11+index*5),to.parameters.slice(6+index*5,11+index*5)));
  const peakMetersPerWallSecond=linearTravel*factor,peakRadiansPerWallSecond=angularTravel*factor;
  const peakFingerRadiansPerWallSecond=Math.max(0,...fingerBounds.flat())*factor;
  const requiredSeconds=wristMotionContract.quinticPeakFactor*wristMotionContract.maximumPlaybackRate*Math.max(
    linearTravel/wristMotionContract.maximumLinearMetersPerSecond,angularTravel/wristMotionContract.maximumAngularRadiansPerSecond,
    Math.max(0,...fingerBounds.flat())/wristMotionContract.maximumFingerAngularRadiansPerSecond);
  const speedValid=[peakMetersPerWallSecond,peakRadiansPerWallSecond,peakFingerRadiansPerWallSecond].every(Number.isFinite)
    &&peakMetersPerWallSecond<=wristMotionContract.maximumLinearMetersPerSecond+1e-8
    &&peakRadiansPerWallSecond<=wristMotionContract.maximumAngularRadiansPerSecond+1e-8
    &&peakFingerRadiansPerWallSecond<=wristMotionContract.maximumFingerAngularRadiansPerSecond+1e-8;
  return {seconds,maximumPlaybackRate:wristMotionContract.maximumPlaybackRate,distanceMeters,angleRadians,liftHeight,...wrist,requiredSeconds,
    fingerBounds,peakMetersPerWallSecond,peakRadiansPerWallSecond,peakFingerRadiansPerWallSecond,speedValid,
    fingerBoundMethod:'maximum piecewise ZYX angular derivative times quintic peak' as const};
}

/** Actual four-weight skin and finite key caps define one contact endpoint. */
export function contactProblem(targets: FingerTarget[], handRotation: Quaternion, left: boolean,
  depth: 0 | 1, search: ContactSearch, handFingers: FingerKinematics[]) {
  const center=targets.length?targets.reduce((sum,target)=>sum+target.x,0)/targets.length:0;
  const bounds:number[][]=[[center-.18,center+.18],[search.wristMinY??.770,.835],[.18,.36],
    [-.95,.95],search.wristRange?[-search.wristRange,search.wristRange]:[-.45,.35],
    search.wristRange?[-search.wristRange,search.wristRange]:[-.35,.35]];
  const units=[.08,.04,.06,.5,.3,.3];
  if(search.wristBounds)for(let i=0;i<6;i++) {
    const [low,high]=search.wristBounds[i]??[];
    if(!Number.isFinite(low)||!Number.isFinite(high)||low>high)throw new Error('Invalid wrist search neighbourhood.');
    bounds[i]=[Math.max(bounds[i][0],low),Math.min(bounds[i][1],high)];
    if(bounds[i][0]>bounds[i][1])throw new Error('Wrist search neighbourhood lies outside the existing pose domain.');
  }
  for(const finger of handFingers) {
    if(!finger.scales||finger.scales.length!==3||finger.scales.some(scale=>!scale.toArray().every(value=>Number.isFinite(value)&&value!==0)))
      throw new Error('Finger geometry requires three explicit finite nonzero local scales.');
    const outward=finger.number===1?[-.5,.4]:finger.number===2?[-.45,.22]:finger.number===5?[-.22,.45]:[-.22,.22];
    bounds.push([finger.number===1?-.4:-.6,.25],left?outward:[-outward[1],-outward[0]],
      finger.number===1?[-.2,.2]:[-.1,.1],[finger.number===1?-.65:-.9,finger.hingeMax[0]],
      [finger.number===1?-.35:-.5,finger.hingeMax[1]]);
    units.push(.5,.5,.25,.5,.4);
  }
  const targetDepth=(target:FingerTarget)=>target.depth??MathUtils.lerp(target.upDepth??0,target.downDepth??1,depth);
  const pressedDepths=new Map(search.domain?.depths(depth)??[]);
  targets.forEach(target=>pressedDepths.set(target.key.midi,targetDepth(target)));
  type Hit=ReturnType<PianoCollision['penetration']>;
  const ownerSamples:number[][]=Array.from({length:6},()=>[]),influencedSamples:number[][]=Array.from({length:7},()=>[]);
  const baseHits:Hit[]=[],probeHits:Hit[]=[],probeMarks:number[]=[];
  let indexedSkin=0,probeGeneration=0,baseParameters:number[]|undefined,baseSkinCount=0;
  const targetMIDIs=Array.from({length:6},(_,number)=>targets.find(target=>target.finger.number===number)?.key.midi);
  type OwnerCollision={depthAccepted:boolean;maximumMM:number;caseMM:number;ownMM:number;neighborMM:number;neighborSample?:SkinSample;neighborMIDI:number};
  let baseOwners:OwnerCollision[]=[];
  const relaxedFlexions=new Map(handFingers.map(finger=>[finger.number,fingerJointFlexions(finger,finger.rotations)]));
  type SupportCache={candidates:SkinSupport[];count:number;key:Key;piano:PianoCollision;depth:number;normalWeight:number;
    matrix:number[];support:SkinSupport|undefined;recovery:number[]};
  // ponytail: 只保留每个target的上一姿态；bind接触点和琴体拓扑在本problem生命周期内固定。
  const supportCache:(SupportCache|undefined)[]=[];
  let forearmParameters:number[]|undefined,forearmResult:ReturnType<ContactDomain['forearm']>|undefined;
  const forward=(parameters:number[],differential=false)=>{
    const wrist=new Vector3(parameters[0],parameters[1],parameters[2]);
    const rotation=rotationY(parameters[3]).multiply(rotationX(parameters[4])).multiply(rotationZ(parameters[5])).multiply(handRotation);
    if(search.domain&&(!forearmParameters||forearmParameters.some((value,index)=>value!==parameters[index]))) {
      forearmResult=search.domain.forearm(wrist,rotation,depth);forearmParameters=parameters.slice(0,6);
    }
    const wristMatrix=search.domain?forearmResult!.wristMatrix:new Matrix4().compose(wrist,rotation,SCALE);
    const skinMatrix=search.domain?forearmResult!.skinMatrix:new Matrix4();
    const actualPosition=search.domain?new Vector3():undefined,actualRotation=search.domain?new Quaternion():undefined;
    if(actualPosition&&actualRotation)wristMatrix.decompose(actualPosition,actualRotation,new Vector3());
    const residual:number[]=[],feasibilityResidual:number[]=[],frameMap=new Map<number,Matrix4[]>([[0,[wristMatrix]]]);
    const posed=new Map<number,{local:Quaternion[];matrix:Matrix4}>();
    const fingerFlexions:number[][]=[];let fingerPostureCost=0;
    const anglesFor=(finger:FingerKinematics)=>parameters.slice(6+(finger.number-1)*5,11+(finger.number-1)*5);
    for(const finger of handFingers) {
      const local=fingerLocalRotations(finger.number,left,finger.rotations,anglesFor(finger));
      const matrices=fingerFrames(finger,wristMatrix,local);
      frameMap.set(finger.number,matrices);posed.set(finger.number,{local,matrix:skinMatrix.clone().multiply(matrices[2])});
      const posture=fingerPosture(finger,local,relaxedFlexions.get(finger.number));
      fingerFlexions.push(posture.flexion);fingerPostureCost=Math.max(fingerPostureCost,posture.cost);
      residual.push(...posture.residual,anglesFor(finger)[1]*.001,anglesFor(finger)[2]*.001);
      feasibilityResidual.push(...posture.residual.map(()=>0),0,0);
    }
    const fingers=targets.map((targetDescriptor,targetIndex)=>{
      const {finger,key}=targetDescriptor,contactDepth=targetDepth(targetDescriptor);
      const {matrix,local}=posed.get(finger.number)!;
      let support={local:finger.pad,normal:finger.normal,index:undefined as number|undefined};
      const direction=new Vector3(0,Math.cos(key.maxAngle*contactDepth),Math.sin(key.maxAngle*contactDepth));
      let recovery:number[]|undefined;
      if(search.skinSupport&&finger.surface?.contact.length) {
        const candidates=finger.surface.contact,piano=search.domain!.piano,normalWeight=search.padNormalWeight??.012;
        let cached=supportCache[targetIndex];
        if(!cached||cached.candidates!==candidates||cached.count!==candidates.length||cached.key!==key||cached.piano!==piano
          ||!Object.is(cached.depth,contactDepth)||!Object.is(cached.normalWeight,normalWeight)
          ||matrix.elements.some((value,index)=>!Object.is(value,cached!.matrix[index]))) {
          cached={candidates,count:candidates.length,key,piano,depth:contactDepth,normalWeight,matrix:[...matrix.elements],
            support:finiteKeySupport(candidates,matrix,key,contactDepth,piano),
            recovery:finiteKeyApproach(candidates,matrix,key,contactDepth,piano,normalWeight)};
          supportCache[targetIndex]=cached;
        }
        support=cached.support??support;recovery=cached.recovery;
      }
      const point=support.local.clone().applyMatrix4(matrix),target=new Vector3(),contactRest=new Vector3();
      const normal=support.normal.clone().applyNormalMatrix(new Matrix3().getNormalMatrix(matrix)),worldNormal=normal.y;
      let capContactValid=true;
      if(search.domain) {
        const hit=search.domain.piano.keySurfaceContact(key.midi,point,contactDepth,target,contactRest);
        capContactValid=hit&&(!search.skinSupport||worldNormal<=normalLimit);
        if(!hit)search.domain.piano.closestKeyTop(key.midi,point,contactDepth,target,contactRest);
      } else {
        const angle=key.maxAngle*contactDepth,localZ=-(point.y-key.pivot[1])*Math.sin(angle)+(point.z-key.pivot[2])*Math.cos(angle)+key.pivot[2];
        const x=clamp(point.x,key.x-(key.black?.001:.004),key.x+(key.black?.001:.004));
        const z=clamp(localZ,key.black?.035:.095,key.black?.077:.143),dy=key.top-key.pivot[1],dz=z-key.pivot[2];
        contactRest.set(x,key.top,z);
        target.set(x,key.pivot[1]+dy*Math.cos(angle)-dz*Math.sin(angle),key.pivot[2]+dy*Math.sin(angle)+dz*Math.cos(angle));
      }
      const difference=target.clone().sub(point),distance=difference.length();
      residual.push(...difference.toArray());
      const normalDot=normal.dot(direction),restoringNormal=search.skinSupport?Math.max(normalDot,worldNormal):normalDot;
      const contactValid=capContactValid&&normalDot<=normalLimit+normalTolerance&&distance*1000<contactLimitMM;
      // Rejected contacts aim inside a real triangle, avoiding ray/triangle roundoff at its boundary.
      // The shrunken triangles are only restoration targets: even shared-edge contacts passing the original ray stay zero.
      if(recovery!==undefined)feasibilityResidual.push(...(contactValid?[0,0,0]:recovery.slice(0,3)));
      else feasibilityResidual.push(...difference.multiplyScalar(distance?(capContactValid?strictRestoration(distance*1000,contactLimitMM)/1000:distance)/distance:0).toArray());
      const normalWeight=search.padNormalWeight??.012,normalResidual=-Math.max(0,restoringNormal+(search.skinSupport?.2:.85))*normalWeight;
      const normalViolation=-normalRestoration(normalDot,search.skinSupport?worldNormal:undefined)*normalWeight;
      residual.push(normalResidual,0,0);
      feasibilityResidual.push(recovery===undefined?normalViolation:contactValid?0:recovery[3],
        recovery!==undefined&&!contactValid?recovery[4]:0,recovery!==undefined&&!contactValid?recovery[5]:0);
      return {number:finger.number,rotations:local,contactRest,residualMM:point.distanceTo(target)*1000,
        surfaceIndex:support.index,normalDot,capContactValid,collision:{ownMM:0,neighborMM:0,vertex:-1,midi:-1}};
    });
    let idleCollisionMM=0,wholeCollisionMM=0,caseCollisionMM=0,armReachMM=0,selfConstraintMM=0,pianoDepthAccepted=true,forearmAngle:number|undefined;
    if(search.skinSupport) {
      if(!search.domain)throw new Error('Actual whole-hand and piano collision domain is required.');
      const forearm=forearmResult!;
      frameMap.set(-1,[forearm.matrix]);
      armReachMM=forearm.actualWrist.distanceTo(wrist)*1000;residual.push(armReachMM/1000);
      feasibilityResidual.push(strictRestoration(armReachMM,armReachLimitMM)/1000);
      const elbow=new Vector3().setFromMatrixPosition(forearm.matrix),axis=forearm.actualWrist.clone().sub(elbow);
      if(axis.lengthSq()<1e-12||!axis.toArray().every(Number.isFinite))throw new Error('Invalid actual forearm axis.');
      forearmAngle=axis.angleTo(Y.clone().applyQuaternion(actualRotation!));
      residual.push(Math.max(0,forearmAngle-preferredForearmPalmAngle)*.01);feasibilityResidual.push(0);
      if(search.collisionWeight!==0) {
        const skin=search.domain.skin,point=new Vector3();
        for(;indexedSkin<skin.length;indexedSkin++) {
          const sample=skin[indexedSkin];ownerSamples[sample.owner].push(indexedSkin);
          const influences:number[]=[];
          for(const influence of sample.influences)if(!influences.includes(influence.finger))influences.push(influence.finger);
          for(const finger of influences)influencedSamples[finger+1].push(indexedSkin);
        }
        // 差分仅复用同一基点中坐标未变的顶点；混权点与新激活的碰撞仍逐点求值。
        // 实际候选逐点核对全部依赖；腕部扰动和新增面内见证重查完整皮肤。
        const sameWrist=baseParameters!==undefined&&baseSkinCount===skin.length
          &&parameters.slice(0,6).every((value,index)=>value===baseParameters![index]);
        const changedFingers=Array(6).fill(false) as boolean[];
        for(const finger of handFingers)changedFingers[finger.number]=!sameWrist||parameters.slice(6+(finger.number-1)*5,11+(finger.number-1)*5)
          .some((value,index)=>value!==baseParameters![6+(finger.number-1)*5+index]);
        const sparse=differential&&sameWrist;
        const generation=++probeGeneration,changedOwners=Array(6).fill(!sparse) as boolean[];
        const measure=(index:number)=>{
          skinPoint(skin[index],frameMap,point,skinMatrix);
          return search.domain!.piano.penetration(point,pressedDepths,true);
        };
        if(sparse) {
          for(const finger of handFingers) {
            if(!changedFingers[finger.number])continue;
            for(const index of influencedSamples[finger.number+1]) {
              if(probeMarks[index]===generation)continue;
              probeHits[index]=measure(index);probeMarks[index]=generation;changedOwners[skin[index].owner]=true;
            }
          }
        } else for(let index=0;index<skin.length;index++) {
          const unchanged=!differential&&sameWrist&&!skin[index].influences.some(influence=>influence.finger>0&&changedFingers[influence.finger]);
          probeHits[index]=unchanged?baseHits[index]:measure(index);probeMarks[index]=generation;
        }
        const owners=ownerSamples.map((indices,owner)=>{
          if(!changedOwners[owner])return baseOwners[owner];
          const summary:OwnerCollision={depthAccepted:true,maximumMM:0,caseMM:0,ownMM:0,neighborMM:0,neighborMIDI:-1};
          for(const index of indices) {
            const hit=probeMarks[index]===generation?probeHits[index]:baseHits[index],sample=skin[index],millimetres=hit.depth*1000;
            summary.depthAccepted&&=hit.depthAccepted;
            summary.maximumMM=Math.max(summary.maximumMM,millimetres);
            if(hit.midi<0)summary.caseMM=Math.max(summary.caseMM,millimetres);
            if(targetMIDIs[owner]===hit.midi)summary.ownMM=Math.max(summary.ownMM,millimetres);
            else if(millimetres>summary.neighborMM){summary.neighborMM=millimetres;summary.neighborSample=sample;summary.neighborMIDI=hit.midi;}
          }
          return summary;
        });
        if(!differential) {
          for(let index=0;index<skin.length;index++)baseHits[index]=probeHits[index];
          baseOwners=owners;baseParameters=[...parameters];baseSkinCount=skin.length;
        }
        for(const [owner,summary]of owners.entries()) {
          pianoDepthAccepted&&=summary.depthAccepted;
          wholeCollisionMM=Math.max(wholeCollisionMM,summary.maximumMM);caseCollisionMM=Math.max(caseCollisionMM,summary.caseMM);
          const finger=fingers.find(entry=>entry.number===owner);
          if(!finger){idleCollisionMM=Math.max(idleCollisionMM,summary.maximumMM);continue;}
          finger.collision.ownMM=summary.ownMM;
          if(summary.neighborSample)Object.assign(finger.collision,{neighborMM:summary.neighborMM,
            vertex:summary.neighborSample.surfaceWitness?-1:summary.neighborSample.index,midi:summary.neighborMIDI,surfaceWitness:summary.neighborSample.surfaceWitness});
        }
        for(let index=0;index<skin.length;index++) {
          const hit=probeMarks[index]===generation?probeHits[index]:baseHits[index],weight=search.collisionWeight??6;
          residual.push(hit.surfacePenalty*weight);
          // The unchanged upward-depth gate owns feasibility; nearest-exit distance retains its escape direction.
          const excess=hit.depthAccepted?0:Math.max(restorationInsetMM,hit.depth*1000-(penetrationLimitMM-restorationInsetMM))/1000;
          feasibilityResidual.push(excess*(hit.depth>0?(hit.interiorPenalty||hit.depth)/hit.depth:1)*weight);
        }
      }
      // A patch's triangle membership and row count are fixed between inspect() calls, including every finite difference.
      // Its original six vertices use the same unnormalised four-weight FK as the piano skin domain.
      const selfPoints=new Map<number,Vector3>();
      const selfPoint=(sample:SkinSample)=>{let point=selfPoints.get(sample.index);if(!point){point=skinPoint(sample,frameMap,new Vector3(),skinMatrix);selfPoints.set(sample.index,point);}return point;};
      for(const patch of search.domain.selfPatches??[]) {
        const values=patch.pairs.map(pair=>selfSeparationResidual(pair.a.map(selfPoint),pair.b.map(selfPoint)));
        selfConstraintMM=Math.max(selfConstraintMM,...values.map(value=>value*1000));
        // RMS keeps a tessellated patch from acquiring extra objective weight solely through triangle count.
        const value=Math.sqrt(values.reduce((sum,value)=>sum+value*value,0)/values.length)*6;
        residual.push(value);feasibilityResidual.push(value);
      }
    }
    return {position:wrist,rotation,actualPosition,actualRotation,yaw:parameters[3],parameters:[...parameters],fingers,residual,feasibilityResidual,selfConstraintMM,
      allRotations:handFingers.map(finger=>posed.get(finger.number)!.local),fingerFlexions,fingerPostureCost,idleCollisionMM,wholeCollisionMM,pianoDepthAccepted,caseCollisionMM,forearmAngle,armReachMM,
      maxResidualMM:Math.max(0,...fingers.map(finger=>finger.residualMM))};
  };
  return {center,bounds,units,forward};
}

const squaredError = (values: number[]) => values.reduce((sum,value)=>sum+value*value,0);
const witnessesChanged=(check:ContactSurfaceCheck)=>check.addedWitnesses>0||check.selfIntersections?.constraintsChanged===true;
const feasible=(pose:ContactSolution)=>(pose.selfConstraintMM??0)===0&&pose.maxResidualMM<contactLimitMM&&(pose.pianoDepthAccepted??((pose.wholeCollisionMM??0)<penetrationLimitMM))&&(pose.armReachMM??0)<armReachLimitMM
  &&pose.fingers.every(finger=>finger.capContactValid!==false&&(finger.normalDot??-1)<=normalLimit+normalTolerance)&&(pose.jointAngularSpeed??0)<=fingerAngularSpeed+motionTolerance&&pose.motionValid!==false&&pose.surfaceCheck?.passed!==false;
function postureCost(pose: Pick<ContactSolution,'position'|'rotation'|'forearmAngle'|'fingerPostureCost'>, arm?: { origin: Vector3; lengths: [number,number] }) {
  const forwardAxis=Y.clone().applyQuaternion(pose.rotation);
  const elbow=arm?solveTwoLink(arm.origin,pose.position,
    pose.position.clone().addScaledVector(forwardAxis,-arm.lengths[1]),...arm.lengths):undefined;
  const bend=pose.forearmAngle??(elbow?elbow.end.clone().sub(elbow.joint).angleTo(forwardAxis):Math.asin(clamp(forwardAxis.y,-1,1)));
  return (bend/preferredForearmPalmAngle)**2+.15*((pose.position.y-.775)/.035)**2+(pose.fingerPostureCost??0);
}

/** Final engineering posture gate; optimisation restoration retains geometric feasibility. */
export function contactPoseAccepted(pose:ContactSolution) {return feasible(pose)&&postureCost(pose)<2;}

/** Bounded multistart DLS is shared by endpoint and complete-strike preparation. */
export function minimise<T extends { parameters: number[]; residual: number[]; feasibilityResidual?:number[] }>(
  forward: (parameters:number[],differential?:boolean)=>T, bounds:number[][], units:number[], seeds:number[][],
  comfort: (pose:T)=>number|undefined,continuation=false) {
  const initialSeedCount=seeds.length;
  let best=forward(seeds[0]), bestCost=Infinity, comfortable:T|undefined, bestComfort=Infinity,bestComfortError=Infinity;
  for(let seedIndex=0;seedIndex<seeds.length;seedIndex++) {
    let parameters=seeds[seedIndex].map((value,i)=>clamp(value,bounds[i][0],bounds[i][1]));
    for(let iteration=0;iteration<(continuation?60:100);iteration++) {
      const current=forward(parameters),merit=comfort(current);
      const violation=squaredError(current.feasibilityResidual??current.residual);
      if(violation<bestCost){best=current;bestCost=violation;}
      const restoring=merit===undefined&&current.feasibilityResidual!==undefined;
      const values=(pose:T)=>restoring?(pose.feasibilityResidual??pose.residual):pose.residual;
      const residual=values(current),error=squaredError(residual);
      const isComfortable=merit!==undefined&&merit<2,wasComfortable=comfortable!==undefined&&bestComfort<2;
      // Within the same comfort tier, retain descent in the complete contact objective.
      if(merit!==undefined && (!comfortable||isComfortable&&!wasComfortable
        ||isComfortable===wasComfortable&&(error<bestComfortError||error===bestComfortError&&merit<bestComfort))) {
        comfortable=current;bestComfort=merit;bestComfortError=error;
      }
      if(!restoring&&error<1e-11)break;
      const jacobian=parameters.map((_,column)=>{
        if(bounds[column][0]===bounds[column][1])return residual.map(()=>0);
        const candidate=[...parameters],epsilon=units[column]*.000001;
        candidate[column]+=epsilon;
        return values(forward(candidate,true)).map((value,row)=>(residual[row]-value)/epsilon*units[column]);
      });
      // ponytail: 仅跳过残差和所有差分列均严格为零的行，保持其余数值乘积的累加顺序。
      const nonzeroRows=jacobian.every(column=>column.length===residual.length)
        ?Array.from({length:residual.length},(_,row)=>row).filter(row=>residual[row]!==0||jacobian.some(column=>column[row]!==0)):undefined;
      const dot=(a:number[],b:number[])=>nonzeroRows&&nonzeroRows.length<a.length
        ?nonzeroRows.reduce((sum,row)=>row in a?sum+a[row]*b[row]:sum,0):a.reduce((sum,value,row)=>sum+value*b[row],0);
      const disabled=new Set<number>();
      let delta:number[]=[];
      for(let activeSet=0;activeSet<6;activeSet++) {
        const active=parameters.map((_,index)=>index).filter(index=>!disabled.has(index));
        if(active.length<residual.length) {
          const gram=active.map((a,row)=>active.map((b,column)=>dot(jacobian[a],jacobian[b])+(row===column?1e-7:0)));
          const rhs=active.map(index=>dot(jacobian[index],residual));
          const solution=linearSolve(gram,rhs);delta=parameters.map(()=>0);
          active.forEach((index,column)=>delta[index]=solution[column]*units[index]);
        } else {
          const size=residual.length;
          const gram=Array.from({length:size},(_,row)=>Array.from({length:size},(_,column)=>
            active.reduce((sum,index)=>sum+jacobian[index][row]*jacobian[index][column],0)+(row===column?1e-7:0)));
          const solution=linearSolve(gram,residual);
          delta=jacobian.map((column,i)=>disabled.has(i)?0:column.reduce((sum,value,row)=>sum+value*solution[row],0)*units[i]);
        }
        const stuck=delta.map((value,i)=>(parameters[i]<=bounds[i][0]+1e-8&&value<0)
          ||(parameters[i]>=bounds[i][1]-1e-8&&value>0)?i:-1).filter((i)=>i>=0&&!disabled.has(i));
        if(!stuck.length)break;stuck.forEach((i)=>disabled.add(i));
      }
      let scale=Math.min(1,...delta.map((value,i)=>units[i]*.3/Math.max(1e-12,Math.abs(value))));
      let accepted=false,lastError=Infinity;
      for(let trial=0;trial<24;trial++) {
        const next=parameters.map((value,i)=>clamp(value+delta[i]*scale,bounds[i][0],bounds[i][1]));
        const trialPose=forward(next),trialMerit=comfort(trialPose);
        lastError=squaredError(values(trialPose));
        const preservesFeasibility=merit===undefined||current.feasibilityResidual===undefined||trialMerit!==undefined;
        if(preservesFeasibility&&((restoring&&trialMerit!==undefined)||lastError<error)) {
          parameters=next;accepted=true;break;
        }
        scale*=.5;
      }
      if(!accepted)break;
    }
    // Finish this feasible descent before accepting a comfortable hand; a wrist-only first hit can be a hooked finger pose.
    if(comfortable&&bestComfort<2)return comfortable;
    if(!continuation&&seedIndex===initialSeedCount-1
      &&(comfortable===undefined||squaredError(comfortable.residual)>1e-6)) {
      const primes=[2,3,5,7,11,13,17,19,23,29,31,37,41,43,47,53,59,61,67,71,73,79,83,89,97,101,103,107,109,113,127];
      const halton=(index:number,base:number)=>{let scale=1,value=0;while(index){scale/=base;value+=scale*(index%base);index=Math.floor(index/base);}return value;};
      for(let start=1;start<=40;start++)seeds.push(best.parameters.map((value,column)=>{
        const h=halton(start,primes[column%primes.length]),[low,high]=bounds[column];
        return column<6?clamp(value+(h-.5)*[.05,.06,.07,.65,.65,.45][column],low,high):low+(high-low)*h;
      }));
    }
  }
  return comfortable??best;
}

function contactSeeds(center:number,bounds:number[][],count:number,initial?:ContactSolution) {
  return [...(initial?[initial.parameters]:[]),
    ...[-.28,0,.2].flatMap((pitch)=>[.23,.28,.33].flatMap((z)=>[-.4,0,.4].map((yaw)=>
      [center,clamp(.795-pitch*.07,bounds[1][0],bounds[1][1]),z,yaw,pitch,0,
        ...Array.from({length:count},()=>[0,0,0,0,0]).flat()])))];
}

/** Keep the actual single-hinge interpolation budget; the full quaternion gate remains authoritative. */
function hingeBudgetInterval(bind:Quaternion,target:Quaternion,reference:number,low:number,high:number,travel:number,referenceFirst:boolean):[number,number]|undefined {
  const rotation=(angle:number)=>bind.clone().multiply(rotationX(angle));
  const allowed=(angle:number)=>{
    const q=rotation(angle);
    return interpolatedAngularTravel(referenceFirst?target:q,referenceFirst?q:target)<=travel;
  };
  const anchor=clamp(reference,low,high),branch=(angle:number)=>Math.abs(rotation(angle).dot(target))>=.9995;
  // A nlerp/SLERP switch can split the feasible angles. Do not discard a valid component across that switch.
  if(branch(low)!==branch(anchor)||branch(high)!==branch(anchor))return [low,high];
  if(!allowed(anchor))return undefined;
  const boundary=(outside:number)=>{
    if(allowed(outside))return outside;
    let inside=anchor;
    for(let iteration=0;iteration<48;iteration++) {
      const middle=(inside+outside)/2;
      if(allowed(middle))inside=middle;else outside=middle;
    }
    return inside;
  };
  return [boundary(low),boundary(high)];
}

export function solveContactPose(targets: FingerTarget[], handRotation: Quaternion, left: boolean,
  depth: 0 | 1, pressed?: ContactSolution, search: ContactSearch = {}, initial?: ContactSolution,
  handFingers: FingerKinematics[] = targets.map((target)=>target.finger),
  arm?: { origin: Vector3; lengths: [number,number] }): ContactSolution {
  const problem=contactProblem(targets,handRotation,left,depth,search,handFingers);
  if(pressed)for(let i=0;i<6;i++)problem.bounds[i]=[pressed.parameters[i],pressed.parameters[i]];
  const previous=search.continuation?search.previous:undefined,next=search.continuation?search.next:undefined;
  if(search.domain)for(const neighbour of [previous,next])if(neighbour&&(!neighbour.actualPosition||!neighbour.actualRotation))
    throw new Error('Actual contact continuation requires measured world wrist endpoints.');
  const intersection=(low:number,high:number):[number,number]|undefined=>low<=high+1e-9?[low,Math.max(low,high)]:undefined;
  if(next&&(!Number.isFinite(next.seconds)||next.seconds<=0))throw new Error('Fixed-event continuation requires positive remaining music time.');
  const reference=previous?{parameters:previous.parameters,position:new Vector3().fromArray(previous.parameters),
    rotation:rotationY(previous.parameters[3]).multiply(rotationX(previous.parameters[4])).multiply(rotationZ(previous.parameters[5])).multiply(handRotation),
    actualPosition:previous.actualPosition,actualRotation:previous.actualRotation}:undefined;
  if(previous) {
    if(!Number.isFinite(previous.seconds)||previous.seconds<=0)throw new Error('Contact continuation requires increasing finite music time.');
    if(pressed&&!previous.quintic) {
      const violation=wristContinuityViolation(reference!,pressed,previous.seconds);if(violation)throw new ContactContinuityError(violation);
    }
    for(let i=0;i<problem.bounds.length;i++) {
      if(i>=3&&i<6||i<6&&pressed)continue;
      const speed=i<3?wristMotionContract.maximumLinearMetersPerSecond:fingerAngularSpeed;
      const step=speed*previous.seconds/wristMotionContract.maximumPlaybackRate/(previous.quintic?wristMotionContract.quinticPeakFactor:1);
      const value=previous.parameters[i],low=Math.max(problem.bounds[i][0],value-step),high=Math.min(problem.bounds[i][1],value+step);
      let interval=intersection(low,high);
      if(!interval)throw new ContactContinuityError({kind:'parameter',dimension:i,seconds:previous.seconds,speed,previous:value,
        requested:previous.planned[i],requestedBounds:[...problem.bounds[i]],permittedBounds:[value-step,value+step],intersection:[low,high]});
      const component=(i-6)%5;
      if(!previous.quintic&&previous.fingers&&i>=6&&component>=3) {
        const finger=handFingers.find(finger=>finger.number===Math.floor((i-6)/5)+1)!,joint=component-2;
        const actual=hingeBudgetInterval(finger.rotations[joint],previous.fingers[finger.number-1][joint],
          value,interval[0],interval[1],step,true);
        if(!actual)throw new ContactContinuityError({kind:'parameter',dimension:i,seconds:previous.seconds,speed,previous:value,
          requested:previous.planned[i],requestedBounds:interval,permittedBounds:[value-step,value+step],intersection:[]});
        interval=actual;
      }
      problem.bounds[i]=interval;
    }
  }
  if(next) {
    if(next.parameters.length!==problem.bounds.length||!next.parameters.every(Number.isFinite))
      throw new Error('Fixed-event continuation requires matching finite parameters.');
    const factor=wristMotionContract.maximumPlaybackRate/next.seconds;
    for(let i=0;i<problem.bounds.length;i++) {
      if(i>=3&&i<6||i<6&&pressed)continue;
      const speed=i<3?wristMotionContract.maximumLinearMetersPerSecond:fingerAngularSpeed,step=speed/factor;
      const value=next.parameters[i];
      let low=Math.max(problem.bounds[i][0],value-step),high=Math.min(problem.bounds[i][1],value+step);
      const interval=intersection(low,high);
      if(!interval)throw new ContactContinuityError({kind:'next-parameter',nextParameter:value,dimension:i,seconds:next.seconds,
        speed,requestedBounds:[...problem.bounds[i]],permittedBounds:[value-step,value+step],intersection:[low,high]});
      [low,high]=interval;
      const component=(i-6)%5;
      if(i>=6&&component>=3) {
        const finger=handFingers.find(finger=>finger.number===Math.floor((i-6)/5)+1)!,joint=component-2;
        const actual=hingeBudgetInterval(finger.rotations[joint],next.fingers[finger.number-1][joint],value,low,high,step,false);
        if(!actual)throw new ContactContinuityError({kind:'next-hinge',dimension:i,seconds:next.seconds,
          speed,requestedBounds:[low,high],nextParameter:value});
        [low,high]=actual;
      }
      problem.bounds[i]=[low,high];
    }
  }
  const seeds=search.continuation&&initial?[initial.parameters]:pressed?[...(initial?[initial.parameters]:[]),pressed.parameters]
    :contactSeeds(problem.center,problem.bounds,handFingers.length,initial);
  if(search.continuation)seeds.splice(1);
  const activeMotionConstraints=[new Set<number>(),new Set<number>()];
  const motionViolations=(linearTravel:number,angularTravel:number,jointTravel:number[],factor:number,side:number,differential:boolean)=>{
    const travels=[linearTravel,angularTravel,...jointTravel],limits=[wristMotionContract.maximumLinearMetersPerSecond,
      wristMotionContract.maximumAngularRadiansPerSecond,...jointTravel.map(()=>fingerAngularSpeed)];
    return travels.map((travel,index)=>{
      const speed=travel*factor,violated=speed>limits[index]+motionTolerance,signed=differential&&activeMotionConstraints[side].has(index);
      if(!differential){if(violated)activeMotionConstraints[side].add(index);else activeMotionConstraints[side].delete(index);}
      // A passing actual candidate has zero hard cost. Restore a violated constraint toward the nominal bound,
      // not the outer rounding-tolerance edge; signed probes keep the active derivative across that edge.
      return (signed||violated?(speed-limits[index])/factor:0)*(index===0?1:.01);
    });
  };
  const forward=(parameters:number[],differential=false)=>{
    const pose=problem.forward(parameters,differential);let jointAngularSpeed=0,wristLinearSpeed=0,wristAngularSpeed=0,motionValid=true;
    if(previous&&reference) {
      const factor=wristMotionContract.maximumPlaybackRate*(previous.quintic?wristMotionContract.quinticPeakFactor:1)/previous.seconds;
      let {linearTravel,angularTravel}=wristMotionExtents(reference,pose);
      let jointTravel:number[]=[];
      if(previous.quintic) {
        const motion=measureEventMotion(reference,pose,left,previous.seconds,previous.lift);
        linearTravel=motion.linearTravel;angularTravel=motion.angularTravel;jointTravel=motion.fingerBounds.flat();
      } else if(previous.fingers)jointTravel=pose.allRotations.flatMap((digit,index)=>digit.map((rotation,joint)=>
        interpolatedAngularTravel(previous.fingers![index][joint],rotation)));
      wristLinearSpeed=linearTravel*factor;wristAngularSpeed=angularTravel*factor;jointAngularSpeed=Math.max(0,...jointTravel)*factor;
      motionValid=wristLinearSpeed<=wristMotionContract.maximumLinearMetersPerSecond+1e-8
        &&wristAngularSpeed<=wristMotionContract.maximumAngularRadiansPerSecond+1e-8&&jointAngularSpeed<=fingerAngularSpeed+1e-8;
      const violations=motionViolations(linearTravel,angularTravel,jointTravel,factor,0,differential);
      pose.residual.push(...violations);pose.feasibilityResidual.push(...violations);
    }
    if(next) {
      const factor=wristMotionContract.maximumPlaybackRate/next.seconds;
      const {linearTravel,angularTravel}=wristMotionExtents(pose,next);
      const jointTravel=pose.allRotations.flatMap((digit,index)=>digit.map((rotation,joint)=>
        interpolatedAngularTravel(rotation,next.fingers[index][joint])));
      wristLinearSpeed=Math.max(wristLinearSpeed,linearTravel*factor);
      wristAngularSpeed=Math.max(wristAngularSpeed,angularTravel*factor);
      jointAngularSpeed=Math.max(jointAngularSpeed,...jointTravel.map(angle=>angle*factor));
      motionValid&&=wristLinearSpeed<=wristMotionContract.maximumLinearMetersPerSecond+1e-8
        &&wristAngularSpeed<=wristMotionContract.maximumAngularRadiansPerSecond+1e-8&&jointAngularSpeed<=fingerAngularSpeed+1e-8;
      const violations=motionViolations(linearTravel,angularTravel,jointTravel,factor,1,differential);
      pose.residual.push(...violations);pose.feasibilityResidual.push(...violations);
    }
    return {...pose,jointAngularSpeed,wristLinearSpeed,wristAngularSpeed,motionValid};
  };
  const preferred=search.continuation?search.preferredParameters:undefined;
  if(preferred?.length===problem.bounds.length&&preferred.every((value,index)=>Number.isFinite(value)
    &&value>=problem.bounds[index][0]&&value<=problem.bounds[index][1])) {
    let candidate:ContactSolution=forward(preferred);
    if(contactPoseAccepted(candidate)) {
      const inspection=search.skinSupport?search.domain?.inspect?.(candidate,depth):undefined;
      if(inspection&&witnessesChanged(inspection))candidate=forward(preferred);
      candidate.surfaceCheck=inspection;
      if(contactPoseAccepted(candidate))return candidate;
    }
  }
  const comfort=(pose:ContactSolution)=>feasible(pose)?(pressed?pose.fingerPostureCost??0:postureCost(pose,arm)):undefined;
  let result:ContactSolution=minimise(forward,problem.bounds,problem.units,seeds,comfort,search.continuation);
  if(search.skinSupport&&search.domain?.inspect)for(let round=0;;round++) {
    const inspection=search.domain.inspect(result,depth);
    if(witnessesChanged(inspection))result=forward(result.parameters);
    result.surfaceCheck=inspection;
    if(feasible(result)||!witnessesChanged(inspection)||round>=3&&(inspection.selfIntersections?.addedPairs??0)===0)break;
    result=minimise(forward,problem.bounds,problem.units,[result.parameters],comfort,true);
  }
  return result;
}

function findSurfaceVertex(root: Object3D, pad: Object3D) {
  const point = pad.getWorldPosition(new Vector3());
  let best: { mesh: SkinnedMesh; index: number } | undefined;
  let distance = 0.015;
  root.traverse((node) => {
    const mesh = node as SkinnedMesh;
    if (!mesh.isSkinnedMesh || !mesh.geometry.attributes.position) return;
    const bounds = mesh.geometry.boundingBox;
    if (bounds && bounds.isEmpty()) return;
    // Only inspected once, against the visible rest mesh; no invisible helper counts as surface evidence.
    mesh.skeleton.update();
    const vertex = new Vector3();
    for (let i = 0; i < mesh.geometry.attributes.position.count; i++) {
      mesh.getVertexPosition(i, vertex).applyMatrix4(mesh.matrixWorld);
      const d = vertex.distanceTo(point);
      if (d < distance) { best = { mesh, index: i }; distance = d; }
    }
  });
  return best;
}

function calibratePad(digit: Digit) {
  const surface = digit.surface;
  if (surface) {
    const { mesh, index } = surface, triangles = mesh.geometry.index;
    const normal = new Vector3(), a = new Vector3(), b = new Vector3(), c = new Vector3();
    if (triangles) for (let i = 0; i < triangles.count; i += 3) {
      const ia = triangles.getX(i), ib = triangles.getX(i + 1), ic = triangles.getX(i + 2);
      if (ia !== index && ib !== index && ic !== index) continue;
      mesh.getVertexPosition(ia, a).applyMatrix4(mesh.matrixWorld);
      mesh.getVertexPosition(ib, b).applyMatrix4(mesh.matrixWorld);
      mesh.getVertexPosition(ic, c).applyMatrix4(mesh.matrixWorld);
      normal.add(b.sub(a).cross(c.sub(a)));
    }
    if (normal.lengthSq() > 1e-15) {
      const frame=mesh.matrixWorld.clone().multiply(mesh.bindMatrixInverse).multiply(digit.bones[2].matrixWorld);
      digit.normalLocal.copy(normal).applyMatrix3(new Matrix3().setFromMatrix4(frame).transpose()).normalize();
    }
  }
  digit.padNormalDistance = digit.padLocal.dot(digit.normalLocal);
  digit.tangentLocal.copy(digit.padLocal).addScaledVector(digit.normalLocal, -digit.padNormalDistance);
  digit.padTangentLength = digit.tangentLocal.length();
  digit.tangentLocal.normalize();
}


/** Bind-state calibration shared by offline preparation and observed-browser skin review. */
export function calibrateHandSurfaces(root:Object3D,hands:ReturnType<typeof readHandBindings>['hands']) {
  root.updateMatrixWorld(true);
  for(const hand of hands)for(const digit of hand.digits) {
    digit.surface=findSurfaceVertex(root,digit.pad);
    if(!digit.surface)throw new Error('Missing actual exported skin at '+digit.pad.name);
    calibratePad(digit);
  }
}

function readDistalSurface(digit: Digit, handDigits: Digit[]): FingerKinematics['surface'] {
  if (!digit.surface) return;
  const mesh=digit.surface.mesh, attrs=mesh.geometry.attributes;
  const distal=mesh.skeleton.bones.findIndex((bone)=>bone===digit.bones[2]);
  const points:{local:Vector3;normal:Vector3;index:number}[]=[], unique=new Set<string>();
  const normalMatrix=new Matrix3().getNormalMatrix(mesh.skeleton.boneInverses[distal].clone().multiply(mesh.bindMatrix));
  const skin:NonNullable<FingerKinematics['surface']>['skin']=[], skinUnique=new Set<string>();
  const wrist=digit.bones[0].parent!, boneIndices=digit.bones.map((bone)=>mesh.skeleton.bones.findIndex((entry)=>entry===bone));
  const wristIndex=mesh.skeleton.bones.findIndex((entry)=>entry===wrist), padWorld=digit.pad.getWorldPosition(new Vector3());
  const knownBones=new Map<number,{finger:number;joint:number;node:Object3D}>([[wristIndex,{finger:0,joint:0,node:wrist}]]);
  for(const owner of handDigits)owner.bones.forEach((node,joint)=>knownBones.set(mesh.skeleton.bones.findIndex((entry)=>entry===node),{finger:owner.number,joint,node}));
  mesh.skeleton.update();
  for(let index=0;index<attrs.position.count;index++) {
    let weight=0,influence=0;
    const world=mesh.getVertexPosition(index,new Vector3()).applyMatrix4(mesh.matrixWorld);
    const bind=Mesh.prototype.getVertexPosition.call(mesh,index,new Vector3()).applyMatrix4(mesh.bindMatrix);
    const influences:NonNullable<FingerKinematics['surface']>['skin'][number]['influences']=[];
    let supported=0;
    for(let i=0;i<4;i++) {
      const bone=attrs.skinIndex.getComponent(index,i), w=attrs.skinWeight.getComponent(index,i);
      if(w<=0)continue;
      if(bone===distal)weight+=w;
      const joint=boneIndices.indexOf(bone);
      if(joint>=1)influence+=w;
      const known=knownBones.get(bone);
      if(known) {
        supported+=w;
        influences.push({finger:known.finger,joint:known.joint,local:bind.clone().applyMatrix4(mesh.skeleton.boneInverses[bone]),weight:w});
      }
    }
    if(influence>.2 && world.distanceTo(padWorld)<.065) {
      if(supported<.99999)throw new Error('Unknown bone weights in contact patch: '+mesh.name+' '+index+' '+[0,1,2,3].map((i)=>mesh.skeleton.bones[attrs.skinIndex.getComponent(index,i)]?.name+':'+attrs.skinWeight.getComponent(index,i)).join(','));
      const identity=world.toArray().map((value)=>Math.round(value*100000)).join(',')+influences.map((v)=>v.finger+':'+v.joint+':'+v.weight.toFixed(5)).join(',');
      if(!skinUnique.has(identity)){skinUnique.add(identity);skin.push({index,influences});}
    }
    if(weight<.99999) continue;
    if(weight!==1||[0,1,2,3].some(channel=>attrs.skinWeight.getComponent(index,channel)>0&&attrs.skinIndex.getComponent(index,channel)!==distal))
      throw new Error('A rigid contact witness contains blended bone weights: '+mesh.name+' '+index);
    const local=bind.clone().applyMatrix4(mesh.skeleton.boneInverses[distal]);
    const identity=local.toArray().map((value)=>Math.round(value*100000)).join(',');
    if(unique.has(identity))continue;unique.add(identity);
    const normal=new Vector3().fromBufferAttribute(attrs.normal,index).applyNormalMatrix(normalMatrix);
    points.push({local,normal,index});
  }
  // Volar pad or rounded fingertip only: exclude dorsal/nail and lateral wall supports.
  const contact=points.filter(({local,normal})=>local.y>digit.padLocal.y-.012 && local.z<.001
    && (normal.z<-.3 || normal.y>.55 && normal.z<.25));
  return {contact,hull:points.map((point)=>point.local),skin};
}

export interface WristTrajectoryEvent extends HandMechanicalEvent {
  pose:Pick<ContactSolution,'parameters'|'position'|'rotation'|'actualPosition'|'actualRotation'>;
  intervalMotion?:ReturnType<typeof measureEventMotion>;violations?:ContinuityDomain[];
}
interface EventPoseCandidate {source:string;parameters:number[]}
type ContactEvent = WristTrajectoryEvent & {pose:ContactSolution;candidates?:EventPoseCandidate[]};

export function tryEventCandidates(event:ContactEvent,replay:(candidate:EventPoseCandidate)=>ContactSolution|undefined,
  accept:()=>boolean):EventPoseCandidate|undefined {
  const original=event.pose;
  for(const candidate of event.candidates??[]) {
    if(candidate.parameters.length===original.parameters.length&&candidate.parameters.every((value,index)=>value===original.parameters[index]))continue;
    let accepted=false;
    try {
      const pose=replay(candidate);
      if(!pose||!contactPoseAccepted(pose))continue;
      event.pose=pose;accepted=accept();
      if(accepted)return candidate;
    } catch(error) {
      if(!(error instanceof ContactContinuityError))throw error;
    } finally {
      if(!accepted)event.pose=original;
    }
  }
}

/** One boundary may retain two note identities only when the same finger and key share depth zero. */
export function mechanicalContacts(notes:readonly ContactNote[],time:number,gates:KeyMotionPlan,contactIDs?:readonly string[]) {
  const wanted=contactIDs?new Set(contactIDs):undefined,selected=notes.filter(note=>{
    const id=noteIdentity(note),gate=gates.get(id);if(!gate)throw new Error('Missing mechanical gate: '+id);
    return wanted?wanted.has(id):gate.pressStart<=time&&time<=gate.releaseEnd;
  });
  if(wanted&&selected.length!==wanted.size)throw new Error('Unknown mechanical contact identity.');
  const contacts:{finger:number;midi:number;depth:number;ids:string[];notes:ContactNote[]}[]=[];
  for(const note of selected) {
    const id=noteIdentity(note),gate=gates.get(id)!;
    if(!note.finger||!keys.has(note.midi)||time<gate.pressStart||time>gate.releaseEnd)throw new Error('Invalid mechanical contact at '+time+': '+id);
    const depth=keyDepression(note,time,gate),existing=contacts.find(contact=>contact.finger===note.finger);
    if(existing) {
      if(existing.midi!==note.midi||existing.depth!==0||depth!==0)throw new ContactContinuityError({
        kind:'contact-boundary',hand:note.hand,time,ids:[...existing.ids,id],finger:note.finger,midis:[existing.midi,note.midi]});
      existing.ids.push(id);existing.notes.push(note);
    } else contacts.push({finger:note.finger,midi:note.midi,depth,ids:[id],notes:[note]});
  }
  contacts.forEach(contact=>contact.ids.sort());
  return contacts.sort((a,b)=>a.finger-b.finger);
}


/** Reuse continuing strokes' measured support as an initial guess, without constraining rolling contact. */
export function heldSupportSeedParameters(previous:Pick<ContactSolution,'parameters'|'fingers'>,
  seed:Pick<ContactSolution,'parameters'|'fingers'>,from:ReturnType<typeof mechanicalContacts>,
  to:ReturnType<typeof mechanicalContacts>,occupiedIDs:readonly string[]) {
  const occupied=new Set(occupiedIDs),shifts:Vector3[]=[];
  for(const current of to) {
    const ids=current.ids.filter(id=>occupied.has(id));if(!ids.length)continue;
    const before=from.find(contact=>contact.finger===current.finger&&contact.midi===current.midi&&ids.every(id=>contact.ids.includes(id)));
    const oldSupport=previous.fingers.find(finger=>finger.number===current.finger),newSupport=seed.fingers.find(finger=>finger.number===current.finger);
    const key=keys.get(current.midi);if(!before||!oldSupport||!newSupport||!key)return undefined;
    const oldRest=oldSupport.contactRest.toArray() as [number,number,number],newRest=newSupport.contactRest.toArray() as [number,number,number];
    shifts.push(keyContact({...key,x:oldRest[0],contactRest:oldRest},current.depth)
      .sub(keyContact({...key,x:newRest[0],contactRest:newRest},current.depth)));
  }
  if(!shifts.length)return undefined;
  const delta=shifts.reduce((sum,shift)=>sum.add(shift),new Vector3()).multiplyScalar(1/shifts.length),parameters=[...seed.parameters];
  for(let axis=0;axis<3;axis++)parameters[axis]+=delta.getComponent(axis);
  return parameters;
}

/** Preserve a measured hand shape only when every continuing contact has the same real key displacement. */
export function transportedContactParameters(previous:Pick<ContactSolution,'parameters'|'fingers'>,
  from:ReturnType<typeof mechanicalContacts>,to:ReturnType<typeof mechanicalContacts>) {
  if(!from.length||from.length!==to.length)return undefined;
  let displacement:Vector3|undefined;
  for(const before of from) {
    const after=to.find(contact=>contact.finger===before.finger&&contact.midi===before.midi
      &&JSON.stringify(contact.ids)===JSON.stringify(before.ids));
    const support=previous.fingers.find(finger=>finger.number===before.finger),key=keys.get(before.midi);
    if(!after||!support||!key)return undefined;
    const rest=support.contactRest.toArray() as [number,number,number],surface={...key,x:rest[0],contactRest:rest};
    const delta=keyContact(surface,after.depth).sub(keyContact(surface,before.depth));
    if(displacement&&delta.distanceTo(displacement)>1e-9)return undefined;
    displacement??=delta;
  }
  const parameters=[...previous.parameters];
  for(let axis=0;axis<3;axis++)parameters[axis]+=displacement!.getComponent(axis);
  return parameters;
}

export function frameTimes(notes:ContactNote[],events:WristTrajectoryEvent[],duration:number,gates:KeyMotionPlan,pairedTimes:readonly number[]=[]) {
  const times=new Set<number>([0,duration,...events.map(event=>event.time),...pairedTimes]);
  for(const note of notes) {
    const gate=gates.get(noteIdentity(note))!;
    for(const [start,end]of [[gate.pressStart,note.time],[gate.releaseStart,gate.releaseEnd]]) {
      times.add(start);times.add(end);
      for(let i=1;i<8;i++)times.add(start+(end-start)*i/8);
    }
  }
  for(let index=1;index<events.length;index++) {
    const from=events[index-1],to=events[index];
    if(from.pose.parameters.every((value,column)=>value===to.pose.parameters[column]))continue;
    const steps=Math.max(1,Math.ceil((to.time-from.time)*60));
    for(let i=1;i<steps;i++)times.add(from.time+(to.time-from.time)*i/steps);
  }
  return [...times].sort((a,b)=>a-b);
}

interface BakedFrameInspection {
  failures:string[];naturalCost:number;wristResidualMM:number;fingerFlexions:number[][];
  actualPosition:Vector3;actualRotation:Quaternion;
  assessment:ReturnType<HandFrameReviewer['evaluate']>;
}
interface BakedIntervalInspection {
  from:number;to:number;failures:string[];motionFailures:string[];time?:number;inspection?:BakedFrameInspection;
  linearSpeed:number;angularSpeed:number;fingerSpeeds:number[][];
  actualSamples:number;actualLinearSpeed?:number;actualAngularSpeed?:number;
}
interface BakedFrameDomain {
  kind:'baked-frame';hand:Hand;time:number;previousTime:number;ids:string[];
  stage:'projection'|'actual-node'|'interval'|'paired-runtime';pose?:DiagnosticPose;reason?:string;
  frame?:PreparedRecital['hands'][number]['frames'][number];inspection?:BakedFrameInspection;interval?:BakedIntervalInspection;
  motion?:{valid?:boolean;fingerSpeed?:number;linearSpeed?:number;angularSpeed?:number};
}
interface BakedNode {time:number;pose:ContactSolution;frame:HandFrame;}
type InspectBakedFrame=(frame:HandFrame,interval:HandFrameInterval)=>BakedFrameInspection;
const storedHandFrame=(frame:HandFrame):PreparedRecital['hands'][number]['frames'][number]=>({
  time:frame.time,position:frame.position.toArray(),rotation:frame.rotation.toArray(),
  fingers:frame.fingers.map(digit=>digit.map(rotation=>rotation.toArray())),contacts:frame.contacts});

/** Check the exact runtime interpolation, including every omitted preferred knot. */
function inspectBakedInterval(left:HandFrame,right:HandFrame,inspectFrame:InspectBakedFrame,preferredTimes:readonly number[]):BakedIntervalInspection {
  const span=right.time-left.time;if(!(span>0))throw new Error('A baked interval requires increasing time.');
  const factor=wristMotionContract.maximumPlaybackRate/span;
  const linearSpeed=left.position.distanceTo(right.position)*factor,angularSpeed=interpolatedAngularTravel(left.rotation,right.rotation)*factor;
  const fingerSpeeds=left.fingers.map((digit,finger)=>digit.map((rotation,joint)=>interpolatedAngularTravel(rotation,right.fingers[finger][joint])*factor));
  const motionFailures:string[]=[];
  if(!Number.isFinite(linearSpeed)||linearSpeed>wristMotionContract.maximumLinearMetersPerSecond+1e-8)motionFailures.push('baked wrist linear speed');
  if(!Number.isFinite(angularSpeed)||angularSpeed>wristMotionContract.maximumAngularRadiansPerSecond+1e-8)motionFailures.push('baked wrist angular speed');
  if(fingerSpeeds.some(digit=>digit.some(speed=>!Number.isFinite(speed)||speed>fingerAngularSpeed+1e-8)))motionFailures.push('baked finger angular speed');
  const result:BakedIntervalInspection={from:left.time,to:right.time,failures:[...motionFailures],motionFailures,linearSpeed,angularSpeed,fingerSpeeds,actualSamples:0};
  if(motionFailures.length)return result;
  const steps=Math.max(1,Math.ceil(span*120/wristMotionContract.maximumPlaybackRate));
  const times=new Set([left.time,right.time,...[.25,.5,.75].map(u=>left.time+span*u)]);
  for(let i=1;i<steps;i++)times.add(left.time+span*i/steps);
  for(const time of preferredTimes)if(time>left.time&&time<right.time)times.add(time);
  let previous:{time:number;position:Vector3;rotation:Quaternion}|undefined;
  for(const time of [...times].sort((a,b)=>a-b)) {
    const interval={left,right,u:(time-left.time)/span},inspection=inspectFrame(interpolateHandFrame(interval,time),interval);
    const position=inspection.actualPosition,rotation=inspection.actualRotation;
    const actualNorm=rotation?.lengthSq();
    if(!position?.toArray().every(Number.isFinite)||!rotation?.toArray().every(Number.isFinite)||!Number.isFinite(actualNorm)||actualNorm===0)
      throw new Error('Finite actual wrist measurements are required for every baked sample.');
    result.actualSamples++;
    if(previous) {
      const actualFactor=wristMotionContract.maximumPlaybackRate/(time-previous.time);
      const actualLinearSpeed=previous.position.distanceTo(position)*actualFactor;
      const actualAngularSpeed=interpolatedAngularTravel(previous.rotation,rotation)*actualFactor;
      result.actualLinearSpeed=Math.max(result.actualLinearSpeed??0,actualLinearSpeed);
      result.actualAngularSpeed=Math.max(result.actualAngularSpeed??0,actualAngularSpeed);
      if(!Number.isFinite(actualLinearSpeed)||actualLinearSpeed>wristMotionContract.maximumLinearMetersPerSecond+1e-8)motionFailures.push('actual baked wrist linear speed');
      if(!Number.isFinite(actualAngularSpeed)||actualAngularSpeed>wristMotionContract.maximumAngularRadiansPerSecond+1e-8)motionFailures.push('actual baked wrist angular speed');
    }
    if(inspection.failures.length||motionFailures.length)
      return {...result,time,inspection,failures:[...motionFailures,...inspection.failures]};
    previous={time,position:position.clone(),rotation:rotation.clone()};
  }
  return result;
}


function bakeHandFrames(hand:ReturnType<typeof readHandBindings>['hands'][number],notes:ContactNote[],
  events:ContactEvent[],duration:number,search:ContactSearch,domainAt:(time:number)=>ContactDomain,gates:KeyMotionPlan,pairedTimes:readonly number[],inspectFrame:InspectBakedFrame) {
  const fingerKinematics=hand.digits.map(digit=>digit.kinematics!),arm={origin:hand.upper.getWorldPosition(new Vector3()),lengths:hand.lengths};
  const planned=handTrajectory(hand,events),preferredTimes=frameTimes(notes,events,duration,gates,pairedTimes),ordered=[...preferredTimes];
  const eventAt=new Map(events.map(event=>[event.time,event])),nodes:BakedNode[]=[];
  const refinements:{from:number;to:number;time:number;direction:'forward'|'backward';reasons:string[]}[]=[];
  const recoveries:{from:number;to:number;kind:'direct-event-edge'|'backward-suffix';joinedAt:number;replaced:number;added:number}[]=[];
  const frameOf=(pose:ContactSolution,time:number):HandFrame=>{
    const active=mechanicalContacts(notes,time,gates);
    const contacts=hand.digits.map(digit=>{
      const contact=active.find(value=>value.finger===digit.number);if(!contact)return null;
      const support=pose.fingers.find(finger=>finger.number===digit.number)!;
      if(support.surfaceIndex===undefined)throw new Error('Missing frame skin witness.');
      return {ids:contact.ids,midi:contact.midi,rest:support.contactRest.toArray(),surfaceIndex:support.surfaceIndex};
    });
    return {time,position:pose.position.clone(),rotation:pose.rotation.clone(),fingers:pose.allRotations!.map(digit=>digit.map(q=>q.clone())),contacts};
  };
  const reject=(node:BakedNode,previous:BakedNode|undefined,stage:BakedFrameDomain['stage'],inspection?:BakedFrameInspection,interval?:BakedIntervalInspection):never=>{
    const error=new ContactContinuityError({kind:'baked-frame',hand:hand.side,time:node.time,previousTime:previous?.time??node.time,
      ids:mechanicalContacts(notes,node.time,gates).flatMap(contact=>contact.ids),stage,pose:diagnosticPose(node.pose),inspection,interval,
      motion:{valid:node.pose.motionValid,fingerSpeed:node.pose.jointAngularSpeed,linearSpeed:node.pose.wristLinearSpeed,angularSpeed:node.pose.wristAngularSpeed}});
    error.context={hand:hand.side,time:node.time,previousTime:previous?.time??node.time,ids:mechanicalContacts(notes,node.time,gates).flatMap(contact=>contact.ids),
      previousParameters:[...(previous?.pose.parameters??[])],plannedParameters:[...planned(node.time).parameters]};
    throw error;
  };
  const project=(time:number,previous?:BakedNode,next?:BakedNode,backwardSeed?:number[]):BakedNode=>{
    const active=mechanicalContacts(notes,time,gates),target=planned(time),event=eventAt.get(time);
    const targets=active.map(contact=>({finger:fingerKinematics.find(finger=>finger.number===contact.finger)!,
      key:keys.get(contact.midi)!,x:keys.get(contact.midi)!.x,depth:contact.depth}));
    // ponytail: 候选仅在整段验收之间事务替换，投影中不优化端点；完整入边独立检查运动预算。
    const scope:ContactSearch={...search,domain:domainAt(time),continuation:true,preferredParameters:event?undefined:backwardSeed??target.parameters,
      next:!event&&next?{seconds:next.time-time,parameters:next.pose.parameters,position:next.pose.position,rotation:next.pose.rotation,
        actualPosition:next.pose.actualPosition,actualRotation:next.pose.actualRotation,fingers:next.pose.allRotations!}:undefined,
      previous:!event&&previous?{parameters:previous.pose.parameters,seconds:time-previous.time,planned:target.parameters,fingers:previous.pose.allRotations,
        actualPosition:previous.pose.actualPosition,actualRotation:previous.pose.actualRotation}:undefined};
    try {
      const problem=contactProblem(targets,hand.rotation,hand.side==='left',1,scope,fingerKinematics);
      const previousPlan=previous?planned(previous.time).parameters:undefined;
      const seed=backwardSeed??(event?event.pose.parameters:target.parameters.map((value,index)=>{
        if(index<6||!previous||!previousPlan)return value;
        const activeFinger=active.some(contact=>contact.finger===Math.floor((index-6)/5)+1);
        return previous.pose.parameters[index]+(activeFinger?0:value-previousPlan[index]);
      }));
      if(event&&backwardSeed&&(seed.length!==problem.bounds.length||seed.some((value,index)=>!Number.isFinite(value)
        ||value<problem.bounds[index][0]||value>problem.bounds[index][1])))throw new ContactContinuityError({
        kind:'baked-frame',hand:hand.side,time,previousTime:previous?.time??time,ids:active.flatMap(contact=>contact.ids),
        stage:'projection',reason:'canonical parameters outside current joint/wrist bounds'});
      let pose:ContactSolution=problem.forward(seed);
      if(event) {
        const inspection=scope.domain!.inspect?.(pose,1);
        if(inspection&&witnessesChanged(inspection))pose=problem.forward(seed);
        pose.surfaceCheck=inspection;
      } else pose=solveContactPose(targets,hand.rotation,hand.side==='left',1,{...pose,parameters:target.parameters},scope,pose,fingerKinematics,arm);
      const node={time,pose,frame:frameOf(pose,time)};
      if(!contactPoseAccepted(pose))reject(node,previous,'projection');
      const inspection=inspectFrame(node.frame,{left:node.frame,right:node.frame,u:0});
      if(inspection.failures.length)reject(node,previous,'actual-node',inspection);
      const actualNorm=inspection.actualRotation?.lengthSq();
      if(!inspection.actualPosition?.toArray().every(Number.isFinite)||!inspection.actualRotation?.toArray().every(Number.isFinite)||!Number.isFinite(actualNorm)||actualNorm===0)
        throw new Error('Actual baked wrist measurements are required.');
      pose.actualPosition=inspection.actualPosition.clone();pose.actualRotation=inspection.actualRotation.clone();
      return node;
    } catch(error) {
      if(error instanceof ContactContinuityError)error.context={hand:hand.side,time,previousTime:previous?.time??time,
        ids:active.flatMap(contact=>contact.ids),previousParameters:[...(previous?.pose.parameters??[])],plannedParameters:[...target.parameters]};
      throw error;
    }
  };
  const edge=(left:BakedNode,right:BakedNode)=>inspectBakedInterval(left.frame,right.frame,inspectFrame,preferredTimes);
  const refine=(from:number,to:number,direction:'forward'|'backward',reasons:string[])=>{
    const time=from+(to-from)/2;if(!(time>from&&time<to))return undefined;
    refinements.push({from,to,time,direction,reasons});
    console.info('Refining baked interval',hand.side,from,to,time,direction,reasons.join('; '));return time;
  };
  const recoverSuffix=(time:number,original:ContactContinuityError):number=>{
    const previous=nodes.at(-1),nextEvent=events.find(event=>event.time>=time);
    if(!previous||!nextEvent)throw original;
    let fixed:BakedNode,lastRejection:unknown;
    const attempts:number[]=[];
    try {
      fixed=project(nextEvent.time);
      const direct=edge(previous,fixed);lastRejection={stage:'direct-event-edge',interval:direct};
      if(!direct.failures.length) {
        nodes.push(fixed);recoveries.push({from:previous.time,to:fixed.time,kind:'direct-event-edge',joinedAt:previous.time,replaced:0,added:1});
        return fixed.time;
      }
      const leftEvent=events.findLast(event=>event.time<nextEvent.time),start=leftEvent?.time??nodes[0].time;
      const originalNodes=new Map(nodes.filter(node=>node.time>=start&&node.time<fixed.time).map(node=>[node.time,node]));
      const pendingTimes=[...new Set([...originalNodes.keys(),time].filter(moment=>moment<fixed.time))].sort((a,b)=>b-a);
      const pending=[fixed];let right=fixed;
      while(pendingTimes.length) {
        const moment=pendingTimes.shift()!,saved=originalNodes.get(moment);
        const join=saved?edge(saved,right):undefined;
        if(join)lastRejection={stage:'backward-join',interval:join,fixedStart:moment===start};
        if(saved&&join&&!join.failures.length) {
          const index=nodes.findIndex(node=>node.time===moment),replaced=nodes.length-index-1,added=pending.length;
          nodes.splice(index+1,nodes.length-index-1,...pending.slice().reverse());
          recoveries.push({from:previous.time,to:fixed.time,kind:'backward-suffix',joinedAt:moment,replaced,added});return fixed.time;
        }
        if(moment===start)throw original;
        const target=planned(moment),seed=[...right.pose.parameters];seed.splice(0,6,...target.parameters.slice(0,6));
        attempts.push(moment);
        const node=project(moment,undefined,right,seed),inspection=edge(node,right);
        if(inspection.failures.length) {
          // Subdivision is justified by a real geometric failure, not by a failed speed budget.
          const midpoint=inspection.inspection&&!inspection.motionFailures.length?refine(moment,right.time,'backward',inspection.failures):undefined;
          if(midpoint!==undefined){pendingTimes.unshift(midpoint,moment);continue;}
          reject(node,undefined,'interval',inspection.inspection,inspection);
        }
        // This pending node may constrain an earlier solve only after its complete outgoing edge passes.
        pending.push(node);right=node;
      }
      throw original;
    } catch(error) {
      if(!(error instanceof ContactContinuityError))throw error;
      original.context={...original.context!,
        recovery:{from:previous.time,to:nextEvent.time,attempts,rejection:error===original?lastRejection:error.details}};
      throw original;
    }
  };
  const candidateSelections:{time:number;source:string;parameters:number[];through:number}[]=[];
  const recover=(time:number,original:ContactContinuityError):number=>{
    try {return recoverSuffix(time,original);}
    catch(error) {if(!(error instanceof ContactContinuityError))throw error;}
    const eventIndex=events.findIndex(event=>event.time>=time),event=events[eventIndex];
    if(!event)throw original;
    let through:number|undefined;
    // ponytail: 此轮只替换同腕指形；改变腕部须联合重算对侧身体域和已烘焙轨迹。
    const wrist=event.pose.parameters.slice(0,6);
    const selected=tryEventCandidates(event,
      candidate=>candidate.parameters.length===event.pose.parameters.length&&wrist.every((value,index)=>value===candidate.parameters[index])
        ?project(event.time,undefined,undefined,candidate.parameters).pose:undefined,
      ()=>{
        const adjacent=events.slice(Math.max(1,eventIndex),eventIndex+2);
        const budgets=adjacent.map(value=>({event:value,motion:value.intervalMotion,violations:value.violations}));
        const savedNodes=[...nodes],savedTimes=[...preferredTimes],savedOrder=[...ordered];
        const refinementCount=refinements.length,recoveryCount=recoveries.length;
        let complete=false;
        try {
          for(const value of adjacent) {
            const previous=events[events.indexOf(value)-1],check=eventMotionViolations(hand.side,previous,value);
            if(check.violations.length)throw new ContactContinuityError(check.violations[0]);
            value.intervalMotion=check.motion;value.violations=check.violations;
          }
          const addedTimes=frameTimes(notes,events,duration,gates,pairedTimes).filter(moment=>!preferredTimes.includes(moment));
          if(addedTimes.length)preferredTimes.splice(0,preferredTimes.length,...[...new Set([...preferredTimes,...addedTimes])].sort((a,b)=>a-b));
          const rejection=new ContactContinuityError(original.details);rejection.context=original.context;
          through=recoverSuffix(time,rejection);
          if(addedTimes.length) {
            const from=events[eventIndex-1]?.time??nodes[0].time;
            for(let index=1;index<nodes.length;index++)if(nodes[index].time>from&&nodes[index-1].time<through) {
              const inspection=edge(nodes[index-1],nodes[index]);
              if(inspection.failures.length)reject(nodes[index],nodes[index-1],'interval',inspection.inspection,inspection);
            }
            // ponytail: 已接回区间的新时刻由完整边检查覆盖；只插入未来节点，保持外层游标的含义。
            ordered.splice(0,ordered.length,...[...new Set([...ordered,...addedTimes.filter(moment=>moment>through!)])].sort((a,b)=>a-b));
          }
          complete=true;return true;
        } finally {
          if(!complete) {
            through=undefined;nodes.splice(0,nodes.length,...savedNodes);refinements.length=refinementCount;recoveries.length=recoveryCount;
            preferredTimes.splice(0,preferredTimes.length,...savedTimes);ordered.splice(0,ordered.length,...savedOrder);
            for(const value of budgets){value.event.intervalMotion=value.motion;value.event.violations=value.violations;}
          }
        }
      });
    if(!selected||through===undefined)throw original;
    candidateSelections.push({time:event.time,source:selected.source,parameters:[...event.pose.parameters],through});
    console.info('Selected continuous event candidate',hand.side,event.time,selected.source);
    return through;
  };
  for(let index=0;index<ordered.length;index++) {
    const time=ordered[index],previous=nodes.at(-1),nextEvent=events.find(event=>event.time>time);
    try {
      const next=nextEvent?{time:nextEvent.time,pose:nextEvent.pose,frame:frameOf(nextEvent.pose,nextEvent.time)}:undefined;
      const node=project(time,previous,next);
      if(previous) {
        const inspection=edge(previous,node);
        if(inspection.failures.length) {
          const midpoint=inspection.inspection&&!inspection.motionFailures.length?refine(previous.time,time,'forward',inspection.failures):undefined;
          if(midpoint!==undefined){ordered.splice(index,0,midpoint);index--;continue;}
          reject(node,previous,'interval',inspection.inspection,inspection);
        }
      }
      nodes.push(node);console.info('Baked accepted node',hand.side,time,node.pose.maxResidualMM,node.pose.wholeCollisionMM,postureCost(node.pose));
    } catch(error) {
      if(!(error instanceof ContactContinuityError))throw error;
      const through=recover(time,error);
      while(index+1<ordered.length&&ordered[index+1]<=through)index++;
      console.info('Recovered baked suffix',hand.side,time,through,recoveries.at(-1));
    }
  }
  return {frames:nodes.map(node=>storedHandFrame(node.frame)),nodes,failures:[],refinements,recoveries,candidateSelections};
}


export function readHandSkin(hand:ReturnType<typeof readHandBindings>['hands'][number],allVertices?:SkinSample[]):SkinSample[] {
  const surface=completeHandSurface(hand),known=new Map<Object3D,{finger:number;joint:number}>();
  known.set(hand.wrist,{finger:0,joint:0});known.set(hand.forearm,{finger:-1,joint:0});
  for(const digit of hand.digits)digit.bones.forEach((node,joint)=>known.set(node,{finger:digit.number,joint}));
  surface.updateSources();
  const samples:SkinSample[]=[],unique=new Set<string>();
  for(const primitive of surface.primitives) {
    const {mesh}=primitive,attrs=mesh.geometry.attributes;
    for(let localIndex=0;localIndex<attrs.position.count;localIndex++) {
      const index=primitive.vertexOffset+localIndex,influences:SkinSample['influences']=[];
      const bind=Mesh.prototype.getVertexPosition.call(mesh,localIndex,new Vector3()).applyMatrix4(mesh.bindMatrix);
      const ownership=[0,0,0,0,0,0];
      for(let channel=0;channel<4;channel++) {
        const weight=attrs.skinWeight.getComponent(localIndex,channel);if(weight<=0)continue;
        const joint=attrs.skinIndex.getComponent(localIndex,channel),bone=mesh.skeleton.bones[joint],owner=known.get(bone);
        if(!owner)throw new Error('Unsupported whole-hand influence: '+bone?.name);
        influences.push({finger:owner.finger,joint:owner.joint,weight,local:bind.clone().applyMatrix4(mesh.skeleton.boneInverses[joint])});
        ownership[Math.max(0,owner.finger)]+=weight;
      }
      // Different primitives retain different bind spaces even at a coincident seam.
      const id=primitive.vertexOffset+';'+influences.map(influence=>influence.finger+':'+influence.joint+':'+influence.weight+':'+influence.local.toArray().join(',')).join(';');
      const sample:SkinSample={index,owner:ownership.indexOf(Math.max(...ownership)),influences,skinMatrix:primitive.skinMatrix};allVertices?.push(sample);
      if(unique.has(id))continue;unique.add(id);samples.push(sample);
    }
  }
  return samples;
}

/** Exact barycentric LBS combination; the original skin weights are not renormalised. */
export function barycentricSkinSample(vertices:SkinSample[],barycentric:number[],index:number,surfaceWitness?:SkinSurfaceWitness):SkinSample {
  if(vertices.length!==3||barycentric.length!==3||!barycentric.every(v=>Number.isFinite(v)&&v>=0)
    ||Math.abs(barycentric.reduce((a,b)=>a+b,0)-1)>1e-8||!Number.isInteger(index)||index>=0)
    throw new Error('Invalid triangle collision witness.');
  const combined=new Map<string,SkinSample['influences'][number]>(),ownership=[0,0,0,0,0,0];
  vertices.forEach((vertex,i)=>vertex.influences.forEach(influence=>{
    const weight=barycentric[i]*influence.weight;if(weight===0)return;
    const identity=influence.finger+':'+influence.joint;
    let out=combined.get(identity);if(!out){out={finger:influence.finger,joint:influence.joint,weight:0,local:new Vector3()};combined.set(identity,out);}
    out.weight+=weight;out.local.addScaledVector(influence.local,weight);
  }));
  const influences=[...combined.values()];for(const influence of influences){influence.local.divideScalar(influence.weight);ownership[Math.max(0,influence.finger)]+=influence.weight;}
  const skinMatrix=vertices[0].skinMatrix;
  if(vertices.some(vertex=>vertex.skinMatrix!==skinMatrix))throw new Error('A barycentric witness cannot span different primitive frames.');
  return {index,owner:ownership.indexOf(Math.max(...ownership)),influences,surfaceWitness,skinMatrix};
}

function eventMotionViolations(hand:Hand,from:WristTrajectoryEvent,to:WristTrajectoryEvent) {
  const motion=measureEventMotion(from.pose,to.pose,hand==='left',to.time-from.time,from.occupiedIDs.length===0);
  const violations:EventMotionDomain[]=[];
  const add=(kind:EventMotionDomain['kind'],speed:number,observedSpeed:number,finger?:number,joint?:number)=>{
    if(!Number.isFinite(observedSpeed)||observedSpeed>speed+1e-8)violations.push({kind,hand,time:to.time,previousTime:from.time,
      seconds:to.time-from.time,speed,observedSpeed,liftHeight:motion.liftHeight,finger,joint});
  };
  add('event-linear',wristMotionContract.maximumLinearMetersPerSecond,motion.peakMetersPerWallSecond);
  add('event-angular',wristMotionContract.maximumAngularRadiansPerSecond,motion.peakRadiansPerWallSecond);
  const factor=wristMotionContract.quinticPeakFactor*wristMotionContract.maximumPlaybackRate/motion.seconds;
  motion.fingerBounds.forEach((digit,finger)=>digit.forEach((angle,joint)=>add('event-finger',fingerAngularSpeed,angle*factor,finger+1,joint+1)));
  return {motion,violations};
}

export function handTrajectory(hand:Pick<ReturnType<typeof readHandBindings>['hands'][number],'side'|'rotation'>,events:WristTrajectoryEvent[],diagnosticOnly=false) {
  if(!events.length)throw new Error('A hand trajectory requires a measured event or rest pose.');
  for(let index=0;index<events.length;index++) {
    if(!Number.isFinite(events[index].time)||index&&events[index].time<=events[index-1].time)throw new Error('Mechanical events must be strictly ordered.');
    if(!index)continue;
    const {motion,violations}=eventMotionViolations(hand.side,events[index-1],events[index]);
    events[index].intervalMotion=motion;events[index].violations=violations;
    if(violations.length&&!diagnosticOnly)throw new ContactContinuityError(violations[0]);
  }
  const copy=(pose:WristTrajectoryEvent['pose'])=>({parameters:[...pose.parameters],position:pose.position.clone(),rotation:pose.rotation.clone()});
  return (time:number)=>{
    if(time<=events[0].time)return copy(events[0].pose);
    const nextIndex=events.findIndex(event=>event.time>time);
    if(nextIndex<0)return copy(events.at(-1)!.pose);
    const from=events[nextIndex-1],to=events[nextIndex],x=clamp((time-from.time)/(to.time-from.time),0,1),u=x*x*x*(x*(x*6-15)+10);
    const position=from.pose.position.clone().lerp(to.pose.position,u),motion=to.intervalMotion!;
    if(motion.liftHeight)position.y+=Math.sin(Math.PI*x)**2*motion.liftHeight;
    const rotation=from.pose.rotation.clone().slerp(to.pose.rotation,u);
    const parameters=from.pose.parameters.map((value,index)=>MathUtils.lerp(value,to.pose.parameters[index],u));
    const relative=new Euler().setFromQuaternion(rotation.clone().multiply(hand.rotation.clone().invert()),'YXZ');
    parameters.splice(0,6,...position.toArray(),relative.y,relative.x,relative.z);
    return {parameters,position,rotation};
  };
}

/** Executed by the offline tool only. Complete skin includes palm, MCP and forearm blends. */
export function prepareRecitalMotion(root:Object3D,piece:Piece,hashes:PreparedRecital['hashes'],
  sourceHashes:Record<string,string>,search:ContactSearch={},piano?:Object3D,diagnostics:PreparationDiagnostics={}):PreparedRecital|DiagnosticEndpoints {
  if(!piano)throw new Error('The actual piano GLB is required for motion preparation.');
  if(diagnostics.scope&&!diagnostics.endpointsOnly)throw new Error('An endpoint subset is diagnostic only.');
  if(diagnostics.refinement&&diagnostics.parameterSeed)throw new Error('Choose strict refinement or a parameter seed, not both.');
  const saved=diagnostics.refinement??diagnostics.parameterSeed;
  if(saved) {
    if(diagnostics.refinement&&!diagnostics.endpointsOnly)throw new Error('Strict endpoint refinement is diagnostic only.');
    const input=saved.checkpoint;
    if(input.kind!=='diagnostic-contact-endpoints'||input.version!==2||!Array.isArray(input.events))throw new Error('Invalid mechanical event parameter source.');
    for(const key of ['performer','rig','performance','geometry'] as const) {
      if(!/^[0-9a-f]{64}$/.test(input.hashes?.[key]??''))throw new Error('Missing endpoint seed identity: '+key);
      if(diagnostics.refinement&&input.hashes[key]!==hashes[key])throw new Error('Endpoint refinement identity mismatch: '+key);
    }
    const identities=new Set<string>();
    for(const event of input.events) {
      const identity=event.hand+':'+event.time;
      if(!['left','right'].includes(event.hand)||!Number.isFinite(event.time)||identities.has(identity)
        ||!Array.isArray(event.events)||!event.events.every(entry=>['attack-start','attack-end','release-start','release-end'].includes(entry.kind)&&typeof entry.occurrenceID==='string')
        ||!Array.isArray(event.contactIDs)||!event.contactIDs.every(id=>typeof id==='string')
        ||!Array.isArray(event.occupiedIDs)||!event.occupiedIDs.every(id=>typeof id==='string'))throw new Error('Invalid mechanical event seed.');
      identities.add(identity);
      if(!Array.isArray(event.pose?.parameters)||event.pose.parameters.length!==31||!event.pose.parameters.every(Number.isFinite))throw new Error('Invalid endpoint seed parameters.');
    }
  }
  search={...search,skinSupport:true};
  const start=performance.now(),notes=piece.notes as ContactNote[],{hands,missing}=readHandBindings(root,notes);
  if(missing.length)throw new Error('Incomplete rig: '+missing.join(', '));
  const gates=prepareKeyMotion(notes);
  for(const note of notes)if(!note.finger||!keys.has(note.midi))throw new Error('Unassigned piano contact: '+noteIdentity(note));
  const rest=new Map<Object3D,{q:Quaternion;p:Vector3}>();root.traverse(node=>rest.set(node,{q:node.quaternion.clone(),p:node.position.clone()}));
  const expression=new ExpressionMotion(root,piece),collision=new PianoCollision(piano,keys.values());
  const restWrists=hands.map(hand=>({position:hand.wrist.getWorldPosition(new Vector3()),rotation:hand.rotation.clone()}));
  const origins=hands.map(hand=>hand.upper.getWorldPosition(new Vector3()));
  const skins=new Map<typeof hands[number],SkinSample[]>(),vertices=new Map<typeof hands[number],SkinSample[]>(),allEvents=new Map<typeof hands[number],ContactEvent[]>();
  const pianoSurface=new PianoSurfaceReviewer(piano,keys.values()),keyNodes=[...keys.values()].map(key=>({key,node:piano.getObjectByName(key.node)!}));
  const surfaceEvidence={checks:0,addedWitnesses:0,maximumWitnessFKResidualMM:0,selfChecks:0,addedSelfPairs:0,maximumSelfWitnessFKResidualMM:0};
  const releaseOf=(note:ContactNote)=>note.release??note.time+note.duration;
  calibrateHandSurfaces(root,hands);
  for(const hand of hands) {
    for(const digit of hand.digits) {
      const points=digit.bones.map(bone=>bone.getWorldPosition(new Vector3()));
      const proximal=points[1].clone().sub(points[0]).normalize(),middle=points[2].clone().sub(points[1]).normalize();
      const distal=Y.clone().applyQuaternion(digit.bones[2].getWorldQuaternion(new Quaternion()));
      const straighten=(a:Vector3,b:Vector3,bone:Object3D)=>{
        const axis=X.clone().applyQuaternion(bone.getWorldQuaternion(new Quaternion()));
        return Math.max(0,-Math.atan2(a.clone().cross(b).dot(axis),a.dot(b)));
      };
      digit.kinematics={number:digit.number,hingeMax:[straighten(proximal,middle,digit.bones[1]),straighten(middle,distal,digit.bones[2])],
        positions:digit.bones.map(bone=>bone.position.clone()) as [Vector3,Vector3,Vector3],
        rotations:digit.bones.map(bone=>bone.quaternion.clone()) as [Quaternion,Quaternion,Quaternion],
        scales:digit.bones.map(bone=>bone.scale.clone()) as [Vector3,Vector3,Vector3],
        pad:digit.padLocal.clone(),normal:digit.normalLocal.clone(),surface:readDistalSurface(digit,hand.digits)};
      if(!digit.kinematics.surface?.contact.length)throw new Error('Missing actual volar contact patch.');
    }
    const all:SkinSample[]=[];skins.set(hand,readHandSkin(hand,all));vertices.set(hand,all);
  }
  const keyDepths=(time:number)=>new Map([...keys.keys()].map(midi=>[midi,Math.max(0,...notes.filter(note=>note.midi===midi).map(note=>keyDepression(note,time,gates.get(noteIdentity(note)))))]));
  let referenceAt=(_time:number)=>restWrists;
  const skinFKProof:NonNullable<NonNullable<PreparedRecital['collisionDomain']>['skinFKProof']>=[];
  const domainFor=(hand:typeof hands[number],time:number,span=.035):ContactDomain=>{
    const skin=[...skins.get(hand)!],baseCount=skin.length,seen=new Set<string>();
    const selfHistory:ContactSelfCheck['history']=[];
    let selfWitnesses:ReturnType<typeof fingerSelfPatches>=[];
    const mesh=completeHandSurface(hand),primary=hand.digits[0].surface!.mesh,indices=mesh.geometry.index!,all=vertices.get(hand)!;
    const domain:ContactDomain={skin,piano:collision,selfPatches:[],depths:phase=>keyDepths(time+span*phase),
      forearm:(position,rotation,phase)=>{
        const moment=time+span*phase,wrists=referenceAt(moment).map((wrist,index)=>hands[index]===hand?{position,rotation}:wrist);
        poseUpperBody(root,hands,wrists,rest,expression,moment);
        mesh.updateSources();
        return {matrix:hand.forearm.matrixWorld.clone(),wristMatrix:hand.wrist.matrixWorld.clone(),
          skinMatrix:primary.matrixWorld.clone().multiply(primary.bindMatrixInverse),actualWrist:hand.wrist.getWorldPosition(new Vector3())};
      },
      inspect:(pose,phase)=>{
        const moment=time+span*phase;
        // The selected solution, not the optimiser's last finite-difference trial, owns this actual replay.
        domain.forearm(pose.position,pose.rotation,phase);
        hand.digits.forEach(digit=>digit.bones.forEach((bone,joint)=>bone.quaternion.copy(pose.allRotations![digit.number-1][joint])));
        root.updateMatrixWorld(true);mesh.skeleton.update();
        const depths=domain.depths(phase);for(const {key,node}of keyNodes)node.rotation.x=key.maxAngle*(depths.get(key.midi)??0);
        piano.updateMatrixWorld(true);
        const inspection=pianoSurface.inspect(mesh,collision,depths,true);
        const skinMatrix=primary.matrixWorld.clone().multiply(primary.bindMatrixInverse);
        const frames=new Map<number,Matrix4[]>([[0,[hand.wrist.matrixWorld]],[-1,[hand.forearm.matrixWorld]]]);
        hand.digits.forEach(digit=>frames.set(digit.number,digit.bones.map(bone=>bone.matrixWorld)));
        const actualPoint=(index:number)=>mesh.getVertexPosition(index,new Vector3()).applyMatrix4(mesh.matrixWorld);
        let addedWitnesses=0,witnessFKResidualMM=0;
        const worstByTriangle=new Map<number,typeof inspection.deepest[number]>();
        for(const hit of inspection.deepest)if(!worstByTriangle.has(hit.skinTriangle))worstByTriangle.set(hit.skinTriangle,hit);
        for(const hit of worstByTriangle.values()) {
          const ids=[0,1,2].map(i=>indices.getX(hit.skinTriangle*3+i)),points=ids.map(actualPoint) as [Vector3,Vector3,Vector3];
          const point=new Vector3().fromArray(hit.point),barycentric=new Triangle(...points).getBarycoord(point,new Vector3());
          if(!barycentric||Math.min(barycentric.x,barycentric.y,barycentric.z)<-1e-7)throw new Error('Invalid actual piano/skin interior witness.');
          const weights=barycentric.toArray().map(value=>Math.max(0,value)),sum=weights.reduce((a,b)=>a+b,0);weights.forEach((v,i)=>weights[i]=v/sum);
          const identity=hit.skinTriangle+':'+weights.map(value=>value.toPrecision(12)).join(',');if(seen.has(identity))continue;seen.add(identity);
          const surfaceWitness:SkinSurfaceWitness={mesh:mesh.name,triangle:hit.skinTriangle,vertices:ids,barycentric:weights,
            hand:hand.side,phase,time:moment,observedPoint:hit.point,midi:hit.midi,upwardExitMM:hit.depthMM,source:mesh.triangleSource(hit.skinTriangle)};
          const sample=barycentricSkinSample(ids.map(index=>all[index]),weights,-1-(skin.length-baseCount),surfaceWitness);
          skin.push(sample);addedWitnesses++;
        }
        for(const sample of skin.slice(baseCount)) {
          const witness=sample.surfaceWitness!,interpolated=witness.vertices.reduce((p,index,i)=>p.addScaledVector(actualPoint(index),witness.barycentric[i]),new Vector3());
          const error=skinPoint(sample,frames,new Vector3(),skinMatrix).distanceTo(interpolated)*1000;witnessFKResidualMM=Math.max(witnessFKResidualMM,error);
          if(!Number.isFinite(error)||error>.001)throw new Error('Barycentric FK disagrees with actual skin triangle: '+error+'mm');
        }
        const hits:FingerSurfaceIntersection[]=[],self=actualFingerIntersections(mesh,hit=>hits.push(hit));
        const patches=fingerSelfPatches(mesh,hits,selfWitnesses);
        selfWitnesses=patches;
        const oldPatches=domain.selfPatches!,previousRows=oldPatches.length,oldSignature=JSON.stringify(oldPatches.map(patch=>patch.id));
        const oldPairs=new Set(oldPatches.flatMap(patch=>patch.pairs.map(pair=>pair.triangles.join('/'))));
        const nextPatches:SelfSkinPatch[]=patches.map(patch=>({id:patch.id,fingers:patch.fingers,
          pairs:patch.pairs.map(pair=>({
            a:pair.a.map(index=>all[index]),b:pair.b.map(index=>all[index]),triangles:pair.triangles}))}));
        const nextPairs=new Set(nextPatches.flatMap(patch=>patch.pairs.map(pair=>pair.triangles.join('/'))));
        const newSignature=JSON.stringify(nextPatches.map(patch=>patch.id));
        const selfIndices=new Set(nextPatches.flatMap(patch=>patch.pairs.flatMap(pair=>[...pair.a,...pair.b].map(sample=>sample.index))));
        let selfWitnessFKResidualMM=0;
        for(const index of selfIndices) {
          const error=skinPoint(all[index],frames,new Vector3(),skinMatrix).distanceTo(actualPoint(index))*1000;
          selfWitnessFKResidualMM=Math.max(selfWitnessFKResidualMM,error);
          if(!Number.isFinite(error)||error>.001)throw new Error('Self-contact FK disagrees with actual skin triangle: '+error+'mm');
        }
        // Refresh only at full replay; each minimisation retains a stable residual dimension.
        // Previously discovered pairs still use current SAT geometry and contribute zero after separation.
        oldPatches.splice(0,oldPatches.length,...nextPatches);
        const selfCheck:ContactSelfCheck={pairs:self.pairs,witnessPairs:nextPairs.size,maxLineMM:self.maxLineMM,constraintsChanged:oldSignature!==newSignature,
          addedPairs:[...nextPairs].filter(id=>!oldPairs.has(id)).length,removedPairs:[...oldPairs].filter(id=>!nextPairs.has(id)).length,
          witnessFKResidualMM:selfWitnessFKResidualMM,skinVertices:selfIndices.size,history:[],
          patches:patches.map(patch=>({id:patch.id,fingers:patch.fingers,triangles:patch.pairs.map(pair=>pair.triangles)}))};
        if(self.pairs||selfCheck.constraintsChanged)selfHistory.push({pairs:self.pairs,previousRows,rows:nextPatches.length,
          addedPairs:selfCheck.addedPairs,removedPairs:selfCheck.removedPairs,changed:selfCheck.constraintsChanged,witnessFKResidualMM:selfWitnessFKResidualMM});
        selfCheck.history=[...selfHistory];
        surfaceEvidence.checks++;surfaceEvidence.addedWitnesses+=addedWitnesses;
        surfaceEvidence.maximumWitnessFKResidualMM=Math.max(surfaceEvidence.maximumWitnessFKResidualMM,witnessFKResidualMM);
        surfaceEvidence.selfChecks++;surfaceEvidence.addedSelfPairs+=selfCheck.addedPairs;
        surfaceEvidence.maximumSelfWitnessFKResidualMM=Math.max(surfaceEvidence.maximumSelfWitnessFKResidualMM,selfWitnessFKResidualMM);
        return {hand:hand.side,phase,time:moment,mesh:mesh.name,
          passed:inspection.analyticDepthViolations===0&&!inspection.degenerateSkinTriangles.length&&!inspection.unresolvedSkinTriangles.length&&self.pairs===0,
          crossingPairs:inspection.crossingPairs,maximumUpwardExitMM:inspection.maximumTriangleDepthMM,
          unresolvedTriangles:inspection.unresolvedSkinTriangles,addedWitnesses,witnessFKResidualMM,
          witnesses:skin.slice(baseCount).map(sample=>sample.surfaceWitness!),selfIntersections:selfCheck};
      },
    };
    return domain;
  };
  let pairedFramesAt:((time:number)=>HandFrame[])|undefined;
  const frameReviewer=new HandFrameReviewer({piano,geometry:{keys:[...keys.values()]},hands,rest});
  const noteByID=new Map(notes.map(note=>[noteIdentity(note),note]));
  const inspectFrame=(hand:typeof hands[number],frame:HandFrame,interval:HandFrameInterval):BakedFrameInspection=>{
    if(hand.side!=='left'&&hand.side!=='right')throw new Error('Unbound frame hand: '+hand.side);
    const domain=domainFor(hand,frame.time,0);
    domain.forearm(frame.position,frame.rotation,1);
    const paired=pairedFramesAt?.(frame.time);
    if(paired)hands.forEach((other,index)=>other.digits.forEach(digit=>digit.bones.forEach((bone,joint)=>bone.quaternion.copy(paired[index].fingers[digit.number-1][joint]))));
    hand.digits.forEach(digit=>digit.bones.forEach((bone,joint)=>bone.quaternion.copy(frame.fingers[digit.number-1][joint])));
    root.updateMatrixWorld(true);
    const depths=keyDepths(frame.time);for(const {key,node}of keyNodes)node.rotation.x=key.maxAngle*(depths.get(key.midi)??0);
    piano.updateMatrixWorld(true);
    const requests=mechanicalContacts(notes.filter(note=>note.hand===hand.side),frame.time,gates).flatMap(contact=>contact.ids.map(id=>{
      const note=noteByID.get(id)!;
      const witness=frameContactWitness(interval,note,frame.time),key=keys.get(contact.midi)!;
      return {note,depth:contact.depth,active:true,
        target:keyContact({...key,x:witness.rest[0],contactRest:witness.rest},contact.depth),surfaceIndex:witness.surfaceIndex};
    }));
    const assessment=frameReviewer.evaluate(hand.side,requests),failures=assessmentFailures(assessment);
    const wristResidualMM=new Vector3().fromArray(assessment.wrist).distanceTo(frame.position)*1000;
    const postures=hand.digits.map(digit=>fingerPosture(digit.kinematics!,frame.fingers[digit.number-1]));
    const naturalCost=postureCost({position:frame.position,rotation:frame.rotation,
      forearmAngle:assessment.wristRelativeToForearm.actualAxisDegrees*Math.PI/180,fingerPostureCost:Math.max(...postures.map(posture=>posture.cost))});
    if(!Number.isFinite(wristResidualMM)||wristResidualMM>.05)failures.push('actual wrist replay residual exceeds 0.05 mm');
    if(!Number.isFinite(naturalCost)||naturalCost>=2)failures.push('actual interpolated posture exceeds the existing natural-cost gate');
    const actualPosition=hand.wrist.getWorldPosition(new Vector3()),actualRotation=hand.wrist.getWorldQuaternion(new Quaternion());
    return {assessment,failures,naturalCost,wristResidualMM,actualPosition,actualRotation,fingerFlexions:postures.map(posture=>posture.flexion)};
  };
  const measureSkinFK=(hand:typeof hands[number],event:HandMechanicalEvent,pose:ContactSolution,domain:ContactDomain)=>{
    domain.forearm(pose.position,pose.rotation,1);
    hand.digits.forEach(digit=>digit.bones.forEach((bone,joint)=>bone.quaternion.copy(pose.allRotations![digit.number-1][joint])));
    root.updateMatrixWorld(true);const mesh=completeHandSurface(hand);mesh.updateSources();
    const primary=hand.digits[0].surface!.mesh;
    const actualPosition=hand.wrist.getWorldPosition(new Vector3()),skinMatrix=primary.matrixWorld.clone().multiply(primary.bindMatrixInverse);
    const frames=new Map<number,Matrix4[]>([[0,[hand.wrist.matrixWorld.clone()]],[-1,[hand.forearm.matrixWorld.clone()]]]);
    for(const digit of hand.digits)frames.set(digit.number,fingerFrames(digit.kinematics!,hand.wrist.matrixWorld,pose.allRotations![digit.number-1]));
    let maximum=0;const predicted=new Vector3(),actual=new Vector3();
    for(const sample of skins.get(hand)!) {
      skinPoint(sample,frames,predicted,skinMatrix);mesh.getVertexPosition(sample.index,actual).applyMatrix4(mesh.matrixWorld);
      maximum=Math.max(maximum,predicted.distanceTo(actual)*1000);
    }
    if(maximum>.001)throw new Error('Whole-hand FK disagrees with actual GLB skin: '+hand.side+' '+event.time+' '+maximum+'mm');
    const proof={hand:hand.side,time:event.time,events:event.events,contactIDs:event.contactIDs,maxMM:maximum,
      wristResidualMM:actualPosition.distanceTo(pose.position)*1000,skinVertices:skins.get(hand)!.length};
    const previous=skinFKProof.findIndex(value=>value.hand===hand.side&&value.time===event.time);
    if(previous<0)skinFKProof.push(proof);else skinFKProof[previous]=proof;
  };
  const preparationEvents:DiagnosticEndpoints['preparationEvents']=[],preparationAttempts:DiagnosticEndpoints['preparationAttempts']=[];
  const plannedContinuity:DiagnosticEndpoints['plannedContinuity']=[];
  const diagnosticSearch={wristMinY:search.wristMinY??.770,wristRange:search.wristRange,padNormalWeight:search.padNormalWeight??.012,skinSupport:true as const};
  const checkpoint=(stage:DiagnosticEndpoints['stage']):DiagnosticEndpoints=>({
    version:2,kind:'diagnostic-contact-endpoints',stage,hashes,sourceHashes,search:diagnosticSearch,scope:diagnostics.scope,
    elapsedMS:performance.now()-start,wristSeedPolicy:'previous-event',preparationAttempts:[...preparationAttempts],
    searchMode:diagnostics.refinement?'local-refinement':diagnostics.parameterSeed?'parameter-seed':undefined,refinementSource:diagnostics.refinement?.source,
    parameterSeedSource:diagnostics.parameterSeed?{...diagnostics.parameterSeed.source,hashes:diagnostics.parameterSeed.checkpoint.hashes,
      sourceHashes:diagnostics.parameterSeed.checkpoint.sourceHashes}:undefined,
    preparationEvents:[...preparationEvents],plannedContinuity:[...plannedContinuity],
    events:[...allEvents].flatMap(([hand,events])=>events.map(event=>({hand:hand.side,time:event.time,events:event.events,
      occupiedIDs:event.occupiedIDs,contactIDs:event.contactIDs,pose:diagnosticPose(event.pose),candidates:event.candidates?.map(candidate=>({...candidate,parameters:[...candidate.parameters]})),intervalMotion:event.intervalMotion,violations:event.violations}))),
  });
  let lastCheckpoint=-Infinity;
  const saveCheckpoint=(stage:DiagnosticEndpoints['stage'],force=false)=>{
    if(force||performance.now()-lastCheckpoint>=5000){diagnostics.onCheckpoint?.(checkpoint(stage));lastCheckpoint=performance.now();}
  };
  const targetsAt=(hand:typeof hands[number],event:HandMechanicalEvent)=>mechanicalContacts(notes.filter(note=>note.hand===hand.side),event.time,gates,event.contactIDs)
    .map(contact=>({finger:hand.digits.find(digit=>digit.number===contact.finger)!.kinematics!,key:keys.get(contact.midi)!,x:keys.get(contact.midi)!.x,depth:contact.depth}));
  const failureFor=(hand:Hand,event:HandMechanicalEvent,pose:ContactSolution,stage:string):EventPoseDomain=>({
    kind:'event-pose',hand,time:event.time,ids:event.contactIDs,stage,residualMM:pose.maxResidualMM,
    wholeCollisionMM:pose.wholeCollisionMM??0,armReachMM:pose.armReachMM??0,jointAngularSpeed:pose.jointAngularSpeed??0,surfaceCheck:pose.surfaceCheck,
    naturalCost:postureCost(pose),forearmAngle:pose.forearmAngle,fingerFlexions:pose.fingerFlexions,fingerPostureCost:pose.fingerPostureCost});
  const replayCandidate=(hand:typeof hands[number],event:HandMechanicalEvent,candidate:EventPoseCandidate,previous?:ContactEvent)=>{
    const domain=domainFor(hand,event.time,0),kinematics=hand.digits.map(digit=>digit.kinematics!);
    const problem=contactProblem(targetsAt(hand,event),hand.rotation,hand.side==='left',1,{...search,domain},kinematics);
    if(candidate.parameters.length!==problem.bounds.length||candidate.parameters.some((value,index)=>!Number.isFinite(value)
      ||value<problem.bounds[index][0]||value>problem.bounds[index][1]))return undefined;
    let pose:ContactSolution=problem.forward([...candidate.parameters]);
    const inspection=domain.inspect!(pose,1);
    if(witnessesChanged(inspection))pose=problem.forward(pose.parameters);
    pose.surfaceCheck=inspection;
    if(previous) {
      const motion=measureEventMotion(previous.pose,pose,hand.side==='left',event.time-previous.time,previous.occupiedIDs.length===0);
      pose.motionValid=motion.speedValid;pose.jointAngularSpeed=motion.peakFingerRadiansPerWallSecond;
      pose.wristLinearSpeed=motion.peakMetersPerWallSecond;pose.wristAngularSpeed=motion.peakRadiansPerWallSecond;
    }
    return pose;
  };
  const fail=(hand:Hand,event:HandMechanicalEvent,pose:ContactSolution|undefined,previous:ContactEvent|undefined,error:ContactContinuityError):never=>{
    error.context={hand,time:event.time,previousTime:previous?.time??event.time,ids:event.contactIDs,
      previousParameters:[...(previous?.pose.parameters??[])],plannedParameters:[...(pose?.parameters??[])]};
    plannedContinuity.push({hand,time:event.time,previousTime:previous?.time??event.time,previousParameters:[...(previous?.pose.parameters??[])],
      plannedParameters:[...(pose?.parameters??[])],violations:[error.details]});
    saveCheckpoint('events',true);throw error;
  };
  for(const [handIndex,hand]of hands.entries()) {
    if(diagnostics.scope?.hand&&diagnostics.scope.hand!==hand.side)continue;
    const handNotes=notes.filter(note=>note.hand===hand.side),kinematics=hand.digits.map(digit=>digit.kinematics!);
    const arm={origin:origins[handIndex],lengths:hand.lengths},events:ContactEvent[]=[];allEvents.set(hand,events);
    const complete=handMechanicalEvents(handNotes,hand.side,gates);
    const selected=new Set(handNotes.filter(note=>note.time>=(diagnostics.scope?.from??-Infinity)&&note.time<=(diagnostics.scope?.to??Infinity)).map(noteIdentity));
    const boundaries=diagnostics.scope?complete.filter(event=>event.events.some(entry=>selected.has(entry.occurrenceID))):complete;
    if(!handNotes.length) {
      const began=performance.now(),domain=domainFor(hand,0,0),problem=contactProblem([],hand.rotation,hand.side==='left',1,{...search,domain},kinematics);
      let pose=problem.forward([...restWrists[handIndex].position.toArray(),0,0,0,...kinematics.flatMap(()=>[0,0,0,0,0])]) as ContactSolution;
      const inspection=domain.inspect!(pose,1);if(witnessesChanged(inspection))pose=problem.forward(pose.parameters);pose.surfaceCheck=inspection;
      const event:ContactEvent={time:0,events:[],occupiedIDs:[],contactIDs:[],pose};events.push(event);
      preparationEvents.push({hand:hand.side,time:0,events:[],occupiedIDs:[],contactIDs:[],cpuMS:performance.now()-began,residualMM:pose.maxResidualMM});
      if(!contactPoseAccepted(pose))fail(hand.side,event,pose,undefined,new ContactContinuityError(failureFor(hand.side,event,pose,'rest')));
      saveCheckpoint('events');continue;
    }
    const candidates=new Map<number,EventPoseCandidate[]>();
    const retainCandidate=(event:HandMechanicalEvent,source:string,parameters:number[])=>{
      const values=candidates.get(event.time)??[];candidates.set(event.time,values);
      if(!values.some(candidate=>candidate.parameters.length===parameters.length&&candidate.parameters.every((value,index)=>value===parameters[index])))
        values.push({source,parameters:[...parameters]});
    };
    const recordAttempt=(event:HandMechanicalEvent,kind:string,pose:ContactSolution,motion?:ReturnType<typeof measureEventMotion>)=>{
      if(contactPoseAccepted(pose))retainCandidate(event,kind,pose.parameters);
      preparationAttempts.push({hand:hand.side,time:event.time,kind,feasible:feasible(pose),accepted:contactPoseAccepted(pose),naturalCost:postureCost(pose),forearmAngle:pose.forearmAngle,
        fingerFlexions:pose.fingerFlexions,fingerPostureCost:pose.fingerPostureCost,residualMM:pose.maxResidualMM,
        wholeCollisionMM:pose.wholeCollisionMM??0,armReachMM:pose.armReachMM??0,surfaceCheck:pose.surfaceCheck,motion});
    };
    const hasLookahead=(event:HandMechanicalEvent,next:HandMechanicalEvent|undefined)=>Boolean(next
      &&event.occupiedIDs.some(id=>next.contactIDs.includes(id))
      &&targetsAt(hand,next).some(future=>!targetsAt(hand,event).some(current=>current.finger.number===future.finger.number)));
    const solveAt=(event:HandMechanicalEvent,previous:ContactEvent|undefined,seed:ContactSolution|undefined,
      anticipation:HandMechanicalEvent|undefined,kind:string,fixedWrist=false):ContactSolution=>{
      const actual=targetsAt(hand,event),targets=[...actual],domain=domainFor(hand,event.time,0);
      if(anticipation&&event.occupiedIDs.some(id=>anticipation.contactIDs.includes(id))) {
        for(const future of targetsAt(hand,anticipation))if(!targets.some(target=>target.finger.number===future.finger.number))
          targets.push({...future,depth:domain.depths(1).get(future.key.midi)??0});
      }
      const previousScope=previous?{parameters:previous.pose.parameters,seconds:event.time-previous.time,planned:seed?.parameters??previous.pose.parameters,
        actualPosition:previous.pose.actualPosition,actualRotation:previous.pose.actualRotation,
        fingers:previous.pose.allRotations,quintic:true,lift:previous.occupiedIDs.length===0}:undefined;
      const scope:ContactSearch={...search,domain,continuation:Boolean(seed||previous),previous:previousScope};
      const problem=contactProblem(targets,hand.rotation,hand.side==='left',1,scope,kinematics);
      let initial=seed;
      if(initial) {
        const parameters=[...initial.parameters];
        if(previous&&!fixedWrist&&previous.occupiedIDs.length===0&&actual.length&&initial===previous.pose) {
          const before=mechanicalContacts(handNotes,previous.time,gates,previous.contactIDs);
          const shifts=actual.flatMap(target=>{
            const contact=before.find(value=>value.finger===target.finger.number);
            const support=previous.pose.fingers.find(value=>value.number===target.finger.number);
            if(!contact||!support)return [];
            const oldKey=keys.get(contact.midi)!,rest=support.contactRest.toArray() as [number,number,number];
            const mapped:[number,number,number]=[target.key.x+rest[0]-oldKey.x,target.key.top+rest[1]-oldKey.top,rest[2]];
            const depth=target.depth??0,point=keyContact({...target.key,x:mapped[0],contactRest:mapped},depth),projected=new Vector3();
            domain.piano.closestKeyTop(target.key.midi,point,depth,projected);
            return [projected.sub(keyContact({...oldKey,x:rest[0],contactRest:rest},contact.depth))];
          });
          if(shifts.length) {
            const displacement=shifts.reduce((sum,value)=>sum.add(value),new Vector3()).multiplyScalar(1/shifts.length);
            for(let axis=0;axis<3;axis++)parameters[axis]+=displacement.getComponent(axis);
          } else {
            const targets=targetsAt(hand,previous),from=targets.length?targets.reduce((sum,target)=>sum+target.x,0)/targets.length:parameters[0];
            parameters[0]+=actual.reduce((sum,target)=>sum+target.x,0)/actual.length-from;
          }
        }
        initial=problem.forward(parameters.map((value,index)=>clamp(value,...problem.bounds[index] as [number,number])));
        if(scope.previous)scope.previous.planned=[...initial.parameters];
      }
      if(initial)retainCandidate(event,kind+'-input',initial.parameters);
      let result:ContactSolution|undefined;
      if(previous&&!fixedWrist) {
        const continuing=mechanicalContacts(handNotes,previous.time,gates,previous.contactIDs);
        const current=mechanicalContacts(handNotes,event.time,gates,event.contactIDs);
        const transported=transportedContactParameters(previous.pose,continuing,current);
        const consider=(candidate:ContactSolution,label:string)=>{
          const motion=measureEventMotion(previous.pose,candidate,hand.side==='left',event.time-previous.time,previous.occupiedIDs.length===0);
          candidate.motionValid=motion.speedValid;candidate.jointAngularSpeed=motion.peakFingerRadiansPerWallSecond;
          candidate.wristLinearSpeed=motion.peakMetersPerWallSecond;candidate.wristAngularSpeed=motion.peakRadiansPerWallSecond;
          recordAttempt(event,label,candidate,motion);
          if(contactPoseAccepted(candidate))result=candidate;
        };
        if(transported&&transported.every((value,index)=>value>=problem.bounds[index][0]&&value<=problem.bounds[index][1])) {
          let candidate=problem.forward(transported) as ContactSolution;
          const inspection=domain.inspect?.(candidate,1);
          if(inspection&&witnessesChanged(inspection))candidate=problem.forward(transported);
          candidate.surfaceCheck=inspection;
          consider(candidate,'same-contact-transport');
        }
        if(!result&&previous.occupiedIDs.some(id=>event.contactIDs.includes(id))
          &&previous.pose.parameters.slice(0,6).every((value,index)=>value>=problem.bounds[index][0]&&value<=problem.bounds[index][1])) {
          const fixedInitial=problem.forward(previous.pose.parameters);
          consider(solveContactPose(targets,hand.rotation,hand.side==='left',1,previous.pose,scope,fixedInitial,kinematics,arm),'held-fixed-wrist');
        }
      }
      if(!result) {
        if(!initial)initial=solveContactPose(targets,hand.rotation,hand.side==='left',1,undefined,
          {...scope,skinSupport:false,padNormalWeight:0,continuation:false,previous:undefined},undefined,kinematics,arm);
        retainCandidate(event,kind+'-input',initial.parameters);
        result=solveContactPose(targets,hand.rotation,hand.side==='left',1,fixedWrist?seed:undefined,scope,initial,kinematics,arm);
        recordAttempt(event,kind,result);
      }
      const actualResult=(pose:ContactSolution):ContactSolution=>{
        const fingers=pose.fingers.filter(finger=>actual.some(target=>target.finger.number===finger.number));
        return {...pose,fingers,maxResidualMM:Math.max(0,...fingers.map(finger=>finger.residualMM))};
      };
      result=actualResult(result);
      if(previous&&!fixedWrist&&!contactPoseAccepted(result)) {
        const held=previous.occupiedIDs.filter(id=>event.occupiedIDs.includes(id));
        const supported=heldSupportSeedParameters(previous.pose,result,
          mechanicalContacts(handNotes,previous.time,gates,previous.contactIDs),
          mechanicalContacts(handNotes,event.time,gates,event.contactIDs),held);
        if(supported) {
          for(let axis=0;axis<3;axis++)supported[axis]=clamp(supported[axis],...problem.bounds[axis] as [number,number]);
          if(supported.slice(0,3).some((value,index)=>value!==result!.parameters[index])) {
            recordAttempt(event,kind+'-held-support-source',result);
            const candidate=actualResult(solveContactPose(targets,hand.rotation,hand.side==='left',1,undefined,
              scope,problem.forward(supported),kinematics,arm));
            recordAttempt(event,kind+'-held-support',candidate);
            if(contactPoseAccepted(candidate))return candidate;
          }
        }
      }
      return result;
    };
    for(const [index,boundary]of boundaries.entries()) {
      const began=performance.now(),previous=events.at(-1),prior=events.at(-2);
      const source=saved?.checkpoint.events.find(event=>event.hand===hand.side&&event.time===boundary.time
        &&JSON.stringify(event.events)===JSON.stringify(boundary.events)&&JSON.stringify(event.contactIDs)===JSON.stringify(boundary.contactIDs)
        &&JSON.stringify(event.occupiedIDs)===JSON.stringify(boundary.occupiedIDs));
      if(diagnostics.refinement&&!source)throw new Error('Mechanical event refinement changed: '+hand.side+' '+boundary.time);
      let seed=previous?.pose;
      if(source)seed=contactProblem(targetsAt(hand,boundary),hand.rotation,hand.side==='left',1,
        {...search,domain:domainFor(hand,boundary.time,0)},kinematics).forward(source.pose.parameters);
      const upcoming=boundaries.slice(index+1).find(event=>event.events.some(entry=>entry.kind==='attack-start'));
      let pose:ContactSolution;
      try {
        pose=solveAt(boundary,previous,seed,upcoming,previous?'previous-event':source?'parameter-seed':'cold');
        if(!contactPoseAccepted(pose)&&!previous&&source&&!diagnostics.refinement)pose=solveAt(boundary,undefined,undefined,upcoming,'cold-after-seed');
        if(!contactPoseAccepted(pose)&&previous&&previous.occupiedIDs.length===0&&!diagnostics.refinement) {
          const cold=solveAt(boundary,undefined,undefined,upcoming,'cold-free-target');
          if(contactPoseAccepted(cold))pose=solveAt(boundary,previous,cold,upcoming,'cold-free-continuation');
        }
        if(!contactPoseAccepted(pose)&&previous&&!diagnostics.refinement) {
          const contacts=mechanicalContacts(handNotes,boundary.time,gates,boundary.contactIDs);
          const history=events.slice().reverse().find(event=>contactPoseAccepted(event.pose)
            &&JSON.stringify(mechanicalContacts(handNotes,event.time,gates,event.contactIDs))===JSON.stringify(contacts));
          if(history)pose=solveAt(boundary,previous,history.pose,upcoming,'historical-contact-depth');
        }
        if(!contactPoseAccepted(pose)&&hasLookahead(boundary,upcoming))pose=solveAt(boundary,previous,pose,undefined,'current-contacts');
        if(!contactPoseAccepted(pose)&&previous&&hasLookahead(previous,boundary)) {
          const repaired=solveAt(previous,prior,previous.pose,boundary,'preceding-lookahead');
          if(contactPoseAccepted(repaired)) {
            const revised={...previous,pose:repaired},next=solveAt(boundary,revised,pose,upcoming,'repaired-neighbour');
            if(contactPoseAccepted(next)&&!eventMotionViolations(hand.side,revised,{...boundary,pose:next}).violations.length) {
              previous.pose=repaired;pose=next;
              const summary=preparationEvents.find(entry=>entry.hand===hand.side&&entry.time===previous.time);if(summary)summary.residualMM=repaired.maxResidualMM;
            }
          }
        }
      } catch(error) {
        if(error instanceof ContactContinuityError)fail(hand.side,boundary,seed??previous?.pose,previous,error);
        throw error;
      }
      const event:ContactEvent={...boundary,pose,candidates:candidates.get(boundary.time)};
      if(!contactPoseAccepted(pose))tryEventCandidates(event,candidate=>replayCandidate(hand,event,candidate,previous),
        ()=>!previous||!eventMotionViolations(hand.side,previous,event).violations.length);
      pose=event.pose;events.push(event);
      preparationEvents.push({hand:hand.side,time:event.time,events:event.events,occupiedIDs:event.occupiedIDs,contactIDs:event.contactIDs,
        cpuMS:performance.now()-began,residualMM:pose.maxResidualMM});
      if(!contactPoseAccepted(pose))fail(hand.side,event,pose,previous,new ContactContinuityError(failureFor(hand.side,event,pose,'event-solve')));
      if(previous) {
        const {motion,violations}=eventMotionViolations(hand.side,previous,event);event.intervalMotion=motion;event.violations=violations;
        if(violations.length)fail(hand.side,event,pose,previous,new ContactContinuityError(violations[0]));
      }
      console.info('Prepared mechanical event',hand.side,event.time,event.events.map(entry=>entry.kind).join(','),(performance.now()-began).toFixed(1)+'ms',pose.maxResidualMM.toFixed(3)+'mm');
      saveCheckpoint('events');
    }
  }
  if(![...allEvents.values()].some(events=>events.length))throw new Error('No selected mechanical events.');
  const trajectories=hands.map((hand,index)=>allEvents.get(hand)?.length?handTrajectory(hand,allEvents.get(hand)!,true):(_time:number)=>restWrists[index]);
  referenceAt=time=>trajectories.map(sample=>sample(time));
  for(const [hand,events]of allEvents)for(const [index,event]of events.entries()) {
    const previous=events[index-1],kinematics=hand.digits.map(digit=>digit.kinematics!),domain=domainFor(hand,event.time,0);
    const targets=targetsAt(hand,event),problem=contactProblem(targets,hand.rotation,hand.side==='left',1,{...search,domain},kinematics);
    let pose:ContactSolution=problem.forward(event.pose.parameters),inspection=domain.inspect!(pose,1);
    if(witnessesChanged(inspection))pose=problem.forward(pose.parameters);pose.surfaceCheck=inspection;
    const invalidMotion=previous&&eventMotionViolations(hand.side,previous,{...event,pose}).violations.length;
    if(!contactPoseAccepted(pose)||invalidMotion) {
      const scope:ContactSearch={...search,domain,continuation:true,previous:previous?{parameters:previous.pose.parameters,
        seconds:event.time-previous.time,planned:pose.parameters,actualPosition:previous.pose.actualPosition,actualRotation:previous.pose.actualRotation,
        fingers:previous.pose.allRotations,quintic:true,lift:previous.occupiedIDs.length===0}:undefined};
      const fixedWrist=pose.parameters.slice(0,6);
      try {pose=solveContactPose(targets,hand.rotation,hand.side==='left',1,pose,scope,pose,kinematics,{origin:origins[hands.indexOf(hand)],lengths:hand.lengths});}
      catch(error){if(error instanceof ContactContinuityError)fail(hand.side,event,pose,previous,error);throw error;}
      if(fixedWrist.some((value,index)=>value!==pose.parameters[index]))throw new Error('Paired contact correction changed its fixed requested wrist.');
      preparationAttempts.push({hand:hand.side,time:event.time,kind:'paired-replay',feasible:feasible(pose),accepted:contactPoseAccepted(pose),naturalCost:postureCost(pose),forearmAngle:pose.forearmAngle,
        fingerFlexions:pose.fingerFlexions,fingerPostureCost:pose.fingerPostureCost,residualMM:pose.maxResidualMM,
        wholeCollisionMM:pose.wholeCollisionMM??0,armReachMM:pose.armReachMM??0,surfaceCheck:pose.surfaceCheck});
    }
    event.pose=pose;
    if(!contactPoseAccepted(pose)||previous&&eventMotionViolations(hand.side,previous,event).violations.length) {
      // ponytail: 此轮保持已联合规划的腕轨迹；改变腕部须联合重算对侧身体域和已烘焙轨迹。
      const wrist=pose.parameters.slice(0,6);
      tryEventCandidates(event,candidate=>candidate.parameters.slice(0,6).every((value,index)=>value===wrist[index])
        ?replayCandidate(hand,event,candidate,previous):undefined,
        ()=>!previous||!eventMotionViolations(hand.side,previous,event).violations.length);
      pose=event.pose;
    }
    if(!contactPoseAccepted(pose))fail(hand.side,event,pose,previous,new ContactContinuityError(failureFor(hand.side,event,pose,'paired-replay')));
    if(previous) {
      const {motion,violations}=eventMotionViolations(hand.side,previous,event);event.intervalMotion=motion;event.violations=violations;
      if(violations.length)fail(hand.side,event,pose,previous,new ContactContinuityError(violations[0]));
    }
    measureSkinFK(hand,event,pose,domain);
  }
  for(const [hand,events]of allEvents)if(events.length)handTrajectory(hand,events);
  saveCheckpoint('endpoints',true);
  if(diagnostics.endpointsOnly)return checkpoint('endpoints');
  const output:PreparedRecital['hands']=[],preparationFailures:PreparedRecital['preparationFailures']=[];
  const bakes=new Map<typeof hands[number],ReturnType<typeof bakeHandFrames>>();
  const pairedTimes=[...new Set([...allEvents.values()].flatMap(events=>events.map(event=>event.time)))];
  for(const hand of hands) {
    const events=allEvents.get(hand)!;
    const baked=bakeHandFrames(hand,notes.filter(note=>note.hand===hand.side),events,piece.duration,search,time=>domainFor(hand,time,0),gates,pairedTimes,(frame,interval)=>inspectFrame(hand,frame,interval));
    bakes.set(hand,baked);
    output.push({side:hand.side,frames:baked.frames,
      track:events.map(event=>({time:event.time,position:event.pose.position.toArray(),rotation:event.pose.rotation.toArray(),yaw:event.pose.yaw})),
      digits:hand.digits.map(digit=>({number:digit.number,normalLocal:digit.normalLocal.toArray(),surface:{mesh:digit.surface!.mesh.name,index:digit.surface!.index}}))});
  }
  // The shared torso consumes both wrists. A per-hand construction is provisional until both actual baked tracks replay together.
  const actualFrames=new Map(hands.map(hand=>[hand,bakes.get(hand)!.nodes.map(node=>node.frame)]));
  pairedFramesAt=time=>hands.map(hand=>interpolateHandFrame(handFrameInterval(actualFrames.get(hand)!,time),time));
  referenceAt=pairedFramesAt;
  const pairedBakedTimes=[...new Set([...actualFrames.values()].flatMap(frames=>frames.map(frame=>frame.time)))].sort((a,b)=>a-b);
  for(const hand of hands) {
    const baked=bakes.get(hand)!,frames=actualFrames.get(hand)!,handNotes=notes.filter(note=>note.hand===hand.side),kinematics=hand.digits.map(digit=>digit.kinematics!);
    const preferredTimes=[...new Set([...frameTimes(handNotes,allEvents.get(hand)!,piece.duration,gates,pairedTimes),...pairedBakedTimes])].sort((a,b)=>a-b);
    for(const node of baked.nodes) {
      const active=mechanicalContacts(handNotes,node.time,gates),targets=active.map(contact=>({finger:kinematics.find(finger=>finger.number===contact.finger)!,key:keys.get(contact.midi)!,x:keys.get(contact.midi)!.x,depth:contact.depth}));
      const domain=domainFor(hand,node.time,0),problem=contactProblem(targets,hand.rotation,hand.side==='left',1,{...search,domain},kinematics);
      let pose:ContactSolution=problem.forward(node.pose.parameters),surface=domain.inspect!(pose,1);
      if(witnessesChanged(surface))pose=problem.forward(pose.parameters);pose.surfaceCheck=surface;
      const interval=handFrameInterval(frames,node.time),frame=interpolateHandFrame(interval,node.time),inspection=inspectFrame(hand,frame,interval);
      if(!contactPoseAccepted(pose)||inspection.failures.length)throw new ContactContinuityError({kind:'baked-frame',hand:hand.side,time:node.time,previousTime:interval.left.time,
        ids:active.flatMap(contact=>contact.ids),stage:'paired-runtime',pose:diagnosticPose(pose),frame:storedHandFrame(frame),inspection});
      const event=allEvents.get(hand)!.find(event=>event.time===node.time);
      if(event)measureSkinFK(hand,event,pose,domain);
    }
    for(let i=1;i<frames.length;i++) {
      const interval=inspectBakedInterval(frames[i-1],frames[i],(frame,sample)=>inspectFrame(hand,frame,sample),preferredTimes);
      if(interval.failures.length)throw new ContactContinuityError({kind:'baked-frame',hand:hand.side,time:interval.time??frames[i].time,previousTime:frames[i-1].time,
        ids:mechanicalContacts(handNotes,interval.time??frames[i].time,gates).flatMap(contact=>contact.ids),stage:'paired-runtime',interval,inspection:interval.inspection});
    }
  }
  return {version:3,motionContract:wristMotionContract,hashes,sourceHashes,preparationMS:performance.now()-start,preparationFailures,preparationEvents,
    collisionDomain:{...collision.evidence,surfaceEvidence,skinFKProofKind:'selected-mechanical-events',skinFKProof,handSkinVertices:hands.map(hand=>({hand:hand.side,count:skins.get(hand)!.length}))},
    search:diagnosticSearch,hands:output};
}

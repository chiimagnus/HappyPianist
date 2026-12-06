import { MathUtils, Object3D, Quaternion, type SkinnedMesh } from 'three';
import type { Piece } from '../music.ts';

// Extracted from the whole-body solver's existing CompletePerformerPose replay implementation.
type V3=[number,number,number];
type Q4=[number,number,number,number];
export interface JointTransform {position:V3;rotation:Q4;scale:V3;}
export interface CompletePerformerFrame {
  time:number; joints:JointTransform[]; morphs:number[][];
}
export interface PerformerFrameBinding {
  joints:{name:string;parent:string|null;rest:JointTransform}[];
  morphs:{mesh:string;names:string[]}[];
}
const vector=(v:unknown,n:number):v is number[]=>Array.isArray(v)&&v.length===n&&v.every(Number.isFinite);
const quaternion=(v:unknown):v is Q4=>vector(v,4)&&Math.abs(v.reduce((s,x)=>s+x*x,0)-1)<.001;
const transform=(n:Object3D):JointTransform=>({position:n.position.toArray() as V3,rotation:n.quaternion.toArray() as Q4,scale:n.scale.toArray() as V3});
/** Full local transforms are the sole replay authority. No IK, expression or foot correction runs after sampling. */
export class CompletePerformerPose {
  readonly binding:PerformerFrameBinding;
  readonly joints:Object3D[];
  readonly morphMeshes:SkinnedMesh[];
  readonly root:Object3D;
  constructor(root:Object3D,jointNames:readonly string[]) {
    this.root=root;
    if(!jointNames.length||new Set(jointNames).size!==jointNames.length)throw Error('Complete pose needs unique rig joint names.');
    const names=new Map<string,Object3D[]>();
    root.traverse(n=>{const own=names.get(n.name)??[];own.push(n);names.set(n.name,own);});
    this.joints=jointNames.map(name=>{const found=names.get(name);if(found?.length!==1)throw Error('Missing or ambiguous rig joint: '+name);return found[0];});
    if(this.joints.some(n=>!(n as any).isBone))throw Error('Rig names must identify actual bones.');
    const included=new Set(this.joints),allBones=new Set<Object3D>();
    root.traverse(n=>{const mesh=n as SkinnedMesh;if(mesh.isSkinnedMesh)for(const bone of mesh.skeleton.bones)allBones.add(bone);});
    if(allBones.size!==included.size||[...allBones].some(b=>!included.has(b)))throw Error('Complete pose must cover every skin joint exactly.');
    this.morphMeshes=[];
    root.traverse(n=>{const mesh=n as SkinnedMesh;if(mesh.isMesh&&mesh.morphTargetDictionary&&mesh.morphTargetInfluences?.length)this.morphMeshes.push(mesh);});
    this.morphMeshes.sort((a,b)=>a.name.localeCompare(b.name));
    if(new Set(this.morphMeshes.map(m=>m.name)).size!==this.morphMeshes.length)throw Error('Morph primitive names must be unique.');
    this.binding={joints:this.joints.map(n=>({name:n.name,parent:included.has(n.parent!)?n.parent!.name:null,rest:transform(n)})),
      morphs:this.morphMeshes.map(m=>({mesh:m.name,names:Object.entries(m.morphTargetDictionary!).sort((a,b)=>a[1]-b[1]).map(([name])=>name)}))};
  }
  capture(time:number):CompletePerformerFrame {
    const frame={time,joints:this.joints.map(transform),morphs:this.morphMeshes.map(m=>[...m.morphTargetInfluences!])};
    this.validate(frame);return frame;
  }
  validate(frame:CompletePerformerFrame) {
    if(!Number.isFinite(frame.time)||!Array.isArray(frame.joints)||frame.joints.length!==this.joints.length
      ||!Array.isArray(frame.morphs)||frame.morphs.length!==this.morphMeshes.length)throw Error('Incomplete performer frame.');
    frame.joints.forEach((v,i)=>{
      if(!v||!vector(v.position,3)||!quaternion(v.rotation)||!vector(v.scale,3)||v.scale.some(x=>x<=0))throw Error('Invalid performer joint transform.');
      const rest=this.binding.joints[i].rest;
      if(v.scale.some((x,a)=>x!==rest.scale[a]))throw Error('A motion frame cannot change authored bone scale.');
      if(this.binding.joints[i].parent!==null&&this.binding.joints[i].name!=='pelvis'&&v.position.some((x,a)=>x!==rest.position[a]))
        throw Error('A motion frame cannot change authored bone offsets.');
    });
    frame.morphs.forEach((row,i)=>{if(!vector(row,this.binding.morphs[i].names.length))throw Error('Incomplete performer morph frame.');});
  }
  apply(frame:CompletePerformerFrame) {
    this.validate(frame); // Preflight the complete transaction before touching a joint.
    frame.joints.forEach((v,i)=>{this.joints[i].position.fromArray(v.position);this.joints[i].quaternion.fromArray(v.rotation);this.joints[i].scale.fromArray(v.scale);});
    frame.morphs.forEach((row,i)=>{row.forEach((v,j)=>this.morphMeshes[i].morphTargetInfluences![j]=v);});
    this.root.updateMatrixWorld(true);
  }
  interpolate(a:CompletePerformerFrame,b:CompletePerformerFrame,time:number):CompletePerformerFrame {
    this.validate(a);this.validate(b);
    if(!Number.isFinite(time)||!(b.time>a.time)||time<a.time||time>b.time)throw Error('Invalid complete-frame interval.');
    // Three's small-angle slerp normalises even at t=0/1; stored endpoint TRS remains authoritative.
    if(time===a.time||time===b.time){const frame=time===a.time?a:b;return {time,joints:structuredClone(frame.joints),morphs:structuredClone(frame.morphs)};}
    const u=(time-a.time)/(b.time-a.time);
    return {time,joints:a.joints.map((v,i)=>({position:v.position.map((x,k)=>x===b.joints[i].position[k]?x:MathUtils.lerp(x,b.joints[i].position[k],u)) as V3,
      rotation:new Quaternion().fromArray(v.rotation).slerp(new Quaternion().fromArray(b.joints[i].rotation),u).toArray() as Q4,
      scale:[...v.scale] as V3})),morphs:a.morphs.map((row,i)=>row.map((v,j)=>MathUtils.lerp(v,b.morphs[i][j],u)))};
  }
  sample(frames:readonly CompletePerformerFrame[],time:number) {
    if(!frames.length||!Number.isFinite(time))throw Error('Missing complete trajectory or invalid music time.');
    for(let i=0;i<frames.length;i++){this.validate(frames[i]);if(i&&frames[i].time<=frames[i-1].time)throw Error('Complete-frame times must increase.');}
    if(time<=frames[0].time)return this.apply(frames[0]);
    if(time>=frames.at(-1)!.time)return this.apply(frames.at(-1)!);
    let low=1,high=frames.length-1;
    while(low<high){const mid=(low+high)>>1;if(frames[mid].time<time)low=mid+1;else high=mid;}
    this.apply(this.interpolate(frames[low-1],frames[low],time));
  }
}

export interface SolverStudy {
  kind: 'whole-body-study';
  label: string;
  hashes: { performer: string; rig: string; piano: string; geometry: string; performance: string };
  range: [number, number];
  binding: PerformerFrameBinding;
  frames: CompletePerformerFrame[];
  piece: Piece;
  source: { report: string; sha256: string; evaluations: number; contactMM: number; pianoMM: number; passesCollocation: boolean };
}

/** Replays no motion: inspect the actual currently posed GLB skin and key meshes.
 * Construct in bind pose, then apply SSR poses or captured browser matrices before evaluate().
 */
import { Euler, Matrix3, Matrix4, Quaternion, Raycaster, Triangle, Vector3, type Object3D, type SkinnedMesh } from 'three';
import { PianoCollision } from '../../src/scene/pianoCollision.ts';
import { PianoSurfaceReviewer } from './piano-surface-review.ts';
import type { ContactNote, HandRig, Key } from '../../src/scene/motion.ts';

export interface FrameContactRequest {
  note:ContactNote;depth:number;active:boolean;target?:Vector3;surfaceIndex?:number;
}
export interface HandFrameReviewOptions {
  piano:Object3D;geometry:{keys:Key[]};hands:HandRig[];
  rest:ReadonlyMap<Object3D,{q:Quaternion;p?:Vector3}>;
}
const handFaces=new WeakMap<SkinnedMesh,{indices:number[];weld:string[];finger:number}[]>();
export function actualFingerIntersections(mesh:SkinnedMesh) {
  let faces=handFaces.get(mesh);
  const attrs=mesh.geometry.attributes,index=mesh.geometry.index!;
  if(!faces) {
    const fingerNames=['thumb','index','middle','ring','little'];
    const weld=Array.from({length:attrs.position.count},(_,i)=>[attrs.position.getX(i),attrs.position.getY(i),attrs.position.getZ(i)]
      .map(value=>Math.round(value*1e6)).join(','));
    faces=[];
    for(let i=0;i<index.count;i+=3) {
      const indices=[index.getX(i),index.getX(i+1),index.getX(i+2)],weights=[0,0,0,0,0];
      for(const vertex of indices)for(let channel=0;channel<4;channel++){
        const bone=mesh.skeleton.bones[attrs.skinIndex.getComponent(vertex,channel)]?.name??'';
        const finger=fingerNames.findIndex(name=>bone.startsWith(name+'_'));
        if(finger>=0)weights[finger]+=attrs.skinWeight.getComponent(vertex,channel);
      }
      const maximum=Math.max(...weights);
      if(maximum>1.5)faces.push({indices,weld:indices.map(i=>weld[i]),finger:weights.indexOf(maximum)});
    }
    handFaces.set(mesh,faces);
  }
  mesh.skeleton.update();
  const vertices=Array.from({length:attrs.position.count},(_,i)=>mesh.getVertexPosition(i,new Vector3()).applyMatrix4(mesh.matrixWorld));
  const boxes=faces.map(face=>{
    const p=face.indices.map(i=>vertices[i]);
    return {min:new Vector3(Math.min(...p.map(v=>v.x)),Math.min(...p.map(v=>v.y)),Math.min(...p.map(v=>v.z))),
      max:new Vector3(Math.max(...p.map(v=>v.x)),Math.max(...p.map(v=>v.y)),Math.max(...p.map(v=>v.z)))};
  });
  const grid=new Map<string,number[]>(),tested=new Set<string>(),hits:any[]=[];
  const intersections=(a:number,b:number)=>{
    const first=faces![a].indices.map(i=>vertices[i]),second=faces![b].indices.map(i=>vertices[i]),points:Vector3[]=[];
    const edges=(from:Vector3[],to:Vector3[])=>{
      const triangle=new Triangle(to[0],to[1],to[2]),normal=triangle.getNormal(new Vector3());
      for(let i=0;i<3;i++){
        const p=from[i],q=from[(i+1)%3],d1=p.clone().sub(to[0]).dot(normal),d2=q.clone().sub(to[0]).dot(normal);
        if(Math.abs(d1-d2)<1e-10||d1*d2>1e-15)continue;
        const t=d1/(d1-d2);if(t<0||t>1)continue;
        const point=p.clone().lerp(q,t);
        if(triangle.containsPoint(point)&&!points.some(other=>other.distanceTo(point)<1e-7))points.push(point);
      }
    };
    edges(first,second);edges(second,first);
    let length=0;for(const p of points)for(const q of points)length=Math.max(length,p.distanceTo(q));
    return {length,points};
  };
  for(let i=0;i<faces.length;i++){
    const box=boxes[i],low=box.min.clone().divideScalar(.012).floor(),high=box.max.clone().divideScalar(.012).floor();
    for(let x=low.x;x<=high.x;x++)for(let y=low.y;y<=high.y;y++)for(let z=low.z;z<=high.z;z++){
      const cell=x+','+y+','+z,prior=grid.get(cell)??[];
      for(const j of prior){
        if(faces[i].finger===faces[j].finger||faces[i].weld.some(value=>faces[j].weld.includes(value)))continue;
        const pair=j+':'+i;if(tested.has(pair))continue;tested.add(pair);
        const other=boxes[j];
        if(box.min.x>other.max.x||box.max.x<other.min.x||box.min.y>other.max.y||box.max.y<other.min.y||box.min.z>other.max.z||box.max.z<other.min.z)continue;
        const crossing=intersections(i,j);
        if(crossing.length>.00005)hits.push({a:faces[i].indices,b:faces[j].indices,fingers:[faces[i].finger+1,faces[j].finger+1],
          lineMM:crossing.length*1000,points:crossing.points.map(point=>point.toArray())});
      }
      prior.push(i);grid.set(cell,prior);
    }
  }
  return {pairs:hits.length,maxLineMM:Math.max(0,...hits.map(hit=>hit.lineMM)),worst:hits.sort((a,b)=>b.lineMM-a.lineMM).slice(0,4),
    scope:'Noncoplanar intersections between different dominant-finger surface triangles; welded adjacent triangles excluded. Not a penetration-depth measurement.'};
}

export const measurementDefinitions={
  finiteCapVolarGapMM:'Signed vertical separation from a rigid distal volar-skin vertex to an actual finite key-cap triangle; positive is air. Minimum absolute witness among classified volar vertices with a downward world normal. Not the global Euclidean distance between surfaces.',
  targetToSurfaceMM:'Euclidean distance from the planned contact target to actual skinned distal triangles; a target-fit diagnostic, not by itself valid volar contact.',
  targetToPickedSkinMM:'Euclidean residual of an explicitly supplied skin vertex against the planned target; null without a discrete witness for this frame. Actual rolling contact is measured separately by finiteCapVolarGapMM.',
  maximumPositivePenetrationMM:'Maximum upward exit depth of every actual hand-skin vertex inside the complete closed piano mesh domain, including depths below 0.5 mm. No palm, MCP, wrist, height or target-key proximity exclusion. This point test alone does not prove that skin edges or faces are outside.',
  fullHandCollisionCount:'Number of actual hand-skin vertices whose deepest piano intersection exceeds 0.5 mm. A zero count does not mean geometric penetration is exactly zero.',
  selfIntersections:'Noncoplanar crossing lines between nonadjacent triangles assigned to different fingers; line length is not penetration depth.',
  pianoSurfaceIntersections:'All exported hand triangles against the complete piano triangle domain, testing edges in both directions. Coplanar overlap, tangent contact, crossing lines and sampled actual interior depths are reported separately; no continuous maximum-depth bound is claimed.',
  wristRelativeToForearm:'Bind-relative rotation currentLocal * inverse(bindLocal), expressed in the forearm parent frame. Axial twist uses the actual scale-adjusted elbow-to-wrist axis in that frame; undefined 180-degree swing is reported as null. These rig angles are not anatomical certification.',
  temporal:'Actual sampled world wrist displacement/angular change and local bone quaternion changes. Rates are measured against playback wall seconds at 120 Hz, with exact mechanical boundaries and baked knot probes added. They are descriptive, not medical limits.',
};

export class HandFrameReviewer {
  private piano:Object3D;
  private geometry:{keys:Key[]};
  private hands:HandRig[];
  private rest:HandFrameReviewOptions['rest'];
  private restBoneRotations=new Map<Object3D,Quaternion>();
  private keyByMidi:Map<number,Key>;
  private keyNodes:Map<number,Object3D>;
  private supportPatches=new Map<any,{index:number;normal:Vector3}[]>();
  private collision:PianoCollision;
  private pianoSurface:PianoSurfaceReviewer;
  private keyRestInverse=new Map<number,Matrix4>();
  constructor({piano,geometry,hands,rest}:HandFrameReviewOptions) {
    this.piano=piano;this.geometry=geometry;this.hands=hands;this.rest=rest;
    this.collision=new PianoCollision(piano,geometry.keys);
    this.pianoSurface=new PianoSurfaceReviewer(piano,geometry.keys);
    this.keyByMidi=new Map(geometry.keys.map(key=>[key.midi,key]));
    this.keyNodes=new Map(geometry.keys.map(key=>{
      const node=piano.getObjectByName(key.node);if(!node)throw new Error('Missing actual piano key '+key.node);
      const rest=node.matrixWorld.clone(),expected=new Matrix4().makeTranslation(...key.pivot as [number,number,number]);
      if(rest.elements.some((value,index)=>Math.abs(value-expected.elements[index])>1e-6))throw new Error('Piano key bind transform violates the shared geometry: '+key.node);
      this.keyRestInverse.set(key.midi,rest.invert());
      return [key.midi,node];
    }));
    for(const hand of hands)for(const digit of hand.digits) {
      if(!digit.surface)throw new Error('Bind the actual exported hand surface before constructing its reviewer.');
      for(const bone of digit.bones)this.restBoneRotations.set(bone,bone.getWorldQuaternion(new Quaternion()));
    }
    for(const hand of this.hands)for(const digit of hand.digits) {
      const mesh=digit.surface!.mesh as SkinnedMesh,attrs=mesh.geometry.attributes;
      mesh.skeleton.update();
      const distal=mesh.skeleton.bones.findIndex(bone=>bone===digit.bones[2]);
      const inverse=digit.bones[2].getWorldQuaternion(new Quaternion()).invert();
      const normalMatrix=new Matrix3().getNormalMatrix(mesh.matrixWorld);
      const selected=[];
      for(let index=0;index<attrs.position.count;index++) {
        let weight=0;
        for(let channel=0;channel<4;channel++)if(attrs.skinIndex.getComponent(index,channel)===distal)
          weight+=attrs.skinWeight.getComponent(index,channel);
        if(weight<.99999)continue;
        const local=digit.bones[2].worldToLocal(mesh.getVertexPosition(index,new Vector3()).applyMatrix4(mesh.matrixWorld));
        const normal=new Vector3().fromBufferAttribute(attrs.normal,index).applyNormalMatrix(normalMatrix).applyQuaternion(inverse);
        if(local.y>digit.padLocal.y-.012&&local.z<.001&&(normal.z<-.3||normal.y>.55&&normal.z<.25))selected.push({index,normal});
      }
      this.supportPatches.set(digit,selected);
    }
  }
  evaluate(side:'left'|'right',requests:FrameContactRequest[]) {
    const hand=this.hands.find(hand=>hand.side===side);
    if(!hand)throw new Error('Unbound hand '+side);
      const digits = requests.map(({note:entry,depth:entryDepth,active,target,surfaceIndex}) => {
        const digit = hand.digits.find((value: any) => value.number === entry.finger);
        if(!digit)throw new Error('Unbound contact finger: '+(entry.occurrenceID??entry.id));
        const pad = digit.pad.getWorldPosition(new Vector3());
        const mesh = digit.surface!.mesh as SkinnedMesh; mesh.skeleton.update();
        const attrs = mesh.geometry.attributes, indices = mesh.geometry.index!;
        const distal = mesh.skeleton.bones.findIndex((bone)=>bone===digit.bones[2]);
        const affected = (index: number) => [0,1,2,3].some((component) =>
          attrs.skinIndex.getComponent(index, component) === distal && attrs.skinWeight.getComponent(index, component) > .2);
        const a = new Vector3(), b = new Vector3(), c = new Vector3(), point = new Vector3(), triangle = new Triangle();
        let surfaceMM:number|null = target?Infinity:null;
        if(target)for (let index=0; index<indices.count; index+=3) {
          const face = [indices.getX(index),indices.getX(index+1),indices.getX(index+2)];
          if (!face.some(affected)) continue;
          mesh.getVertexPosition(face[0],a).applyMatrix4(mesh.matrixWorld);
          mesh.getVertexPosition(face[1],b).applyMatrix4(mesh.matrixWorld);
          mesh.getVertexPosition(face[2],c).applyMatrix4(mesh.matrixWorld);
          triangle.set(a,b,c).closestPointToPoint(target,point);
          surfaceMM = Math.min(surfaceMM!, point.distanceTo(target)*1000);
        }
        const supportIndex=surfaceIndex??null;
        const support=supportIndex===null?null:mesh.getVertexPosition(supportIndex,new Vector3()).applyMatrix4(mesh.matrixWorld);
        const sourceSupportNormal=supportIndex===null?null:new Vector3().fromBufferAttribute(attrs.normal,supportIndex)
          .applyNormalMatrix(new Matrix3().getNormalMatrix(mesh.matrixWorld))
          .applyQuaternion(this.restBoneRotations.get(digit.bones[2])!.clone().invert());
        const ownRay=new Raycaster(),ownKey=this.keyByMidi.get(entry.midi)!,ownNode=this.keyNodes.get(entry.midi)!;
        let contact:any=null;
        for(const candidate of this.supportPatches.get(digit)??[]) {
          const actual=mesh.getVertexPosition(candidate.index,new Vector3()).applyMatrix4(mesh.matrixWorld);
          const normal=candidate.normal.clone().applyQuaternion(digit.bones[2].getWorldQuaternion(new Quaternion()));
          if(normal.y>-.2)continue;
          const local=ownNode.worldToLocal(actual.clone());
          if(Math.abs(local.x)>ownKey.width*.5||local.z < -ownKey.pivot[2]||local.z>ownKey.front-ownKey.pivot[2])continue;
          ownRay.set(actual.clone().add(new Vector3(0,.08,0)),new Vector3(0,-1,0));ownRay.near=0;ownRay.far=.14;
          const hit=ownRay.intersectObject(ownNode,true)[0];
          if(!hit)continue;
          const gap=(actual.y-hit.point.y)*1000;
          if(!contact||Math.abs(gap)<Math.abs(contact.gapMM))contact={index:candidate.index,gapMM:gap,
            point:actual.toArray(),cap:hit.point.toArray(),normal:normal.toArray()};
        }
        return { id:entry.occurrenceID??entry.id,midi:entry.midi,finger:entry.finger,target:target?.toArray()??null,supportIndex,realCapContact:contact,active,depth:entryDepth,
          supportResidualMM:target&&support?support.distanceTo(target)*1000:null,
          supportPosition:support?.toArray()??null,
          supportLocalNormal:sourceSupportNormal?.toArray()??null,
          supportWorldNormal:sourceSupportNormal?.clone().applyQuaternion(digit.bones[2].getWorldQuaternion(new Quaternion())).toArray()??null,
          joints:digit.bones.map((bone:Object3D)=>bone.getWorldPosition(new Vector3()).toArray()),
          sourcePadResidualMM:target?pad.distanceTo(target)*1000:null,actualSurfaceMM:surfaceMM,
          lengthsMM:digit.lengths.map((value:number)=>value*1000),
          normalWorld:digit.normalLocal.clone().applyQuaternion(digit.bones[2].getWorldQuaternion(new Quaternion())).toArray(),
          deltaZYX:digit.bones.map((bone:Object3D)=>new Euler().setFromQuaternion(
            this.rest.get(bone)!.q.clone().invert().multiply(bone.quaternion),'ZYX').toArray()),
        };
      });
      const depths=new Map<number,number>(),relative=new Matrix4(),expected=new Matrix4();
      for(const key of this.geometry.keys) {
        relative.copy(this.keyRestInverse.get(key.midi)!).multiply(this.keyNodes.get(key.midi)!.matrixWorld);
        const angle=Math.atan2(relative.elements[6],relative.elements[5]),depth=angle/key.maxAngle;
        expected.makeRotationX(angle);
        if(depth<-.0001||depth>1.0001||relative.elements.some((value,index)=>Math.abs(value-expected.elements[index])>1e-5))
          throw new Error('Observed key transform is not a valid shared-axis depression: '+key.node);
        depths.set(key.midi,Math.max(0,Math.min(1,depth)));
      }
      const fullHandCollisions:any[]=[];let maximumPositivePenetrationMM=0;
      const mesh=hand.digits[0].surface!.mesh,point=new Vector3();mesh.skeleton.update();
      for(let index=0;index<mesh.geometry.attributes.position.count;index++) {
        mesh.getVertexPosition(index,point).applyMatrix4(mesh.matrixWorld);
        const hit=this.collision.penetration(point,depths),depthMM=hit.depth*1000;
        maximumPositivePenetrationMM=Math.max(maximumPositivePenetrationMM,depthMM);
        if(depthMM>.5)fullHandCollisions.push({mesh:mesh.name,index,kind:hit.midi<0?'case':'key',midi:hit.midi,depthMM,point:point.toArray(),
          influences:[0,1,2,3].map(component=>({bone:mesh.skeleton.bones[mesh.geometry.attributes.skinIndex.getComponent(index,component)]?.name,
            weight:mesh.geometry.attributes.skinWeight.getComponent(index,component)})).filter(entry=>entry.weight>0)});
      }
      const wristDelta=hand.wrist.quaternion.clone().multiply(this.rest.get(hand.wrist)!.q.clone().invert()).normalize();
      const forearmAxis=hand.wrist.position.clone().multiply(hand.forearm.scale).normalize();
      const axial=wristDelta.x*forearmAxis.x+wristDelta.y*forearmAxis.y+wristDelta.z*forearmAxis.z;
      return {hand:hand.side,pianoSurfaceIntersections:this.pianoSurface.inspect(mesh,point=>this.collision.penetration(point,depths)), selfIntersections:actualFingerIntersections(hand.digits[0].surface!.mesh), fullHandCollisionCount:fullHandCollisions.length,maximumPositivePenetrationMM,
        wristRelativeToForearm:{frame:'forearm-parent',forearmAxis:forearmAxis.toArray(),bindRelativeZYX:new Euler().setFromQuaternion(wristDelta,'ZYX').toArray(),
          angleDegrees:2*Math.acos(Math.min(1,Math.abs(wristDelta.w)))*180/Math.PI,
          swingDegrees:forearmAxis.angleTo(forearmAxis.clone().applyQuaternion(wristDelta))*180/Math.PI,
          twistDegrees:axial*axial+wristDelta.w*wristDelta.w<1e-14?null:(2*Math.atan2(axial,wristDelta.w)*180/Math.PI+540)%360-180,
          actualAxisDegrees:hand.wrist.getWorldPosition(new Vector3()).sub(hand.forearm.getWorldPosition(new Vector3()))
            .normalize().angleTo(new Vector3(0,1,0).applyQuaternion(hand.wrist.getWorldQuaternion(new Quaternion())))*180/Math.PI },
        elbow:hand.forearm.getWorldPosition(new Vector3()).toArray(),
        caseCollisionCount:fullHandCollisions.filter((hit)=>hit.kind==='case').length,
        worstFullHandCollisions:fullHandCollisions.sort((a,b)=>b.depthMM-a.depthMM).slice(0,8),
        wrist:hand.wrist.getWorldPosition(new Vector3()).toArray(),
        wristYXZ:new Euler().setFromQuaternion(hand.wrist.getWorldQuaternion(new Quaternion())
          .multiply(hand.rotation.clone().invert()),'YXZ').toArray(), digits};
  }
}

export function assessmentFailures(row:ReturnType<HandFrameReviewer['evaluate']>) {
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

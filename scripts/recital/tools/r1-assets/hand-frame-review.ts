/** Replays no motion: inspect the actual currently posed GLB skin and key meshes.
 * Construct in bind pose, then apply SSR poses or captured browser matrices before evaluate().
 */
import { Euler, Matrix3, Matrix4, Mesh, Quaternion, Raycaster, Triangle, Vector3, type Object3D, type SkinnedMesh } from 'three';
import {PianoCollision,pianoContactLimitMM} from '../../src/scene/pianoCollision.ts';
import { PianoSurfaceReviewer } from './piano-surface-review.ts';
import type { ContactNote, HandRig, Key } from '../../src/scene/motion.ts';

export interface FrameContactRequest {
  note:ContactNote;depth:number;active:boolean;target?:Vector3;surfaceIndex?:number;
}
export interface HandFrameReviewOptions {
  piano:Object3D;geometry:{keys:Key[]};hands:HandRig[];
  rest:ReadonlyMap<Object3D,{q:Quaternion;p?:Vector3}>;
}
import { actualFingerIntersections } from '../../src/scene/handSelfContact.ts';
import { completeHandSurface } from '../../src/scene/handSurfaces.ts';
export { actualFingerIntersections } from '../../src/scene/handSelfContact.ts';

export const measurementDefinitions={
  surfacePrimitives:'All SkinnedMesh material primitives beneath the anatomical hand node. Global collision vertex/triangle indices map through these stable offsets to original mesh-local indices; contact witness indices remain local to their original pad mesh.',
  finiteCapVolarGapMM:'Signed vertical separation from a rigid distal volar-skin vertex to an actual finite key-cap triangle; positive is air. Minimum absolute witness among classified volar vertices with a downward world normal. Not the global Euclidean distance between surfaces.',
  targetToSurfaceMM:'Euclidean distance from the planned contact target to actual skinned distal triangles; a target-fit diagnostic, not by itself valid volar contact.',
  targetToPickedSkinMM:'Euclidean residual of an explicitly supplied skin vertex against the planned target; null without a discrete witness for this frame. Actual rolling contact is measured separately by finiteCapVolarGapMM.',
  maximumPositivePenetrationMM:'Maximum upward exit depth of every actual hand-skin vertex inside the complete closed piano mesh domain, including depths below 0.05 mm. No palm, MCP, wrist, height or target-key proximity exclusion. This point test alone does not prove that skin edges or faces are outside.',
  fullHandCollisionCount:'Number of actual hand-skin vertices whose exact upward depth fails the strict 0.05 mm gate. The rounded displayed maximum is not used to decide this count.',
  selfIntersections:'Noncoplanar crossing lines between nonadjacent triangles assigned to different fingers; line length is not penetration depth.',
  pianoSurfaceIntersections:'All exported hand triangles against the complete piano solids. Exact dyadic/rational cell partitions report the one-sided upward-depth supremum and its strict 0.05 mm verdict. Boundary crossings and midpoint samples are separate diagnostics; this single frame does not prove a swept-time path.',
  wristRelativeToForearm:'Bind-relative rotation currentLocal * inverse(bindLocal), expressed in the forearm parent frame. Axial twist uses the actual scale-adjusted elbow-to-wrist axis in that frame; undefined 180-degree swing is reported as null. These rig angles are not anatomical certification.',
  temporal:'Actual sampled world wrist displacement/angular change and local bone quaternion changes. Rates are measured against playback wall seconds at 120 Hz, with exact mechanical boundaries and baked knot probes added. They are descriptive, not medical limits.',
};

export class HandFrameReviewer {
  private piano:Object3D;
  private geometry:{keys:Key[]};
  private hands:HandRig[];
  private rest:HandFrameReviewOptions['rest'];
  private bindNormalMatrices=new Map<Object3D,Matrix3>();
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
    }
    // Freeze seam topology in the documented bind pose, before any replay frame.
    for(const hand of this.hands)completeHandSurface(hand);
    for(const hand of this.hands)for(const digit of hand.digits) {
      const mesh=digit.surface!.mesh as SkinnedMesh,attrs=mesh.geometry.attributes;
      mesh.skeleton.update();
      const distal=mesh.skeleton.bones.findIndex(bone=>bone===digit.bones[2]);
      const bindMatrix=mesh.skeleton.boneInverses[distal].clone().multiply(mesh.bindMatrix);
      const normalMatrix=new Matrix3().getNormalMatrix(bindMatrix);
      this.bindNormalMatrices.set(digit.bones[2],normalMatrix);
      const selected=[];
      for(let index=0;index<attrs.position.count;index++) {
        let weight=0;
        for(let channel=0;channel<4;channel++)if(attrs.skinIndex.getComponent(index,channel)===distal)
          weight+=attrs.skinWeight.getComponent(index,channel);
        if(weight<.99999)continue;
        if(weight!==1||[0,1,2,3].some(channel=>attrs.skinWeight.getComponent(index,channel)>0&&attrs.skinIndex.getComponent(index,channel)!==distal))
          throw new Error('A rigid contact witness contains blended bone weights: '+mesh.name+' '+index);
        const local=Mesh.prototype.getVertexPosition.call(mesh,index,new Vector3()).applyMatrix4(bindMatrix);
        const normal=new Vector3().fromBufferAttribute(attrs.normal,index).applyNormalMatrix(normalMatrix);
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
          .applyNormalMatrix(this.bindNormalMatrices.get(digit.bones[2])!);
        const posedNormalMatrix=new Matrix3().getNormalMatrix(mesh.matrixWorld.clone()
          .multiply(mesh.bindMatrixInverse).multiply(digit.bones[2].matrixWorld));
        const ownRay=new Raycaster(),ownKey=this.keyByMidi.get(entry.midi)!,ownNode=this.keyNodes.get(entry.midi)!;
        let contact:any=null;
        for(const candidate of this.supportPatches.get(digit)??[]) {
          const actual=mesh.getVertexPosition(candidate.index,new Vector3()).applyMatrix4(mesh.matrixWorld);
          const normal=candidate.normal.clone().applyNormalMatrix(posedNormalMatrix);
          if(normal.y>-.2)continue;
          const local=ownNode.worldToLocal(actual.clone());
          if(Math.abs(local.x)>ownKey.width*.5||local.z < -ownKey.pivot[2]||local.z>ownKey.front-ownKey.pivot[2])continue;
          ownRay.set(actual.clone().add(new Vector3(0,.08,0)),new Vector3(0,-1,0));ownRay.near=0;ownRay.far=.14;
          const hit=ownRay.intersectObject(ownNode,true).find(hit=>this.collision.isKeyCapFace(entry.midi,hit.object,hit.faceIndex));
          if(!hit)continue;
          const gap=(actual.y-hit.point.y)*1000;
          if(!contact||Math.abs(gap)<Math.abs(contact.gapMM))contact={index:candidate.index,gapMM:gap,
            point:actual.toArray(),cap:hit.point.toArray(),normal:normal.toArray()};
        }
        return { id:entry.occurrenceID??entry.id,midi:entry.midi,finger:entry.finger,target:target?.toArray()??null,supportIndex,realCapContact:contact,active,depth:entryDepth,
          supportResidualMM:target&&support?support.distanceTo(target)*1000:null,
          supportPosition:support?.toArray()??null,
          supportLocalNormal:sourceSupportNormal?.toArray()??null,
          supportWorldNormal:sourceSupportNormal?.clone().applyNormalMatrix(posedNormalMatrix).toArray()??null,
          joints:digit.bones.map((bone:Object3D)=>bone.getWorldPosition(new Vector3()).toArray()),
          sourcePadResidualMM:target?pad.distanceTo(target)*1000:null,actualSurfaceMM:surfaceMM,
          lengthsMM:digit.lengths.map((value:number)=>value*1000),
          normalWorld:digit.normalLocal.clone().applyNormalMatrix(posedNormalMatrix).toArray(),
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
      const mesh=completeHandSurface(hand),point=new Vector3();mesh.updateSources();
      for(let index=0;index<mesh.geometry.attributes.position.count;index++) {
        mesh.getVertexPosition(index,point).applyMatrix4(mesh.matrixWorld);
        const hit=this.collision.penetration(point,depths),depthMM=hit.depth*1000;
        maximumPositivePenetrationMM=Math.max(maximumPositivePenetrationMM,depthMM);
        if(!hit.depthAccepted)fullHandCollisions.push({mesh:mesh.name,index,source:{mesh:mesh.vertexSource(index).primitive.mesh.name,index:mesh.vertexSource(index).index},kind:hit.midi<0?'case':'key',midi:hit.midi,depthMM,exactDepth:hit.exactDepth,point:point.toArray(),
          influences:[0,1,2,3].map(component=>({bone:mesh.skeleton.bones[mesh.geometry.attributes.skinIndex.getComponent(index,component)]?.name,
            weight:mesh.geometry.attributes.skinWeight.getComponent(index,component)})).filter(entry=>entry.weight>0)});
      }
      const wristDelta=hand.wrist.quaternion.clone().multiply(this.rest.get(hand.wrist)!.q.clone().invert()).normalize();
      const forearmAxis=hand.wrist.position.clone().multiply(hand.forearm.scale).normalize();
      const axial=wristDelta.x*forearmAxis.x+wristDelta.y*forearmAxis.y+wristDelta.z*forearmAxis.z;
      return {hand:hand.side,pianoSurfaceIntersections:this.pianoSurface.inspect(mesh,this.collision,depths), selfIntersections:actualFingerIntersections(mesh), surfacePrimitives:mesh.provenance(), fullHandCollisionCount:fullHandCollisions.length,maximumPositivePenetrationMM,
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
    ...(active.some(digit=>digit.realCapContact&&(!Number.isFinite(digit.realCapContact.gapMM)||Math.abs(digit.realCapContact.gapMM)>=pianoContactLimitMM))?['volar-gap']:[]),
    ...(active.some(digit=>digit.actualSurfaceMM===null||!Number.isFinite(digit.actualSurfaceMM)||digit.actualSurfaceMM>=pianoContactLimitMM)?['target-surface-gap']:[]),
    ...(row.fullHandCollisionCount>0?['skin-vertex-inside-piano']:[]),
    ...(surface.analyticDepthViolations>0?['skin-face-inside-piano']:[]),
    ...(surface.degenerateSkinTriangles.length?['degenerate-skin-surface']:[]),
    ...(surface.unresolvedSkinTriangles.length?['unresolved-surface-crossing']:[]),
    ...(row.selfIntersections.pairs?['finger-surface-intersection']:[]),
  ];
}

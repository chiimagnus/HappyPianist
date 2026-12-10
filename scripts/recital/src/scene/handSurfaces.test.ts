import assert from 'node:assert/strict';
import { test, before, after } from 'node:test';
import { Bone, BoxGeometry, BufferGeometry, Float32BufferAttribute, Uint16BufferAttribute, Group, Matrix4, Mesh, MeshBasicMaterial, Skeleton, SkinnedMesh, Vector3 } from 'three';
import { createServer, type ViteDevServer } from 'vite';
import { HandSurfaceCollection, completeHandSurface } from './handSurfaces.ts';
import { actualFingerIntersections } from './handSelfContact.ts';
import { PianoCollision } from './pianoCollision.ts';
import { PianoSurfaceReviewer } from '../../tools/r1-assets/piano-surface-review.ts';
import type { HandRig } from './motion.ts';
let server: ViteDevServer, contact: typeof import('./handContact.ts');
before(async()=>{server=await createServer({logLevel:'error',server:{middlewareMode:true,hmr:false,ws:false,watch:null},appType:'custom'});contact=await server.ssrLoadModule('/src/scene/handContact.ts') as typeof import('./handContact.ts');});
after(async()=>{await server.close();});
function primitive(points:number[][],bones:Bone[],joint:number,name:string,bind=new Matrix4()) {
  const geometry=new BufferGeometry();geometry.setAttribute('position',new Float32BufferAttribute(points.flat(),3));
  geometry.setIndex([0,1,2]);geometry.setAttribute('skinIndex',new Uint16BufferAttribute(points.flatMap(()=>[joint,0,0,0]),4));
  geometry.setAttribute('skinWeight',new Float32BufferAttribute(points.flatMap(()=>[1,0,0,0]),4));
  const mesh=new SkinnedMesh(geometry,new MeshBasicMaterial());mesh.name=name;mesh.bindMode='detached';mesh.bind(new Skeleton(bones),bind);return mesh;
}
function fixture(points:number[][]) {
  const root=new Group(),anchor=new Group();anchor.name='Performer_Hand_l';root.add(anchor);
  const forearm=new Bone(),wrist=new Bone(),thumb=new Bone(),index=new Bone();
  forearm.name='forearm_l';wrist.name='hand_l';thumb.name='thumb_1_l';index.name='index_1_l';
  root.add(forearm);forearm.add(wrist);wrist.add(thumb,index);root.updateMatrixWorld(true);
  const first=primitive([[.2,.2,0],[.21,.2,0],[.2,.21,0]],[thumb,index,wrist,forearm],0,'skin');
  const second=primitive(points,[forearm,wrist,index,thumb],2,'nail',new Matrix4().makeRotationY(.31));
  anchor.add(first,second);root.updateMatrixWorld(true);
  const hand={side:'left',wrist,forearm,digits:[{number:1,bones:[thumb,thumb,thumb],surface:{mesh:first,index:0}},{number:2,bones:[index,index,index],surface:{mesh:second,index:0}}]} as unknown as HandRig;
  return {root,anchor,forearm,wrist,thumb,index,first,second,hand};
}
test('complete surface delegates each primitive bind space, palette, morph and parent transform',()=>{
  const f=fixture([[0,0,0],[.01,0,0],[0,.01,0]]);
  f.second.position.set(.03,-.02,.01);f.second.rotation.set(.1,.2,.3);f.root.updateMatrixWorld(true);
  f.second.geometry.morphAttributes.position=[new Float32BufferAttribute([[.001,.002,0],[.01,.003,0],[0,.012,0]].flat(),3)];
  f.second.updateMorphTargets();f.second.morphTargetInfluences![0]=.4;
  f.first.geometry.setAttribute('skinWeight',new Uint16BufferAttribute(Array.from({length:3},()=>[16384,49151,0,0]).flat(),4,true));
  f.first.geometry.setAttribute('skinIndex',new Uint16BufferAttribute(Array.from({length:3},()=>[0,1,0,0]).flat(),4));
  const surface=new HandSurfaceCollection([f.first,f.second]);
  for(let i=0;i<3;i++)for(let k=0;k<4;k++)assert.equal(surface.geometry.attributes.skinWeight.getComponent(i,k),f.first.geometry.attributes.skinWeight.getComponent(i,k));
  for(const angle of [0,.3,-.6]) {
    f.index.rotation.z=angle;f.thumb.rotation.x=angle*.5;f.root.rotation.y=angle*.2;f.root.updateMatrixWorld(true);surface.updateSources();
    for(let i=0;i<6;i++) {
      const {primitive:part,index}=surface.vertexSource(i),expected=part.mesh.getVertexPosition(index,new Vector3()).applyMatrix4(part.mesh.matrixWorld);
      assert.ok(surface.getVertexPosition(i,new Vector3()).distanceTo(expected)<1e-12);
    }
  }
  assert.equal(surface.triangleSource(1).mesh,'nail');assert.equal(surface.triangleSource(1).triangle,0);
  assert.deepEqual(surface.triangleSource(1).vertices,[0,1,2]);
  assert.equal(surface.skeleton.bones[surface.geometry.attributes.skinIndex.getX(3)],f.index);
});
test('an unbound mesh inside the anatomical hand fails instead of silently reducing coverage',()=>{
  const f=fixture([[0,0,0],[.01,0,0],[0,.01,0]]);
  const extra=new Mesh(new BoxGeometry(.001,.001,.001),new MeshBasicMaterial());extra.name='unbound nail';f.anchor.add(extra);
  assert.throws(()=>completeHandSurface(f.hand),/Unskinned geometry/);
});
test('second primitive point penetration is not hidden by a clear nearest-pad mesh',()=>{
  const f=fixture([[0,0,0],[.03,0,0],[0,.03,0]]),surface=new HandSurfaceCollection([f.first,f.second]);
  const piano=new Group();piano.add(new Mesh(new BoxGeometry(.02,.02,.02),new MeshBasicMaterial()));piano.updateMatrixWorld(true);
  const collision=new PianoCollision(piano,[]),penetration=(mesh:Mesh)=>Array.from({length:mesh.geometry.attributes.position.count},(_,i)=>collision.penetration(mesh.getVertexPosition(i,new Vector3()).applyMatrix4(mesh.matrixWorld),new Map()).depth);
  assert.ok(penetration(f.first).every(depth=>depth===0));
  assert.ok(penetration(surface).some(depth=>depth>.0005));
});
test('second primitive triangle interior crosses a solid when every vertex and first primitive are clear',()=>{
  const f=fixture([[-.03,-.03,0],[.03,-.03,0],[0,.03,0]]),surface=new HandSurfaceCollection([f.first,f.second]);
  const piano=new Group();piano.add(new Mesh(new BoxGeometry(.02,.02,.02),new MeshBasicMaterial()));piano.updateMatrixWorld(true);
  const collision=new PianoCollision(piano,[]),reviewer=new PianoSurfaceReviewer(piano,[]),inside=(p:Vector3)=>collision.penetration(p,new Map());
  for(let i=0;i<6;i++)assert.equal(inside(surface.getVertexPosition(i,new Vector3())).depth,0);
  assert.equal(reviewer.inspect(f.first,collision,new Map()).crossingPairs,0);
  const complete=reviewer.inspect(surface,collision,new Map());
  assert.ok(complete.crossingPairs>0);assert.ok(complete.maximumSampledInteriorDepthMM>.5);
  assert.ok(complete.worst.every(hit=>surface.triangleSource(hit.skinTriangle).mesh==='nail'));
});
test('different dominant fingers intersect across material primitive boundaries',()=>{
  const f=fixture([[0,-.02,-.02],[0,.02,-.02],[0,0,.02]]);
  const positions=f.first.geometry.attributes.position as Float32BufferAttribute;
  [[-.02,-.02,0],[.02,-.02,0],[0,.02,0]].forEach((p,i)=>positions.setXYZ(i,...p as [number,number,number]));
  const surface=new HandSurfaceCollection([f.first,f.second]);
  assert.equal(actualFingerIntersections(f.first).pairs,0);assert.equal(actualFingerIntersections(f.second).pairs,0);
  assert.ok(actualFingerIntersections(surface).pairs>0);
});
test('whole-hand FK uses each actual primitive outer transform and inverse-bind palette',()=>{
  const f=fixture([[0,0,0],[.01,0,0],[0,.01,0]]);f.second.position.set(.04,.01,-.02);f.second.rotation.y=.4;f.root.updateMatrixWorld(true);
  const all:import('./handContact.ts').SkinSample[]=[];contact.readHandSkin(f.hand,all);assert.equal(all.length,6);
  for(const angle of [0,.4,-.3]){
    f.index.rotation.x=angle;f.thumb.rotation.z=-angle;f.root.rotation.y=angle*.3;f.root.updateMatrixWorld(true);contact.readHandSkin(f.hand);
    for(const sample of all){
      const point=new Vector3();
      for(const inf of sample.influences){const bone=inf.finger===0?f.wrist:inf.finger===-1?f.forearm:inf.finger===1?f.thumb:f.index;point.addScaledVector(inf.local.clone().applyMatrix4(bone.matrixWorld),inf.weight);}
      point.applyMatrix4(sample.skinMatrix!);
      const mesh=sample.index<3?f.first:f.second,local=sample.index%3;
      assert.ok(point.distanceTo(mesh.getVertexPosition(local,new Vector3()).applyMatrix4(mesh.matrixWorld))<1e-10);
    }
  }
  const source=contact.barycentricSkinSample(all.slice(3),[.2,.3,.5],-1);
  assert.equal(source.skinMatrix,all[3].skinMatrix);
  assert.throws(()=>contact.barycentricSkinSample([all[0],all[3],all[4]],[.2,.3,.5],-1),/different primitive frames/);
});

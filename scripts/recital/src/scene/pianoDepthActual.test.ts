import assert from 'node:assert/strict';
import {before,test} from 'node:test';
import {readFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {Matrix4,Triangle,Vector3,type Mesh,type Object3D} from 'three';
import {PianoCollision,type Key} from './pianoCollision.ts';
import {compareExactDepthMillimetres} from './triangleDepth.ts';
import {loadReviewGLB} from '../../tools/r1-assets/glb-for-review.ts';

let collision:PianoCollision,piano:Object3D,keyboard:Key[];
before(async()=>{
 const bytes=await readFile(new URL('../../public/assets/r1/piano.glb',import.meta.url));
 assert.equal(createHash('sha256').update(bytes).digest('hex'),'b3d09549459e905562699321e29f57075b472e3f7d1d8bfe3627eb31569043f2','Recorded actual-triangle controls require their original P0 piano.');
 const geometry=JSON.parse(await readFile(new URL('../../public/assets/r1/piano-geometry.json',import.meta.url),'utf8')) as {keys:Key[]};
 keyboard=geometry.keys;piano=(await loadReviewGLB(bytes)).scene;piano.updateMatrixWorld(true);collision=new PianoCollision(piano,geometry.keys);
});
for(const fixture of [
 {midi:58,triangle:27718,points:[[-.09526254299856418,.7241453759282236,.08016856432300792],[-.09522292183823278,.7239812445451591,.08065342830044579],[-.09532367165300121,.7232291506535244,.08043000934417831]]},
 {midi:56,triangle:239,points:[[-.113092193194227,.715298873116752,.08027874138472033],[-.11243325905619533,.7152770664977327,.07908559114137612],[-.11276011426598907,.7146104253999848,.08001716007291407]]}
])test('actual shared black-key edges do not invent material at recorded J8 triangle '+fixture.triangle,()=>{
 const points=fixture.points.map(p=>new Vector3().fromArray(p)) as [Vector3,Vector3,Vector3];
 assert(points.every(p=>collision.solidPenetration(fixture.midi,p,0).depth===0));
 const result=collision.trianglePenetration(fixture.midi,points,0);
 assert.equal(result.depth,0);assert.equal(result.insideCells,0);assert.equal(result.exactPartitionArea,'1/2');
 assert.equal(compareExactDepthMillimetres(result.exactDepth,.05),-1);
});
test('actual key 57 bottom-crossing triangle keeps its one-sided 19 mm depth plateau',()=>{
 const original=[[-.10566130240017152,.7210017869430508,.07601035662585741],[-.10566377297321622,.7210742068674356,.0759191282849313],[-.10524396799502439,.7206502339266189,.07567799242875882]];
 const top=.7400000095367432,bottom=.7210000157356262;
 for(const dy of [-.00005,0,.00001,.00005,.0001,.0002,.0003,.0004,.0005,.001,-.0001,.02]){
  const points=original.map(p=>new Vector3(p[0],p[1]+dy,p[2])) as [Vector3,Vector3,Vector3],actual=collision.trianglePenetration(57,points,0);
  const expected=dy===-.0001||dy===.02?0:dy<=.0003?top-bottom:top-Math.min(...points.map(p=>p.y));
  assert.equal(actual.depth,expected,'world shift '+dy);
 }
});
test('nearest-cap contacts preserve the actual GLB rest transform at every tested depression',()=>{
 for(const midi of [60,61])for(const depression of [0,.5,1]){
  const key=keyboard.find(k=>k.midi===midi)!,node=piano.getObjectByName(key.node)!,rest=node.matrixWorld.clone(),inverse=rest.clone().invert();
  const posed=rest.clone().multiply(new Matrix4().makeRotationX(key.maxAngle*depression)),probe=new Vector3(.003,.023,.45).applyMatrix4(posed);
  const expected=new Vector3(),temporary=new Vector3();let distance=Infinity;
  node.traverse(child=>{
   const mesh=child as Mesh;if(!mesh.isMesh)return;const index=mesh.geometry.index!,transform=posed.clone().multiply(inverse).multiply(mesh.matrixWorld);
   for(let i=0;i<index.count;i+=3){
    if(!collision.isKeyCapFace(midi,mesh,i/3))continue;
    const triangle=new Triangle(...[0,1,2].map(c=>new Vector3().fromBufferAttribute(mesh.geometry.attributes.position,index.getX(i+c)).applyMatrix4(transform)) as [Vector3,Vector3,Vector3]);
    if(triangle.getNormal(new Vector3()).dot(new Vector3(0,1,0).transformDirection(posed))<1-1e-10)continue;
    triangle.closestPointToPoint(probe,temporary);const squared=temporary.distanceToSquared(probe);if(squared<distance){distance=squared;expected.copy(temporary);}
   }
  });
  assert(Number.isFinite(distance));const actual=new Vector3(),anchor=new Vector3();collision.closestKeyTop(midi,probe,depression,actual,anchor);
  assert(actual.distanceTo(expected)<1e-14);const expectedRest=expected.clone().applyMatrix4(posed.clone().invert()).applyMatrix4(rest);
  assert(anchor.distanceTo(expectedRest)<1e-14);
 }
});
test('actual exposed key side faces have consistent point and complete-face boundaries',()=>{
 for(const midi of [60,61]){
  const node=piano.getObjectByName('key_'+midi)!,inverse=node.matrixWorld.clone().invert(),faces:Triangle[]=[];
  node.traverse(child=>{
   const mesh=child as Mesh;if(!mesh.isMesh)return;
   const positions=mesh.geometry.attributes.position,index=mesh.geometry.index!,transform=inverse.clone().multiply(mesh.matrixWorld);
   for(let i=0;i<index.count;i+=3)faces.push(new Triangle(...[0,1,2].map(c=>new Vector3().fromBufferAttribute(positions,index.getX(i+c)).applyMatrix4(transform)) as [Vector3,Vector3,Vector3]));
  });
  for(const axis of [0,2])for(const side of [-1,1]){
   const shape=faces.filter(f=>Math.abs(f.getNormal(new Vector3()).getComponent(axis)-side)<1e-12&&f.a.getComponent(axis)===f.b.getComponent(axis)&&f.a.getComponent(axis)===f.c.getComponent(axis)).sort((a,b)=>b.getArea()-a.getArea())[0];
   assert(shape);const center=shape.a.clone().add(shape.b).add(shape.c).multiplyScalar(1/3),coordinate=shape.a.getComponent(axis);center.setComponent(axis,coordinate);
   const patch=[shape.a,shape.b,shape.c].map(p=>p.clone().sub(center).multiplyScalar(.125).add(center).setComponent(axis,coordinate).applyMatrix4(node.matrixWorld)) as [Vector3,Vector3,Vector3];
   assert.equal(collision.trianglePenetration(midi,patch,0).depth,0);
   assert.equal(collision.solidPenetration(midi,center.clone().applyMatrix4(node.matrixWorld),0).depth,0);
   for(const offset of [-2e-9,-.5e-9,.5e-9,2e-9]){
    const p=center.clone().setComponent(axis,coordinate+offset).applyMatrix4(node.matrixWorld),hit=collision.solidPenetration(midi,p,0);
    assert.equal(hit.depth>0,offset*side<0,'actual key '+midi+' side '+axis+','+side+' offset '+offset);
   }
  }
 }
});

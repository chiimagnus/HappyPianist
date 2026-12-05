import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Bone, BufferGeometry, Float32BufferAttribute, Uint16BufferAttribute, Skeleton, SkinnedMesh, MeshBasicMaterial, Matrix4, Object3D, Quaternion, Vector3 } from 'three';
import { createServer } from 'vite';
import { actualFingerIntersections, fingerSelfPatches, selfSeparationResidual, trianglePairSeparation, triangleSeparationAxes, type FingerSurfaceIntersection } from './handSelfContact.ts';

const points=(values:number[][])=>values.map(value=>new Vector3(...value as [number,number,number]).multiplyScalar(.01));
const first=points([[-1,-1,0],[1,-1,0],[0,1,0]]),second=points([[0,-.5,-1],[0,-.5,1],[0,.5,0]]);
function meshFor(triangles:Vector3[][],fingers:number[]) {
  const geometry=new BufferGeometry(),positions=triangles.flatMap(triangle=>triangle.flatMap(point=>point.toArray()));
  geometry.setAttribute('position',new Float32BufferAttribute(positions,3));
  geometry.setIndex(Array.from({length:positions.length/3},(_,index)=>index));
  geometry.setAttribute('skinIndex',new Uint16BufferAttribute(triangles.flatMap((_,i)=>Array.from({length:3},()=>[fingers[i]-1,0,0,0]).flat()),4));
  geometry.setAttribute('skinWeight',new Float32BufferAttribute(Array.from({length:positions.length/3},()=>[1,0,0,0]).flat(),4));
  const bones=['thumb','index','middle','ring','little'].map(name=>{const bone=new Bone();bone.name=name+'_1_l';return bone;});
  const mesh=new SkinnedMesh(geometry,new MeshBasicMaterial());bones.forEach(bone=>mesh.add(bone));mesh.updateMatrixWorld(true);mesh.bind(new Skeleton(bones));
  return mesh;
}
test('all ten finger pairs share the unchanged real-triangle detector and mirrored separation',()=>{
  for(let a=1;a<=5;a++)for(let b=a+1;b<=5;b++)for(const mirror of [1,-1]) {
    const transform=(triangle:Vector3[])=>triangle.map(point=>new Vector3(point.x*mirror,point.y,point.z));
    const mesh=meshFor([transform(first),transform(second)],[a,b]),hits:FingerSurfaceIntersection[]=[];
    const report=actualFingerIntersections(mesh,hit=>hits.push(hit));
    assert.equal(report.pairs,1);assert.equal(hits.length,1);
    const patches=fingerSelfPatches(mesh,hits);assert.equal(patches.length,1);assert.deepEqual(patches[0].fingers,[a,b]);
    const pair=patches[0].pairs[0],point=(index:number)=>mesh.getVertexPosition(index,new Vector3()).applyMatrix4(mesh.matrixWorld);
    const pa=pair.a.map(point),pb=pair.b.map(point),before=selfSeparationResidual(pa,pb,patches[0].axis);
    const shifted=pb.map(point=>point.clone().addScaledVector(patches[0].axis,patches[0].translationMeters+.001));
    assert.ok(before>0);assert.equal(selfSeparationResidual(pa,shifted,patches[0].axis),0);
  }
});
test('same dominant finger and welded adjacent faces retain their exact original exclusions',()=>{
  assert.equal(actualFingerIntersections(meshFor([first,second],[3,3])).pairs,0);
  const touching=[first[0].clone(),new Vector3(0,-.005,-.01),new Vector3(0,.005,.01)];
  assert.equal(actualFingerIntersections(meshFor([first,touching],[3,4])).pairs,0);
});
test('an old patch plane imposes no constraint after actual separation along another axis',()=>{
  const axis=new Vector3(0,0,1),shifted=second.map(point=>point.clone().add(new Vector3(4,0,0)));
  assert.ok(Math.max(...first.map(p=>p.dot(axis)))-Math.min(...shifted.map(p=>p.dot(axis)))>0);
  assert.equal(trianglePairSeparation(first,shifted).separated,true);
  assert.equal(selfSeparationResidual(first,shifted,axis),0);
  assert.ok(selfSeparationResidual(first,second,axis)>0);
});
test('coplanar separating axes and degenerate geometry remain explicit without accepting invalid contact',()=>{
  const coplanar=first.map(point=>point.clone().add(new Vector3(4,0,0)));
  assert.equal(trianglePairSeparation(first,coplanar).separated,true);
  const degenerate=points([[0,0,0],[0,0,0],[0,0,0]]);
  assert.ok(triangleSeparationAxes(first,degenerate).degenerateFaces>0);
  assert.equal(trianglePairSeparation(first,degenerate).separated,false);
  assert.throws(()=>selfSeparationResidual(first,second,new Vector3()),/axis/);
});

for(const left of [false,true])for(const norm of [1,.9999998,1.0000002])
test('transported self direction preserves raw wrist calculation '+JSON.stringify({left,norm}),async()=>{
  const server=await createServer({logLevel:'silent',server:{middlewareMode:true,ws:false,hmr:false,watch:null},appType:'custom'});
  try {
    const contact=await server.ssrLoadModule('/src/scene/handContact.ts') as typeof import('./handContact.ts');
    // Existing future-budget wrist frame and supported norm errors. Synthetic triangles test FK arithmetic, not motion quality.
    const base=new Quaternion().setFromAxisAngle(new Vector3(1,0,0),-Math.PI/2);
    const rotation=new Quaternion(base.x*norm,base.y*norm,base.z*norm,base.w*norm),original=rotation.toArray();
    const actual=new Object3D();actual.quaternion.copy(rotation);actual.updateMatrixWorld(true);
    const axisLocal=new Vector3(left?-.2:.2,.3,.9).normalize().applyQuaternion(actual.getWorldQuaternion(new Quaternion()).invert());
    const vertices=[...first,...second].map((p,index)=>({index,owner:index<3?3:4,
      influences:[{finger:0,joint:0,local:p.clone(),weight:1}]}));
    const fingers=Array.from({length:5},(_,index):import('./handContact.ts').FingerKinematics=>({number:index+1,
      positions:[new Vector3((index-2)*.02,.08,0),new Vector3(0,.035,0),new Vector3(0,.025,0)],
      rotations:[new Quaternion(),new Quaternion(),new Quaternion()],scales:[new Vector3(1,1,1),new Vector3(1,1,1),new Vector3(1,1,1)],hingeMax:[1,1] as [number,number],
      pad:new Vector3(0,.02,0),normal:new Vector3(0,0,-1)}));
    const parameters=[0,.795,.24,0,0,0,...Array.from({length:5},()=>[.2,0,0,0,0]).flat()];
    const domain={skin:[],piano:{} as import('./pianoCollision.ts').PianoCollision,depths:()=>new Map<number,number>(),
      selfPatches:[{id:'synthetic-near-unit-axis',fingers:[3,4] as [number,number],axisLocal,
        pairs:[{a:vertices.slice(0,3),b:vertices.slice(3),triangles:[0,1] as [number,number]}]}],
      forearm:(position:Vector3,rotation:Quaternion)=>({matrix:new Matrix4().compose(position.clone().add(new Vector3(0,0,.1)),rotation,new Vector3(1,1,1)),actualWrist:position.clone(),
        wristMatrix:new Matrix4().compose(position,rotation,new Vector3(1,1,1)),skinMatrix:new Matrix4()})};
    const pose=contact.contactProblem([],rotation,left,1,{skinSupport:true,collisionWeight:0,domain},fingers).forward(parameters);
    const baseline=contact.contactProblem([],rotation,left,1,{},fingers).forward(parameters);
    assert.deepEqual(pose.rotation.toArray(),baseline.rotation.toArray(),'normalise only the transported direction, never the bone pose');
    assert.deepEqual(rotation.toArray(),original,'source wrist quaternion is unchanged');
    assert.ok(pose.selfConstraintMM!>0,'intersecting real FK points remain constrained');
  }finally{await server.close();}
});

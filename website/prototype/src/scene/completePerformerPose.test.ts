import assert from 'node:assert/strict';
import {test} from 'node:test';
import {Bone,BufferGeometry,Float32BufferAttribute,Group,MeshBasicMaterial,Quaternion,Skeleton,SkinnedMesh,Uint16BufferAttribute,Vector3} from 'three';
import {CompletePerformerPose} from './completePerformerPose.ts';

function fixture() {
  const root=new Group(),pelvis=new Bone(),hand=new Bone();pelvis.name='pelvis';hand.name='hand_l';hand.position.y=.4;
  // Exported float32 rotations can be near-unit without being exactly unit; replay retains those stored values.
  pelvis.quaternion.fromArray(new Float32Array([Math.SQRT1_2,0,0,Math.SQRT1_2]));pelvis.add(hand);root.add(pelvis);
  const geometry=new BufferGeometry();geometry.setAttribute('position',new Float32BufferAttribute([0,0,0],3));
  geometry.setAttribute('skinIndex',new Uint16BufferAttribute([0,0,0,0],4));geometry.setAttribute('skinWeight',new Float32BufferAttribute([1,0,0,0],4));
  geometry.morphAttributes.position=[new Float32BufferAttribute([0,.01,0],3)];
  const mesh=new SkinnedMesh(geometry,new MeshBasicMaterial());mesh.name='skin';root.add(mesh);root.updateMatrixWorld(true);
  mesh.bind(new Skeleton([pelvis,hand]));
  const pose=new CompletePerformerPose(root,['pelvis','hand_l']),a=pose.capture(0),b=structuredClone(a),c=structuredClone(a);
  b.time=1;
  b.joints[0].position[0]=.01;b.morphs[0][0]=.3;
  b.joints[0].rotation=new Quaternion().fromArray(a.joints[0].rotation).multiply(new Quaternion().setFromAxisAngle(new Vector3(0,1,0),.002)).toArray();
  c.time=2;c.joints[0].position[0]=.02;
  const world=()=>pose.joints.map(j=>j.matrixWorld.toArray());
  return {pose,a,b,c,world};
}

test('raw endpoint transforms survive interpolation and an exact interior stored knot',()=>{
  const {pose,a,b,c,world}=fixture();assert.notEqual(a.joints[0].rotation.reduce((s,v)=>s+v*v,0),1);
  for(const endpoint of [a,b]) {
    const original=structuredClone(endpoint);pose.apply(endpoint);const expectedWorld=world();
    const sampled=pose.interpolate(a,b,endpoint.time);assert.deepEqual(sampled,original);
    pose.apply(sampled);assert.deepEqual(world(),expectedWorld);
    sampled.joints[0].position[0]+=1;sampled.joints[0].rotation[0]+=1;sampled.morphs[0][0]+=1;
    assert.deepEqual(endpoint,original,'an endpoint result must not share writable arrays with its source');
  }
  pose.apply(b);const expectedWorld=world();pose.apply(a);pose.sample([a,b,c],b.time);
  assert.deepEqual(pose.capture(b.time),b);assert.deepEqual(world(),expectedWorld);
});

test('strict interior samples retain the existing Three slerp and linear interpolation',()=>{
  const {pose,a,b}=fixture(),time=.37,sampled=pose.interpolate(a,b,time);
  for(let i=0;i<a.joints.length;i++)assert.deepEqual(sampled.joints[i].rotation,
    new Quaternion().fromArray(a.joints[i].rotation).slerp(new Quaternion().fromArray(b.joints[i].rotation),time).toArray());
  assert.equal(sampled.joints[0].position[0],.01*time);assert.equal(sampled.morphs[0][0],.3*time);
  assert.notDeepEqual(sampled.joints[0].rotation,a.joints[0].rotation);assert.notDeepEqual(sampled.joints[0].rotation,b.joints[0].rotation);
});

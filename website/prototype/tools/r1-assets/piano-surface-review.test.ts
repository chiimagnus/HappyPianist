import assert from 'node:assert/strict';
import { before, test } from 'node:test';
import { readFile } from 'node:fs/promises';
import { BoxGeometry, BufferGeometry, DoubleSide, Float32BufferAttribute, Group, Mesh, MeshBasicMaterial, Raycaster, Vector3, type Object3D } from 'three';
import { PianoCollision, type Key } from '../../src/scene/pianoCollision.ts';
import { loadReviewGLB } from './glb-for-review.ts';
import { PianoSurfaceReviewer } from './piano-surface-review.ts';

let key:Key,node:Object3D,whiteNode:Object3D,collision:PianoCollision,surface:PianoSurfaceReviewer,top:number;
before(async()=>{
  const geometry=JSON.parse(await readFile(new URL('../../public/assets/r1/piano-geometry.json',import.meta.url),'utf8'));
  const {scene:piano}=await loadReviewGLB(await readFile(new URL('../../public/assets/r1/piano.glb',import.meta.url)));
  key=geometry.keys.find((entry:Key)=>entry.midi===61);node=piano.getObjectByName(key.node)!;
  whiteNode=piano.getObjectByName('key_64')!;
  node.traverse(object=>{const mesh=object as Mesh;if(mesh.isMesh)for(const material of Array.isArray(mesh.material)?mesh.material:[mesh.material])material.side=DoubleSide;});
  collision=new PianoCollision(piano,geometry.keys);surface=new PianoSurfaceReviewer(piano,geometry.keys);
  top=new Raycaster(new Vector3(key.x,key.top+.01,.045),new Vector3(0,-1,0)).intersectObject(node,true)[0].point.y;
});
function inspect(points:Vector3[]) {
  const geometry=new BufferGeometry();geometry.setAttribute('position',new Float32BufferAttribute(points.flatMap(point=>point.toArray()),3));geometry.setIndex([0,1,2]);
  const mesh=new Mesh(geometry,new MeshBasicMaterial());mesh.updateMatrixWorld(true);
  const actual=[0,1,2].map(index=>mesh.getVertexPosition(index,new Vector3()));
  const vertices=actual.map(point=>collision.penetration(point,new Map()).depth);
  const edgeHits=actual.map((start,index)=>{
    const end=actual[(index+1)%3],ray=new Raycaster(start,end.clone().sub(start).normalize(),0,start.distanceTo(end));
    return ray.intersectObject(node,true).length;
  });
  const result=surface.inspect(mesh,point=>collision.penetration(point,new Map()));
  geometry.dispose();(mesh.material as MeshBasicMaterial).dispose();
  return {vertices,edgeHits,...result};
}
test('repeated solid queries keep negative cells, overlapping parts and clearance independent',()=>{
  const piano=new Group(),geometry=new BoxGeometry(.08,.02,.08),material=new MeshBasicMaterial();
  const left=new Mesh(geometry,material),right=new Mesh(geometry,material);right.position.x=.03;piano.add(left,right);
  const query=new PianoCollision(piano,[]),depths=new Map<number,number>();
  const cases=[
    {point:[0,.009,0],depth:.001,penalty:.00102},
    {point:[.035,.009,0],depth:.001,penalty:.00102},
    {point:[-.039999,0,0],depth:.01,penalty:.000021},
    {point:[.070001,0,0],depth:0,penalty:.000019},
    {point:[0,.01001,0],depth:0,penalty:.00001},
    {point:[.035,0,.04001],depth:0,penalty:.00001},
    {point:[-.02,.009,-.02],depth:.001,penalty:.00102},
    {point:[.02,.009,.02],depth:.001,penalty:.00102},
    {point:[.4,.4,.4],depth:0,penalty:0},
  ];
  for(let round=0;round<24;round++)for(const entry of round%2?[...cases].reverse():cases) {
    const point=new Vector3().fromArray(entry.point),result=query.penetration(point,depths,true);
    assert.ok(Math.abs(result.depth-entry.depth)<1e-8,JSON.stringify({entry,result}));
    assert.ok(Math.abs(result.surfacePenalty-entry.penalty)<1e-8,JSON.stringify({entry,result}));
    assert.equal(result.midi,-1);assert.deepEqual(point.toArray(),entry.point);
    assert.equal(query.penetration(point,depths).depth,result.depth);
  }
  geometry.dispose();material.dispose();
});

test('finite key-side optimisation is continuous while upward penetration stays authoritative',()=>{
  const y=.7392,z=.14;
  const hit=new Raycaster(new Vector3(-.05,y,z),new Vector3(1,0,0)).intersectObject(whiteNode,true)[0];
  assert.ok(hit);
  const samples=[-1e-6,0,1e-6].map(offset=>collision.penetration(new Vector3(hit.point.x+offset,y,z),new Map(),true));
  assert.equal(samples[0].depth,0);assert.ok(samples[2].depth>.00014,JSON.stringify({hit:hit.point,samples}));
  assert.ok(Math.abs(samples[2].surfacePenalty-samples[0].surfacePenalty)<2.1e-6);
  assert.ok(samples[0].surfacePenalty>0&&samples[2].surfacePenalty>samples[0].surfacePenalty);
});

test('refinement can request every real interior witness while diagnostic summaries remain bounded',()=>{
  const points=[new Vector3(key.x-.030,.700,.045),new Vector3(key.x+.030,.700,.045),new Vector3(key.x,.800,.045)];
  const geometry=new BufferGeometry();geometry.setAttribute('position',new Float32BufferAttribute(points.flatMap(point=>point.toArray()),3));
  geometry.setIndex(Array.from({length:9},()=>[0,1,2]).flat());
  const mesh=new Mesh(geometry,new MeshBasicMaterial());mesh.updateMatrixWorld(true);
  const inside=(point:Vector3)=>collision.penetration(point,new Map());
  const summary=surface.inspect(mesh,inside),complete=surface.inspect(mesh,inside,true);
  assert.equal(summary.deepest.length,6);assert.ok(complete.deepest.length>6);
  assert.equal(new Set(complete.deepest.map(witness=>witness.skinTriangle)).size,9);
  assert.equal(summary.maximumSampledInteriorDepthMM,complete.maximumSampledInteriorDepthMM);
  assert.equal(summary.crossingPairs,complete.crossingPairs);
  assert.deepEqual(summary.deepest,complete.deepest.slice(0,6));
  geometry.dispose();(mesh.material as MeshBasicMaterial).dispose();
});
test('skin edge crosses an actual black key while all skin vertices stay outside',()=>{
  const result=inspect([new Vector3(key.x-key.width*.5-.006,key.top-.002,.045),new Vector3(key.x+key.width*.5+.006,key.top-.002,.045),new Vector3(key.x,key.top+.012,.065)]);
  assert(result.vertices.every(depth=>depth===0));assert(result.edgeHits.some(count=>count>=2));assert(result.crossingPairs>0);
  assert(result.maximumSampledInteriorDepthMM>1.9);
});
test('reverse edge direction detects piano edges crossing the interior of a skin face',()=>{
  const result=inspect([new Vector3(key.x-.030,.700,.045),new Vector3(key.x+.030,.700,.045),new Vector3(key.x,.800,.045)]);
  assert(result.vertices.every(depth=>depth===0));assert(result.edgeHits.every(count=>count===0));assert(result.crossingPairs>0);
  assert(result.maximumSampledInteriorDepthMM>.5);
});
test('a coplanar key-cap touch is distinct from positive interior penetration',()=>{
  const result=inspect([new Vector3(key.x-.002,top,.04),new Vector3(key.x+.002,top,.04),new Vector3(key.x,top,.05)]);
  assert(result.coplanarPairs>0);assert.equal(result.crossingPairs,0);assert.equal(result.maximumSampledInteriorDepthMM,0);
});
test('a separated skin triangle has neither surface crossing nor coplanar overlap',()=>{
  const result=inspect([new Vector3(key.x-.002,top+.001,.04),new Vector3(key.x+.002,top+.001,.04),new Vector3(key.x,top+.001,.05)]);
  assert.equal(result.crossingPairs,0);assert.equal(result.coplanarPairs,0);assert.equal(result.maximumSampledInteriorDepthMM,0);
});
test('a single cap plane cutting a skin triangle retains the interior vertex witness',()=>{
  const result=inspect([new Vector3(key.x,top-.0003,.045),new Vector3(key.x-.001,top+.001,.043),new Vector3(key.x+.001,top+.001,.047)]);
  assert(result.crossingPairs>0);assert(result.maximumSampledInteriorDepthMM>.29);assert.equal(result.unresolvedSkinTriangles.length,0);
});

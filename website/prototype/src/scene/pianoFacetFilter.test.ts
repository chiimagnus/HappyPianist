import assert from 'node:assert/strict';
import {before,test} from 'node:test';
import {readFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {BoxGeometry,Group,Matrix4,Mesh,MeshBasicMaterial,Triangle,Vector3,type Object3D} from 'three';
import {PianoCollision,type Key} from './pianoCollision.ts';
import {triangleUpwardDepth,compareExactDepths,compareExactDepthMillimetres,type VerticalFacet,type VerticalBounds,type TriangleDepthResult} from './triangleDepth.ts';
import {loadReviewGLB} from '../../tools/r1-assets/glb-for-review.ts';

type Points=[Vector3,Vector3,Vector3];
interface SourceFace extends VerticalFacet {node:Mesh;shape:Triangle;}
interface SourceSolid {faces:SourceFace[];bounds:VerticalBounds;}
interface IndexedSolid {trianglePenetration(points:Points):TriangleDepthResult;bounds:{min:Vector3;max:Vector3};cellSize:number;cells:Map<number,Map<number,{faces:VerticalFacet[]}>>;}
interface LocalKey {solid:IndexedSolid;rest:Matrix4;posed:Matrix4;}
let piano:Object3D,collision:PianoCollision;
const references=new Map<number,SourceSolid>(),keyEntries=new Map<number,LocalKey>();
let compared=0;
function sourceSolid(root:Object3D,toLocal=new Matrix4()):SourceSolid {
  const faces:SourceFace[]=[],minimum=new Vector3(Infinity,Infinity,Infinity),maximum=new Vector3(-Infinity,-Infinity,-Infinity);
  root.traverse(object=>{
    const mesh=object as Mesh;if(!mesh.isMesh)return;
    const positions=mesh.geometry.attributes.position,index=mesh.geometry.index,transform=toLocal.clone().multiply(mesh.matrixWorld),count=index?.count??positions.count;
    for(let offset=0;offset<count;offset+=3){
      const points=[0,1,2].map(i=>new Vector3().fromBufferAttribute(positions,index?index.getX(offset+i):offset+i).applyMatrix4(transform)) as Points;
      points.forEach(p=>{minimum.min(p);maximum.max(p);});
      faces.push({points:points.map(p=>p.toArray()),object:mesh.name,triangle:offset/3,node:mesh,shape:new Triangle(...points)});
    }
  });
  return {faces,bounds:{min:minimum.toArray(),max:maximum.toArray()}};
}
before(async()=>{
  const bytes=await readFile(new URL('../../public/assets/r1/piano.glb',import.meta.url));
  assert.equal(createHash('sha256').update(bytes).digest('hex'),'b3d09549459e905562699321e29f57075b472e3f7d1d8bfe3627eb31569043f2');
  const geometry=JSON.parse(await readFile(new URL('../../public/assets/r1/piano-geometry.json',import.meta.url),'utf8')) as {keys:Key[]};
  piano=(await loadReviewGLB(bytes)).scene;piano.updateMatrixWorld(true);collision=new PianoCollision(piano,geometry.keys);
  // The local wrapper exposes exact source-side boundary inputs before world/local roundoff.
  const entries=(collision as unknown as {capByMIDI:Map<number,LocalKey>}).capByMIDI;
  for(const midi of [57,60,61]){
    const node=piano.getObjectByName('key_'+midi)!;
    references.set(midi,sourceSolid(node,node.matrixWorld.clone().invert()));keyEntries.set(midi,entries.get(midi)!);
  }
});
function compareDepth(actual:TriangleDepthResult,expected:TriangleDepthResult){
  assert.equal(actual.depth,expected.depth);
  assert.equal(compareExactDepths(actual.exactDepth,expected.exactDepth),0);
  assert.equal(compareExactDepthMillimetres(actual.exactDepth,.05),compareExactDepthMillimetres(expected.exactDepth,.05));
}
function compare(actual:TriangleDepthResult,expected:TriangleDepthResult,positive?:boolean){
  compareDepth(actual,expected);assert.deepEqual(actual.witness,expected.witness);
  if(positive!==undefined)assert.equal(actual.depth>0,positive);
  compared++;
}
/** Original complete cell candidate list, with no per-facet elimination.
 * Preserve its input order to compare the exact same witness representation.
 * A different full-solid partition can choose another valid insideBarycentric.
 */
function unfilteredReference(points:Points,solid:IndexedSolid){
  const min=new Vector3().copy(points[0]).min(points[1]).min(points[2]),max=new Vector3().copy(points[0]).max(points[1]).max(points[2]),faces=new Set<VerticalFacet>();
  if(min.x<solid.bounds.max.x&&max.x>solid.bounds.min.x&&min.y<solid.bounds.max.y&&max.y>solid.bounds.min.y&&min.z<solid.bounds.max.z&&max.z>solid.bounds.min.z)
    for(let x=Math.floor(min.x/solid.cellSize);x<=Math.floor(max.x/solid.cellSize);x++)for(let z=Math.floor(min.z/solid.cellSize);z<=Math.floor(max.z/solid.cellSize);z++)
      for(const face of solid.cells.get(x)?.get(z)?.faces??[])faces.add(face);
  return triangleUpwardDepth(points.map(p=>p.toArray()),[...faces],{min:solid.bounds.min.toArray(),max:solid.bounds.max.toArray()});
}
function reference(points:Points,source:SourceSolid){
  // Deliberately pass every actual facet. This oracle never calls the wrapper's cell pruning.
  return triangleUpwardDepth(points.map(p=>p.toArray()),source.faces,source.bounds);
}
function checkKey(midi:number,local:Points,positive?:boolean){
  const entry=keyEntries.get(midi)!,source=references.get(midi)!;
  const localActual=entry.solid.trianglePenetration(local);
  compare(localActual,unfilteredReference(local,entry.solid),positive);compareDepth(localActual,reference(local,source));
  for(const depth of [0,.37,1]){
    const pose=(collision as unknown as {keyPose(midi:number,depth:number):LocalKey}).keyPose(midi,depth).posed;
    const world=local.map(p=>p.clone().applyMatrix4(pose)) as Points,roundTrip=world.map(p=>p.clone().applyMatrix4(pose.clone().invert())) as Points;
    const expected=unfilteredReference(roundTrip,entry.solid);
    if(expected.witness){
      const point=new Vector3().fromArray(expected.witness.point),exit=point.clone();exit.y+=expected.depth;
      expected.witness.point=point.applyMatrix4(pose).toArray();expected.witness.exitPoint=exit.applyMatrix4(pose).toArray();
    }
    const actual=collision.trianglePenetration(midi,world,depth);
    compare(actual,expected);compareDepth(actual,reference(roundTrip,source));
  }
}
const view=new DataView(new ArrayBuffer(8));
function adjacent(value:number,direction:-1|1){
  if(value===0)return direction*Number.MIN_VALUE;
  view.setFloat64(0,value,false);view.setBigUint64(0,view.getBigUint64(0,false)+((value>0)===(direction>0)?1n:-1n),false);return view.getFloat64(0,false);
}
test('actual finite side wrappers preserve exact contact and both adjacent IEEE values at every declared depth',()=>{
  const start=compared;
  for(const midi of [60,61])for(const axis of [0,2])for(const direction of [-1,1]){
    const face=references.get(midi)!.faces.filter(f=>Math.abs(f.shape.getNormal(new Vector3()).getComponent(axis)-direction)<1e-12&&f.shape.a.getComponent(axis)===f.shape.b.getComponent(axis)&&f.shape.a.getComponent(axis)===f.shape.c.getComponent(axis)).sort((a,b)=>b.shape.getArea()-a.shape.getArea())[0];
    assert.ok(face);const {shape}=face,center=shape.a.clone().add(shape.b).add(shape.c).multiplyScalar(1/3),coordinate=shape.a.getComponent(axis);center.setComponent(axis,coordinate);
    for(const value of [adjacent(coordinate,-1),coordinate,adjacent(coordinate,1),coordinate-1e-7,coordinate+1e-7]){
      const patch=[shape.a,shape.b,shape.c].map(p=>p.clone().sub(center).multiplyScalar(.125).add(center).setComponent(axis,value)) as Points;
      checkKey(midi,patch,(value-coordinate)*direction<0);
    }
  }
  assert.equal(compared-start,160);
});
test('actual bevel, cap-bottom and cap-top wrappers retain full witnesses, including strict depth limits',()=>{
  const start=compared;
  for(const midi of [60,61]){
    const bevels=references.get(midi)!.faces.filter(f=>collision.isKeyCapFace(midi,f.node,f.triangle)&&f.shape.getNormal(new Vector3()).y>0&&f.shape.getNormal(new Vector3()).y<1).sort((a,b)=>b.shape.getArea()-a.shape.getArea()).slice(0,3);
    assert.equal(bevels.length,3);
    for(const face of bevels)for(const direction of [-1,0,1] as const){
      const patch=[face.shape.a,face.shape.b,face.shape.c].map(p=>p.clone().setY(direction?adjacent(p.y,direction):p.y)) as Points;
      checkKey(midi,patch,direction===0?false:undefined);
    }
  }
  const entry=keyEntries.get(57)!,faces=references.get(57)!.faces;
  const topFace=faces.find(f=>f.object==='key_57_Ivory'&&f.triangle===378)!,bottomFace=faces.find(f=>f.object==='key_57_Ivory'&&f.triangle===357)!;
  assert.ok(topFace&&bottomFace);for(const f of [topFace,bottomFace])assert.ok(f.shape.a.y===f.shape.b.y&&f.shape.a.y===f.shape.c.y);
  const top=topFace.shape.a.y,bottom=bottomFace.shape.a.y,limit=top-.00005;assert.ok(bottom<top);
  const patch=[[-.10566130240017152,.7210017869430508,.07601035662585741],[-.10566377297321622,.7210742068674356,.0759191282849313],[-.10524396799502439,.7206502339266189,.07567799242875882]].map(p=>new Vector3().fromArray(p).applyMatrix4(entry.rest.clone().invert()));
  for(const y of [bottom-.02,bottom-.0001,adjacent(bottom,-1),bottom,adjacent(bottom,1),(bottom+top)/2,adjacent(limit,-1),limit,adjacent(limit,1),adjacent(top,-1),top,adjacent(top,1),top+.02])
    checkKey(57,patch.map(p=>p.clone().setY(y)) as Points,y>bottom&&y<top?true:y===bottom||y>=top?false:undefined);
  assert.equal(compared-start,124);
});
test('static wrappers preserve separated, overlapping and internal-seam unions and reject malformed triangles',()=>{
  const start=compared,fixtures=[
    {name:'single',parts:[[0,0,0,.02,.02,.02]]},
    {name:'vertical-gap',parts:[[0,-.02,0,.02,.02,.02],[0,.02,0,.02,.02,.02]]},
    {name:'overlapping-union',parts:[[0,-.005,0,.02,.02,.02],[0,.005,0,.02,.02,.02]]},
    {name:'flat-interior-seam',parts:[[0,-.015625,0,.03125,.03125,.03125],[0,.015625,0,.03125,.03125,.03125]]},
    {name:'xz-gap',parts:[[-.02,0,0,.02,.02,.02],[.02,0,0,.02,.02,.02]]}
  ];
  for(const fixture of fixtures){
    const root=new Group(),material=new MeshBasicMaterial(),geometries:BoxGeometry[]=[];
    fixture.parts.forEach(([x,y,z,w,h,d],i)=>{const geometry=new BoxGeometry(w,h,d),mesh=new Mesh(geometry,material);geometries.push(geometry);mesh.name=fixture.name+'-'+i;mesh.position.set(x,y,z);root.add(mesh);});root.updateMatrixWorld(true);
    try{
      const actual=new PianoCollision(root,[]),source=sourceSolid(root),solid=(actual as unknown as {fixed:IndexedSolid}).fixed,low=source.bounds.min[1],high=source.bounds.max[1];
      for(const y of [low-.01,adjacent(low,-1),low,adjacent(low,1),-.015,0,.015,adjacent(high,-1),high,adjacent(high,1),high+.01]){
        const patch:Points=[new Vector3(-.003,y,-.003),new Vector3(.003,y,-.003),new Vector3(0,y,.003)];
        const result=actual.trianglePenetration(-1,patch,0);
        compare(result,unfilteredReference(patch,solid));compareDepth(result,reference(patch,source));
      }
      for(const patch of [[new Vector3(),new Vector3(.001,0,0),new Vector3(.002,0,0)],[new Vector3(NaN,0,0),new Vector3(.001,0,0),new Vector3(0,0,.002)]] as Points[]){
        let originalMessage='';try{reference(patch,source);}catch(error){originalMessage=String(error);}assert.ok(originalMessage);
        assert.throws(()=>actual.trianglePenetration(-1,patch,0),error=>String(error)===originalMessage);
      }
    }finally{for(const geometry of geometries)geometry.dispose();material.dispose();}
  }
  assert.equal(compared-start,55);
});

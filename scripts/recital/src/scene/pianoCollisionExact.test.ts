import assert from 'node:assert/strict';
import {test} from 'node:test';
import {BufferAttribute,BufferGeometry,Group,Mesh,MeshBasicMaterial,Triangle,Vector3} from 'three';
import {PianoCollision} from './pianoCollision.ts';
import {PianoSurfaceReviewer} from '../../tools/r1-assets/piano-surface-review.ts';
import {compilePointDepth,compareExactDepthMillimetres,projectedFacetOrientation,triangleUpwardDepth,type VerticalFacet} from './triangleDepth.ts';

type XZ=[number,number];
function prism(xz:[XZ,XZ,XZ],top:(p:XZ)=>number,bottom:(p:XZ)=>number){
 const vertices=[...xz.map(p=>[p[0],top(p),p[1]]),...xz.map(p=>[p[0],bottom(p),p[1]])];
 const indices=[0,2,1,3,4,5];
 for(let i=0;i<3;i++){const j=(i+1)%3;indices.push(i+3,i,j+3,j+3,i,j);}
 const geometry=new BufferGeometry();geometry.setAttribute('position',new BufferAttribute(new Float64Array(vertices.flat()),3));geometry.setIndex(indices);
 const material=new MeshBasicMaterial(),mesh=new Mesh(geometry,material),root=new Group();mesh.name='exact-source-prism';root.add(mesh);
 const faces:VerticalFacet[]=[];for(let i=0;i<indices.length;i+=3)faces.push({object:mesh.name,triangle:i/3,points:indices.slice(i,i+3).map(v=>vertices[v])});
 return {collision:new PianoCollision(root,[]),root,faces,dispose(){geometry.dispose();material.dispose();}};
}
const height=2**-6;
const cases=[
 {name:'a nonzero cap whose 3D area is below the old filter',xz:[[0,0],[2**-23,0],[0,2**-23]] as [XZ,XZ,XZ],top:()=>height,old:'area'},
 {name:'a near-vertical cap with a small nonzero XZ projection',xz:[[0,0],[2**-14,0],[0,2**-40]] as [XZ,XZ,XZ],
  top:([x,z]:XZ)=>.25+.125*x/2**-14+.25*z/2**-40,old:'projection'},
 {name:'a cap whose floating determinant cancels despite a nonzero exact projection',
  xz:[[0,0],[2**27*2**-30,(2**27-1)*2**-30],[(2**27+1)*2**-30,2**27*2**-30]] as [XZ,XZ,XZ],top:()=>height,old:'cancellation'}
];
for(const spec of cases)test('solid construction retains '+spec.name,()=>{
 const {xz,top}=spec,fixture=prism(xz,top,p=>top(p)-height),collision=fixture.collision;
 try{
  const raw=xz.map(p=>[p[0],top(p),p[1]]),area=new Triangle(...raw.map(p=>new Vector3().fromArray(p)) as [Vector3,Vector3,Vector3]).getArea();
  const det=(xz[1][0]-xz[0][0])*(xz[2][1]-xz[0][1])-(xz[1][1]-xz[0][1])*(xz[2][0]-xz[0][0]);
  assert.equal(projectedFacetOrientation(raw),1);
  if(spec.old==='area'){assert(area<1e-14);assert(det>1e-14);}
  if(spec.old==='projection'){assert(area>1e-14);assert(det>0&&det<1e-14);}
  if(spec.old==='cancellation')assert.equal(det,0);
  const p:XZ=[(xz[1][0]+xz[2][0])*.25,(xz[1][1]+xz[2][1])*.25],y=top(p)-height*.5;
  const hit=collision.penetration(new Vector3(p[0],y,p[1]),new Map());
  assert.equal(hit.depth,height*.5);assert.equal(hit.depthAccepted,false);
  for(const outside of [[p[0],top(p),p[1]],[p[0],top(p)-height,p[1]],[-height,y,p[1]]]){
   const query=collision.penetration(new Vector3().fromArray(outside),new Map());assert.equal(query.depth,0);assert.equal(query.depthAccepted,true);
  }
  const skin=[[.125,.125],[.25,.125],[.125,.25]].map(([u,v])=>{
   const q:XZ=[u*xz[1][0]+v*xz[2][0],u*xz[1][1]+v*xz[2][1]];return new Vector3(q[0],top(q)-height*.5,q[1]);
  }) as [Vector3,Vector3,Vector3];
  assert.equal(collision.trianglePenetration(-1,skin,0).depth,height*.5);
 }finally{fixture.dispose();}
});
test('actual point gates distinguish below, at and above 0.05 mm even when displayed depth is identical',()=>{
 const xz:[XZ,XZ,XZ]=[[0,0],[125*2**-16,0],[0,2**-6]];
 const fixture=prism(xz,([x])=>.05*x/(125*2**-16),()=>-.01);
 try{
  const results=[2**-80,0,-(2**-80)].map(y=>fixture.collision.penetration(new Vector3(2**-19,y,2**-12),new Map()));
  assert.deepEqual(results.map(r=>r.depth),[.00005,.00005,.00005]);
  assert.deepEqual(results.map(r=>compareExactDepthMillimetres(r.exactDepth,.05)),[-1,0,1]);
  assert.deepEqual(results.map(r=>r.depthAccepted),[true,false,false]);
 }finally{fixture.dispose();}
});
test('complete-face review finds wholly embedded triangles and applies the exact 0.05 mm gate',()=>{
 const fixture=prism([[0,0],[125*2**-16,0],[0,2**-6]],([x])=>.05*x/(125*2**-16),()=>-.01);
 const surface=new PianoSurfaceReviewer(fixture.root,[]);
 try{
  const results=[2**-80,0,-(2**-80)].map(y=>{
   const geometry=new BufferGeometry(),material=new MeshBasicMaterial();
   geometry.setAttribute('position',new BufferAttribute(new Float64Array([2**-19,y,2**-12,2**-19,2**-29,2**-11,2**-19,y,3*2**-12]),3));geometry.setIndex([0,1,2]);
   const mesh=new Mesh(geometry,material);mesh.updateMatrixWorld(true);
   try{return surface.inspect(mesh,fixture.collision,new Map());}finally{geometry.dispose();material.dispose();}
  });
  assert.deepEqual(results.map(r=>r.maximumTriangleDepthMM),[.05,.05,.05]);
  assert.deepEqual(results.map(r=>r.analyticDepthViolations),[0,1,1]);
  assert(results.every(r=>r.crossingPairs===0&&r.unresolvedSkinTriangles.length===0));
 }finally{fixture.dispose();}
});
function slab(name:string,top:(x:number,z:number)=>number,bottom:(x:number,z:number)=>number):VerticalFacet[]{
 const xz=[[-1,-1],[1,-1],[1,1],[-1,1]],t=xz.map(([x,z])=>[x,top(x,z),z]),b=xz.map(([x,z])=>[x,bottom(x,z),z]);
 return [[t[0],t[2],t[1]],[t[0],t[3],t[2]],[b[0],b[1],b[2]],[b[0],b[2],b[3]]].map((points,triangle)=>({object:name,triangle,points}));
}
test('a sloped pinch is not strict interior and terminates an upward path from below',()=>{
 for(const axis of [0,1])for(const reverse of [false,true]){
  const faces=[...slab('lower',(x,z)=>[x,z][axis],()=>-2),...slab('upper',()=>2,(x,z)=>-[x,z][axis])];
  if(reverse)faces.reverse();const bounds={min:[-1,-2,-1],max:[1,2,1]},compiled=compilePointDepth(faces,bounds);
  const p=axis===0?[0,0,.25]:[.25,0,0];assert.equal(compiled.query(p).depth,0);p[1]=-.5;assert.equal(compiled.query(p).depth,.5);
  const skin=axis===0?[[0,-.5,-.25],[0,-.25,.25],[0,.25,0]]:[[-.25,-.5,0],[.25,-.25,0],[0,.25,0]];
  assert.equal(triangleUpwardDepth(skin,faces,bounds).depth,2); // The portion above the pinch enters the upper solid.
  skin[2][1]=-.125;assert.equal(triangleUpwardDepth(skin,faces,bounds).depth,.5);
 }
 const flat=[...slab('lower',()=>0,()=>-2),...slab('upper',()=>2,()=>0)];
 assert.equal(compilePointDepth(flat,{min:[-1,-2,-1],max:[1,2,1]}).query([0,0,.25]).depth,2);
});
test('an immutable empty compiled solid accepts finite points without inventing bounds',()=>{
 const compiled=compilePointDepth([],{min:[Infinity,Infinity,Infinity],max:[-Infinity,-Infinity,-Infinity]});
 assert.equal(compiled.query([0,0,0]).depth,0);assert.throws(()=>compiled.query([NaN,0,0]),/Finite/);
});

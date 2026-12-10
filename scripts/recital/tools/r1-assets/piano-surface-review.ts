import { Matrix4, Triangle, Vector3, type Mesh, type Object3D, type SkinnedMesh } from 'three';
import {PianoCollision,pianoPenetrationLimitMM,type Key} from '../../src/scene/pianoCollision.ts';
import {compareExactDepthMillimetres,type ExactDyadicDepth} from '../../src/scene/triangleDepth.ts';

type Points=[Vector3,Vector3,Vector3];
interface Face {points:Points;shape:Triangle;normal:Vector3;constant:number;min:Vector3;max:Vector3;object:string;triangle:number;}
const epsilon=1e-8;
function face(points:Points,object='',triangle=-1):Face {
  const shape=new Triangle(...points),normal=shape.getNormal(new Vector3());
  return {points,shape,normal,constant:normal.dot(points[0]),object,triangle,
    min:new Vector3(Math.min(...points.map(p=>p.x)),Math.min(...points.map(p=>p.y)),Math.min(...points.map(p=>p.z))),
    max:new Vector3(Math.max(...points.map(p=>p.x)),Math.max(...points.map(p=>p.y)),Math.max(...points.map(p=>p.z)))};
}
function overlap(a:Face,b:Face) {
  return a.min.x<=b.max.x+epsilon&&a.max.x>=b.min.x-epsilon&&a.min.y<=b.max.y+epsilon&&a.max.y>=b.min.y-epsilon
    &&a.min.z<=b.max.z+epsilon&&a.max.z>=b.min.z-epsilon;
}
function coplanarArea(a:Face,b:Face) {
  const axis=Math.abs(a.normal.x)>Math.abs(a.normal.y)?(Math.abs(a.normal.x)>Math.abs(a.normal.z)?0:2):(Math.abs(a.normal.y)>Math.abs(a.normal.z)?1:2);
  const project=(p:Vector3):[number,number]=>axis===0?[p.y,p.z]:axis===1?[p.x,p.z]:[p.x,p.y];
  const clip=b.points.map(project);let polygon=a.points.map(project);
  const cross=(p:number[],q:number[],r:number[])=> (q[0]-p[0])*(r[1]-p[1])-(q[1]-p[1])*(r[0]-p[0]);
  const sign=cross(clip[0],clip[1],clip[2])>=0?1:-1;
  for(let i=0;i<3&&polygon.length;i++) {
    const p=clip[i],q=clip[(i+1)%3],next:[number,number][]=[];
    for(let j=0;j<polygon.length;j++) {
      const from=polygon[j],to=polygon[(j+1)%polygon.length],u=cross(p,q,from)*sign,v=cross(p,q,to)*sign;
      if(u>=-1e-12)next.push(from);
      if((u>0&&v<0)||(u<0&&v>0)) {const t=u/(u-v);next.push([from[0]+(to[0]-from[0])*t,from[1]+(to[1]-from[1])*t]);}
    }
    polygon=next;
  }
  let area=0;for(let i=0;i<polygon.length;i++){const p=polygon[i],q=polygon[(i+1)%polygon.length];area+=p[0]*q[1]-p[1]*q[0];}
  return Math.abs(area)*.5/Math.max(1e-12,Math.abs(a.normal.getComponent(axis)));
}
/** Both edge directions are necessary: a large skin triangle can enclose a narrow piano section. */
export function triangleSurfaceContact(first:Points,second:Points) { return contact(face(first),face(second)); }
function contact(a:Face,b:Face) {
  if(!overlap(a,b))return null;
  const da=a.points.map(p=>b.normal.dot(p)-b.constant),db=b.points.map(p=>a.normal.dot(p)-a.constant);
  if(Math.min(...da)>epsilon||Math.max(...da)<-epsilon||Math.min(...db)>epsilon||Math.max(...db)<-epsilon)return null;
  if(new Vector3().crossVectors(a.normal,b.normal).lengthSq()<1e-14) {
    if(Math.max(...da.map(Math.abs))>epsilon)return null;
    const area=coplanarArea(a,b);
    return area>1e-14?{kind:'coplanar' as const,points:[] as Vector3[],length:0,area}:null;
  }
  const points:Vector3[]=[];
  const edges=(from:Face,to:Face,distances:number[])=>{
    const bary=new Vector3();
    for(let i=0;i<3;i++) {
      const u=distances[i],v=distances[(i+1)%3];if(Math.abs(u-v)<1e-14)continue;
      const t=u/(u-v);if(t<0||t>1)continue;
      const point=from.points[i].clone().lerp(from.points[(i+1)%3],t);
      if(!to.shape.getBarycoord(point,bary)||Math.min(bary.x,bary.y,bary.z)<-1e-8)continue;
      if(!points.some(other=>other.distanceToSquared(point)<1e-16))points.push(point);
    }
  };
  edges(a,b,da);edges(b,a,db);
  if(!points.length)return null;
  let length=0;for(const p of points)for(const q of points)length=Math.max(length,p.distanceTo(q));
  const straddles=(distances:number[])=>Math.min(...distances)<-epsilon&&Math.max(...distances)>epsilon;
  return {kind:straddles(da)&&straddles(db)?'crossing' as const:'touch' as const,points,length,area:0};
}

export interface SurfaceDepthWitness {skinTriangle:number;skinVertices:number[];midi:number;depthMM:number;exactDepth:ExactDyadicDepth;maximumVertexDepthMM:number;point:number[];barycentric:number[];insideBarycentric:number[];oneSided:boolean;exitObject?:string;exitTriangle?:number;requiresAnalyticWitness:boolean;}
class SurfaceIndex {
  private cells=new Map<string,Face[]>();
  readonly faces:Face[]=[];
  readonly min=new Vector3(Infinity,Infinity,Infinity);
  readonly max=new Vector3(-Infinity,-Infinity,-Infinity);
  constructor(objects:Object3D[],toLocal=new Matrix4()) {
    for(const object of objects) {
      const mesh=object as Mesh,positions=mesh.geometry?.attributes.position,indices=mesh.geometry?.index;
      if(!positions)continue;
      const matrix=toLocal.clone().multiply(mesh.matrixWorld);
      for(let i=0;i<(indices?.count??positions.count);i+=3) {
        const points=[0,1,2].map(c=>new Vector3().fromBufferAttribute(positions,indices?indices.getX(i+c):i+c).applyMatrix4(matrix)) as Points;
        const entry=face(points,mesh.name,i/3);if(entry.normal.lengthSq()<.5)continue;
        this.faces.push(entry);this.min.min(entry.min);this.max.max(entry.max);
        for(let x=Math.floor(entry.min.x/.02);x<=Math.floor(entry.max.x/.02);x++)for(let z=Math.floor(entry.min.z/.02);z<=Math.floor(entry.max.z/.02);z++) {
          const id=x+','+z,cell=this.cells.get(id)??[];cell.push(entry);this.cells.set(id,cell);
        }
      }
    }
  }
  *candidates(probe:Face) {
    if(probe.min.x>this.max.x||probe.max.x<this.min.x||probe.min.y>this.max.y||probe.max.y<this.min.y||probe.min.z>this.max.z||probe.max.z<this.min.z)return;
    const seen=new Set<Face>();
    for(let x=Math.floor(probe.min.x/.02);x<=Math.floor(probe.max.x/.02);x++)for(let z=Math.floor(probe.min.z/.02);z<=Math.floor(probe.max.z/.02);z++)
      for(const candidate of this.cells.get(x+','+z)??[])if(!seen.has(candidate)) {seen.add(candidate);if(overlap(probe,candidate))yield candidate;}
  }
}

/** Offline only; complete exported piano triangles, including vertical faces and bevels. */
export class PianoSurfaceReviewer {
  private fixed:SurfaceIndex;
  private moving:{key:Key;node:Object3D;index:SurfaceIndex;inverse:Matrix4}[]=[];
  private keyBins=new Map<number,typeof this.moving>();
  readonly evidence:{staticTriangles:number;keyTriangles:number;cellMetres:number};
  constructor(piano:Object3D,keyboard:Iterable<Key>) {
    piano.updateMatrixWorld(true);
    const fixed:Object3D[]=[];
    piano.traverse(node=>{
      if(!(node as Mesh).isMesh)return;
      let owner:Object3D|null=node;while(owner&&!/^key_\d+$/.test(owner.name))owner=owner.parent;
      if(!owner)fixed.push(node);
    });
    this.fixed=new SurfaceIndex(fixed);
    for(const key of keyboard) {
      const node=piano.getObjectByName(key.node);if(!node)throw new Error('Missing piano key '+key.node);
      const objects:Object3D[]=[];node.traverse(child=>{if((child as Mesh).isMesh)objects.push(child);});
      const entry={key,node,index:new SurfaceIndex(objects,node.matrixWorld.clone().invert()),inverse:new Matrix4()};this.moving.push(entry);
      for(let bin=Math.floor((key.x+entry.index.min.x)/.02);bin<=Math.floor((key.x+entry.index.max.x)/.02);bin++) {
        const entries=this.keyBins.get(bin)??[];entries.push(entry);this.keyBins.set(bin,entries);
      }
    }
    this.evidence={staticTriangles:this.fixed.faces.length,keyTriangles:this.moving.reduce((sum,entry)=>sum+entry.index.faces.length,0),cellMetres:.02};
  }
  inspect(mesh:Mesh,solid:PianoCollision,depths:ReadonlyMap<number,number>,retainAllWitnesses=false) {
    const inside=(point:Vector3)=>solid.penetration(point,depths);
    if((mesh as SkinnedMesh).isSkinnedMesh)(mesh as SkinnedMesh).skeleton.update();
    const vertices=Array.from({length:mesh.geometry.attributes.position.count},(_,i)=>mesh.getVertexPosition(i,new Vector3()).applyMatrix4(mesh.matrixWorld));
    const indices=mesh.geometry.index;if(!indices)throw new Error('Surface inspection requires indexed exported hand triangles.');
    this.moving.forEach(entry=>entry.inverse.copy(entry.node.matrixWorld).invert());
    let crossingPairs=0,touchPairs=0,coplanarPairs=0,maximumLineMM=0,maximumCoplanarAreaMM2=0,maximumSampledInteriorDepthMM=0,interiorWitnessesAboveTolerance=0;
    const crossedSkin=new Set<number>(),worst:any[]=[],deepest:any[]=[],unresolvedSkin:number[]=[];
    let witnessQueries=0,maximumTriangleDepthMM=0,analyticQueries=0,analyticCells=0,maximumAnalyticCells=0,analyticDepthViolations=0;
    const suprema:SurfaceDepthWitness[]=[],degenerateSkinTriangles:number[]=[];
    for(let offset=0;offset<indices.count;offset+=3) {
      const ids=[indices.getX(offset),indices.getX(offset+1),indices.getX(offset+2)],points=ids.map(i=>vertices[i]) as Points,skin=face(points,mesh.name,offset/3);
      if(skin.normal.lengthSq()<.5){degenerateSkinTriangles.push(offset/3);continue;}
      const boundary:Vector3[]=[];let trianglePositive=false;
      const inspectSolid=(midi:number)=>{
        const result=solid.trianglePenetration(midi,points,depths.get(midi)??0),depthMM=result.depth*1000;analyticQueries++;analyticCells+=result.cells;maximumAnalyticCells=Math.max(maximumAnalyticCells,result.cells);
        maximumTriangleDepthMM=Math.max(maximumTriangleDepthMM,depthMM);
        if(result.exactDepth.numerator!=='0')trianglePositive=true;
        if(compareExactDepthMillimetres(result.exactDepth,pianoPenetrationLimitMM)>=0){
          analyticDepthViolations++;
          if(!result.witness)throw Error('A positive actual triangle depth requires its geometric witness.');
          const w=result.witness,vertexMaximum=Math.max(...points.map(p=>solid.solidPenetration(midi,p,depths.get(midi)??0).depth*1000));
          const vertexOnly=w.barycentric.filter(v=>v!==0).length===1;
          suprema.push({skinTriangle:offset/3,skinVertices:ids,midi,depthMM,exactDepth:result.exactDepth,maximumVertexDepthMM:vertexMaximum,point:w.point,barycentric:w.barycentric,insideBarycentric:w.insideBarycentric,oneSided:w.oneSided,
            exitObject:w.exitObject,exitTriangle:w.exitTriangle,requiresAnalyticWitness:!vertexOnly||w.oneSided||depthMM!==vertexMaximum});
        }
      };
      const check=(probe:Face,index:SurfaceIndex,midi:number,toWorld?:Matrix4)=>{
        for(const other of index.candidates(probe)) {
          const hit=contact(probe,other);if(!hit)continue;
          if(hit.kind==='coplanar'){coplanarPairs++;maximumCoplanarAreaMM2=Math.max(maximumCoplanarAreaMM2,hit.area*1e6);continue;}
          if(hit.kind==='touch'){touchPairs++;continue;}
          crossingPairs++;crossedSkin.add(offset/3);maximumLineMM=Math.max(maximumLineMM,hit.length*1000);
          const world=hit.points.map(p=>toWorld?p.clone().applyMatrix4(toWorld):p);
          for(const p of world)if(!boundary.some(q=>q.distanceToSquared(p)<1e-14))boundary.push(p);
          worst.push({skinTriangle:offset/3,skinVertices:ids,pianoTriangle:other.triangle,object:other.object,midi,lineMM:hit.length*1000,points:world.map(p=>p.toArray()),pianoPoints:other.points.map(p=>(toWorld?p.clone().applyMatrix4(toWorld):p).toArray())});
        }
      };
      check(skin,this.fixed,-1);inspectSolid(-1);
      const nearby=new Set<typeof this.moving[number]>();
      for(let bin=Math.floor(skin.min.x/.02);bin<=Math.floor(skin.max.x/.02);bin++)for(const entry of this.keyBins.get(bin)??[])nearby.add(entry);
      for(const entry of nearby) {
        if(skin.min.x>entry.key.x+entry.index.max.x||skin.max.x<entry.key.x+entry.index.min.x)continue;
        const transformed=face(points.map(point=>point.clone().applyMatrix4(entry.inverse)) as Points);
        check(transformed,entry.index,entry.key.midi,entry.node.matrixWorld);inspectSolid(entry.key.midi);
      }
      if(!boundary.length)continue;
      let maximum=0;
      const sample=(p:Vector3)=>{
        witnessQueries++;const hit=inside(p),depthMM=hit.depth*1000;maximum=Math.max(maximum,depthMM);
        maximumSampledInteriorDepthMM=Math.max(maximumSampledInteriorDepthMM,depthMM);
        if(!hit.depthAccepted){interiorWitnessesAboveTolerance++;deepest.push({skinTriangle:offset/3,skinVertices:ids,midi:hit.midi,depthMM,exactDepth:hit.exactDepth,point:p.toArray()});}
      };
      points.forEach(sample);
      sample(boundary.reduce((sum,p)=>sum.add(p),new Vector3()).divideScalar(boundary.length));
      for(const edgePoint of boundary)for(const vertex of points)sample(edgePoint.clone().lerp(vertex,.5));
      for(let i=0;i<boundary.length;i++)for(let j=i+1;j<boundary.length;j++)sample(boundary[i].clone().lerp(boundary[j],.5));
      if(maximum<=1e-5&&!trianglePositive)unresolvedSkin.push(offset/3);
    }
    return {crossingPairs,crossedSkinTriangles:crossedSkin.size,touchPairs,coplanarPairs,maximumLineMM,maximumCoplanarAreaMM2,
      maximumSampledInteriorDepthMM,maximumTriangleDepthMM,analyticDepthViolations,analyticQueries,analyticCells,maximumAnalyticCells,degenerateSkinTriangles,
      suprema:suprema.sort((a,b)=>b.depthMM-a.depthMM).slice(0,retainAllWitnesses?undefined:6),interiorWitnessesAboveTolerance,witnessQueries,unresolvedSkinTriangles:unresolvedSkin,
      worst:worst.sort((a,b)=>b.lineMM-a.lineMM).slice(0,retainAllWitnesses?undefined:6),deepest:deepest.sort((a,b)=>b.depthMM-a.depthMM).slice(0,retainAllWitnesses?undefined:6),
      scope:'Every exported skin triangle against actual fixed piano and moving key solids. The maximum triangle depth is the one-sided upward-exit supremum of positive-area barycentric cells under exact dyadic projected facets, rational event heights and strict local 3D interior/first-exit classification; the strict depth gate compares the exact rational in millimetres, independently of the rounded display value; key depths use key-local Y and fixed solids use world Y. Coplanar overlap, boundary touch, line length and old midpoint samples remain separate diagnostics. This is a spatial surface check at one frame, not a swept-time certificate.'};
  }
}

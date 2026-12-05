/** Actual exported hand triangles shared by production preparation and independent frame review.
 * This module uses only Three geometry. Detection retains the original welded seam and line threshold semantics.
 */
import { Triangle, Vector3, type SkinnedMesh } from 'three';

export interface FingerSurfaceIntersection {
  a:number[];b:number[];fingers:[number,number];lineMM:number;points:number[][];
}

const handFaces=new WeakMap<SkinnedMesh,{indices:number[];weld:string[];finger:number}[]>();
export function actualFingerIntersections(mesh:SkinnedMesh,onHit?:(hit:FingerSurfaceIntersection)=>void) {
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
        if(crossing.length>.00005) {
          const hit:FingerSurfaceIntersection={a:faces[i].indices,b:faces[j].indices,fingers:[faces[i].finger+1,faces[j].finger+1],
            lineMM:crossing.length*1000,points:crossing.points.map(point=>point.toArray())};
          hits.push(hit);onHit?.(hit);
        }
      }
      prior.push(i);grid.set(cell,prior);
    }
  }
  return {pairs:hits.length,maxLineMM:Math.max(0,...hits.map(hit=>hit.lineMM)),worst:hits.sort((a,b)=>b.lineMM-a.lineMM).slice(0,4),
    scope:'Noncoplanar intersections between different dominant-finger surface triangles; welded adjacent triangles excluded. Not a penetration-depth measurement.'};
}

export interface FingerSelfPatch {
  id:string;fingers:[number,number];axis:Vector3;
  pairs:{a:number[];b:number[];triangles:[number,number];lineMM:number}[];
  translationMeters:number;candidateAxes:number;degenerateAxes:number;
}

function projection(points:readonly Vector3[],axis:Vector3) {
  let low=Infinity,high=-Infinity;
  for(const point of points){const value=point.dot(axis);low=Math.min(low,value);high=Math.max(high,value);}
  return {low,high};
}

/** Separating axes of the actual six triangle vertices, not a proxy volume.
 * Normalised edge directions make the degeneracy test independent of metre scale.
 * The in-plane axes also cover coplanar pairs; they do not change the authoritative detector.
 */
export function triangleSeparationAxes(a:readonly Vector3[],b:readonly Vector3[]) {
  if(a.length!==3||b.length!==3||![...a,...b].every(p=>p.toArray().every(Number.isFinite)))throw new Error('Invalid self-contact triangles.');
  const edges=(points:readonly Vector3[])=>points.map((p,i)=>points[(i+1)%3].clone().sub(p).normalize());
  const first=edges(a),second=edges(b),normalA=first[0].clone().cross(first[1]),normalB=second[0].clone().cross(second[1]);
  const degenerateFaces=Number(normalA.lengthSq()<=1e-20)+Number(normalB.lengthSq()<=1e-20);
  const proposed=[normalA,normalB,...first.flatMap(p=>second.map(q=>p.clone().cross(q))),
    ...first.map(p=>p.clone().cross(normalA)),...second.map(p=>p.clone().cross(normalB))];
  const axes:Vector3[]=[];let degenerateAxes=0;
  for(const axis of proposed) {
    if(axis.lengthSq()<=1e-20){degenerateAxes++;continue;}
    axes.push(axis.normalize());
  }
  return {axes,degenerateAxes,degenerateFaces};
}

/** A positive gap along any valid axis is a real separation certificate for this pair. */
export function trianglePairSeparation(a:readonly Vector3[],b:readonly Vector3[]) {
  const geometry=triangleSeparationAxes(a,b);let maximumGap=-Infinity;
  if(!geometry.degenerateFaces)for(const axis of geometry.axes) {
    const first=projection(a,axis),second=projection(b,axis);
    maximumGap=Math.max(maximumGap,second.low-first.high,first.low-second.high);
  }
  return {separated:!geometry.degenerateFaces&&maximumGap>0,maximumGap,
    degenerateFaces:geometry.degenerateFaces,degenerateAxes:geometry.degenerateAxes};
}

/** An active unilateral patch constraint, not a penetration-depth estimate.
 * Once any actual separating axis exists, a former patch direction imposes no ordering.
 * The 1 micrometre solver reserve is not an acceptance tolerance; the unchanged full detector remains authoritative.
 */
export function selfSeparationResidual(a:readonly Vector3[],b:readonly Vector3[],axis:Vector3) {
  if(!axis.toArray().every(Number.isFinite)||Math.abs(axis.lengthSq()-1)>1e-8)throw new Error('Invalid self-contact separation axis.');
  if(trianglePairSeparation(a,b).separated)return 0;
  const first=projection(a,axis),second=projection(b,axis);
  return Math.max(0,first.high-second.low+1e-6);
}

/** Intersecting pairs form a patch only when both participating surfaces are welded neighbours.
 * All pairs in a patch share one oriented direction. No hand, time, finger-pair, or active-note exception exists.
 */
export function fingerSelfPatches(mesh:SkinnedMesh,hits:readonly FingerSurfaceIntersection[]) {
  const attrs=mesh.geometry.attributes,index=mesh.geometry.index!;
  const weld=Array.from({length:attrs.position.count},(_,i)=>[attrs.position.getX(i),attrs.position.getY(i),attrs.position.getZ(i)]
    .map(value=>Math.round(value*1e6)).join(','));
  const triangleIDs=new Map<string,number>();
  for(let i=0;i<index.count;i+=3)triangleIDs.set([index.getX(i),index.getX(i+1),index.getX(i+2)].join(','),i/3);
  const points=new Map<number,Vector3>();
  const point=(i:number)=>{let value=points.get(i);if(!value){value=mesh.getVertexPosition(i,new Vector3()).applyMatrix4(mesh.matrixWorld);points.set(i,value);}return value;};
  const ordered=hits.map(hit=>{
    const reversed=hit.fingers[0]>hit.fingers[1],a=reversed?hit.b:hit.a,b=reversed?hit.a:hit.b;
    const fingers=(reversed?[hit.fingers[1],hit.fingers[0]]:[...hit.fingers]) as [number,number];
    const triangles=[triangleIDs.get(a.join(',')),triangleIDs.get(b.join(','))];
    if(triangles.some(value=>value===undefined))throw new Error('Self-contact triangle identity is missing.');
    return {a,b,fingers,triangles:triangles as [number,number],lineMM:hit.lineMM,wa:a.map(i=>weld[i]),wb:b.map(i=>weld[i])};
  }).sort((a,b)=>a.fingers[0]-b.fingers[0]||a.fingers[1]-b.fingers[1]||a.triangles[0]-b.triangles[0]||a.triangles[1]-b.triangles[1]);
  const parent=ordered.map((_,i)=>i),root=(i:number):number=>parent[i]===i?i:(parent[i]=root(parent[i]));
  for(let i=0;i<ordered.length;i++)for(let j=0;j<i;j++) {
    const a=ordered[i],b=ordered[j];
    if(a.fingers[0]===b.fingers[0]&&a.fingers[1]===b.fingers[1]
      &&a.wa.some(v=>b.wa.includes(v))&&a.wb.some(v=>b.wb.includes(v)))parent[root(i)]=root(j);
  }
  const components=new Map<number,typeof ordered>();
  ordered.forEach((pair,i)=>{const id=root(i),component=components.get(id)??[];component.push(pair);components.set(id,component);});
  const patches:FingerSelfPatch[]=[];
  for(const component of components.values()) {
    const first=[...new Set(component.flatMap(pair=>pair.a))].map(point),second=[...new Set(component.flatMap(pair=>pair.b))].map(point);
    const axes:Vector3[]=[];let degenerateAxes=0;
    for(const pair of component) {
      const geometry=triangleSeparationAxes(pair.a.map(point),pair.b.map(point));degenerateAxes+=geometry.degenerateAxes;
      if(geometry.degenerateFaces)throw new Error('An authoritative self intersection has a degenerate triangle.');
      for(const axis of geometry.axes)if(!axes.some(other=>Math.abs(other.dot(axis))>1-1e-10))axes.push(axis);
    }
    let selected:Vector3|undefined,minimum=Infinity;
    for(const axis of axes) {
      const a=projection(first,axis),b=projection(second,axis);
      for(const [sign,travel]of [[1,a.high-b.low],[-1,b.high-a.low]])if(Math.max(0,travel)<minimum) {
        minimum=Math.max(0,travel);selected=axis.clone().multiplyScalar(sign);
      }
    }
    if(!selected||!Number.isFinite(minimum))throw new Error('No finite actual self-contact separation direction.');
    patches.push({id:component[0].fingers.join(':')+':'+component.map(pair=>pair.triangles.join('/')).join(','),
      fingers:component[0].fingers,axis:selected,translationMeters:minimum,candidateAxes:axes.length,degenerateAxes,
      pairs:component.map(({a,b,triangles,lineMM})=>({a,b,triangles,lineMM}))});
  }
  return patches;
}

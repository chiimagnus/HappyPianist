import { Matrix4, Quaternion, Ray, Triangle, Vector3, type Mesh, type Object3D } from 'three';
import type geometry from '../../public/assets/r1/piano-geometry.json';
import {triangleUpwardDepth,compilePointDepth,projectedFacetOrientation,compareExactDepths,compareExactDepthMillimetres,type VerticalFacet,type TriangleDepthResult,type PointDepthResult,type CompiledPointDepth} from './triangleDepth.ts';
export const pianoPenetrationLimitMM=.05,pianoContactLimitMM=.4;

export type Key = (typeof geometry.keys)[number];

type Face=VerticalFacet&{min:Vector3;max:Vector3};
interface SurfaceFace {shape:Triangle;min:Vector3;max:Vector3;query:number;cap:boolean;}
interface CapFace {object:Object3D;face:number;surface:SurfaceFace;flat:boolean;}
interface Cell { top:number;bottom:number;faces:Face[];surfaces:SurfaceFace[];pointDepth?:CompiledPointDepth; }
const contactClearance=.00002;
const zeroPointDepth:PointDepthResult=Object.freeze({depth:0,exactDepth:Object.freeze({numerator:'0',denominator:'1',binaryExponent:0})});

/** Vertical solid queries built from the exported triangles, including bevels.
 * Oriented crossings retain the union of overlapping closed parts after material merging.
 * A depth is the upward exit distance, not a Euclidean signed-distance estimate.
 */
class VerticalSolid {
  private cells=new Map<number,Map<number,Cell>>();
  private query=0;
  private point=new Vector3();
  private closest=new Vector3();
  private escape=new Vector3();
  private normal=new Vector3();
  readonly bounds={min:new Vector3(Infinity,Infinity,Infinity),max:new Vector3(-Infinity,-Infinity,-Infinity)};
  triangles=0;
  private cellSize:number;
  private capTop:Triangle[]=[];
  private upperCap:SurfaceFace[]=[];
  private contactRegion?:{pose:number[];gap:number;interiorFraction:number;surfaces:{shape:Triangle;normal:Vector3;faces:Triangle[];min:Vector3;max:Vector3}[]};
  private capFaces=new Map<Object3D,Set<number>>();
  constructor(objects:Object3D[],toLocal=new Matrix4(),cellSize=.02,capTopY?:number) {
    this.cellSize=cellSize;
    const vertices=[new Vector3(),new Vector3(),new Vector3()],capFaces:CapFace[]=[];
    for(const object of objects) {
      const mesh=object as Mesh,index=mesh.geometry?.index,positions=mesh.geometry?.attributes.position;
      if(!positions)continue;
      const transform=toLocal.clone().multiply(mesh.matrixWorld),count=index?.count??positions.count;
      for(let offset=0;offset<count;offset+=3) {
        vertices.forEach((point,i)=>point.fromBufferAttribute(positions,index?index.getX(offset+i):offset+i).applyMatrix4(transform));
        const [a,b,c]=vertices;
        vertices.forEach(point=>{this.bounds.min.min(point);this.bounds.max.max(point);});
        const points=vertices.map(point=>point.toArray()),orientation=projectedFacetOrientation(points);
        const shape=new Triangle(a.clone(),b.clone(),c.clone());
        const flat=capTopY!==undefined&&orientation<0&&vertices.every(point=>Math.abs(point.y-capTopY)<1e-6);
        if(flat)this.capTop.push(shape);
        const surface:SurfaceFace={shape,min:new Vector3().copy(a).min(b).min(c),max:new Vector3().copy(a).max(b).max(c),query:0,cap:false};
        if(capTopY!==undefined)capFaces.push({object,face:offset/3,surface,flat});
        // Keep every authored facet. Zero projection is decided exactly by the compiled query.
        const face:Face={points,object:mesh.name,triangle:offset/3,min:surface.min,max:surface.max};
        const minX=Math.floor(Math.min(a.x,b.x,c.x)/cellSize),maxX=Math.floor(Math.max(a.x,b.x,c.x)/cellSize);
        const minZ=Math.floor(Math.min(a.z,b.z,c.z)/cellSize),maxZ=Math.floor(Math.max(a.z,b.z,c.z)/cellSize);
        for(let x=minX;x<=maxX;x++)for(let z=minZ;z<=maxZ;z++) {
          let column=this.cells.get(x);
          if(!column){column=new Map();this.cells.set(x,column);}
          let cell=column.get(z);
          if(!cell){cell={top:-Infinity,bottom:Infinity,faces:[],surfaces:[]};column.set(z,cell);}
          cell.top=Math.max(cell.top,a.y,b.y,c.y);cell.bottom=Math.min(cell.bottom,a.y,b.y,c.y);
          cell.faces.push(face);cell.surfaces.push(surface);
        }
        if(orientation!==0)this.triangles++;
      }
    }
    if(capTopY!==undefined)this.classifyCap(capFaces);
  }
  private classifyCap(faces:CapFace[]) {
    const parents=faces.map((_,index)=>index),edges=new Map<string,number>();
    const root=(index:number)=>{while(parents[index]!==index){parents[index]=parents[parents[index]];index=parents[index];}return index;};
    for(const [index,{surface:{shape}}] of faces.entries()) {
      const vertices=[shape.a,shape.b,shape.c].map(point=>point.toArray().join(','));
      for(let edge=0;edge<3;edge++) {
        const key=[vertices[edge],vertices[(edge+1)%3]].sort().join('|'),other=edges.get(key);
        if(other===undefined)edges.set(key,index);else parents[root(index)]=root(other);
      }
    }
    const topComponents=new Set(faces.flatMap((face,index)=>face.flat?[root(index)]:[]));
    if(topComponents.size!==1)throw new Error('Expected one connected actual key-cap top.');
    const body=faces.filter((_,index)=>topComponents.has(root(index)));
    const levels=[...new Set(body.flatMap(({surface:{shape}})=>[shape.a.y,shape.b.y,shape.c.y]))].sort((a,b)=>a-b);
    let gap=0,split=NaN;
    for(let i=1;i<levels.length;i++)if(levels[i]-levels[i-1]>gap){gap=levels[i]-levels[i-1];split=(levels[i]+levels[i-1])/2;}
    // ponytail: 生成源的挤出键帽在上下倒角环之间有唯一长直侧壁；不同拓扑必须重新声明可弹面，不能按当前朝上方向猜测。
    if(!(gap>(levels.at(-1)!-levels[0])*.5))throw new Error('Key-cap upper/lower rim topology is not separated.');
    for(const {object,face,surface} of body)if(surface.min.y>split) {
      if(surface.shape.getNormal(this.normal).y<=0)throw new Error('The static upper key-cap face must face upward.');
      surface.cap=true;this.upperCap.push(surface);let selected=this.capFaces.get(object);
      if(!selected){selected=new Set();this.capFaces.set(object,selected);}selected.add(face);
    }
  }
  isCapFace(object:Object3D,face:number|undefined|null) {
    return face!==undefined&&face!==null&&(this.capFaces.get(object)?.has(face)??false);
  }
  /** Actual finite flat cap triangles, including the narrower white-key tails. */
  closestCapTop(x:number,y:number,z:number,output:Vector3) {
    if(!this.capTop.length)throw new Error('Missing actual finite key-cap top triangles.');
    const point=this.point.set(x,y,z);let distance=Infinity;
    for(const triangle of this.capTop) {
      triangle.closestPointToPoint(point,this.closest);const squared=this.closest.distanceToSquared(point);
      if(squared<distance){distance=squared;output.copy(this.closest);}
    }
    return distance;
  }
  closestUpperCap(point:Vector3,output:Vector3) {
    let nearest=Infinity;
    for(const surface of this.upperCap) {
      const dx=Math.max(surface.min.x-point.x,0,point.x-surface.max.x),dy=Math.max(surface.min.y-point.y,0,point.y-surface.max.y),dz=Math.max(surface.min.z-point.z,0,point.z-surface.max.z);
      if(dx*dx+dy*dy+dz*dz>=nearest)continue;
      surface.shape.closestPointToPoint(point,this.closest);const squared=this.closest.distanceToSquared(point);
      if(squared<nearest){nearest=squared;output.copy(this.closest);}
    }
    if(!Number.isFinite(nearest))throw new Error('Missing actual finite upper key-cap triangles.');
  }
  /** Distance to the finite cap swept only vertically by the existing contact tolerance.
   * This keeps lateral gaps at concave notches and finite edges; a spherical fit reserve would erase them.
   */
  contactRegionDistance(point:Vector3,pose:Matrix4,gap:number,interiorFraction:number,output?:Vector3) {
    if(!this.contactRegion||this.contactRegion.gap!==gap||this.contactRegion.interiorFraction!==interiorFraction||pose.elements.some((value,index)=>value!==this.contactRegion!.pose[index])) {
      const surfaces=this.upperCap.map(({shape})=>{
        const vertices=[shape.a,shape.b,shape.c].map(point=>point.clone().applyMatrix4(pose));
        if(interiorFraction>0) {
          const center=vertices[0].clone().add(vertices[1]).add(vertices[2]).multiplyScalar(1/3);
          vertices.forEach(point=>point.lerp(center,interiorFraction));
        }
        const world=new Triangle(...vertices as [Vector3,Vector3,Vector3]),normal=world.getNormal(new Vector3());
        const top=vertices.map(point=>point.clone().add(new Vector3(0,gap,0))),bottom=vertices.map(point=>point.clone().add(new Vector3(0,-gap,0)));
        const faces=[new Triangle(...top as [Vector3,Vector3,Vector3]),new Triangle(...bottom as [Vector3,Vector3,Vector3])];
        for(let edge=0;edge<3;edge++) {
          const next=(edge+1)%3;
          faces.push(new Triangle(top[edge],bottom[edge],top[next]),new Triangle(bottom[edge],bottom[next],top[next]));
        }
        return {shape:world,normal,faces,min:new Vector3().copy(vertices[0]).min(vertices[1]).min(vertices[2]).add(new Vector3(0,-gap,0)),
          max:new Vector3().copy(vertices[0]).max(vertices[1]).max(vertices[2]).add(new Vector3(0,gap,0))};
      }).filter(surface=>surface.normal.y>0);
      this.contactRegion={pose:[...pose.elements],gap,interiorFraction,surfaces};
    }
    let nearest=Infinity;
    for(const surface of this.contactRegion.surfaces) {
      const dx=Math.max(surface.min.x-point.x,0,point.x-surface.max.x),dy=Math.max(surface.min.y-point.y,0,point.y-surface.max.y),dz=Math.max(surface.min.z-point.z,0,point.z-surface.max.z);
      if(dx*dx+dy*dy+dz*dz>=nearest)continue;
      const vertical=(surface.normal.dot(surface.shape.a)-surface.normal.dot(point))/surface.normal.y;
      this.closest.copy(point);this.closest.y+=vertical;
      if(Math.abs(vertical)<=gap&&surface.shape.containsPoint(this.closest)){output?.copy(point);return 0;}
      for(const face of surface.faces) {
        face.closestPointToPoint(point,this.closest);const squared=this.closest.distanceToSquared(point);
        if(squared<nearest){nearest=squared;output?.copy(this.closest);}
      }
    }
    if(!Number.isFinite(nearest))throw new Error('Missing actual finite upper key-contact region.');
    return nearest;
  }
  trianglePenetration(points:[Vector3,Vector3,Vector3]):TriangleDepthResult {
    const min=new Vector3().copy(points[0]).min(points[1]).min(points[2]),max=new Vector3().copy(points[0]).max(points[1]).max(points[2]),candidates=new Set<Face>();
    if(min.x<this.bounds.max.x&&max.x>this.bounds.min.x&&min.y<this.bounds.max.y&&max.y>this.bounds.min.y&&min.z<this.bounds.max.z&&max.z>this.bounds.min.z)
      for(let x=Math.floor(min.x/this.cellSize);x<=Math.floor(max.x/this.cellSize);x++)for(let z=Math.floor(min.z/this.cellSize);z<=Math.floor(max.z/this.cellSize);z++)
        for(const face of this.cells.get(x)?.get(z)?.faces??[])candidates.add(face);
    const faces=[...candidates];
    // A strict XZ interval separation cannot cover any skin point. A facet entirely
    // below the skin cannot affect its upper winding or first exit. Touching bounds
    // remain in the exact kernel; the solid's AABB never proves interior membership.
    const relevant=faces.filter(face=>!(face.max.x<min.x||face.min.x>max.x||face.max.z<min.z||face.min.z>max.z||face.max.y<min.y));
    const result=triangleUpwardDepth(points.map(p=>p.toArray()),relevant,{min:this.bounds.min.toArray(),max:this.bounds.max.toArray()});
    if(result.witness)result.witness.exitFace=faces.indexOf(relevant[result.witness.exitFace]);
    return result;
  }
  /** Downward ray against only the static upper cap and its upper rim bevels. */
  capBelow(ray:Ray,output:Vector3) {
    const far=.14;
    const endZ=ray.origin.z+ray.direction.z*far,column=this.cells.get(Math.floor(ray.origin.x/this.cellSize));
    if(!column)return false;
    const query=++this.query;let nearest=far,found=false;
    for(let iz=Math.floor(Math.min(ray.origin.z,endZ)/this.cellSize);iz<=Math.floor(Math.max(ray.origin.z,endZ)/this.cellSize);iz++) {
      const cell=column.get(iz);if(!cell)continue;
      for(const surface of cell.surfaces) {
        if(!surface.cap||surface.query===query)continue;surface.query=query;
        const {a,b,c}=surface.shape,hit=ray.intersectTriangle(a,b,c,true,this.closest);
        if(!hit)continue;
        const distance=(hit.y-ray.origin.y)*ray.direction.y+(hit.z-ray.origin.z)*ray.direction.z;
        if(distance>nearest)continue;
        nearest=distance;found=true;output.copy(hit);
      }
    }
    return found;
  }
  /** Continuous optimisation penalty; final acceptance still uses the upward interior query. */
  contactPenalty(x:number,y:number,z:number,upwardDepth:number) {
    const radius=Math.max(contactClearance,upwardDepth);
    if(x<this.bounds.min.x-radius||x>this.bounds.max.x+radius||y<this.bounds.min.y-radius||y>this.bounds.max.y+radius
      ||z<this.bounds.min.z-radius||z>this.bounds.max.z+radius)return 0;
    const point=this.point.set(x,y,z),closest=this.closest,escape=this.escape,query=++this.query;
    let nearest=radius*radius;
    for(let ix=Math.floor((x-radius)/this.cellSize);ix<=Math.floor((x+radius)/this.cellSize);ix++)
      for(let iz=Math.floor((z-radius)/this.cellSize);iz<=Math.floor((z+radius)/this.cellSize);iz++) {
        const cell=this.cells.get(ix)?.get(iz);
        if(!cell)continue;
        const dy=Math.max(cell.bottom-y,0,y-cell.top);
        if(dy*dy>=nearest)continue;
        for(const surface of cell.surfaces) {
          if(surface.query===query)continue;surface.query=query;
          const dx=Math.max(surface.min.x-x,0,x-surface.max.x),dy=Math.max(surface.min.y-y,0,y-surface.max.y),dz=Math.max(surface.min.z-z,0,z-surface.max.z);
          if(dx*dx+dy*dy+dz*dz>=nearest)continue;
          surface.shape.closestPointToPoint(point,closest);const distance=closest.distanceToSquared(point);
          if(distance>=nearest)continue;
          if(upwardDepth>0) {
            if(distance>1e-20)escape.copy(closest).sub(point).multiplyScalar(1e-7/Math.sqrt(distance)).add(closest);
            else escape.copy(closest).addScaledVector(surface.shape.getNormal(this.normal),1e-7);
            if(this.penetration(escape.x,escape.y,escape.z).depth>0)continue;
          }
          nearest=distance;
        }
      }
    return Math.max(0,contactClearance+(upwardDepth>0?1:-1)*Math.sqrt(nearest));
  }
  penetration(x:number,y:number,z:number):PointDepthResult {
    if(!Number.isFinite(x)||!Number.isFinite(y)||!Number.isFinite(z))throw Error('Finite actual point required.');
    if(x<this.bounds.min.x||x>this.bounds.max.x||y<this.bounds.min.y||y>this.bounds.max.y||z<this.bounds.min.z||z>this.bounds.max.z)return zeroPointDepth;
    const cell=this.cells.get(Math.floor(x/this.cellSize))?.get(Math.floor(z/this.cellSize));
    if(!cell||y>=cell.top||y<=cell.bottom)return zeroPointDepth;
    // The immutable cell owns its compiled planes for this solid's lifetime.
    cell.pointDepth??=compilePointDepth(cell.faces,{min:this.bounds.min.toArray(),max:this.bounds.max.toArray()});
    return cell.pointDepth.query([x,y,z]);
  }
}

export class PianoCollision {
  private fixed:VerticalSolid;
  private caps:{key:Key;solid:VerticalSolid}[]=[];
  private capByMIDI=new Map<number,{key:Key;solid:VerticalSolid;rest:Matrix4;posed:Matrix4;inverse:Matrix4;depth:number}>();
  private capRay=new Ray();
  private capPoint=new Vector3();
  private capRotation=new Quaternion();
  private capRotationMatrix=new Matrix4();
  private keyBins=new Map<number,{key:Key;solid:VerticalSolid}[]>();
  readonly evidence:{staticProjectedTriangles:number;keyProjectedTriangles:number;keyCount:number};
  constructor(piano:Object3D,keyboard:Iterable<Key>) {
    piano.updateMatrixWorld(true);
    const fixed:Object3D[]=[];
    piano.traverse(node=>{
      if(!(node as Mesh).isMesh)return;
      let owner:Object3D|null=node;
      while(owner&&!/^key_\d+$/.test(owner.name))owner=owner.parent;
      if(!owner)fixed.push(node);
    });
    this.fixed=new VerticalSolid(fixed);
    for(const key of keyboard) {
      const node=piano.getObjectByName(key.node);
      if(!node)throw new Error('Missing actual piano key '+key.node);
      const objects:Object3D[]=[];node.traverse(child=>{if((child as Mesh).isMesh)objects.push(child);});
      const solid=new VerticalSolid(objects,node.matrixWorld.clone().invert(),.012,key.top-key.pivot[1]),entry={key,solid,rest:node.matrixWorld.clone(),posed:new Matrix4(),inverse:new Matrix4(),depth:NaN};
      this.caps.push(entry);this.capByMIDI.set(key.midi,entry);
      for(let bin=Math.floor((solid.bounds.min.x+key.x-contactClearance)/.012);bin<=Math.floor((solid.bounds.max.x+key.x+contactClearance)/.012);bin++) {
        const list=this.keyBins.get(bin)??[];list.push(entry);this.keyBins.set(bin,list);
      }
    }
    this.evidence={staticProjectedTriangles:this.fixed.triangles,keyProjectedTriangles:this.caps.reduce((sum,entry)=>sum+entry.solid.triangles,0),keyCount:this.caps.length};
  }
  /** Static semantic membership shared with independent actual-mesh ray review. */
  isKeyCapFace(midi:number,object:Object3D,face:number|undefined|null) {
    const entry=this.capByMIDI.get(midi);if(!entry)throw new Error('Missing actual piano key '+midi);
    return entry.solid.isCapFace(object,face);
  }
  /** Project onto this key's exported cap, then retain its undeformed contact coordinate. */
  closestKeyTop(midi:number,point:Vector3,depth:number,output:Vector3,rest?:Vector3) {
    const entry=this.keyPose(midi,depth),local=this.capPoint.copy(point).applyMatrix4(entry.inverse);
    const squared=entry.solid.closestCapTop(local.x,local.y,local.z,output);
    rest?.copy(output).applyMatrix4(entry.rest);output.applyMatrix4(entry.posed);return squared;
  }
  private keyPose(midi:number,depth:number) {
    const entry=this.capByMIDI.get(midi);if(!entry)throw new Error('Missing actual piano key '+midi);
    if(entry.depth!==depth) {
      const halfAngle=entry.key.maxAngle*depth/2;
      this.capRotation.set(Math.sin(halfAngle),0,0,Math.cos(halfAngle));
      entry.posed.copy(entry.rest).multiply(this.capRotationMatrix.makeRotationFromQuaternion(this.capRotation));
      entry.inverse.copy(entry.posed).invert();entry.depth=depth;
    }
    return entry;
  }
  /** Recovery distance to the same finite cap, plus the unchanged ray-query footprint constraint. Neither is contact evidence. */
  closestKeyCap(midi:number,point:Vector3,depth:number,output:Vector3) {
    const entry=this.keyPose(midi,depth),{key,solid}=entry,local=this.capPoint.copy(point).applyMatrix4(entry.inverse);
    const footprintSquared=Math.max(Math.abs(local.x)-key.width*.5,0)**2+Math.max(-key.pivot[2]-local.z,0,local.z-(key.front-key.pivot[2]))**2;
    solid.closestUpperCap(local,output);output.applyMatrix4(entry.posed);
    return {distanceSquared:point.distanceToSquared(output),footprintSquared};
  }
  /** A restoration query, never contact evidence: distance to the unchanged finite contact domain. */
  contactRegionDistance(midi:number,point:Vector3,depth:number,gap:number,interiorFraction=0,recovery?:{closest:Vector3;footprint:Vector3}) {
    if(!Number.isFinite(gap)||gap<=0||!Number.isFinite(interiorFraction)||interiorFraction<0||interiorFraction>=1)throw new Error('Invalid finite contact restoration region.');
    const entry=this.keyPose(midi,depth),{key,solid}=entry,local=this.capPoint.copy(point).applyMatrix4(entry.inverse);
    const footprintSquared=Math.max(Math.abs(local.x)-key.width*.5,0)**2+Math.max(-key.pivot[2]-local.z,0,local.z-(key.front-key.pivot[2]))**2;
    if(recovery)recovery.footprint.set(Math.sign(local.x)*Math.max(Math.abs(local.x)-key.width*.5,0),0,
      local.z < -key.pivot[2]?local.z+key.pivot[2]:Math.max(local.z-(key.front-key.pivot[2]),0));
    return {distanceSquared:solid.contactRegionDistance(point,entry.posed,gap,interiorFraction,recovery?.closest),footprintSquared};
  }
  trianglePenetration(midi:number,points:[Vector3,Vector3,Vector3],depth:number):TriangleDepthResult {
    if(midi<0)return this.fixed.trianglePenetration(points);
    const entry=this.keyPose(midi,depth),local=points.map(p=>p.clone().applyMatrix4(entry.inverse)) as [Vector3,Vector3,Vector3],result=entry.solid.trianglePenetration(local);
    if(result.witness){
      const point=new Vector3().fromArray(result.witness.point),exit=point.clone();exit.y+=result.depth;
      result.witness.point=point.applyMatrix4(entry.posed).toArray();result.witness.exitPoint=exit.applyMatrix4(entry.posed).toArray();
    }
    return result;
  }
  solidPenetration(midi:number,point:Vector3,depth:number) {
    if(midi<0)return this.fixed.penetration(point.x,point.y,point.z);
    const entry=this.keyPose(midi,depth),local=this.capPoint.copy(point).applyMatrix4(entry.inverse);
    return entry.solid.penetration(local.x,local.y,local.z);
  }
  /** Actual finite vertical contact; nearness outside the key footprint is not contact. */
  keySurfaceContact(midi:number,point:Vector3,depth:number,output:Vector3,rest?:Vector3) {
    const entry=this.keyPose(midi,depth),{key,solid}=entry;
    const local=this.capPoint.copy(point).applyMatrix4(entry.inverse);
    if(Math.abs(local.x)>key.width*.5||local.z < -key.pivot[2]||local.z>key.front-key.pivot[2])return false;
    this.capRay.origin.copy(point);this.capRay.origin.y+=.08;this.capRay.direction.set(0,-1,0);
    this.capRay.applyMatrix4(entry.inverse);
    if(!solid.capBelow(this.capRay,output))return false;
    rest?.copy(output).applyMatrix4(entry.rest);output.applyMatrix4(entry.posed);
    return true;
  }
  penetration(point:Vector3,depths:ReadonlyMap<number,number>,continuousPenalty=false) {
    let result=this.fixed.penetration(point.x,point.y,point.z),midi=-1;
    let surfacePenalty=continuousPenalty?this.fixed.contactPenalty(point.x,point.y,point.z,result.depth):0;
    for(const {key,solid} of this.keyBins.get(Math.floor(point.x/.012))??[]) {
      const e=this.keyPose(key.midi,depths.get(key.midi)??0).inverse.elements;
      const x=e[0]*point.x+e[4]*point.y+e[8]*point.z+e[12],localY=e[1]*point.x+e[5]*point.y+e[9]*point.z+e[13],localZ=e[2]*point.x+e[6]*point.y+e[10]*point.z+e[14];
      const value=solid.penetration(x,localY,localZ);
      if(continuousPenalty)surfacePenalty=Math.max(surfacePenalty,solid.contactPenalty(x,localY,localZ,value.depth));
      if(value.exactDepth.numerator!=='0'&&(result.exactDepth.numerator==='0'||compareExactDepths(value.exactDepth,result.exactDepth)>0)){result=value;midi=key.midi;}
    }
    // Clearance is an ordinary posture preference; exact interior depth owns the final gate.
    const interiorPenalty=Math.max(0,surfacePenalty-contactClearance),depthAccepted=result.exactDepth.numerator==='0'||compareExactDepthMillimetres(result.exactDepth,pianoPenetrationLimitMM)<0;
    return {...result,midi,surfacePenalty,interiorPenalty,depthAccepted};
  }
}

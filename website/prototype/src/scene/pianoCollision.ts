import { Matrix4, Ray, Triangle, Vector3, type Mesh, type Object3D } from 'three';
import type geometry from '../../public/assets/r1/piano-geometry.json';

export type Key = (typeof geometry.keys)[number];

interface Face { ax:number;az:number;ay:number;bx:number;bz:number;by:number;cx:number;cz:number;cy:number;det:number;sign:number; }
interface SurfaceFace {shape:Triangle;min:Vector3;max:Vector3;query:number;}
interface Cell { top:number;bottom:number;faces:Face[];surfaces:SurfaceFace[]; }
const contactClearance=.00002;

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
  private ray=new Ray();
  readonly bounds={min:new Vector3(Infinity,Infinity,Infinity),max:new Vector3(-Infinity,-Infinity,-Infinity)};
  triangles=0;
  private cellSize:number;
  private capTop:Triangle[]=[];
  constructor(objects:Object3D[],toLocal=new Matrix4(),cellSize=.02,capTopY?:number) {
    this.cellSize=cellSize;
    const vertices=[new Vector3(),new Vector3(),new Vector3()];
    for(const object of objects) {
      const mesh=object as Mesh,index=mesh.geometry?.index,positions=mesh.geometry?.attributes.position;
      if(!positions)continue;
      const transform=toLocal.clone().multiply(mesh.matrixWorld),count=index?.count??positions.count;
      for(let offset=0;offset<count;offset+=3) {
        vertices.forEach((point,i)=>point.fromBufferAttribute(positions,index?index.getX(offset+i):offset+i).applyMatrix4(transform));
        const [a,b,c]=vertices;
        vertices.forEach(point=>{this.bounds.min.min(point);this.bounds.max.max(point);});
        const det=(b.x-a.x)*(c.z-a.z)-(b.z-a.z)*(c.x-a.x);
        const shape=new Triangle(a.clone(),b.clone(),c.clone());
        if(shape.getArea()<1e-14)continue;
        if(capTopY!==undefined&&det< -1e-14&&vertices.every(point=>Math.abs(point.y-capTopY)<1e-6))this.capTop.push(shape);
        const surface:SurfaceFace={shape,min:new Vector3().copy(a).min(b).min(c),max:new Vector3().copy(a).max(b).max(c),query:0};
        const face:Face|undefined=Math.abs(det)<1e-14?undefined:
          {ax:a.x,az:a.z,ay:a.y,bx:b.x,bz:b.z,by:b.y,cx:c.x,cz:c.z,cy:c.y,det,sign:det<0?1:-1};
        const minX=Math.floor(Math.min(a.x,b.x,c.x)/cellSize),maxX=Math.floor(Math.max(a.x,b.x,c.x)/cellSize);
        const minZ=Math.floor(Math.min(a.z,b.z,c.z)/cellSize),maxZ=Math.floor(Math.max(a.z,b.z,c.z)/cellSize);
        for(let x=minX;x<=maxX;x++)for(let z=minZ;z<=maxZ;z++) {
          let column=this.cells.get(x);
          if(!column){column=new Map();this.cells.set(x,column);}
          let cell=column.get(z);
          if(!cell){cell={top:-Infinity,bottom:Infinity,faces:[],surfaces:[]};column.set(z,cell);}
          cell.top=Math.max(cell.top,a.y,b.y,c.y);cell.bottom=Math.min(cell.bottom,a.y,b.y,c.y);
          if(face)cell.faces.push(face);cell.surfaces.push(surface);
        }
        if(face)this.triangles++;
      }
    }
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
  /** Match the actual downward mesh ray, including the finite cap's bevels. */
  capBelow(x:number,y:number,z:number,c:number,s:number,output:Vector3) {
    const ray=this.ray,far=.14;ray.origin.set(x,y+.08*c,z-.08*s);ray.direction.set(0,-c,s);
    const endZ=ray.origin.z+ray.direction.z*far,column=this.cells.get(Math.floor(x/this.cellSize));
    if(!column)return false;
    const query=++this.query;let nearest=far,found=false;
    for(let iz=Math.floor(Math.min(ray.origin.z,endZ)/this.cellSize);iz<=Math.floor(Math.max(ray.origin.z,endZ)/this.cellSize);iz++) {
      const cell=column.get(iz);if(!cell)continue;
      for(const surface of cell.surfaces) {
        if(surface.query===query)continue;surface.query=query;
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
            if(this.penetration(escape.x,escape.y,escape.z)>0)continue;
          }
          nearest=distance;
        }
      }
    return Math.max(0,contactClearance+(upwardDepth>0?1:-1)*Math.sqrt(nearest));
  }
  penetration(x:number,y:number,z:number) {
    if(x<this.bounds.min.x||x>this.bounds.max.x||y<this.bounds.min.y||y>this.bounds.max.y||z<this.bounds.min.z||z>this.bounds.max.z)return 0;
    const cell=this.cells.get(Math.floor(x/this.cellSize))?.get(Math.floor(z/this.cellSize));
    if(!cell||y>=cell.top||y<=cell.bottom)return 0;
    // Nanometre offset resolves shared triangle edges without moving the inspected skin.
    x+=1.324e-9;z+=.812e-9;
    const crossings:{y:number;sign:number}[]=[];
    let winding=0;
    for(const face of cell.faces) {
      const dx=x-face.ax,dz=z-face.az;
      const u=(dx*(face.cz-face.az)-dz*(face.cx-face.ax))/face.det;
      const v=((face.bx-face.ax)*dz-(face.bz-face.az)*dx)/face.det;
      if(u<0||v<0||u+v>1)continue;
      const height=face.ay+u*(face.by-face.ay)+v*(face.cy-face.ay);
      if(height>y){winding+=face.sign;crossings.push({y:height,sign:face.sign});}
    }
    if(winding<=0)return 0;
    crossings.sort((a,b)=>a.y-b.y);
    for(const crossing of crossings) {
      winding-=crossing.sign;
      if(winding<=0)return Math.max(0,crossing.y-y);
    }
    throw new Error('Piano collision surface does not close above the inspected point.');
  }
}

export class PianoCollision {
  private fixed:VerticalSolid;
  private caps:{key:Key;solid:VerticalSolid}[]=[];
  private capByMIDI=new Map<number,{key:Key;solid:VerticalSolid;pivot:Vector3}>();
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
      const solid=new VerticalSolid(objects,node.matrixWorld.clone().invert(),.012,key.top-key.pivot[1]),entry={key,solid,pivot:new Vector3().setFromMatrixPosition(node.matrixWorld)};
      this.caps.push(entry);this.capByMIDI.set(key.midi,entry);
      for(let bin=Math.floor((solid.bounds.min.x+key.x-contactClearance)/.012);bin<=Math.floor((solid.bounds.max.x+key.x+contactClearance)/.012);bin++) {
        const list=this.keyBins.get(bin)??[];list.push(entry);this.keyBins.set(bin,list);
      }
    }
    this.evidence={staticProjectedTriangles:this.fixed.triangles,keyProjectedTriangles:this.caps.reduce((sum,entry)=>sum+entry.solid.triangles,0),keyCount:this.caps.length};
  }
  /** Project onto this key's exported cap, then retain its undeformed contact coordinate. */
  closestKeyTop(midi:number,point:Vector3,depth:number,output:Vector3,rest?:Vector3) {
    const entry=this.capByMIDI.get(midi);if(!entry)throw new Error('Missing actual piano key '+midi);
    const {key,solid}=entry,angle=key.maxAngle*depth,c=Math.cos(angle),s=Math.sin(angle);
    const y=point.y-key.pivot[1],z=point.z-key.pivot[2];
    const squared=solid.closestCapTop(point.x-key.pivot[0],y*c+z*s,-y*s+z*c,output);
    const x=output.x+key.pivot[0],localY=output.y,localZ=output.z;
    rest?.set(x,key.pivot[1]+localY,key.pivot[2]+localZ);
    output.set(x,key.pivot[1]+localY*c-localZ*s,key.pivot[2]+localY*s+localZ*c);
    return squared;
  }
  /** Actual finite vertical contact; nearness outside the key footprint is not contact. */
  keySurfaceContact(midi:number,point:Vector3,depth:number,output:Vector3,rest?:Vector3) {
    const entry=this.capByMIDI.get(midi);if(!entry)throw new Error('Missing actual piano key '+midi);
    const {key,solid,pivot}=entry,angle=key.maxAngle*depth,c=Math.cos(angle),s=Math.sin(angle);
    const x=point.x-pivot.x,y=point.y-pivot.y,z=point.z-pivot.z,localY=y*c+z*s,localZ=-y*s+z*c;
    if(Math.abs(x)>key.width*.5||localZ < -key.pivot[2]||localZ>key.front-key.pivot[2])return false;
    if(!solid.capBelow(x,localY,localZ,c,s,output))return false;
    const localX=output.x,hitY=output.y,hitZ=output.z;
    rest?.set(pivot.x+localX,pivot.y+hitY,pivot.z+hitZ);
    output.set(pivot.x+localX,pivot.y+hitY*c-hitZ*s,pivot.z+hitY*s+hitZ*c);
    return true;
  }
  penetration(point:Vector3,depths:ReadonlyMap<number,number>,continuousPenalty=false) {
    let depth=this.fixed.penetration(point.x,point.y,point.z),midi=-1;
    let surfacePenalty=continuousPenalty?this.fixed.contactPenalty(point.x,point.y,point.z,depth):0;
    for(const {key,solid} of this.keyBins.get(Math.floor(point.x/.012))??[]) {
      const angle=key.maxAngle*(depths.get(key.midi)??0),c=Math.cos(angle),s=Math.sin(angle);
      const y=point.y-key.pivot[1],z=point.z-key.pivot[2];
      const x=point.x-key.pivot[0],localY=y*c+z*s,localZ=-y*s+z*c;
      const value=solid.penetration(x,localY,localZ);
      if(continuousPenalty)surfacePenalty=Math.max(surfacePenalty,solid.contactPenalty(x,localY,localZ,value));
      if(value>depth){depth=value;midi=key.midi;}
    }
    return {depth,midi,surfacePenalty};
  }
}

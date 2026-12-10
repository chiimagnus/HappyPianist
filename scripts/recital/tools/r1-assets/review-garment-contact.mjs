/** Offline actual GLB sleeve–torso review; no asset edits or natural-motion approval. */
import {readFile,writeFile,mkdir} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {createHash} from 'node:crypto';
import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
const args=process.argv.slice(2);
function option(name,fallback){const i=args.indexOf(name);if(i<0)return fallback;const value=args[i+1];if(!value||value.startsWith('--'))throw Error('Missing '+name);args.splice(i,2);return value;}
const cwd=fileURLToPath(new URL('../../',import.meta.url));
const candidateOption=option('--candidate',null),outputOption=option('--output',null);
if(!candidateOption||!outputOption)throw Error('Supply --candidate and a separate --output path; zero pose packets checks the actual bind surface only.');
const candidate=resolve(candidateOption),output=resolve(outputOption);
const require=createRequire(resolve(cwd,'package.json'));
const {createServer}=await import(require.resolve('vite'));
const {clone}=await import(require.resolve('three/addons/utils/SkeletonUtils.js'));
const {Vector3,Triangle,Ray}=await import(resolve(cwd,'node_modules/three/build/three.module.js'));
const packetPaths=args.map(p=>resolve(p));
const sha=bytes=>createHash('sha256').update(bytes).digest('hex');
const sourcePaths=[resolve(candidate,'performer.glb'),resolve(candidate,'performer-rig.json'),resolve(cwd,'tools/r1-assets/piano-surface-review.ts'),resolve(cwd,'tools/r1-assets/glb-for-review.ts'),new URL(import.meta.url).pathname,...packetPaths];
const bytes=new Map(await Promise.all(sourcePaths.map(async p=>[p,await readFile(p)])));
const rig=JSON.parse(bytes.get(resolve(candidate,'performer-rig.json')));
const server=await createServer({root:cwd,configFile:false,logLevel:'error',server:{middlewareMode:true,hmr:false,watch:null},appType:'custom'});
const torsoNames=new Set(['pelvis','spine','chest','neck','head']);
const C=.02,range=(low,high)=>{const result=[];for(let n=Math.floor(low/C);n<=Math.floor(high/C);n++)result.push(n);return result;};
const bounds=points=>({min:new Vector3(...[0,1,2].map(a=>Math.min(...points.map(p=>p.getComponent(a))))),max:new Vector3(...[0,1,2].map(a=>Math.max(...points.map(p=>p.getComponent(a)))))});
function entry(ids,vertices,id){const points=ids.map(i=>vertices[i]);return{ids,id,points,shape:new Triangle(...points),...bounds(points)};}
function addCell(map,key,value){const row=map.get(key)??[];row.push(value);map.set(key,row);}
function indexFaces(faces){const xyz=new Map(),xy=new Map();for(const face of faces)for(const x of range(face.min.x,face.max.x))for(const y of range(face.min.y,face.max.y)){addCell(xy,x+','+y,face);for(const z of range(face.min.z,face.max.z))addCell(xyz,x+','+y+','+z,face);}return{xyz,xy};}
const report={candidate,hashes:Object.fromEntries([...bytes].map(([p,b])=>[p,sha(b)])),selection:'Actual final GLB Performer_Sweater LBS. Torso triangles: every vertex torso >90% / all-arm <10%; side sleeve triangles: every vertex same-side upperarm+forearm >50%. Regions have no shared source vertices.',contact:'Shared triangleSurfaceContact, both edge directions and coplanar branch; plus opposite world-Z rays on actual torso triangles for whole sleeve vertices.',scope:'Finite offline diagnostic candidate poses, not a complete closed-body collision proof or natural-motion acceptance.',packets:[]};
try{
 const {loadReviewGLB}=await server.ssrLoadModule('/tools/r1-assets/glb-for-review.ts');
 const {triangleSurfaceContact}=await server.ssrLoadModule('/tools/r1-assets/piano-surface-review.ts');
 function wholeSurface(mesh){
  const geometry=mesh.geometry,index=geometry.index;mesh.skeleton.update();
  const vertices=Array.from({length:geometry.attributes.position.count},(_,i)=>mesh.getVertexPosition(i,new Vector3()).applyMatrix4(mesh.matrixWorld));
  const weld=Array.from({length:geometry.attributes.position.count},(_,i)=>new Vector3().fromBufferAttribute(geometry.attributes.position,i).applyMatrix4(mesh.matrixWorld).toArray().map(v=>v.toFixed(7)).join(','));
  const faces=Array.from({length:index.count/3},(_,id)=>entry([0,1,2].map(c=>index.getX(id*3+c)),vertices,id)),grid=indexFaces(faces);
  let crossingPairs=0,coplanarPairs=0,maxLineMM=0;const worst=[];
  for(const face of faces){
   const candidates=new Set();
   for(const x of range(face.min.x,face.max.x))for(const y of range(face.min.y,face.max.y))for(const z of range(face.min.z,face.max.z))for(const other of grid.xyz.get(x+','+y+','+z)??[])candidates.add(other);
   for(const other of candidates){
    if(other.id<=face.id||face.ids.some(i=>other.ids.some(j=>weld[i]===weld[j])))continue;
    const hit=triangleSurfaceContact(face.points,other.points);if(!hit)continue;
    if(hit.kind==='coplanar'){coplanarPairs++;continue;}if(hit.kind!=='crossing')continue;
    crossingPairs++;maxLineMM=Math.max(maxLineMM,hit.length*1000);
    worst.push({firstTriangle:face.id,firstVertices:face.ids,secondTriangle:other.id,secondVertices:other.ids,lineMM:hit.length*1000,points:hit.points.map(p=>p.toArray())});
   }
  }
  worst.sort((a,b)=>b.lineMM-a.lineMM);
  return {triangles:faces.length,crossingPairs,coplanarPairs,maxLineMM,worstCrossings:worst.slice(0,8),scope:'All nonadjacent triangle pairs of this actual mesh; exact shared bind vertices and UV seam copies excluded. No closed-body or continuous-path claim.'};
 }
 const {scene:template}=await loadReviewGLB(bytes.get(resolve(candidate,'performer.glb')));template.updateMatrixWorld(true);
 const oldOwner=template.getObjectByName('Performer_Sweater');const oldMeshes=[];oldOwner.traverse(o=>{if(o.isSkinnedMesh)oldMeshes.push(o);});
 if(oldMeshes.length!==1)throw Error('Expected single sweater primitive owner');
 const oldMesh=oldMeshes[0],g=oldMesh.geometry,indices=g.index;
 const armBind=Object.fromEntries(['l','r'].map(side=>{const shoulder=template.getObjectByName('upperarm_'+side).getWorldPosition(new Vector3()),elbow=template.getObjectByName('forearm_'+side).getWorldPosition(new Vector3());return[side,{shoulder,axis:elbow.clone().sub(shoulder)}];}));
 const info=Array.from({length:g.attributes.position.count},(_,i)=>{
  const joints=[0,1,2,3].map(slot=>oldMesh.skeleton.bones[g.attributes.skinIndex.getComponent(i,slot)].name),weights=[0,1,2,3].map(slot=>g.attributes.skinWeight.getComponent(i,slot));
  const torso=joints.reduce((sum,n,s)=>sum+(torsoNames.has(n)?weights[s]:0),0),arm=joints.reduce((sum,n,s)=>sum+(/^(upperarm_|forearm_|hand_)/.test(n)?weights[s]:0),0);
  const sides=Object.fromEntries(['l','r'].map(side=>[side,joints.reduce((sum,n,s)=>sum+(n==='upperarm_'+side||n==='forearm_'+side?weights[s]:0),0)]));
  const rest=new Vector3().fromBufferAttribute(g.attributes.position,i).applyMatrix4(oldMesh.matrixWorld);
  const restFractions=Object.fromEntries(Object.entries(armBind).map(([side,b])=>[side,rest.clone().sub(b.shoulder).dot(b.axis)/b.axis.lengthSq()]));
  return{torso,arm,sides,joints,weights,restFractions,weldKey:rest.toArray().map(v=>v.toFixed(7)).join(',')};
 });
 const allTriangles=Array.from({length:indices.count/3},(_,id)=>({id,ids:[0,1,2].map(c=>indices.getX(id*3+c))}));
 const bodyTriangles=allTriangles.filter(t=>t.ids.every(i=>info[i].torso>.9&&info[i].arm<.1));
 const sleeveTriangles=Object.fromEntries(['l','r'].map(side=>[side,allTriangles.filter(t=>t.ids.every(i=>info[i].sides[side]>.5))]));
 const neutralBones=Object.fromEntries(Object.keys(rig.bones).map(name=>{const b=template.getObjectByName(name);return[name,{position:b.position.toArray(),quaternion:b.quaternion.toArray(),scale:b.scale.toArray(),worldMatrix:b.matrixWorld.toArray()}];}));
 oldMesh.skeleton.update();const neutralSamples=Array.from({length:45},(_,i)=>{const index=Math.floor(i*(g.attributes.position.count-1)/44);return{index,rest:new Vector3().fromBufferAttribute(g.attributes.position,index).toArray(),posed:oldMesh.getVertexPosition(index,new Vector3()).applyMatrix4(oldMesh.matrixWorld).toArray()};});
 const packets=[{path:'actual current GLB bind pose; no runtime arm solve',packet:{frames:[{time:0,label:'actual-bind',bind:neutralBones,bones:neutralBones,meshes:[{name:oldMesh.name,object:'Performer_Sweater',samples:neutralSamples}]}]}},...packetPaths.map(path=>({path,packet:JSON.parse(bytes.get(path))}))];
 for(const {path:packetPath,packet} of packets){
  const row={path:packetPath,frames:[]};
  for(const frame of packet.frames){
   const root=clone(template);root.updateMatrixWorld(true);let bindError=0;
   for(const name of Object.keys(rig.bones)){
    const b=root.getObjectByName(name),old=frame.bind[name],p=frame.bones[name];if(!b||!old||!p)throw Error('Missing complete bone frame');
    bindError=Math.max(bindError,...b.matrixWorld.elements.map((v,i)=>Math.abs(v-old.worldMatrix[i])));
    b.position.fromArray(p.position);b.quaternion.fromArray(p.quaternion).normalize();b.scale.fromArray(p.scale);
   }
   if(bindError>2e-5)throw Error('Candidate mechanical bind differs from packet');
   root.traverse(object=>{
    if(!object.morphTargetDictionary||!object.morphTargetInfluences)return;
    let owner=object;while(owner&&!frame.morphs?.[owner.name])owner=owner.parent;
    for(const [name,index] of Object.entries(object.morphTargetDictionary))object.morphTargetInfluences[index]=owner?frame.morphs[owner.name][name]??0:0;
   });
   root.updateMatrixWorld(true);const owner=root.getObjectByName('Performer_Sweater');let mesh;owner.traverse(o=>{if(o.isSkinnedMesh)mesh=o;});mesh.skeleton.update();
   const vertices=Array.from({length:g.attributes.position.count},(_,i)=>mesh.getVertexPosition(i,new Vector3()).applyMatrix4(mesh.matrixWorld));
   let sampleError=0,boneWorldError=0,suppliedSkinSamples=0;
   for(const [name,pose] of Object.entries(frame.bones))boneWorldError=Math.max(boneWorldError,...root.getObjectByName(name).matrixWorld.elements.map((v,i)=>Math.abs(v-pose.worldMatrix[i])));
   if(boneWorldError>2e-6)throw Error('Complete reconstructed bone frames disagree with packet '+boneWorldError);
   for(const source of frame.meshes){
    const sampleMesh=root.getObjectByName(source.name);if(!sampleMesh?.isSkinnedMesh)throw Error('Cannot match actual supplied skin '+source.name);
    sampleMesh.skeleton.update();
    for(const sample of source.samples){const point=sampleMesh.getVertexPosition(sample.index,new Vector3()).applyMatrix4(sampleMesh.matrixWorld);sampleError=Math.max(sampleError,point.distanceTo(new Vector3().fromArray(sample.posed)));suppliedSkinSamples++;}
   }
   if(!suppliedSkinSamples||sampleError>2e-6)throw Error('Actual GLB skin disagrees with supplied pose samples '+sampleError);
   const wholeSweater=wholeSurface(mesh),collars=[];
   root.getObjectByName('Performer_Collar').traverse(object=>{if(object.isSkinnedMesh)collars.push(object);});
   if(collars.length!==1)throw Error('Expected single collar primitive owner');
   const wholeCollar=wholeSurface(collars[0]);
   const body=bodyTriangles.map(t=>entry(t.ids,vertices,t.id)),grid=indexFaces(body);const total=bounds(body.flatMap(t=>t.points));
   const frameReport={time:frame.time,label:frame.label,bindError,boneWorldError,sampleError,suppliedSkinSamples,suppliedMeshOwners:frame.meshes.map(m=>m.object),wholeSweater,wholeCollar,torsoTriangles:body.length,sleeves:{}};
   for(const side of ['l','r']){
    let crossingPairs=0,touchPairs=0,coplanarPairs=0,maxLineMM=0,maxAreaMM2=0,midAndDistalCrossingPairs=0;const worst=[],crossed=new Set();
    for(const triangle of sleeveTriangles[side]){
     const face=entry(triangle.ids,vertices,triangle.id),candidates=new Set();
     for(const x of range(face.min.x,face.max.x))for(const y of range(face.min.y,face.max.y))for(const z of range(face.min.z,face.max.z))for(const t of grid.xyz.get(x+','+y+','+z)??[])candidates.add(t);
     for(const other of candidates){
      const hit=triangleSurfaceContact(face.points,other.points);if(!hit)continue;
      if(hit.kind==='coplanar'){coplanarPairs++;maxAreaMM2=Math.max(maxAreaMM2,hit.area*1e6);continue;}
      if(hit.kind==='touch'){touchPairs++;continue;}
      crossingPairs++;crossed.add(face.id);maxLineMM=Math.max(maxLineMM,hit.length*1000);
      const restUpperArmFraction=face.ids.reduce((sum,i)=>sum+info[i].restFractions[side],0)/3;
      if(restUpperArmFraction>=.5)midAndDistalCrossingPairs++;
      worst.push({armTriangle:face.id,armVertices:face.ids,torsoTriangle:other.id,torsoVertices:other.ids,restUpperArmFraction,lineMM:hit.length*1000,points:hit.points.map(p=>p.toArray())});
     }
    }
    const inside=[];let noBracketRays=0;
    const frontRay=new Ray(new Vector3(),new Vector3(0,0,1)),backRay=new Ray(new Vector3(),new Vector3(0,0,-1));
    for(let i=0;i<vertices.length;i++){
     if(info[i].sides[side]<=.5)continue;const point=vertices[i];let front=null,back=null;
     frontRay.origin.set(point.x,point.y,total.min.z-.1);backRay.origin.set(point.x,point.y,total.max.z+.1);
     for(const t of grid.xy.get(Math.floor(point.x/C)+','+Math.floor(point.y/C))??[]){
      const f=frontRay.intersectTriangle(...t.points,false,new Vector3());if(f&&(!front||f.z<front.point.z))front={point:f,triangle:t};
      const b=backRay.intersectTriangle(...t.points,false,new Vector3());if(b&&(!back||b.z>back.point.z))back={point:b,triangle:t};
     }
     if(!front||!back){noBracketRays++;continue;}
     if(point.z>front.point.z+1e-6&&point.z<back.point.z-1e-6){
      const depth=Math.min(point.z-front.point.z,back.point.z-point.z)*1000;
      inside.push({vertex:i,restUpperArmFraction:info[i].restFractions[side],point:point.toArray(),frontDepthMM:(point.z-front.point.z)*1000,backDepthMM:(back.point.z-point.z)*1000,minAxialDepthMM:depth,joints:info[i].joints,weights:info[i].weights});
     }
    }
    inside.sort((a,b)=>b.minAxialDepthMM-a.minAxialDepthMM);worst.sort((a,b)=>b.lineMM-a.lineMM);
    const midAndDistal=inside.filter(v=>v.restUpperArmFraction>=.5);
    frameReport.sleeves[side]={triangles:sleeveTriangles[side].length,crossingPairs,midAndDistalCrossingPairs,midAndDistalInsideVertices:midAndDistal.length,midAndDistalMaxAxialDepthMM:midAndDistal[0]?.minAxialDepthMM??0,crossedTriangles:crossed.size,touchPairs,coplanarPairs,maxLineMM,maxAreaMM2,bracketedSleeveVertices:inside.length,maxAxialInteriorDepthMM:inside[0]?.minAxialDepthMM??0,noBracketRays,worstCrossings:worst.slice(0,8),deepestVertices:inside.slice(0,8)};
   }
   row.frames.push(frameReport);console.log(JSON.stringify({packet:packetPath,time:frame.time,wholeSweater:{crossingPairs:wholeSweater.crossingPairs,coplanarPairs:wholeSweater.coplanarPairs,maxLineMM:wholeSweater.maxLineMM},wholeCollar:{crossingPairs:wholeCollar.crossingPairs,coplanarPairs:wholeCollar.coplanarPairs,maxLineMM:wholeCollar.maxLineMM},sleeves:Object.fromEntries(Object.entries(frameReport.sleeves).map(([side,r])=>[side,{crossingPairs:r.crossingPairs,midAndDistalCrossingPairs:r.midAndDistalCrossingPairs,maxLineMM:r.maxLineMM,insideVertices:r.bracketedSleeveVertices,midAndDistalInsideVertices:r.midAndDistalInsideVertices,maxAxialDepthMM:r.maxAxialInteriorDepthMM,midAndDistalMaxAxialDepthMM:r.midAndDistalMaxAxialDepthMM}]))}));
  }
  report.packets.push(row);
 }
 for(const path of sourcePaths)if(sha(await readFile(path))!==sha(bytes.get(path)))throw Error('Review input changed '+path);
 await mkdir(resolve(output,'..'),{recursive:true});await writeFile(output,JSON.stringify(report,null,2)+'\n');
}finally{await server.close();}

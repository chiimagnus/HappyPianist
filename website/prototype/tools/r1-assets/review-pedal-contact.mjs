// Reproduce finite leaf / whole skinned shoe contact checks on the current production assets.
// Run from website/prototype; no browser or source mutation. Numerical sampling is not visual sign-off.
import {readFile,writeFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {createServer} from 'vite';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {clone} from 'three/addons/utils/SkeletonUtils.js';
import {Vector3,Triangle,Ray} from 'three';
const files=['src/scene/lowerBody.ts','src/scene/motion.ts','public/assets/r1/performer.glb','public/assets/r1/piano.glb','public/assets/r1/piano-geometry.json'];
const bytes=new Map(await Promise.all(files.map(async f=>[f,await readFile(f)])));
const hash=b=>createHash('sha256').update(b).digest('hex'),hashes=Object.fromEntries([...bytes].map(([f,b])=>[f,hash(b)]));
function stripped(raw){const len=raw.readUInt32LE(12),g=JSON.parse(raw.subarray(20,20+len));function clean(v){if(!v||typeof v!=='object')return;for(const k of Object.keys(v)){if(/Texture$/.test(k))delete v[k];else clean(v[k]);}}for(const m of g.materials??[])clean(m);delete g.images;delete g.textures;delete g.samplers;const j=Buffer.from(JSON.stringify(g)),p=Buffer.alloc(Math.ceil(j.length/4)*4,32);j.copy(p);const bin=raw.subarray(20+len),h=Buffer.alloc(20);h.writeUInt32LE(0x46546c67,0);h.writeUInt32LE(2,4);h.writeUInt32LE(20+p.length+bin.length,8);h.writeUInt32LE(p.length,12);h.writeUInt32LE(0x4e4f534a,16);const b=Buffer.concat([h,p,bin]);return b.buffer.slice(b.byteOffset,b.byteOffset+b.byteLength);}
const loader=new GLTFLoader();
const [{scene:original},{scene:piano}]=await Promise.all([loader.parseAsync(stripped(bytes.get(files[2])),''),loader.parseAsync(stripped(bytes.get(files[3])),'')]);
const vite=await createServer({logLevel:'error',server:{middlewareMode:true},appType:'custom'});
try{
 const lower=await vite.ssrLoadModule('/src/scene/lowerBody.ts'),motion=await vite.ssrLoadModule('/src/scene/motion.ts');
 const contract=motion.pianoGeometry.sustain,pedal=piano.getObjectByName(contract.node),leaves=[];pedal.traverse(n=>{if(n.isMesh)leaves.push(n);});
 function patch(mesh){const points=Array.from({length:mesh.geometry.attributes.position.count},(_,i)=>mesh.getVertexPosition(i,new Vector3()).applyMatrix4(mesh.matrixWorld));const idx=mesh.geometry.index,tris=[];for(let i=0;i<idx.count;i+=3)tris.push(new Triangle(points[idx.getX(i)],points[idx.getX(i+1)],points[idx.getX(i+2)]));return {name:mesh.name,points,tris};}
 function closest(point,patches){let d=Infinity,result=null;const v=new Vector3();for(const p of patches)for(const t of p.tris){t.closestPointToPoint(point,v);if(v.distanceToSquared(point)<d){d=v.distanceToSquared(point);result=v.clone();}}return {point:result,distance:Math.sqrt(d)};}
 function projected(patches){return patches.map(p=>({name:p.name,tris:p.tris.map(t=>{const {a,b,c}=t;return {a,b,c,minX:Math.min(a.x,b.x,c.x),maxX:Math.max(a.x,b.x,c.x),minZ:Math.min(a.z,b.z,c.z),maxZ:Math.max(a.z,b.z,c.z),den:(b.z-c.z)*(a.x-c.x)+(c.x-b.x)*(a.z-c.z)};}).filter(t=>Math.abs(t.den)>1e-12)}));}
 function inside(point,parts){let max=0;for(const part of parts){const hits=[];for(const t of part.tris){if(point.x<t.minX-1e-8||point.x>t.maxX+1e-8||point.z<t.minZ-1e-8||point.z>t.maxZ+1e-8)continue;const u=((t.b.z-t.c.z)*(point.x-t.c.x)+(t.c.x-t.b.x)*(point.z-t.c.z))/t.den,v=((t.c.z-t.a.z)*(point.x-t.c.x)+(t.a.x-t.c.x)*(point.z-t.c.z))/t.den;if(u>=-1e-8&&v>=-1e-8&&u+v<=1+1e-8)hits.push(u*t.a.y+v*t.b.y+(1-u-v)*t.c.y);}const ys=[...new Set(hits.map(y=>y.toFixed(7)))].map(Number);if(ys.filter(y=>y>point.y+1e-7).length%2===1)max=Math.max(max,Math.min(...ys.map(y=>Math.abs(y-point.y))));}return max;}
 pedal.rotation.x=0;piano.updateMatrixWorld(true);const restLeaves=leaves.map(patch),results=[];
 for(const z of [contract.contactRest[2]]){
  const ray=new Ray(new Vector3(contract.contactRest[0],.4,z),new Vector3(0,-1,0)),point=new Vector3(),ys=[];
  for(const part of restLeaves)for(const tri of part.tris)if(ray.intersectTriangle(tri.a,tri.b,tri.c,false,point))ys.push(point.y);
  if(!ys.length){results.push({z,error:'no actual leaf intersection'});continue;}
  const y=Math.max(...ys);if(Math.abs(y-contract.contactRest[1])>.0001)throw new Error('Actual pedal top differs from contact contract by more than 0.1mm');
  const character=clone(original),body=new lower.LowerBodyMotion(character),shoes=[];character.traverse(n=>{if(n.isSkinnedMesh&&/loafer.*_r_/i.test(n.name))shoes.push(n);});
  let maxUnreachable=0;const solve=body.solveLeg.bind(body);body.solveLeg=(leg,ankle,rotation,side)=>{maxUnreachable=Math.max(maxUnreachable,motion.solveTwoLink(leg.thigh.getWorldPosition(new Vector3()),ankle,new Vector3(side*.17,.55,.11),...leg.lengths).unreachable);return solve(leg,ankle,rotation,side);};
  const result={z,raycastY:y,samples:1001,maxGapMM:0,maxInsideMM:0,insideOverPoint5MM:0,minShoeYMM:Infinity,maxLegUnreachableMM:0,maxContactTargetResidualMM:0,maxHeelXZDisplacementMM:0,maxHeelStepMM:0,maxSupportXZDisplacementMM:0,worst:null,contacts:[]};
  let firstHeel=null,prevHeel=null,firstSupport=null;
  for(let d=0;d<=1000;d++){
   const depth=d/1000;body.pose(depth);pedal.rotation.x=contract.maxAngle*depth;character.updateMatrixWorld(true);piano.updateMatrixWorld(true);shoes.forEach(m=>m.skeleton.update());
   const shoePatches=shoes.map(patch),leafPatches=leaves.map(patch),marker=character.getObjectByName('pedal_contact_r').getWorldPosition(new Vector3());
   const sole=closest(marker,shoePatches),surface=closest(sole.point,leafPatches);
   const allShoePoints=shoePatches.flatMap(p=>p.points),support=allShoePoints.reduce((a,b)=>b.y<a.y?b:a).clone();
   const heel=character.getObjectByName('heel_r').getWorldPosition(new Vector3());
   if(!firstHeel){firstHeel=heel.clone();firstSupport=support.clone();} if(prevHeel)result.maxHeelStepMM=Math.max(result.maxHeelStepMM,heel.distanceTo(prevHeel)*1000);prevHeel=heel.clone();
   result.maxHeelXZDisplacementMM=Math.max(result.maxHeelXZDisplacementMM,Math.hypot(heel.x-firstHeel.x,heel.z-firstHeel.z)*1000);
   result.maxSupportXZDisplacementMM=Math.max(result.maxSupportXZDisplacementMM,Math.hypot(support.x-firstSupport.x,support.z-firstSupport.z)*1000);
   const target=new Vector3();
   const a=contract.maxAngle*depth,dy=contract.contactRest[1]-contract.pivot[1],dz=contract.contactRest[2]-contract.pivot[2];target.set(contract.contactRest[0],contract.pivot[1]+dy*Math.cos(a)-dz*Math.sin(a),contract.pivot[2]+dy*Math.sin(a)+dz*Math.cos(a));
   result.maxContactTargetResidualMM=Math.max(result.maxContactTargetResidualMM,marker.distanceTo(target)*1000);result.maxGapMM=Math.max(result.maxGapMM,surface.distance*1000);
   result.minShoeYMM=Math.min(result.minShoeYMM,...shoePatches.flatMap(p=>p.points.map(p=>p.y*1000)));
   const pts=new Map();for(const part of leafPatches){for(const p of part.points)pts.set(p.toArray().map(n=>n.toFixed(7)).join(','),p);for(const t of part.tris){const p=t.getMidpoint(new Vector3());pts.set(p.toArray().map(n=>n.toFixed(7)).join(','),p);}}
   const parts=projected(shoePatches);
   for(const p of pts.values()){const amount=inside(p,parts)*1000;if(amount>.5)result.insideOverPoint5MM++;if(amount>result.maxInsideMM){result.maxInsideMM=amount;result.worst={depth,pedalPoint:p.toArray(),verticalInsideMM:amount};}}
   if(d===0||d===500||d===1000)result.contacts.push({depth,heel:heel.toArray(),support:support.toArray(),target:target.toArray(),marker:marker.toArray(),sole:sole.point.toArray(),leaf:surface.point.toArray(),gapMM:surface.distance*1000});
  }
  result.maxLegUnreachableMM=maxUnreachable*1000;results.push(result);
 }
 const changed=[];for(const f of files)if(hash(await readFile(f))!==hashes[f])changed.push(f);
 const report={hashes,changed,criteria:'Candidate valid only if actual sole/leaf gap <=0.5mm and sampled leaf vertices/triangle centroids are never >0.5mm inside a closed shoe part; all floor and reach constraints also checked.',results,valid:results.filter(r=>r.maxGapMM<=.5&&r.maxInsideMM<=.5&&r.minShoeYMM>=.99&&r.maxLegUnreachableMM<.1).map(r=>r.z)};
 await writeFile('/tmp/happypianist-r1-pedal-contact-rolling-review.json',JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify({hashes,changed,valid:report.valid,results},null,2));
}finally{await vite.close();}
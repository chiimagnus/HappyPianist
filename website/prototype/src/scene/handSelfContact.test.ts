import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Bone, BufferGeometry, Float32BufferAttribute, Uint16BufferAttribute, Skeleton, SkinnedMesh, MeshBasicMaterial, Matrix4, Quaternion, Vector3 } from 'three';
import { createServer } from 'vite';
import { actualFingerIntersections, fingerSelfPatches, selfSeparationResidual, trianglePairSeparation, triangleSeparationAxes, type FingerSurfaceIntersection } from './handSelfContact.ts';

const points=(values:number[][])=>values.map(value=>new Vector3(...value as [number,number,number]).multiplyScalar(.01));
const first=points([[-1,-1,0],[1,-1,0],[0,1,0]]),second=points([[0,-.5,-1],[0,-.5,1],[0,.5,0]]);
function meshFor(triangles:Vector3[][],fingers:number[]) {
  const geometry=new BufferGeometry(),positions=triangles.flatMap(triangle=>triangle.flatMap(point=>point.toArray()));
  geometry.setAttribute('position',new Float32BufferAttribute(positions,3));
  geometry.setIndex(Array.from({length:positions.length/3},(_,index)=>index));
  geometry.setAttribute('skinIndex',new Uint16BufferAttribute(triangles.flatMap((_,i)=>Array.from({length:3},()=>[fingers[i]-1,0,0,0]).flat()),4));
  geometry.setAttribute('skinWeight',new Float32BufferAttribute(Array.from({length:positions.length/3},()=>[1,0,0,0]).flat(),4));
  const bones=['thumb','index','middle','ring','little'].map(name=>{const bone=new Bone();bone.name=name+'_1_l';return bone;});
  const mesh=new SkinnedMesh(geometry,new MeshBasicMaterial());bones.forEach(bone=>mesh.add(bone));mesh.updateMatrixWorld(true);mesh.bind(new Skeleton(bones));
  return mesh;
}
test('all ten finger pairs share the unchanged real-triangle detector and mirrored separation',()=>{
  for(let a=1;a<=5;a++)for(let b=a+1;b<=5;b++)for(const mirror of [1,-1]) {
    const transform=(triangle:Vector3[])=>triangle.map(point=>new Vector3(point.x*mirror,point.y,point.z));
    const mesh=meshFor([transform(first),transform(second)],[a,b]),hits:FingerSurfaceIntersection[]=[];
    const report=actualFingerIntersections(mesh,hit=>hits.push(hit));
    assert.equal(report.pairs,1);assert.equal(hits.length,1);
    const patches=fingerSelfPatches(mesh,hits);assert.equal(patches.length,1);assert.deepEqual(patches[0].fingers,[a,b]);
    const pair=patches[0].pairs[0],point=(index:number)=>mesh.getVertexPosition(index,new Vector3()).applyMatrix4(mesh.matrixWorld);
    const pa=pair.a.map(point),pb=pair.b.map(point),before=selfSeparationResidual(pa,pb);
    const shifted=pb.map(point=>point.clone().add(new Vector3(.1,0,0)));
    assert.ok(before>0);assert.equal(selfSeparationResidual(pa,shifted),0);
  }
});
test('same dominant finger and welded adjacent faces retain their exact original exclusions',()=>{
  assert.equal(actualFingerIntersections(meshFor([first,second],[3,3])).pairs,0);
  const touching=[first[0].clone(),new Vector3(0,-.005,-.01),new Vector3(0,.005,.01)];
  assert.equal(actualFingerIntersections(meshFor([first,touching],[3,4])).pairs,0);
});
test('an old patch plane imposes no constraint after actual separation along another axis',()=>{
  const axis=new Vector3(0,0,1),shifted=second.map(point=>point.clone().add(new Vector3(4,0,0)));
  assert.ok(Math.max(...first.map(p=>p.dot(axis)))-Math.min(...shifted.map(p=>p.dot(axis)))>0);
  assert.equal(trianglePairSeparation(first,shifted).separated,true);
  assert.equal(selfSeparationResidual(first,shifted),0);
  assert.ok(selfSeparationResidual(first,second)>0);
});
test('coplanar separating axes and degenerate geometry remain explicit without accepting invalid contact',()=>{
  const coplanar=first.map(point=>point.clone().add(new Vector3(4,0,0)));
  assert.equal(trianglePairSeparation(first,coplanar).separated,true);
  const degenerate=points([[0,0,0],[0,0,0],[0,0,0]]);
  assert.ok(triangleSeparationAxes(first,degenerate).degenerateFaces>0);
  assert.equal(trianglePairSeparation(first,degenerate).separated,false);
  assert.throws(()=>selfSeparationResidual(first,[new Vector3(NaN,0,0),...second.slice(1)]),/triangles/);
});

for(const left of [false,true])for(const norm of [1,.9999998,1.0000002])
test('self FK preserves raw wrist calculation '+JSON.stringify({left,norm}),async()=>{
  const server=await createServer({logLevel:'silent',server:{middlewareMode:true,ws:false,hmr:false,watch:null},appType:'custom'});
  try {
    const contact=await server.ssrLoadModule('/src/scene/handContact.ts') as typeof import('./handContact.ts');
    // Existing future-budget wrist frame and supported norm errors. Synthetic triangles test FK arithmetic, not motion quality.
    const base=new Quaternion().setFromAxisAngle(new Vector3(1,0,0),-Math.PI/2);
    const rotation=new Quaternion(base.x*norm,base.y*norm,base.z*norm,base.w*norm),original=rotation.toArray();
    const vertices=[...first,...second].map((p,index)=>({index,owner:index<3?3:4,
      influences:[{finger:0,joint:0,local:p.clone(),weight:1}]}));
    const fingers=Array.from({length:5},(_,index):import('./handContact.ts').FingerKinematics=>({number:index+1,
      positions:[new Vector3((index-2)*.02,.08,0),new Vector3(0,.035,0),new Vector3(0,.025,0)],
      rotations:[new Quaternion(),new Quaternion(),new Quaternion()],scales:[new Vector3(1,1,1),new Vector3(1,1,1),new Vector3(1,1,1)],hingeMax:[1,1] as [number,number],
      pad:new Vector3(0,.02,0),normal:new Vector3(0,0,-1)}));
    const parameters=[0,.795,.24,0,0,0,...Array.from({length:5},()=>[.2,0,0,0,0]).flat()];
    const domain={skin:[],piano:{} as import('./pianoCollision.ts').PianoCollision,depths:()=>new Map<number,number>(),
      selfPatches:[{id:'synthetic-near-unit-axis',fingers:[3,4] as [number,number],
        pairs:[{a:vertices.slice(0,3),b:vertices.slice(3),triangles:[0,1] as [number,number]}]}],
      forearm:(position:Vector3,rotation:Quaternion)=>({matrix:new Matrix4().compose(position.clone().add(new Vector3(0,0,.1)),rotation,new Vector3(1,1,1)),actualWrist:position.clone(),
        wristMatrix:new Matrix4().compose(position,rotation,new Vector3(1,1,1)),skinMatrix:new Matrix4()})};
    const pose=contact.contactProblem([],rotation,left,1,{skinSupport:true,collisionWeight:0,domain},fingers).forward(parameters);
    const baseline=contact.contactProblem([],rotation,left,1,{},fingers).forward(parameters);
    assert.deepEqual(pose.rotation.toArray(),baseline.rotation.toArray(),'self residuals preserve the actual unnormalised wrist pose');
    assert.deepEqual(rotation.toArray(),original,'source wrist quaternion is unchanged');
    assert.ok(pose.selfConstraintMM!>0,'intersecting real FK points remain constrained');
  }finally{await server.close();}
});

test('self residual crosses every mirrored SAT edge without a finite jump',()=>{
  for(const mirror of [1,-1])for(const angle of [0,.7,2.3])for(const scale of [.1,1,10])for(const epsilon of [1e-5,1e-7,1e-9,1e-11]) {
    const rotation=new Quaternion().setFromAxisAngle(new Vector3(.2,.7,.4).normalize(),angle);
    const transform=(p:Vector3)=>new Vector3(p.x*mirror,p.y,p.z).multiplyScalar(scale).applyQuaternion(rotation).add(new Vector3(.03,.78,.12));
    const a=first.map(transform),at=(offset:number)=>second.map(p=>transform(p.clone().add(new Vector3(.0075+offset,0,0))));
    const inside=at(-epsilon),outside=at(epsilon);
    assert.ok(trianglePairSeparation(a,outside).separated);
    assert.ok(!trianglePairSeparation(a,inside).separated);
    const low=selfSeparationResidual(a,inside),high=selfSeparationResidual(a,outside);
    assert.ok(low>0,'a genuine crossing keeps a positive constraint');
    assert.equal(high,0,'actual separation immediately releases the old patch');
    const movement=Math.max(...inside.map((p,i)=>p.distanceTo(outside[i])));
    assert.ok(Math.abs(low-high)<=movement*1.01+1e-13,'SAT edge cannot amplify a small geometric change');
  }
});

test('actual LH failed-search pair has bounded residual across its nanometre SAT transition',()=>{
  // Recorded unchanged 692 producer at LH event 21.869761904761905; source receipt is kept with this isolated study.
  const cases=[{"a":[[-0.09814871054733482,0.7716573846298371,0.06780494564912622],[-0.09751199745425,0.7707189602609306,0.0680888789505713],[-0.09784217212412319,0.7703155930329774,0.06884199920231417]],"b":[[-0.09782436883805871,0.771398635297184,0.06806710634609674],[-0.09737551039584899,0.7699604763906545,0.06851074412595755],[-0.09703256087624923,0.7696317387507581,0.06815276452265745]],"axis":[-0.0640299261557133,-0.8862037690869382,0.4588497011142085]},{"a":[[-0.09814871087036728,0.7716573846776376,0.06780494544861039],[-0.09751199774923108,0.770718960305803,0.06808887877586574],[-0.09784217243572373,0.7703155930803841,0.06884199901215358]],"b":[[-0.09782436922885493,0.7713986353513176,0.0680671060950578],[-0.09737551078672155,0.7699604764446737,0.06851074387281575],[-0.09703256128482049,0.7696317388057593,0.06815276425763438]],"axis":[-0.0640299239594866,-0.8862037694905356,0.45884970064118813]}];
  for(const mirror of [1,-1])for(const angle of [0,.9]) {
    const rotation=new Quaternion().setFromAxisAngle(new Vector3(.1,.3,.8).normalize(),angle);
    const transform=(p:number[])=>new Vector3(p[0]*mirror,p[1],p[2]).applyQuaternion(rotation);
    const base=cases[0],next=cases[1];
    const a=base.a.map(transform),b=base.b.map(transform),pa=next.a.map(transform),pb=next.b.map(transform);
    assert.equal(selfSeparationResidual(a,b),0);
    const residual=selfSeparationResidual(pa,pb);
    assert.ok(residual>0,'the newly crossed pair remains constrained');
    const movement=Math.max(...a.map((p,i)=>p.distanceTo(pa[i])))+Math.max(...b.map((p,i)=>p.distanceTo(pb[i])));
    assert.ok(residual<=movement*1.01+1e-13,'a subnanometre crossing must not create a millimetre residual');
  }
});

test('degenerate self witness geometry fails explicitly instead of producing zero feasibility',()=>{
  const collapsed=[new Vector3(),new Vector3(),new Vector3()];
  assert.throws(()=>selfSeparationResidual(first,collapsed),/degenerate/i);
});

test('minimum SAT axis switches without discontinuity or an unbounded translation derivative',()=>{
  for(const mirror of [1,-1])for(const angle of [0,1.1]) {
    const rotation=new Quaternion().setFromAxisAngle(new Vector3(.3,.4,.8).normalize(),angle);
    const transform=(p:Vector3)=>new Vector3(p.x*mirror,p.y,p.z).applyQuaternion(rotation);
    const a=first.map(transform),winners=new Set<number>();
    let previous:Vector3[]|undefined,previousResidual=0;
    for(let i=0;i<=480;i++){
      const t=i*Math.PI*2/480,shift=new Vector3(.012*Math.cos(t),.002*Math.sin(t*2),.006*Math.sin(t));
      const b=second.map(p=>transform(p.clone().add(shift))),geometry=triangleSeparationAxes(a,b);
      const gaps=geometry.axes.map(q=>Math.max(Math.min(...b.map(p=>p.dot(q)))-Math.max(...a.map(p=>p.dot(q))),Math.min(...a.map(p=>p.dot(q)))-Math.max(...b.map(p=>p.dot(q)))));
      winners.add(gaps.indexOf(Math.max(...gaps)));
      const residual=selfSeparationResidual(a,b);
      if(previous){
        const movement=Math.max(...b.map((p,j)=>p.distanceTo(previous![j])));
        assert.ok(Math.abs(residual-previousResidual)<=movement*1.01+1e-13,'switching the nearest exit keeps the geometric translation bound');
      }
      previous=b;previousResidual=residual;
    }
    assert.ok(winners.size>2,'the path actually crosses multiple SAT-axis regions');
  }
});

test('nearly coplanar actual triangles retain a finite continuous separation amount',()=>{
  for(const mirror of [1,-1])for(const theta of [0,1e-12,1e-10,1e-8,1e-5,.01]){
    const a=first.map(p=>new Vector3(p.x*mirror,p.y,p.z)),rotation=new Quaternion().setFromAxisAngle(new Vector3(1,0,0),theta);
    const b=a.map(p=>p.clone().applyQuaternion(rotation)),geometry=triangleSeparationAxes(a,b);
    assert.equal(geometry.degenerateFaces,0,'coplanarity is not a collapsed face');
    const residual=selfSeparationResidual(a,b),movement=Math.max(...a.map((p,i)=>p.distanceTo(b[i])));
    assert.ok(Number.isFinite(residual)&&residual>=0);
    assert.ok(residual<=movement*1.01+1e-13,'approaching coplanarity cannot create a finite jump');
  }
});

test('patch refresh preserves every actual pair exactly once with deterministic connected components',()=>{
  const square=points([[-1,-1,0],[1,-1,0],[1,1,0],[-1,1,0]]);
  const vertical=points([[0,-1,-1],[0,1,-1],[0,1,1],[0,-1,1]]);
  const cell=[[square[0],square[1],square[2]],[square[0],square[2],square[3]],
    [vertical[0],vertical[1],vertical[2]],[vertical[0],vertical[2],vertical[3]]];
  for(const mirror of [1,-1]){
    const triangles=[0,.05].flatMap(offset=>cell.map(triangle=>triangle.map(p=>new Vector3((p.x+offset)*mirror,p.y,p.z))));
    const mesh=meshFor(triangles,[3,3,4,4,3,3,4,4]),hits:FingerSurfaceIntersection[]=[];
    actualFingerIntersections(mesh,hit=>hits.push(hit));
    assert.ok(hits.length>=4,'both independent patches contain multiple actual intersecting triangle pairs');
    const signature=(values:FingerSurfaceIntersection[])=>fingerSelfPatches(mesh,values).map(p=>({id:p.id,triangles:p.pairs.map(pair=>pair.triangles)}));
    const patches=signature(hits);assert.equal(patches.length,2);
    assert.deepEqual(signature([...hits].reverse()),patches,'input enumeration cannot change the patch dimensions or ownership');
    for(const selected of [hits,hits.slice(1)]){
      const expected=selected.map(hit=>[hit.a,hit.b].map(indices=>Math.floor(indices[0]/3)).sort((a,b)=>a-b).join('/')).sort();
      const actual=signature(selected).flatMap(p=>p.triangles.map(pair=>[...pair].sort((a,b)=>a-b).join('/'))).sort();
      assert.deepEqual(actual,expected,'refresh neither drops current pairs nor retains removed pairs');
      assert.equal(new Set(actual).size,actual.length);
    }
  }
});

test('self witnesses survive migration and re-entry without retaining a fixed separation direction',()=>{
  for(let a=1;a<=5;a++)for(let b=a+1;b<=5;b++)for(const mirror of [1,-1]) {
    const transform=(p:Vector3)=>new Vector3(p.x*mirror,p.y,p.z);
    const far=first.map(p=>p.clone().add(new Vector3(.05,0,0)));
    const mesh=meshFor([first.map(transform),far.map(transform),second.map(transform)],[a,a,b]);
    let known:ReturnType<typeof fingerSelfPatches>=[];
    const observe=(x:number)=>{
      mesh.skeleton.bones[b-1].position.x=x*mirror;mesh.updateMatrixWorld(true);mesh.skeleton.update();
      const hits:FingerSurfaceIntersection[]=[];const actual=actualFingerIntersections(mesh,hit=>hits.push(hit));
      known=fingerSelfPatches(mesh,hits,known);return {actual,hits};
    };
    const initial=observe(0);assert.equal(initial.actual.pairs,1);assert.equal(known.flatMap(p=>p.pairs).length,1);
    const migrated=observe(.05);assert.equal(migrated.actual.pairs,1);assert.equal(known.flatMap(p=>p.pairs).length,2,'current detector does not erase an earlier material pair');
    const current=(pair:typeof known[number]['pairs'][number])=>selfSeparationResidual(pair.a.map(i=>mesh.getVertexPosition(i,new Vector3()).applyMatrix4(mesh.matrixWorld)),pair.b.map(i=>mesh.getVertexPosition(i,new Vector3()).applyMatrix4(mesh.matrixWorld)));
    let values=known.flatMap(p=>p.pairs.map(current));assert.equal(values.filter(v=>v===0).length,1);assert.equal(values.filter(v=>v>0).length,1);
    const returned=observe(0);assert.equal(returned.actual.pairs,1);assert.equal(known.flatMap(p=>p.pairs).length,2,'re-entry reuses the same identity instead of duplicating its weight');
    values=known.flatMap(p=>p.pairs.map(current));assert.equal(values.filter(v=>v===0).length,1);assert.equal(values.filter(v=>v>0).length,1,'the previously separated pair reactivates from current skin geometry');
    observe(.1);assert.equal(known.flatMap(p=>p.pairs.map(current)).every(v=>v===0),true,'separation along any current axis releases every retained witness');
    assert.equal(fingerSelfPatches(mesh,[]).length,0,'a new domain without a supplied history starts empty');
  }
});

test('retained pair grouping is canonical and deduplicated under reversed observations',()=>{
  const mesh=meshFor([first,second],[3,4]),hits:FingerSurfaceIntersection[]=[];
  actualFingerIntersections(mesh,hit=>hits.push(hit));assert.equal(hits.length,1);
  const initial=fingerSelfPatches(mesh,hits),hit=hits[0],reversed={...hit,a:hit.b,b:hit.a,fingers:[hit.fingers[1],hit.fingers[0]] as [number,number]};
  const repeated=fingerSelfPatches(mesh,[...Array.from({length:7},()=>hit),reversed],initial);
  assert.deepEqual(repeated,initial,'duplicate discoveries neither add residual rows nor duplicate RMS membership');
  const retained=fingerSelfPatches(mesh,[],initial);assert.deepEqual(retained,initial,'an empty current crossing set does not discard the domain witnesses');
});

// These controls execute the exact production consumer with scripted minimiser outputs.
// Every self observation and SAT residual comes from the real skinned-triangle helpers.
async function witnessGrowthControl(schedule:number[],pianoFailure=false) {
  const {readFile}=await import('node:fs/promises'),{stripTypeScriptTypes}=await import('node:module');
  const source=await readFile(new URL('./handContact.ts',import.meta.url),'utf8');
  const start=source.indexOf('export function solveContactPose('),end=source.indexOf('\n}\n',start)+3;
  assert.ok(start>=0&&end>start);
  const changedStart=source.indexOf('const witnessesChanged='),feasibleStart=source.indexOf('const feasible=',changedStart),postureStart=source.indexOf('\nfunction postureCost(',feasibleStart);
  const accepted=source.match(/export function contactPoseAccepted[^\n]+/)![0];
  const {pianoContactLimitMM,pianoPenetrationLimitMM}=await import('./pianoCollision.ts');
  assert.equal(pianoContactLimitMM,.4);assert.equal(pianoPenetrationLimitMM,.05);
  const limits=source.match(/^const contactLimitMM=.*;$/m);assert.ok(limits,'The consumer keeps the production acceptance limits.');
  const consumer=stripTypeScriptTypes(limits[0]+'\n'+source.slice(changedStart,postureStart)+'\n'+source.slice(start,end)+'\n'+accepted).replaceAll('export function','function');
  const triangles=Array.from({length:6},(_,index)=>first.map(p=>p.clone().add(new Vector3(index*.05,0,0))));
  const mesh=meshFor([...triangles,second],[3,3,3,3,3,3,4]);
  let known:ReturnType<typeof fingerSelfPatches>=[],calls=0,inspections=0;
  const records:{actual:number;witness:number;added:number;piano:number}[]=[];
  const move=(parameters:number[])=>{mesh.skeleton.bones[3].position.x=parameters[0]*.05;mesh.updateMatrixWorld(true);mesh.skeleton.update();};
  const currentSAT=()=>Math.max(0,...known.flatMap(patch=>patch.pairs.map(pair=>selfSeparationResidual(
    pair.a.map(i=>mesh.getVertexPosition(i,new Vector3()).applyMatrix4(mesh.matrixWorld)),
    pair.b.map(i=>mesh.getVertexPosition(i,new Vector3()).applyMatrix4(mesh.matrixWorld)))*1000)));
  const forward=(parameters:number[])=>{move(parameters);return {parameters:[...parameters],position:new Vector3(0,.775,0),rotation:new Quaternion(),
    residual:[],feasibilityResidual:[],fingers:[],allRotations:[],maxResidualMM:0,wholeCollisionMM:0,selfConstraintMM:currentSAT(),forearmAngle:0,fingerPostureCost:0};};
  const problem={bounds:Array.from({length:6},()=>[-10,10]),units:Array(6).fill(1),center:new Vector3(),forward};
  const minimise=(next:(parameters:number[])=>ReturnType<typeof forward>)=>{
    assert.ok(calls<schedule.length,'consumer must stop instead of repeating an exhausted witness set');
    const parameters=[schedule[calls++],0,0,0,0,0];return next(parameters);
  };
  const domain={inspect:(pose:ReturnType<typeof forward>)=>{
    inspections++;move(pose.parameters);const hits:FingerSurfaceIntersection[]=[];const actual=actualFingerIntersections(mesh,hit=>hits.push(hit));
    const before=new Set(known.flatMap(patch=>patch.pairs.map(pair=>patch.fingers.join(':')+':'+pair.triangles.join('/'))));
    known=fingerSelfPatches(mesh,hits,known);const after=new Set(known.flatMap(patch=>patch.pairs.map(pair=>patch.fingers.join(':')+':'+pair.triangles.join('/'))));
    const added=[...after].filter(id=>!before.has(id)).length,piano=pianoFailure&&inspections===schedule.length?1:0;
    records.push({actual:actual.pairs,witness:after.size,added,piano});
    return {passed:actual.pairs===0&&!piano,addedWitnesses:piano,selfIntersections:{pairs:actual.pairs,witnessPairs:after.size,addedPairs:added,removedPairs:0,constraintsChanged:added>0}};
  }};
  const api=new Function('contactProblem','minimise','postureCost','fingerAngularSpeed','pianoContactLimitMM','pianoPenetrationLimitMM',consumer+'\nreturn {solveContactPose,contactPoseAccepted};')(()=>problem,minimise,()=>0,12,pianoContactLimitMM,pianoPenetrationLimitMM);
  const pose=api.solveContactPose([],new Quaternion(),true,0,undefined,{continuation:true,skinSupport:true,domain},{parameters:Array(6).fill(0)},[]);
  return {pose,accepted:api.contactPoseAccepted(pose),calls,inspections,records};
}

test('self refinement consumes more than four genuinely new triangle-pair batches before acceptance',async()=>{
  const result=await witnessGrowthControl([0,1,2,3,4,5,6]);
  assert.equal(result.inspections,7);assert.equal(result.calls,7);
  assert.deepEqual(result.records.map(row=>row.added),[1,1,1,1,1,1,0]);
  assert.equal(result.records.at(-1)!.witness,6);assert.equal(result.records.at(-1)!.actual,0);assert.equal(result.accepted,true);
});

test('repeated existing self pair cannot extend refinement after the original budget',async()=>{
  const result=await witnessGrowthControl([0,1,2,3,0]);
  assert.equal(result.inspections,5);assert.equal(result.calls,5);assert.equal(result.records.at(-1)!.added,0);
  assert.equal(result.records.at(-1)!.actual,1);assert.equal(result.accepted,false,'final actual failure remains rejected');
});

test('new piano-only witnesses do not extend the finite self-pair recovery budget',async()=>{
  const result=await witnessGrowthControl([0,1,2,3,6],true);
  assert.equal(result.inspections,5);assert.equal(result.calls,5);
  assert.deepEqual(result.records.at(-1),{actual:0,witness:4,added:0,piano:1});
  assert.equal(result.accepted,false,'no self intersections does not erase a failed actual piano inspection');
});

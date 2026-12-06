import { stripTypeScriptTypes } from 'node:module';
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { loadReviewGLB } from '../../tools/r1-assets/glb-for-review.ts';
import { createServer, type ViteDevServer } from 'vite';
import { BoxGeometry, Euler, Matrix3, Matrix4, Mesh, Quaternion, Raycaster, Vector3, Object3D, Triangle } from 'three';
import { pieces } from '../music.ts';
import type { PreparedRecital } from './motion.ts';

let server:ViteDevServer,module:typeof import('./motion.ts'),contact:typeof import('./handContact.ts');
let actualCapPiano:Object3D,actualCaps:import('./pianoCollision.ts').PianoCollision;
const digest=(value:unknown)=>createHash('sha256').update(JSON.stringify(value)).digest('hex');
const piece={...pieces[0],duration:1,notes:[]};
const performerSHA='a'.repeat(64);
before(async()=>{
  server=await createServer({logLevel:'silent',plugins:[{name:'geometry-reader-test-exports',enforce:'pre',transform(code,id){if(id.split('?')[0].endsWith('/src/scene/handContact.ts'))return code+'\nexport { readHandSkin as __readHandSkin, readDistalSurface as __readDistalSurface };';}}],server:{middlewareMode:true,ws:false,hmr:false,watch:null},appType:'custom'});
  module=await server.ssrLoadModule('/src/scene/motion.ts') as typeof import('./motion.ts');
  contact=await server.ssrLoadModule('/src/scene/handContact.ts') as typeof import('./handContact.ts');
  const {PianoCollision}=await server.ssrLoadModule('/src/scene/pianoCollision.ts') as typeof import('./pianoCollision.ts');
  ({scene:actualCapPiano}=await loadReviewGLB(await readFile(new URL('../../public/assets/r1/piano.glb',import.meta.url))));
  actualCaps=new PianoCollision(actualCapPiano,module.keys.values());
});
after(async()=>{await server?.close();});

/** Contract fixture only: these invented proof values never constitute physical motion evidence. */
function fixture():PreparedRecital {
  const hands=(['left','right'] as const).map(side=>({side,
    track:[{time:0,position:[0,0,0],rotation:[0,0,0,1],yaw:0}],
    frames:[0,1].map(time=>({time,position:[0,0,0],rotation:[0,0,0,1],
      fingers:Array.from({length:5},()=>Array.from({length:3},()=>[0,0,0,1])),contacts:Array(5).fill(null)})),
    digits:[1,2,3,4,5].map(number=>({number,normalLocal:[0,0,-1],surface:{mesh:'contract-fixture',index:0}}))}));
  return {version:3,motionContract:module.wristMotionContract,hashes:{performer:performerSHA,rig:'b'.repeat(64),performance:digest(piece.notes),geometry:digest(module.pianoGeometry)},
    sourceHashes:{},preparationMS:0,preparationFailures:[],search:{wristMinY:.76,padNormalWeight:.012,skinSupport:true},hands,
    collisionDomain:{staticProjectedTriangles:1,keyProjectedTriangles:1,keyCount:88,skinFKProofKind:'selected-mechanical-events',
      handSkinVertices:hands.map(hand=>({hand:hand.side,count:1})),
      skinFKProof:hands.map(hand=>({hand:hand.side,time:0,events:[],contactIDs:[],maxMM:0,wristResidualMM:0,skinVertices:1}))}};
}
/** These fabricated positions and proof scalars test the rejection contract, never actual skin acceptance. */
function mechanicalClip(notes:import('./motion.ts').ContactNote[]) {
  const score={...piece,duration:2,notes},clip=fixture(),gates=module.prepareKeyMotion(notes);
  clip.hashes.performance=digest(notes);clip.collisionDomain!.skinFKProof=[];
  const pairedTimes=([...module.handMechanicalEvents(notes,'left',gates),...module.handMechanicalEvents(notes,'right',gates)]).map(event=>event.time);
  for(const hand of clip.hands) {
    const own=notes.filter(note=>note.hand===hand.side),measured=module.handMechanicalEvents(notes,hand.side,gates);
    const events=measured.length?measured:[{time:0,events:[],occupiedIDs:[],contactIDs:[]}];
    hand.track=events.map(event=>({time:event.time,position:[0,0,0],rotation:[0,0,0,1],yaw:0}));
    hand.frames=[...new Set([0,2,...pairedTimes])].sort((a,b)=>a-b).map(time=>{
      const active=contact.mechanicalContacts(own,time,gates);
      return {time,position:[0,0,0],rotation:[0,0,0,1],fingers:Array.from({length:5},()=>Array.from({length:3},()=>[0,0,0,1])),
        contacts:[1,2,3,4,5].map(finger=>{const item=active.find(contact=>contact.finger===finger);
          return item?{ids:item.ids,midi:item.midi,rest:[...module.keys.get(item.midi)!.contactRest],surfaceIndex:0}:null;})};
    });
    clip.collisionDomain!.skinFKProof.push(...events.map(event=>({hand:hand.side,time:event.time,events:event.events,contactIDs:event.contactIDs,maxMM:0,wristResidualMM:0,skinVertices:1})));
  }
  return {score,clip};
}
const failure={hand:'left' as const,time:0,ids:[],residualMM:1,collisions:[]};
test('explicit mechanical timing drives both key depth and every held-note event boundary',()=>{
  const notes=[
    {id:'held',midi:60,hand:'right' as const,finger:1,time:1,release:2,duration:1,attackStart:.98,releaseEnd:2.03,velocity:80},
    {id:'strike',midi:64,hand:'right' as const,finger:3,time:1.5,release:1.7,duration:.2,attackStart:1.48,releaseEnd:1.73,velocity:80},
  ];
  const gates=module.prepareKeyMotion(notes),events=module.handMechanicalEvents(notes,'right',gates);
  assert.equal(events.length,8);
  assert.deepEqual(events.find(event=>event.time===1.48)?.occupiedIDs,['held','strike']);
  assert.deepEqual(events.find(event=>event.time===1.73)?.occupiedIDs,['held']);
  assert.deepEqual(events.find(event=>event.time===1.73)?.contactIDs,['held','strike']);
  assert.deepEqual(events.at(-1),{time:2.03,events:[{kind:'release-end',occurrenceID:'held'}],occupiedIDs:[],contactIDs:['held']});
  for(const note of notes) {
    const gate=gates.get(note.id)!;
    for(const [time,depth]of [[gate.pressStart,0],[(gate.pressStart+note.time)/2,.5],[note.time,1],[gate.releaseStart,1],[(gate.releaseStart+gate.releaseEnd)/2,.5],[gate.releaseEnd,0]])
      assert.ok(Math.abs(module.keyDepression(note,time)-depth)<1e-12);
  }
});
test('same-key rearm is half-open while the shared event retains both actual release and attack witnesses',()=>{
  const first={id:'a',midi:60,hand:'right' as const,finger:1,time:1,release:1.05,duration:.05,attackStart:.98,releaseEnd:1.075,velocity:80};
  const second={...first,id:'b',time:1.1,release:1.15,attackStart:1.075,releaseEnd:1.175};
  const notes=[first,second],events=module.handMechanicalEvents(notes,'right');
  const boundary=events.find(event=>event.time===1.075)!;
  assert.deepEqual(boundary.occupiedIDs,['b']);assert.deepEqual(boundary.contactIDs,['a','b']);
  assert.deepEqual(boundary.events,[{kind:'release-end',occurrenceID:'a'},{kind:'attack-start',occurrenceID:'b'}]);
  assert.equal(module.keyDepression(first,boundary.time),0);assert.equal(module.keyDepression(second,boundary.time),0);
  assert.throws(()=>module.prepareKeyMotion([first,{...second,attackStart:1.074}]),/rearm overlaps/);
  for(const invalid of [{attackStart:1},{releaseEnd:1.05},{release:0.99},{attackStart:NaN},{releaseEnd:Infinity}])
    assert.throws(()=>module.prepareKeyMotion([{...first,...invalid}]),/Invalid mechanical event timing/);
});
test('runtime contact targets retain exact node witnesses without inventing a continuous material point',()=>{
  // This frame-only fixture exercises the actual sampler, not physical motion acceptance.
  const from=1.8267708333333335,to=1.8289583333333335,mid=from+(to-from)*.5;
  assert.ok((mid-from)/(to-from)>.5);
  assert.ok((mid-Number.EPSILON-from)/(to-from)<.5);
  for(const side of ['left','right'] as const) {
    const note={id:'source',occurrenceID:'played-'+side,hand:side,finger:1,midi:60,time:from,release:to,duration:to-from,velocity:.6};
    const first={ids:[note.occurrenceID],midi:60,rest:[-.01,.74,.12],surfaceIndex:4};
    const last={...first,rest:[.01,.74,.14],surfaceIndex:9};
    const frames=[{time:from,contacts:[first,null,null,null,null]},{time:to,contacts:[last,null,null,null,null]}];
    const motion=Object.assign(Object.create(module.RecitalMotion.prototype),{hands:[{side,frames}]}) as InstanceType<typeof module.RecitalMotion>;
    assert.deepEqual(motion.witnessAt(note,from),first);
    assert.deepEqual(motion.witnessAt(note,to),last);
    for(const time of [from+Number.EPSILON,from+(to-from)*.25,mid-Number.EPSILON,mid,mid+Number.EPSILON,from+(to-from)*.75,to-Number.EPSILON]) {
      const sample=motion.witnessAt(note,time),u=(time-from)/(to-from);
      assert.equal(sample.surfaceIndex,undefined,'an interior target is not paired with either endpoint vertex');
      assert.deepEqual(sample.ids,first.ids);
      sample.rest.forEach((value,index)=>assert.ok(Math.abs(value-(first.rest[index]*(1-u)+last.rest[index]*u))<1e-15));
      const expected=module.keyContact({...module.keys.get(60)!,x:sample.rest[0],contactRest:sample.rest},.4);
      assert.ok(motion.contactAt(note,.4,time).distanceTo(expected)<1e-15);
    }
    // Keeping the same vertex number does not turn an interpolated key target into measured contact.
    last.surfaceIndex=first.surfaceIndex;
    assert.equal(motion.witnessAt(note,mid).surfaceIndex,undefined);
    const other={...note,id:'next',occurrenceID:'next-'+side};
    last.ids=[note.occurrenceID,other.occurrenceID];
    assert.deepEqual(motion.witnessAt(other,to),last);
    assert.equal(motion.witnessAt(other,mid).surfaceIndex,undefined);
    assert.deepEqual(motion.witnessAt(other,mid).rest,last.rest);
    assert.throws(()=>motion.witnessAt({...note,occurrenceID:'missing'},mid),/遗漏当前接触/);
  }
});
test('barycentric skin witnesses preserve mixed-weight LBS and original vertex identity',()=>{
  const vertices:import('./handContact.ts').SkinSample[]=[
    {index:91,owner:2,influences:[{finger:2,joint:1,weight:.7,local:new Vector3(.01,.02,.03)},{finger:0,joint:0,weight:.30000001,local:new Vector3(.04,.05,.06)}]},
    {index:4,owner:2,influences:[{finger:2,joint:1,weight:.2,local:new Vector3(-.02,.04,.01)},{finger:-1,joint:0,weight:.8,local:new Vector3(.03,-.01,.02)}]},
    {index:771,owner:3,influences:[{finger:3,joint:2,weight:.6,local:new Vector3(.03,.01,-.02)},{finger:0,joint:0,weight:.4,local:new Vector3(.02,.03,.04)}]},
  ];
  const before=JSON.stringify(vertices),barycentric=[.2,.3,.5];
  const sample=contact.barycentricSkinSample(vertices,barycentric,-1);
  assert.equal(sample.index,-1);assert.equal(sample.influences.length,4);assert.equal(JSON.stringify(vertices),before);
  assert.ok(Math.abs(sample.influences.reduce((sum,influence)=>sum+influence.weight,0)-1.000000002)<1e-15,'keep the actual Float32 weight sum');
  for(const angle of [0,.3,-.7]) {
    const matrices=new Map(sample.influences.map(influence=>[influence.finger+':'+influence.joint,
      new Matrix4().compose(new Vector3(influence.finger*.03,.8,influence.joint*.04),new Quaternion().setFromEuler(new Euler(angle,.2,-.1)),new Vector3(1,1,1))]));
    const posed=(vertex:import('./handContact.ts').SkinSample)=>vertex.influences.reduce((sum,influence)=>sum.addScaledVector(
      influence.local.clone().applyMatrix4(matrices.get(influence.finger+':'+influence.joint)!),influence.weight),new Vector3());
    const actual=vertices.reduce((sum,vertex,index)=>sum.addScaledVector(posed(vertex),barycentric[index]),new Vector3());
    assert.ok(posed(sample).distanceTo(actual)<1e-14);
  }
  contact.barycentricSkinSample(vertices,[1,0,0],-2).influences.forEach((influence,index)=>{
    const original=vertices[0].influences[index];assert.equal(influence.weight,original.weight);
    assert.equal(influence.finger,original.finger);assert.equal(influence.joint,original.joint);assert.ok(influence.local.distanceTo(original.local)<1e-15);
  });
});
test('synthetic collision witnesses reject invalid barycentric or original-vertex identities',()=>{
  const vertex={index:0,owner:1,influences:[{finger:1,joint:0,weight:1,local:new Vector3()}]};
  for(const weights of [[.2,.2,.2],[-.1,.5,.6],[NaN,0,1],[Infinity,0,0],[.5,.5]])
    assert.throws(()=>contact.barycentricSkinSample([vertex,vertex,vertex],weights,-1));
  assert.throws(()=>contact.barycentricSkinSample([vertex,vertex],[.2,.3,.5],-1));
  assert.throws(()=>contact.barycentricSkinSample([vertex,vertex,vertex],[.2,.3,.5],0));
});
test('sparse contact differences recheck every dependent skin point and preserve complete residuals',()=>{
  for(const left of [true,false]) {
  // Synthetic collision field checks dependency reuse, not actual skin-contact acceptance.
  const fingers:import('./handContact.ts').FingerKinematics[]=Array.from({length:5},(_,index)=>({number:index+1,
    positions:[new Vector3(index*.02,.02,0),new Vector3(0,.04,0),new Vector3(0,.03,0)],
    rotations:[new Quaternion(),new Quaternion(),new Quaternion()],scales:[new Vector3(1,1,1),new Vector3(1,1,1),new Vector3(1,1,1)],pad:new Vector3(0,.02,-.005),normal:new Vector3(0,0,-1),hingeMax:[.5,.5]}));
  const sample=(index:number,owner:number,influences:[number,number,number][]):import('./handContact.ts').SkinSample=>({index,owner,
    influences:influences.map(([finger,joint,weight])=>({finger,joint,weight,local:new Vector3(.003,.02,.005)}))});
  const skin=[sample(0,0,[[0,0,1]]),sample(1,1,[[1,1,1]]),sample(2,2,[[2,1,1]]),
    sample(3,2,[[2,1,.7],[3,0,.3]]),sample(4,3,[[3,2,1]]),sample(5,0,[[2,0,.4],[-1,0,.6]]),
    sample(6,4,[[4,1,1]]),sample(7,5,[[5,2,1]])];
  let calls=0,observedPenalties:number[]=[];
  const domain:NonNullable<import('./handContact.ts').ContactSearch['domain']>={skin,depths:()=>new Map(),
    forearm:(position,rotation)=>({matrix:new Matrix4().compose(position.clone().add(new Vector3(0,-.2,0)),rotation,new Vector3(1,1,1)),actualWrist:position.clone(),
      wristMatrix:new Matrix4().compose(position,rotation,new Vector3(1,1,1)),skinMatrix:new Matrix4()}),
    piano:{contactRegionDistance:actualCaps.contactRegionDistance.bind(actualCaps),closestKeyCap:actualCaps.closestKeyCap.bind(actualCaps),closestKeyTop:actualCaps.closestKeyTop.bind(actualCaps),keySurfaceContact:actualCaps.keySurfaceContact.bind(actualCaps),
      penetration:(point:Vector3)=>{calls++;const depth=Math.max(0,point.z-.255);observedPenalties.push(depth);return {depth,depthAccepted:depth*1000<.05,midi:point.x>.02?60:-1,surfacePenalty:depth,interiorPenalty:depth};}} as unknown as import('./pianoCollision.ts').PianoCollision};
  const key=module.keys.get(60)!,targets=[{finger:fingers[1],key,x:key.x}];
  const problem=(collisionWeight=6)=>contact.contactProblem(targets,new Quaternion(),left,1,{skinSupport:true,domain,collisionWeight},fingers);
  const sparse=problem(),base=[0,.8,.25,0,0,0,...Array(25).fill(0)];
  const first=sparse.forward(base);assert.equal(calls,skin.length);assert.equal(first.wholeCollisionMM,0);
  const compare=(parameters:number[],expectedCalls:number)=>{
    calls=0;const actual=sparse.forward(parameters,true);assert.equal(calls,expectedCalls);
    calls=0;observedPenalties=[];const expected=problem().forward(parameters);assert.equal(calls,skin.length);
    const withoutCollision=problem(0).forward(parameters),ordinaryStart=withoutCollision.residual.length,restoreStart=withoutCollision.feasibilityResidual.length;
    const observedRows=observedPenalties.map(penalty=>penalty*6),restorationRows=observedPenalties.map(penalty=>penalty*1000<.05?0:(penalty*1000-.049)/1000*6);
    assert.equal(observedRows.length,skin.length);
    assert.deepEqual(expected.residual.slice(ordinaryStart),observedRows,'each measured point keeps its row, including clear skin');
    assert.deepEqual(expected.feasibilityResidual.slice(restoreStart),restorationRows,'every original point keeps its own excess over the unchanged hard gate');
    assert.deepEqual(expected.residual.slice(0,ordinaryStart),withoutCollision.residual);
    assert.deepEqual(expected.feasibilityResidual.slice(0,restoreStart),withoutCollision.feasibilityResidual);
    const ownerSquares=Array(6).fill(0) as number[];
    observedPenalties.forEach((penalty,index)=>ownerSquares[skin[index].owner]+=penalty*penalty);
    const oldCollisionCost=ownerSquares.reduce((sum,value)=>sum+(6*Math.sqrt(value))**2,0);
    const squared=(values:number[])=>values.reduce((sum,value)=>sum+value*value,0);
    const oldCost=squared(withoutCollision.residual)+oldCollisionCost;
    assert.ok(Math.abs(squared(expected.residual)-oldCost)<=1e-12*Math.max(1e-20,oldCost),'ordinary collision preference is unchanged');
    assert.ok(Math.abs(squared(expected.feasibilityResidual)-squared(withoutCollision.feasibilityResidual)-squared(restorationRows))<1e-15);
    assert.equal(expected.wholeCollisionMM,Math.max(...observedPenalties)*1000,'the geometric maximum is independent of residual grouping');
    assert.deepEqual(actual.residual,expected.residual);assert.deepEqual(actual.feasibilityResidual,expected.feasibilityResidual);
    for(const field of ['wholeCollisionMM','caseCollisionMM','idleCollisionMM','armReachMM'] as const)assert.equal(actual[field],expected[field]);
    assert.deepEqual(actual.fingers.map(finger=>finger.collision),expected.fingers.map(finger=>finger.collision));
    return actual;
  };
  const second=[...base];second[11]=.02;
  assert.ok(compare(second,3).wholeCollisionMM!>0,'a previously clear dependent vertex becomes a real collision');
  const third=[...base];third[16]=-.02;compare(third,2);
  const mixed=[...second];mixed[16]=-.02;compare(mixed,4);
  const wrist=[...base];wrist[2]-=.001;compare(wrist,skin.length);
  compare(second,3);compare(base,0);
  skin.push(contact.barycentricSkinSample([skin[2],skin[3],skin[4]],[.2,.3,.5],-1));
  compare(second,skin.length);
  calls=0;sparse.forward(base);assert.equal(calls,skin.length);
  compare(second,4);
  calls=0;const actual=sparse.forward(second);assert.equal(calls,4,'a real candidate rechecks all dependent points, including the appended witness');
  assert.deepEqual(actual.residual,problem().forward(second).residual);
  calls=0;sparse.forward(wrist);assert.equal(calls,skin.length,'a changed wrist requires every actual skin point');
  }
});


test('real key clearance stays a soft preference while restoration measures actual skin penetration',()=>{
  const position=new Vector3(0,.8,.25),parameters=[...position.toArray(),0,0,0];
  for(const midi of [60,61])for(const depth of [0,.5,1])for(const gap of [.00001,-.00001,-.000049,-.000051]) {
    const key=module.keys.get(midi)!,surface=new Vector3(),depths=new Map([[midi,depth]]);
    assert.ok(actualCaps.keySurfaceContact(midi,new Vector3(key.x,key.top,key.front*.5),depth,surface),JSON.stringify({midi,depth,gap}));
    const point=surface.clone().add(new Vector3(0,gap,0)),hit=actualCaps.penetration(point,depths,true);
    const domain:NonNullable<import('./handContact.ts').ContactSearch['domain']>={
      skin:[{index:0,owner:0,influences:[{finger:0,joint:0,weight:1,local:point.clone().sub(position)}]}],
      piano:actualCaps,depths:()=>depths,
      forearm:(position,rotation)=>({matrix:new Matrix4().compose(position.clone().add(new Vector3(0,-.2,0)),rotation,new Vector3(1,1,1)),
        actualWrist:position.clone(),wristMatrix:new Matrix4().compose(position,rotation,new Vector3(1,1,1)),skinMatrix:new Matrix4()}),
    };
    const pose=contact.contactProblem([],new Quaternion(),true,1,{skinSupport:true,domain},[]).forward(parameters);
    assert.ok(hit.surfacePenalty>0);
    assert.ok(Math.abs(pose.residual.at(-1)!-hit.surfacePenalty*6)<1e-12);
    assert.ok(Math.abs(pose.wholeCollisionMM!-hit.depth*1000)<1e-9,'the authoritative upward-depth measurement is unchanged');
    if(hit.depth*1000<.05) {
      assert.equal(pose.feasibilityResidual.at(-1),0,'a point passing the unchanged upward-depth gate cannot compete with a hard speed violation');
      assert.equal(contact.contactPoseAccepted(pose),true);
    } else {
      assert.ok(pose.feasibilityResidual.at(-1)!>0,'excess actual penetration still drives restoration');
      assert.ok(pose.feasibilityResidual.at(-1)!<pose.residual.at(-1)!,'ordinary clearance remains a preference');
      assert.equal(contact.contactPoseAccepted(pose),false);
    }
  }
});

test('DLS uses differential probes only for the Jacobian and fully evaluates candidates',()=>{
  let probes=0,full=0;
  const forward=([x]:number[],differential=false)=>{differential?probes++:full++;return {parameters:[x],residual:[x-.4],differential};};
  const result=contact.minimise(forward,[[0,1]],[1],[[0]],pose=>{assert.equal(pose.differential,false);return 0;},true);
  assert.ok(probes>0&&full>probes);assert.equal(result.differential,false);assert.ok(Math.abs(result.parameters[0]-.4)<1e-6);
});

test('actual bind shafts supply mirror-consistent flexion for all ten fingers',async()=>{
  const {scene}=await loadReviewGLB(await readFile('public/assets/r1/performer.glb'));
  const {hands}=module.readHandBindings(scene,[]),result:number[][][]=[];
  for(const hand of hands) {
    const rows:number[][]=[];
    for(const digit of hand.digits) {
      const finger:import('./handContact.ts').FingerKinematics={number:digit.number,
        positions:digit.bones.map(bone=>bone.position.clone()) as [Vector3,Vector3,Vector3],
        rotations:digit.bones.map(bone=>bone.quaternion.clone()) as [Quaternion,Quaternion,Quaternion],
        scales:digit.bones.map(bone=>bone.scale.clone()) as [Vector3,Vector3,Vector3],
        pad:digit.padLocal,normal:digit.normalLocal,hingeMax:[1,1]};
      const posture=contact.fingerPosture(finger,finger.rotations),bend=contact.fingerJointFlexions(finger,finger.rotations);
      rows.push(bend);assert.ok(bend.every(Number.isFinite));
      assert.deepEqual(posture.residual.slice(-3),[0,0,0],'bind is already authored relaxation, with no added idle curl');
      const moved=finger.rotations.map(q=>q.clone());moved[1].multiply(new Quaternion().setFromAxisAngle(new Vector3(1,0,0),-.2));
      const changed=contact.fingerJointFlexions(finger,moved);
      assert.ok(Math.abs(changed[1]-bend[1]-.2)<2e-5,'real PIP shaft angle, including the nonzero bind bend');
      assert.ok(Math.abs(changed[2]-bend[2])<1e-12,'moving the parent does not change the actual DIP bend');
      assert.ok(Math.abs(changed[0]-bend[0])<1e-12);
    }
    result.push(rows);
  }
  for(let finger=0;finger<5;finger++)for(let joint=0;joint<3;joint++)
    assert.ok(Math.abs(result[0][finger][joint]-result[1][finger][joint])<2e-5,'left/right physical flexion convention');
});
test('a distributed real-shaft arch costs less than the observed near-flat MCP and hooked PIP/DIP',()=>{
  // v34 actual LH middle-finger local rotations at 54.44887955182074 s, not an anatomical limit.
  const rotations=[[-.13168199360370636,.010551323182880878,-.07917125523090363,.9880690574645996],
    [-.07980596274137497,-.0034532002173364162,.029919035732746124,.9963553547859192],
    [-.07618452608585358,.0007494626916013658,.005781857762485743,.997076690196991]]
    .map(values=>new Quaternion().fromArray(values)) as [Quaternion,Quaternion,Quaternion];
  const finger:import('./handContact.ts').FingerKinematics={number:3,positions:[
    new Vector3(.0017503228737041354,.09083867818117142,.00271721463650465),
    new Vector3(9.77063763230035e-9,.04259908199310303,2.3283064365386963e-9),
    new Vector3(5.587935447692871e-9,.03479380160570145,2.7008354663848877e-8)],
    rotations,scales:[new Vector3(1,1,1),new Vector3(1,1,1),new Vector3(1,1,1)],pad:new Vector3(0,.02,-.006),normal:new Vector3(0,0,-1),hingeMax:[.2,.2]};
  const hooked=[[-.026536999653492932,.07642613356099182,.015316102176827683,.9966043741658934],
    [-.5045299260041991,-.01610219110870318,.025451772677303874,.862868784037208],
    [-.3204968545018531,-.0007042907907842124,.00578753384385228,.9472316371424312]].map(values=>new Quaternion().fromArray(values));
  const arch=hooked.map(q=>q.clone());[-.5,.35,.2].forEach((angle,joint)=>arch[joint].multiply(new Quaternion().setFromAxisAngle(new Vector3(1,0,0),angle)));
  const bad=contact.fingerPosture(finger,hooked),better=contact.fingerPosture(finger,arch);
  assert.ok(bad.flexion[0]<.06&&bad.flexion[1]>1&&bad.flexion[2]>.6);
  assert.ok(better.cost<bad.cost*.2);
  assert.ok(better.residual.reduce((sum,v)=>sum+v*v,0)<bad.residual.reduce((sum,v)=>sum+v*v,0)*.2);
  assert.ok(Math.abs(better.flexion.reduce((a,b)=>a+b)-bad.flexion.reduce((a,b)=>a+b))<.08,'redistribute similar total flexion, rather than rewarding straight fingers');
  const thumb={...finger,number:1};
  assert.ok(contact.fingerPosture(thumb,hooked).residual.length===4,'thumb CMC is not forced into the MCP/PIP relation');
});
test('finite support can use a real white-key neck behind the former front band',()=>{
  const key=module.keys.get(62)!;
  const candidates=[
    {index:0,local:new Vector3(key.x,key.top+.00005,.05),normal:new Vector3(0,-1,0)},
    {index:1,local:new Vector3(key.x,key.top+.0005,.11),normal:new Vector3(0,-1,0)},
  ];
  assert.equal(contact.finiteKeySupport(candidates,new Matrix4(),key,0,actualCaps)?.index,0);
});
test('finite support uses the moving key and hand frames while excluding dorsal and distant points',()=>{
  const key=module.keys.get(61)!,depth=.7,rotation=new Quaternion().setFromEuler(new Euler(.17,-.29,.08)),origin=new Vector3(.1,.2,-.07);
  const inverse=rotation.clone().invert(),down=new Vector3(0,-1,0).applyQuaternion(inverse);
  const point=(x:number,y:number)=>module.keyContact({...key,x:key.x+x,contactRest:[key.x+x,key.top,.06]},depth)
    .add(new Vector3(0,y,0)).sub(origin).applyQuaternion(inverse);
  const candidates=[
    {index:0,local:point(key.width,0),normal:down.clone()},
    {index:1,local:point(0,.0002),normal:down.clone()},
    {index:2,local:point(0,0),normal:down.clone().negate()},
  ];
  assert.equal(contact.finiteKeySupport(candidates,new Matrix4().compose(origin,rotation,new Vector3(1,1,1)),key,depth,actualCaps)?.index,1);
});
test('a real concave key neck rejects the neighbouring black-key space and retains lateral restoration',()=>{
  const key=module.keys.get(62)!,notch=new Vector3(module.keys.get(63)!.x,key.top,.05),edge=new Vector3();
  actualCaps.closestKeyTop(key.midi,notch,0,edge);
  assert.ok(edge.distanceTo(notch)>.004,'white top must not fill the black-key notch');
  const candidates=[
    {index:0,local:edge.clone().add(new Vector3(.0001,.00001,0)),normal:new Vector3(0,-1,0)},
    {index:1,local:new Vector3(key.x,key.top+.002,.05),normal:new Vector3(0,-1,0)},
  ];
  for(const x of [-8e-8,0,8e-8]) {
    const support=contact.finiteKeySupport(candidates,new Matrix4().makeTranslation(x,0,0),key,0,actualCaps)!;
    assert.equal(support.index,0);
    const world=support.local.clone().add(new Vector3(x,0,0)),target=new Vector3();
    actualCaps.closestKeyTop(key.midi,world,0,target);
    assert.ok(world.x-target.x>.00009,'the nearest witness still carries its actual side error');
  }
});
test('an approaching contact selects the nearest actual volar surface before any overlap',()=>{
  const key=module.keys.get(60)!;
  const candidates=[
    {index:0,local:new Vector3(key.x,key.top-.02,.3),normal:new Vector3(0,-1,0)},
    {index:1,local:new Vector3(key.x,key.top+.001,.14),normal:new Vector3(0,-1,0)},
  ];
  assert.equal(contact.finiteKeySupport(candidates,new Matrix4(),key,0,actualCaps)?.index,1);
});
test('all 88 actual finite cap projections stay on the moving GLB top and retain undeformed contact coordinates',()=>{
  assert.equal(module.keys.size,88);
  const result=new Vector3(),rest=new Vector3(),nearest=new Vector3(),reference=new Vector3();
  for(const key of module.keys.values()) {
    const node=actualCapPiano.getObjectByName(key.node)!,localTop:Triangle[]=[];
    node.rotation.x=0;actualCapPiano.updateMatrixWorld(true);
    const actualRest=node.matrixWorld.clone(),actualRestInverse=actualRest.clone().invert(),actualPivot=new Vector3().setFromMatrixPosition(actualRest);
    node.traverse(object=>{
      const mesh=object as import('three').Mesh,positions=mesh.geometry?.attributes.position,index=mesh.geometry?.index;
      if(!positions)return;
      const toKey=node.matrixWorld.clone().invert().multiply(mesh.matrixWorld);
      for(let offset=0;offset<(index?.count??positions.count);offset+=3) {
        const points=[0,1,2].map(i=>new Vector3().fromBufferAttribute(positions,index?index.getX(offset+i):offset+i).applyMatrix4(toKey));
        const triangle=new Triangle(points[0],points[1],points[2]);
        if(triangle.getArea()>1e-14&&triangle.getNormal(new Vector3()).y>.999999
          &&points.every(point=>Math.abs(point.y-(key.top-key.pivot[1]))<1e-6))localTop.push(triangle);
      }
    });
    assert.ok(localTop.length,'missing real flat top '+key.midi);
    try {for(const depth of [0,.37,1]) {
      node.rotation.x=key.maxAngle*depth;actualCapPiano.updateMatrixWorld(true);
      const worldTop=localTop.map(triangle=>new Triangle(...[triangle.a,triangle.b,triangle.c].map(point=>point.clone().applyMatrix4(node.matrixWorld)) as [Vector3,Vector3,Vector3]));
      for(const dx of [-2,-1.2,-.75,-.2,0,.3,.75,1.2,2])for(const z of [-.01,0,.01,.04,.075,.09,.1,.14,.17])for(const dy of [-.005,.002,.035]) {
        const query=new Vector3(key.x+dx*key.width*.5,key.top+dy,z),original=query.toArray();
        const squared=actualCaps.closestKeyTop(key.midi,query,depth,result,rest);let minimum=Infinity;
        for(const triangle of worldTop) {
          triangle.closestPointToPoint(query,nearest);const distance=nearest.distanceToSquared(query);
          if(distance<minimum){minimum=distance;reference.copy(nearest);}
        }
        assert.ok(result.distanceTo(reference)<1e-6,'projected point left actual cap '+key.midi);
        assert.ok(Math.abs(squared-minimum)<1e-8,'distance disagrees with world mesh '+key.midi);
        const local=rest.clone().applyMatrix4(actualRestInverse);
        assert.ok(Math.min(...localTop.map(triangle=>triangle.closestPointToPoint(local,nearest).distanceTo(local)))<1e-12,'stored rest is not on undeformed cap '+key.midi);
        const roundTrip=local.clone().applyMatrix4(node.matrixWorld);
        assert.ok(roundTrip.distanceTo(result)<1e-12,'rest was stored in depressed coordinates '+key.midi);
        const metadataRoundTrip=module.keyContact({...key,x:rest.x,contactRest:rest.toArray()},depth),bindDelta=new Vector3(...key.pivot).sub(actualPivot);
        const expectedMetadataOffset=bindDelta.clone().sub(bindDelta.clone().applyAxisAngle(new Vector3(1,0,0),key.maxAngle*depth));
        assert.ok(metadataRoundTrip.sub(result).distanceTo(expectedMetadataOffset)<1e-12,'metadata pivot roundoff is not explained by its measured bind difference '+key.midi);
        assert.deepEqual(query.toArray(),original);
      }
    }} finally {node.rotation.x=0;actualCapPiano.updateMatrixWorld(true);}
  }
});
test('an actual vertical contact cannot use a nearby point outside the finite key front',async()=>{
  // A closed finite cap isolates contact coverage from either production piano's bevel size.
  const {PianoCollision}=await server.ssrLoadModule('/src/scene/pianoCollision.ts') as typeof import('./pianoCollision.ts');
  const key=module.keys.get(61)!,piano=new Object3D(),node=new Object3D(),mesh=new Mesh(new BoxGeometry(key.width,.012,key.front));
  node.name=key.node;node.position.fromArray(key.pivot);
  mesh.position.set(0,key.top-key.pivot[1]-.006,key.front*.5-key.pivot[2]);node.add(mesh);piano.add(node);
  const caps=new PianoCollision(piano,[key]),outside=new Vector3(key.x,key.top+.00001,key.front+.00001),target=new Vector3();
  assert.ok(Math.sqrt(caps.closestKeyTop(key.midi,outside,0,target))<.0004,'reproduces a close Euclidean approach');
  assert.equal(caps.keySurfaceContact(key.midi,outside,0,target),false,'no finite face lies below the witness');
  const inside=new Vector3(key.x,key.top+.00036,key.front-.003);
  assert.equal(caps.keySurfaceContact(key.midi,inside,0,target),true);
  assert.ok(Math.abs(inside.y-target.y-.00036)<1e-6);
  const candidates=[outside,inside].map((local,index)=>({index,local,normal:new Vector3(0,-1,0)}));
  assert.equal(contact.finiteKeySupport(candidates,new Matrix4(),key,0,caps)?.index,1,
    'an actual covered volar witness takes precedence over a closer outside approach');
});
test('finite contact requires a downward world normal in addition to the existing key-normal condition',()=>{
  const key=module.keys.get(61)!,depth=1,angle=key.maxAngle*depth,up=new Vector3(0,Math.cos(angle),Math.sin(angle));
  const normal=new Vector3(0,-.199,-Math.sign(Math.sin(angle))*Math.sqrt(1-.199**2));
  assert.ok(normal.dot(up)<-.2,'the old key-normal gate alone accepts this direction');
  const point=module.keyContact({...key,x:key.x,contactRest:[key.x,key.top,.06]},depth);
  const candidates=[
    {index:0,local:point.clone().add(new Vector3(0,.00001,0)),normal},
    {index:1,local:point.clone().add(new Vector3(0,.0003,0)),normal:new Vector3(0,-1,0)},
  ];
  assert.equal(contact.finiteKeySupport(candidates,new Matrix4(),key,depth,actualCaps)?.index,1);
});
test('all real-key contact queries match independent upper-cap GLB rays and preserve actual undeformed coordinates',()=>{
  const target=new Vector3(),rest=new Vector3(),ray=new Raycaster();
  for(const key of module.keys.values()) {
    const node=actualCapPiano.getObjectByName(key.node)!;
    node.rotation.x=0;actualCapPiano.updateMatrixWorld(true);const bind=node.matrixWorld.clone();
    try {for(const depth of [0,.37,1]) {
      node.rotation.x=key.maxAngle*depth;actualCapPiano.updateMatrixWorld(true);
      for(const dx of [-1.2,-.75,0,.75,1.2])for(const z of [-.01,.01,.05,.089,.09,.091,.14,.17])for(const dy of [-.005,.002,.035]) {
        const point=new Vector3(key.x+dx*key.width*.5,key.top+dy,z),original=point.toArray(),local=node.worldToLocal(point.clone());
        const nominal=Math.abs(local.x)<=key.width*.5&&local.z>=-key.pivot[2]&&local.z<=key.front-key.pivot[2];
        ray.set(point.clone().add(new Vector3(0,.08,0)),new Vector3(0,-1,0));ray.near=0;ray.far=.14;
        const expected=nominal?ray.intersectObject(node,true).find(hit=>actualCaps.isKeyCapFace(key.midi,hit.object,hit.faceIndex)):undefined;
        const actual=actualCaps.keySurfaceContact(key.midi,point,depth,target,rest);
        assert.equal(actual,Boolean(expected),'coverage mismatch '+key.midi+' '+depth+' '+original.join(','));
        if(expected) {
          assert.ok(target.distanceTo(expected.point)<1e-10,'contact differs from actual GLB ray '+key.midi);
          const undeformed=node.worldToLocal(expected.point.clone()).applyMatrix4(bind);
          assert.ok(rest.distanceTo(undeformed)<1e-10,'rest stores a deformed-world hit '+key.midi);
          const replay=module.keyContact({...key,x:rest.x,contactRest:rest.toArray()},depth);
          assert.ok(replay.distanceTo(target)<1e-6,'contact leaves the existing one-micrometre FK agreement '+key.midi);
        }
        assert.deepEqual(point.toArray(),original);
      }
    }} finally {node.rotation.x=0;actualCapPiano.updateMatrixWorld(true);}
  }
});
/** Acceptance-only fixtures use metrics from the actual v36 cold rejection and warm control;
 * they do not replace replaying skin, contacts, or the complete performance. */
function postureGateFixture(forearmAngle:number,fingerPostureCost:number,y:number,maxResidualMM:number):import('./handContact.ts').ContactSolution {
  return {position:new Vector3(0,y,.2),rotation:new Quaternion(),yaw:0,parameters:[],fingers:[
    {number:1,rotations:[],contactRest:new Vector3(),residualMM:maxResidualMM,normalDot:-.8}],
    maxResidualMM,wholeCollisionMM:0,armReachMM:.00004,forearmAngle,fingerPostureCost,jointAngularSpeed:0,motionValid:true};
}
test('final contact acceptance rejects the recorded 74-degree wrist despite geometric feasibility',()=>{
  const folded=postureGateFixture(1.2956142807646873,1.487506861095597,.8098173280583678,.3999999977971045);
  assert.equal(contact.contactPoseAccepted(folded),false);
});
test('a recorded natural pose still requires every existing geometric and motion gate',()=>{
  const natural=postureGateFixture(.45026421946739004,.003993384333041184,.7882250696968479,.020557692931153303);
  assert.equal(contact.contactPoseAccepted(natural),true);
  for(const change of [{maxResidualMM:.4},{wholeCollisionMM:.05},{armReachMM:.05},{jointAngularSpeed:12.01},{motionValid:false},
    {fingers:[{...natural.fingers[0],normalDot:-.19}]},{fingers:[{...natural.fingers[0],capContactValid:false}]}])assert.equal(contact.contactPoseAccepted({...natural,...change}),false);
  const surfaceCheck:NonNullable<import('./handContact.ts').ContactSolution['surfaceCheck']>={hand:'left',phase:1,time:0,mesh:'acceptance-fixture',
    passed:false,crossingPairs:1,maximumUpwardExitMM:.6,unresolvedTriangles:[],addedWitnesses:0,witnessFKResidualMM:0,witnesses:[]};
  assert.equal(contact.contactPoseAccepted({...natural,surfaceCheck}),false);
});
test('actual exact piano acceptance is authoritative when the rounded display equals its limit',()=>{
  const natural=postureGateFixture(.45026421946739004,.003993384333041184,.7882250696968479,.020557692931153303);
  assert.equal(contact.contactPoseAccepted({...natural,wholeCollisionMM:.05,pianoDepthAccepted:true}),true);
  assert.equal(contact.contactPoseAccepted({...natural,wholeCollisionMM:.05,pianoDepthAccepted:false}),false);
});
test('the existing engineering posture threshold applies only to returned candidates and includes finger arch cost',()=>{
  const near=postureGateFixture(.45*Math.sqrt(2-1e-6),0,.775,.02);
  assert.equal(contact.contactPoseAccepted(near),true);
  assert.equal(contact.contactPoseAccepted({...near,forearmAngle:.45*Math.sqrt(2+1e-6)}),false);
  assert.equal(contact.contactPoseAccepted({...near,forearmAngle:0,fingerPostureCost:2}),false);
  // Restoration/soft search still calls its original feasibility callback, not final posture acceptance.
  const result=contact.minimise(([x]:number[])=>({parameters:[x],residual:[x-1],feasibilityResidual:[0]}),
    [[0,1]],[1],[[0]],()=>3,true);
  assert.ok(Math.abs(result.parameters[0]-1)<1e-6);
});

test('contact solve prioritises feasibility when the soft optimum violates a hard constraint',()=>{
  const forward=([x]:number[])=>({parameters:[x],residual:[x],feasibilityResidual:[Math.max(0,1-x)]});
  const result=contact.minimise(forward,[[0,2]],[1],[[0]],pose=>pose.parameters[0]>=1-1e-6?0:undefined);
  assert.ok(result.parameters[0]>=1-1e-6);
});
test('a feasible wrist does not short-circuit the remaining hand-posture descent',()=>{
  const forward=([x]:number[])=>({parameters:[x],residual:[x-1],feasibilityResidual:[0]});
  const result=contact.minimise(forward,[[0,2]],[1],[[0]],()=>0,true);
  assert.ok(Math.abs(result.parameters[0]-1)<1e-6,'the first feasible pose is not the finished posture');
});
test('feasible contact tracking retains descent in the full objective when posture costs differ',()=>{
  const forward=([x]:number[])=>({parameters:[x],residual:[x-1,.01*x],feasibilityResidual:[0]});
  const merit=(pose:ReturnType<typeof forward>)=>1+.0001*pose.parameters[0]**2;
  const result=contact.minimise(forward,[[-2,2]],[1],[[0]],merit,true);
  assert.ok(result.residual.reduce((sum,value)=>sum+value*value,0)<.001);
  assert.ok(merit(result)<2);
});
test('full objective ranking preserves the preferred comfort tier',()=>{
  const forward=([x]:number[])=>({parameters:[x],residual:[x-1],feasibilityResidual:[0]});
  const merit=(pose:ReturnType<typeof forward>)=>1+1.2*pose.parameters[0];
  const result=contact.minimise(forward,[[-2,2]],[1],[[.5]],merit,true);
  assert.ok(result.parameters[0]>.5,'retain an improved preferred pose');
  assert.ok(merit(result)<2,'a lower residual cannot discard the preferred naturalness tier');
});
test('full objective ranking retains complete feasibility',()=>{
  const forward=([x]:number[])=>({parameters:[x],residual:[x-1,.01*x],feasibilityResidual:[Math.max(0,x-.7)]});
  const result=contact.minimise(forward,[[-2,2]],[1],[[0]],
    pose=>pose.parameters[0]<=.7?1+.0001*pose.parameters[0]**2:undefined,true);
  assert.ok(result.parameters[0]<=.7);
  assert.ok(result.residual.reduce((sum,value)=>sum+value*value,0)<.1);
});
test('smaller normal equations preserve overdetermined, underdetermined and bound-active DLS solutions',()=>{
  const over=contact.minimise(([x,y]:number[])=>({parameters:[x,y],residual:[x-.4,2*y+1.4,x+y+.3]}),
    [[-2,2],[-2,2]],[1,1],[[0,0]],()=>0,true);
  assert.ok(Math.abs(over.parameters[0]-.4)<1e-6&&Math.abs(over.parameters[1]+.7)<1e-6);
  const under=contact.minimise(([x,y]:number[])=>({parameters:[x,y],residual:[x+2*y-1]}),
    [[-2,2],[-2,2]],[1,2],[[0,0]],()=>0,true);
  assert.ok(Math.abs(under.parameters[0]-1/17)<1e-6&&Math.abs(under.parameters[1]-8/17)<1e-6);
  const bounded=contact.minimise(([x,y]:number[])=>({parameters:[x,y],residual:[x-.8,y-.4,2*(y-.4)]}),
    [[0,.2],[-1,1]],[1,1],[[0,0]],()=>0,true);
  assert.ok(Math.abs(bounded.parameters[0]-.2)<1e-6&&Math.abs(bounded.parameters[1]-.4)<1e-6);
});
test('inactive zero surface rows preserve bounded and restoring solver iterates',()=>{
  for(const upper of [0,.2,1])for(const hard of [false,true])for(const continuation of [false,true]) {
    const run=(padding:number)=>{
      const visits:{parameters:number[];differential:boolean}[]=[];
      const pad=(values:number[])=>values.flatMap(value=>[...Array(padding).fill(0),value]);
      const forward=(parameters:number[],differential=false)=>{
        visits.push({parameters:[...parameters],differential});
        const [x,y]=parameters;
        return {parameters:[...parameters],residual:pad([x-.8,y-.4,2*(y-.4)]),
          feasibilityResidual:pad([Math.max(0,.6-x),Math.max(0,y-.5),0])};
      };
      const result=contact.minimise(forward,[[0,upper],[-1,1]],[1,1],[[0,0]],
        pose=>!hard||pose.feasibilityResidual.every(value=>value===0)?0:undefined,continuation);
      return {parameters:result.parameters,visits};
    };
    assert.deepEqual(run(128),run(0),JSON.stringify({upper,hard,continuation}));
  }
});
test('an infeasible bounded contact problem remains unaccepted',()=>{
  const forward=([x]:number[])=>({parameters:[x],residual:[x],feasibilityResidual:[Math.max(0,1-x)]});
  const result=contact.minimise(forward,[[0,.5]],[1],[[0]],pose=>pose.parameters[0]>=1?0:undefined,true);
  assert.ok(result.parameters[0]<=.5);assert.ok(result.feasibilityResidual[0]>=.5);
  assert.ok(Math.abs(result.parameters[0]-.5)<1e-8,'failed diagnostics retain the closest feasible-direction iterate, not the soft optimum');
});
function endpointFixture():import('./handContact.ts').DiagnosticEndpoints {
  const clip=fixture();
  return {version:2,kind:'diagnostic-contact-endpoints',stage:'events',hashes:clip.hashes,sourceHashes:{},search:clip.search,
    elapsedMS:0,wristSeedPolicy:'previous-event',events:[],preparationEvents:[],preparationAttempts:[],plannedContinuity:[]};
}
test('full preparation accepts seed parameters only as input and still requires the actual rig',()=>{
  const checkpoint=endpointFixture();checkpoint.hashes={...checkpoint.hashes,performer:'c'.repeat(64)};
  assert.throws(()=>contact.prepareRecitalMotion(new Object3D(),piece,fixture().hashes,{}, {},new Object3D(),
    {parameterSeed:{checkpoint,source:{path:'contract-fixture',sha256:'d'.repeat(64)}}}),/Incomplete rig/);
});
test('strict endpoint refinement remains diagnostic and cannot skip full preparation',()=>{
  assert.throws(()=>contact.prepareRecitalMotion(new Object3D(),piece,fixture().hashes,{}, {},new Object3D(),
    {refinement:{checkpoint:endpointFixture(),source:{path:'contract-fixture',sha256:'d'.repeat(64)}}}),/diagnostic only/);
});
test('nonfinite endpoint seeds are rejected before reaching any pose solver',()=>{
  const checkpoint=endpointFixture(),phase={parameters:Array(31).fill(0),position:[0,0,0],rotation:[0,0,0,1],fingers:[],contacts:[],maxResidualMM:0,naturalCost:0};
  phase.parameters[10]=NaN;checkpoint.events=[{hand:'left',time:0,events:[],occupiedIDs:[],contactIDs:['fixture'],pose:phase}];
  assert.throws(()=>contact.prepareRecitalMotion(new Object3D(),piece,fixture().hashes,{}, {},new Object3D(),
    {parameterSeed:{checkpoint,source:{path:'contract-fixture',sha256:'d'.repeat(64)}}}),/Invalid endpoint seed parameters/);
});
test('diagnostic endpoint checkpoints cannot load as runtime motion',async()=>{
  await assert.rejects(module.validateRecitalMotion(piece,performerSHA,{kind:'diagnostic-contact-endpoints',version:2} as any));
});
test('incompatible fixed wrist and previous-frame bounds retain exact failure evidence',()=>{
  const previous=[.012350533984290311,.8194623159178873,.24486792536049384,-.30004327960374566,-.1654320756305656,.051422497263080104];
  const planned=[.05771027457112045,.8219952072465366,.2261263988355401,-.11694563564609108,-.052661129808327836,.0186529429879638];
  const pose={parameters:planned,position:new Vector3().fromArray(planned),rotation:new Quaternion(),yaw:planned[3],fingers:[],maxResidualMM:0};
  assert.throws(()=>contact.solveContactPose([],new Quaternion(),false,1,pose,
    {continuation:true,previous:{parameters:previous,seconds:.016145833333339965,planned}},pose,[]),(error:unknown)=>{
      assert.ok(error instanceof contact.ContactContinuityError);
      assert.equal(error.details.kind,'wrist-linear');assert.equal(error.details.speed,2.5);
      assert.deepEqual(error.details.from,previous.slice(0,3));assert.deepEqual(error.details.to,planned.slice(0,3));
      assert.ok(error.details.observedSpeed>2.5);return true;
    });
});
test('wrist gates use 3D norm and actual playback seconds',()=>{
  const origin={position:new Vector3(),rotation:new Quaternion()};
  assert.equal(contact.wristContinuityViolation(origin,{position:new Vector3(.02,.02,0),rotation:new Quaternion()},.01)?.kind,'wrist-linear');
  assert.equal(contact.wristContinuityViolation(origin,{position:new Vector3(),rotation:new Quaternion().setFromAxisAngle(new Vector3(0,1,0),.06)},.01)?.kind,'wrist-angular');
  const q=new Quaternion().setFromAxisAngle(new Vector3(0,1,0),.8);
  assert.equal(module.rotationDistance(q,new Quaternion(-q.x,-q.y,-q.z,-q.w)),0);
});
function eventPose(position:Vector3,rotation=new Quaternion(),flex=0) {
  const euler=new Euler().setFromQuaternion(rotation,'YXZ'),parameters=[...position.toArray(),euler.y,euler.x,euler.z,...Array(25).fill(0)];
  parameters[6]=flex;return {parameters,position,rotation};
}
function trajectoryEvent(time:number,pose:ReturnType<typeof eventPose>,occupiedIDs:string[]=['held']):import('./handContact.ts').WristTrajectoryEvent {
  return {time,events:[],occupiedIDs,contactIDs:[...occupiedIDs],pose};
}
test('mechanical trajectory preserves four independent poses without reversing an onset pair for release',()=>{
  const note={id:'stroke',time:1,release:1.5,releaseEnd:1.545,attackStart:.965,duration:.5,midi:60,velocity:.5,hand:'right' as const,finger:1};
  const poses=[
    eventPose(new Vector3(0,.8,.25),new Quaternion(),0),
    eventPose(new Vector3(.003,.792,.249),new Quaternion().setFromAxisAngle(new Vector3(1,0,0),.02),.08),
    eventPose(new Vector3(.006,.792,.251),new Quaternion().setFromAxisAngle(new Vector3(1,0,0),.025),.11),
    eventPose(new Vector3(.007,.802,.252),new Quaternion().setFromAxisAngle(new Vector3(1,0,0),.01),.02),
  ];
  const events=module.handMechanicalEvents([note],'right').map((event,index)=>({...event,pose:poses[index]}));
  const sample=contact.handTrajectory({side:'right',rotation:new Quaternion()},events);
  events.forEach((event,index)=>{
    const value=sample(event.time);assert.ok(value.position.distanceTo(poses[index].position)<1e-12);
    assert.ok(module.rotationDistance(value.rotation,poses[index].rotation)<1e-12);assert.ok(Math.abs(value.parameters[6]-poses[index].parameters[6])<1e-12);
  });
  assert.ok(sample(1.545).position.distanceTo(sample(.965).position)>.001,'release-end is independently measured');
  assert.ok(sample(1.5).position.distanceTo(sample(1).position)>.001,'release-start can follow a held-contact shift');
  const midpoint=sample((1.5+1.545)/2),expected=poses[2].position.clone().lerp(poses[3].position,.5);
  assert.ok(midpoint.position.distanceTo(expected)<1e-12);assert.ok(Math.abs(midpoint.parameters[6]-.065)<1e-12);
  assert.ok(new Vector3().fromArray(midpoint.parameters).distanceTo(midpoint.position)<1e-12);
});
for(const [label,displacement,angle,kind] of [
  ['linear norm',new Vector3(.028,.028,0),0,'event-linear'],['angular',new Vector3(),.1,'event-angular'],
] as const)test('mechanical event segment rejects excessive '+label+' peak at maximum playback rate',()=>{
  const start=eventPose(new Vector3(0,.8,.25)),end=eventPose(start.position.clone().add(displacement),new Quaternion().setFromAxisAngle(new Vector3(1,0,0),angle));
  const events=[trajectoryEvent(1,start),trajectoryEvent(1.035,end)];
  assert.throws(()=>contact.handTrajectory({side:'right',rotation:new Quaternion()},events),(error:unknown)=>{
    assert.ok(error instanceof contact.ContactContinuityError);assert.equal(error.details.kind,kind);return true;
  });
  contact.handTrajectory({side:'right',rotation:new Quaternion()},events,true);assert.equal(events[1].violations?.[0].kind,kind);
});
test('combined MCP axes cannot bypass the event parameter-path angular bound',()=>{
  const start=eventPose(new Vector3(0,.8,.25)),end=eventPose(start.position.clone());end.parameters[6]=end.parameters[7]=end.parameters[8]=.15;
  const events=[trajectoryEvent(1,start),trajectoryEvent(1.035,end)];
  assert.throws(()=>contact.handTrajectory({side:'right',rotation:new Quaternion()},events),/event-finger/);
  contact.handTrajectory({side:'right',rotation:new Quaternion()},events,true);assert.ok(events[1].violations?.some(value=>value.kind==='event-finger'));
});
test('event wrist speed uses the actual near-angle Three interpolation peak',()=>{
  const from=eventPose(new Vector3(0,.8,.25)),to=eventPose(from.position.clone(),new Quaternion().setFromAxisAngle(new Vector3(0,1,0),.06));
  const factor=module.wristMotionContract.quinticPeakFactor*module.wristMotionContract.maximumPlaybackRate;
  const meanSeconds=.06*factor/6,peakSeconds=module.interpolatedAngularTravel(from.rotation,to.rotation)*factor/6;
  assert.ok(peakSeconds>meanSeconds);
  assert.equal(contact.measureEventMotion(from,to,false,meanSeconds).speedValid,false);
  assert.equal(contact.measureEventMotion(from,to,false,peakSeconds).speedValid,true);
});
for(const [number,left,from,to] of [
  [1,false,[0,0,0,0,0],[.15,.15,.15,.1,.08]],
  [1,false,[-.1,.49,.2,0,0],[.1,.48,-.2,.1,-.1]],
  [1,true,[-.1,-.49,-.2,0,0],[.1,-.48,.2,.1,-.1]],
  [3,false,[-.2,-.2,-.1,-.3,-.2],[.1,.2,.1,.1,.05]],
] as const)test('MCP parameter speed bound covers the actual ZYX curve and thumb clamp '+number+'/'+left+'/'+from[1],()=>{
  const bound=contact.fingerStrokeBounds(number,left,from,to),epsilon=1e-7;
  const rotations=(u:number)=>contact.fingerLocalRotations(number,left,[new Quaternion(),new Quaternion(),new Quaternion()],from.map((x,i)=>x+(to[i]-x)*u));
  for(let i=0;i<=400;i++) {
    const u=i/400,lo=Math.max(0,u-epsilon),hi=Math.min(1,u+epsilon),a=rotations(lo),b=rotations(hi);
    for(let joint=0;joint<3;joint++)assert.ok(module.rotationDistance(a[joint],b[joint])/(hi-lo)<=bound[joint]+1e-7);
  }
});

test('staggered releases retain every held contact and the independently released boundary witness',()=>{
  const held={id:'held',time:1,release:2,releaseEnd:2.045,attackStart:.965,duration:1,midi:60,velocity:.5,hand:'right' as const,finger:1};
  const fresh={...held,id:'new',time:1.5,attackStart:1.465,release:1.7,releaseEnd:1.745,midi:64,finger:3};
  const notes=[held,fresh],gates=module.prepareKeyMotion(notes),events=module.handMechanicalEvents(notes,'right',gates);
  const start=events.find(event=>event.time===1.7)!,end=events.find(event=>event.time===1.745)!;
  assert.deepEqual(contact.mechanicalContacts(notes,start.time,gates,start.contactIDs).map(value=>[value.ids,value.depth]),[[['held'],1],[['new'],1]]);
  assert.deepEqual(contact.mechanicalContacts(notes,end.time,gates,end.contactIDs).map(value=>[value.ids,value.depth]),[[['held'],1],[['new'],0]]);
  assert.deepEqual(contact.mechanicalContacts(notes,end.time+1e-6,gates).flatMap(value=>value.ids),['held']);
});
test('same-finger same-key zero-depth rearm shares one witness while retaining both note identities',()=>{
  const first={id:'old',time:1,attackStart:.98,release:1.05,releaseEnd:1.075,duration:.05,midi:60,velocity:.5,hand:'right' as const,finger:1};
  const next={...first,id:'new',time:1.1,attackStart:1.075,release:1.15,releaseEnd:1.175};
  const notes=[first,next],gates=module.prepareKeyMotion(notes),event=module.handMechanicalEvents(notes,'right',gates).find(event=>event.time===1.075)!;
  const contacts=contact.mechanicalContacts(notes,event.time,gates,event.contactIDs);
  assert.equal(contacts.length,1);assert.deepEqual(contacts[0].ids,['new','old']);assert.equal(contacts[0].depth,0);assert.equal(contacts[0].midi,60);
  assert.throws(()=>contact.mechanicalContacts(notes,event.time,gates,['missing']),/Unknown mechanical contact/);
});
test('same-finger different-key instantaneous rearm retains an explicit physical boundary failure',()=>{
  const first={id:'old',time:1,attackStart:.98,release:1.05,releaseEnd:1.075,duration:.05,midi:60,velocity:.5,hand:'right' as const,finger:1};
  const next={...first,id:'new',time:1.1,attackStart:1.075,release:1.15,releaseEnd:1.175,midi:64};
  const notes=[first,next],gates=module.prepareKeyMotion(notes),event=module.handMechanicalEvents(notes,'right',gates).find(event=>event.time===1.075)!;
  assert.throws(()=>contact.mechanicalContacts(notes,event.time,gates,event.contactIDs),(error:unknown)=>{
    assert.ok(error instanceof contact.ContactContinuityError);assert.equal(error.details.kind,'contact-boundary');
    if(error.details.kind==='contact-boundary')assert.deepEqual(error.details.midis,[60,64]);return true;
  });
});
test('frame sampling retains every explicit event, shared zero-depth boundary and paired hand time',()=>{
  const first={id:'old',time:1,attackStart:.98,release:1.05,releaseEnd:1.075,duration:.05,midi:60,velocity:.5,hand:'right' as const,finger:1};
  const next={...first,id:'new',time:1.1,attackStart:1.075,release:1.15,releaseEnd:1.175};
  const notes=[first,next],gates=module.prepareKeyMotion(notes),events=module.handMechanicalEvents(notes,'right',gates).map(event=>({...event,pose:eventPose(new Vector3(0,.8,.25))}));
  const times=contact.frameTimes(notes,events,2,gates,[1.0123]);
  for(const event of events)assert.ok(times.includes(event.time));assert.equal(times.filter(time=>time===1.075).length,1);
  assert.ok(times.includes(1.0123));assert.ok(times.includes(.98+(1-.98)/8));assert.ok(times.includes(1.05+(1.075-1.05)/8));
});
test('small held event displacement has no lift or duplicate mechanical release reserve',()=>{
  const from=eventPose(new Vector3(0,.79,.26)),to=eventPose(new Vector3(.005,.79,.26));
  const events=[trajectoryEvent(1,from,['held']),trajectoryEvent(1.03,to,['held','new'])],sample=contact.handTrajectory({side:'right',rotation:new Quaternion()},events);
  assert.equal(events[1].intervalMotion?.liftHeight,0);assert.ok(events[1].intervalMotion!.requiredSeconds<.005);
  const epsilon=1e-6,middle=1.015,speed=sample(middle-epsilon).position.distanceTo(sample(middle+epsilon).position)/(2*epsilon)*1.25;
  assert.ok(Math.abs(speed-.390625)<1e-6);assert.equal(sample(middle).position.y,.79);
});
test('free transfer establishes lift before lateral travel and keeps clearance before landing',()=>{
  for(const side of ['left','right'] as const)for(const direction of [-1,1])for(const dy of [-.02,0,.02]) {
    const from=eventPose(new Vector3(0,.8,.25)),to=eventPose(new Vector3(direction*.12,.8+dy,.33),
      new Quaternion().setFromAxisAngle(new Vector3(0,1,0),.03),.05);
    const seconds=.5,freeEvents=[trajectoryEvent(0,from,[]),trajectoryEvent(seconds,to)],
      heldEvents=[trajectoryEvent(0,from),trajectoryEvent(seconds,to)];
    const free=contact.handTrajectory({side,rotation:new Quaternion()},freeEvents),
      held=contact.handTrajectory({side,rotation:new Quaternion()},heldEvents),height=freeEvents[1].intervalMotion!.liftHeight;
    assert.ok(height>0);
    for(const fraction of [.25,.75]) {
      const lifted=free(seconds*fraction),reference=held(seconds*fraction);
      assert.ok(lifted.position.y-reference.position.y>height/4,'clearance must lead the slow lateral departure and remain during landing');
      assert.equal(lifted.position.x,reference.position.x);assert.equal(lifted.position.z,reference.position.z);
      assert.deepEqual(lifted.rotation.toArray(),reference.rotation.toArray());
      assert.deepEqual(lifted.parameters.filter((_,index)=>index!==1),reference.parameters.filter((_,index)=>index!==1));
    }
    assert.deepEqual(free(0).parameters,from.parameters);assert.deepEqual(free(seconds).parameters,to.parameters);
    assert.ok(Math.abs(free(seconds/2).position.y-held(seconds/2).position.y-height)<1e-12);
  }
});

test('the existing conservative wrist budget covers mixed lift and translation phases in either direction',()=>{
  const displacements=[new Vector3(),new Vector3(0,.02,0)];
  for(const x of [-.18,.18])for(const y of [-.025,.025])for(const z of [-.08,.08])displacements.push(new Vector3(x,y,z));
  for(const side of ['left','right'] as const)for(const displacement of displacements) {
    const from=eventPose(new Vector3(0,.8,.25)),to=eventPose(from.position.clone().add(displacement));
    const minimum=contact.measureEventMotion(from,to,side==='left',1,true).requiredSeconds,seconds=Math.max(.05,minimum);
    const events=[trajectoryEvent(0,from,[]),trajectoryEvent(seconds,to)],sample=contact.handTrajectory({side,rotation:new Quaternion()},events);
    const budget=events[1].intervalMotion!.peakMetersPerWallSecond;
    let previous=sample(0).position;
    for(let index=1;index<=400;index++) {
      const current=sample(seconds*index/400).position,speed=current.distanceTo(previous)*400/seconds*module.wristMotionContract.maximumPlaybackRate;
      assert.ok(speed<=budget+1e-8);previous=current;
    }
    assert.ok(budget<=module.wristMotionContract.maximumLinearMetersPerSecond+1e-8);
  }
});

test('an empty event interval alone receives the complete sinusoidal lift and its speed bound',()=>{
  const from=eventPose(new Vector3(0,.79,.26)),to=eventPose(new Vector3(.6,.81,.26));
  const seconds=contact.measureEventMotion(from,to,false,1,true).requiredSeconds;
  const events=[trajectoryEvent(1,from,[]),trajectoryEvent(1+seconds,to,['next'])],sample=contact.handTrajectory({side:'right',rotation:new Quaternion()},events);
  assert.equal(events[1].intervalMotion?.liftHeight,.028);
  assert.ok(Math.abs(sample(1+seconds/2).position.y-(.8+.028))<1e-12);
  let maximum=0,previous=sample(1).position;
  for(let index=1;index<=2000;index++){
    const current=sample(1+seconds*index/2000).position;maximum=Math.max(maximum,current.distanceTo(previous)/(seconds/2000)*1.25);previous=current;
  }
  assert.ok(maximum<=2.5+1e-6&&maximum>2);
  assert.throws(()=>contact.handTrajectory({side:'right',rotation:new Quaternion()},[events[0],{...events[1],time:1+seconds*.9}]),/event-linear/);
});
test('a large held movement stays blocked while tiny common-wrist changes retain their measured value',()=>{
  const start=eventPose(new Vector3(0,.79,.26)),large=eventPose(new Vector3(.15,.79,.26));
  const blocked=[trajectoryEvent(1,start),trajectoryEvent(1.03,large)];
  assert.throws(()=>contact.handTrajectory({side:'right',rotation:new Quaternion()},blocked),/event-linear/);
  const tiny=eventPose(new Vector3(1e-8,.79,.26),new Quaternion().setFromAxisAngle(new Vector3(0,1,0),1e-7));
  const events=[trajectoryEvent(1,start),trajectoryEvent(1.03,tiny)],sample=contact.handTrajectory({side:'right',rotation:new Quaternion()},events);
  assert.ok(events[1].intervalMotion!.requiredSeconds>0&&events[1].intervalMotion!.requiredSeconds<1e-6);
  assert.ok(sample(1).position.distanceTo(sample(1.03).position)>0);assert.ok(module.rotationDistance(sample(1).rotation,sample(1.03).rotation)>0);
});
test('event trajectories reject unordered or absent knots and preserve a silent hand rest event',()=>{
  const rest=trajectoryEvent(0,eventPose(new Vector3(0,.8,.25)),[]),hand={side:'right' as const,rotation:new Quaternion()};
  assert.throws(()=>contact.handTrajectory(hand,[]),/requires/);assert.throws(()=>contact.handTrajectory(hand,[rest,rest]),/strictly ordered/);
  const sample=contact.handTrajectory(hand,[rest]);assert.ok(sample(5).position.distanceTo(rest.pose.position)<1e-12);
});
for(const kind of ['same-finger','same-key'] as const)test('mechanical gate rejects unprepared '+kind+' reuse',()=>{
  const a={id:'first',time:1,release:1.1,duration:.1,midi:60,velocity:.5,hand:'right' as const,finger:1};
  const b={...a,id:'next',time:1.1,release:1.2,midi:kind==='same-key'?60:64,finger:kind==='same-finger'?1:2};
  assert.throws(()=>module.prepareKeyMotion([a,b]),/mechanical|rearm|finger/i);
});
test('distinct finger/keys may overlap while prepared repeated keys still rearm',()=>{
  const a={id:'first',time:1,release:1.1,duration:.1,midi:60,velocity:.5,hand:'right' as const,finger:1};
  const b={...a,id:'next',time:1.1,release:1.2,midi:64,finger:2};
  assert.equal(module.prepareKeyMotion([a,b]).size,2);assert.equal(module.prepareKeyMotion([a,{...b,time:1.18,midi:60}]).size,2);
});
test('local continuation may move its wrist while the complete three-dimensional speed remains constrained',()=>{
  const parameters=[0,.79,.25,0,0,0],seed=[.02,.81,.25,0,0,0];
  const pose={parameters:seed,position:new Vector3().fromArray(seed),rotation:new Quaternion(),yaw:0,fingers:[],allRotations:[],maxResidualMM:0};
  const result=contact.solveContactPose([],new Quaternion(),false,1,undefined,
    {continuation:true,previous:{parameters,seconds:.01,planned:seed,fingers:[]}},pose,[]);
  assert.ok(result.position.distanceTo(new Vector3().fromArray(parameters))<=.02+1e-8);
  assert.ok((result.wristLinearSpeed??Infinity)<=2.5+1e-8);assert.equal(result.motionValid,true);
});
test('newly added interior witnesses are queried even when the independent face threshold passes',()=>{
  const parameters=[0,.79,.25,0,0,0],skin:import('./handContact.ts').SkinSample[]=[],seed={parameters,position:new Vector3().fromArray(parameters),rotation:new Quaternion(),yaw:0,fingers:[],allRotations:[],maxResidualMM:0};
  let inspections=0,queries=0;
  const domain={skin,piano:{penetration(){queries++;return {depth:.001,midi:-1,surfacePenalty:.001,interiorPenalty:.001};}} as any,depths:()=>new Map<number,number>(),
    forearm:(position:Vector3,rotation:Quaternion)=>({matrix:new Matrix4().makeTranslation(0,.59,.25),actualWrist:position.clone(),
      wristMatrix:new Matrix4().compose(position,rotation,new Vector3(1,1,1)),skinMatrix:new Matrix4()}),
    inspect:()=>{const addedWitnesses=inspections++===0?1:0;if(addedWitnesses)skin.push({index:0,owner:0,influences:[{finger:0,joint:0,weight:1,local:new Vector3()}]});
      return {hand:'right' as const,phase:1,time:0,mesh:'contract-fixture',passed:true,crossingPairs:0,maximumUpwardExitMM:0,unresolvedTriangles:[],addedWitnesses,witnessFKResidualMM:0,witnesses:[]};}};
  const result=contact.solveContactPose([],new Quaternion(),false,1,seed,{skinSupport:true,domain,continuation:true},seed,[]);
  assert.ok(queries>0);assert.equal(result.wholeCollisionMM,1);assert.equal(result.surfaceCheck?.passed,true);
});

test('shared arm pose assigns axial rotation to the forearm while preserving real rig wrist targets',async()=>{
  const {scene}=await loadReviewGLB(await readFile('public/assets/r1/performer.glb'));
  const {hands,missing}=module.readHandBindings(scene,[]);assert.equal(missing.length,0);
  const rest=new Map<Object3D,{q:Quaternion;p:Vector3}>();scene.traverse(node=>rest.set(node,{q:node.quaternion.clone(),p:node.position.clone()}));
  const {ExpressionMotion}=await server.ssrLoadModule('/src/scene/expression.ts') as typeof import('./expression.ts');
  const targets=hands.map(hand=>{
    const position=hand.wrist.getWorldPosition(new Vector3()),axis=position.clone().sub(hand.forearm.getWorldPosition(new Vector3())).normalize();
    return {position,rotation:new Quaternion().setFromAxisAngle(axis,hand.side==='left'?.8:-.8).multiply(hand.rotation)};
  });
  module.poseUpperBody(scene,hands,targets,rest,new ExpressionMotion(scene,piece),0);
  hands.forEach((hand,index)=>{
    assert.ok(hand.wrist.getWorldPosition(new Vector3()).distanceTo(targets[index].position)<1e-6);
    assert.ok(module.rotationDistance(hand.wrist.getWorldQuaternion(new Quaternion()),targets[index].rotation)<1e-6);
    const delta=hand.wrist.quaternion.clone().multiply(rest.get(hand.wrist)!.q.clone().invert()).normalize();
    const axis=hand.wrist.position.clone().multiply(hand.forearm.scale).normalize();
    const axial=delta.x*axis.x+delta.y*axis.y+delta.z*axis.z;
    // Float32 GLB scales introduce matrix-decomposition roundoff; use the same angular precision as the wrist target.
    assert.ok(Math.abs(2*Math.atan2(axial,delta.w))<1e-6,'remaining roll angle about the actual forearm axis');
  });
});
for(const side of ['left','right'] as const) {
  for(const [name,angle,seconds,accepted]of [
    ['exact slerp',1.2,.125,true],['excess slerp',1.2000001,.125,false],
    ['nlerp average is insufficient',.06,.00625,false],['exact nlerp peak',.06,4*Math.tan(.06/4)*1.25/12,true],
  ]as const)test('production finger frames '+name+': '+side,async()=>{
    const clip=fixture(),hand=clip.hands.find(entry=>entry.side===side)!;
    hand.frames[1]={...hand.frames[1],time:seconds,fingers:structuredClone(hand.frames[1].fingers)};
    hand.frames[1].fingers[2][0]=new Quaternion().setFromAxisAngle(new Vector3(0,1,0),angle).toArray();
    hand.frames.push({...hand.frames[1],time:1});
    if(accepted)await module.validateRecitalMotion(piece,performerSHA,clip);
    else await assert.rejects(module.validateRecitalMotion(piece,performerSHA,clip),module.RecitalMotionQualityError);
  });
  test('production wrist frames accept exact linear/SLERP bounds and quaternion sign: '+side,async()=>{
    const clip=fixture(),hand=clip.hands.find(entry=>entry.side===side)!;
    const origin=new Quaternion().setFromAxisAngle(new Vector3(1,2,3).normalize(),.7);
    const end=origin.clone().multiply(new Quaternion().setFromAxisAngle(new Vector3(0,1,0),.6));
    hand.frames[0].rotation=origin.toArray();
    hand.frames[1]={...hand.frames[1],time:.125,position:[.15,.2,0],rotation:end.toArray()};
    hand.frames.push({...hand.frames[1],time:1,rotation:end.toArray().map(value=>-value)});
    await module.validateRecitalMotion(piece,performerSHA,clip);
  });
  for(const [name,position,angle] of [
    ['linear maximum playback rate',[.2500001,0,0],0],
    ['linear three-dimensional norm',[.2,.2,0],0],
    ['angular maximum playback rate',[0,0,0],.6000001],
  ] as const)test('production wrist frames reject '+name+': '+side,async()=>{
    const clip=fixture(),hand=clip.hands.find(entry=>entry.side===side)!;
    hand.frames[1]={...hand.frames[1],time:.125,position:[...position],
      rotation:new Quaternion().setFromAxisAngle(new Vector3(0,1,0),angle).toArray()};
    hand.frames.push({...hand.frames[1],time:1});
    await assert.rejects(module.validateRecitalMotion(piece,performerSHA,clip),module.RecitalMotionQualityError);
  });
  test('production wrist frames inspect every later short interval: '+side,async()=>{
    const clip=fixture(),hand=clip.hands.find(entry=>entry.side===side)!;
    hand.frames.splice(1,0,{...hand.frames[0],time:.99});
    hand.frames[2].position=[.0200001,0,0];
    await assert.rejects(module.validateRecitalMotion(piece,performerSHA,clip),module.RecitalMotionQualityError);
  });
  test('production wrist frames use the actual small-angle interpolation peak: '+side,async()=>{
    const clip=fixture(),hand=clip.hands.find(entry=>entry.side===side)!;
    const turn=new Quaternion().setFromAxisAngle(new Vector3(0,1,0),.06),seconds=.0125;
    const from=new Quaternion().slerp(turn,.4999),to=new Quaternion().slerp(turn,.5001);
    const actualPeak=module.rotationDistance(from,to)/(.0002*seconds)*1.25;
    assert.ok(actualPeak>6.0004,'installed Three small-angle nlerp is not constant angular speed');
    hand.frames[1]={...hand.frames[1],time:seconds,rotation:turn.toArray()};
    hand.frames.push({...hand.frames[1],time:1});
    await assert.rejects(module.validateRecitalMotion(piece,performerSHA,clip),module.RecitalMotionQualityError);
  });
  test('production wrist frames accept the exact small-angle peak bound: '+side,async()=>{
    const clip=fixture(),hand=clip.hands.find(entry=>entry.side===side)!;
    const angle=.06,seconds=4*Math.tan(angle/4)*1.25/6;
    hand.frames[1]={...hand.frames[1],time:seconds,
      rotation:new Quaternion().setFromAxisAngle(new Vector3(0,1,0),angle).toArray()};
    hand.frames.push({...hand.frames[1],time:1});
    await module.validateRecitalMotion(piece,performerSHA,clip);
  });
  for(const [name,angle,fromScale,toScale] of [
    ['nlerp unequal lengths',.06,1.0002,.9999],
    ['small angle in slerp branch',.06,.9998,.9998],
    ['slerp unequal lengths',.6,1.0002,.9998],
    ['negative quaternion representation',.06,1.0002,-.9999],
  ] as const)test('production wrist frames retain input precision with '+name+': '+side,async()=>{
    const from=new Quaternion(0,0,0,fromScale);
    const turn=new Quaternion().setFromAxisAngle(new Vector3(0,1,0),angle);
    const to=new Quaternion(...turn.toArray().map(value=>value*toScale) as [number,number,number,number]);
    let sampledPeak=0,previous=from.clone().slerp(to,0);
    for(let index=1;index<=1000;index++) {
      const current=from.clone().slerp(to,index/1000);
      sampledPeak=Math.max(sampledPeak,module.rotationDistance(previous,current)*1000);previous=current;
    }
    for(const margin of [1.00001,.99999]) {
      const clip=fixture(),hand=clip.hands.find(entry=>entry.side===side)!;
      hand.frames[0].rotation=from.toArray();
      hand.frames[1]={...hand.frames[1],time:sampledPeak*1.25/6*margin,rotation:to.toArray()};
      hand.frames.push({...hand.frames[1],time:1});
      const checked=module.validateRecitalMotion(piece,performerSHA,clip);
      if(margin>1)await checked;else await assert.rejects(checked,module.RecitalMotionQualityError);
    }
  });
  test('production wrist frames use the quaternion short arc across pi: '+side,async()=>{
    const clip=fixture(),hand=clip.hands.find(entry=>entry.side===side)!;
    hand.frames[0].rotation=new Quaternion().setFromAxisAngle(new Vector3(0,1,0),Math.PI-.015).toArray();
    hand.frames[1]={...hand.frames[1],time:.125,
      rotation:new Quaternion().setFromAxisAngle(new Vector3(0,1,0),-Math.PI+.015).toArray()};
    hand.frames.push({...hand.frames[1],time:1});
    await module.validateRecitalMotion(piece,performerSHA,clip);
  });
}
test('stable validation promises preserve success and production rejection',async()=>{
  const accepted=fixture(),success=module.validateRecitalMotion(piece,performerSHA,accepted);
  assert.equal(success,module.validateRecitalMotion(piece,performerSHA,accepted));await success;
  const blocked=fixture();blocked.preparationFailures=[failure];
  const rejected=module.validateRecitalMotion(piece,performerSHA,blocked);
  assert.equal(rejected,module.validateRecitalMotion(piece,performerSHA,blocked));await assert.rejects(rejected,module.RecitalMotionQualityError);
});
test('production contract requires all four note events and every held contact at the released boundary',async()=>{
  const held={id:'held',midi:60,hand:'right' as const,finger:1,time:.5,attackStart:.48,release:1.5,releaseEnd:1.55,duration:1,velocity:80};
  const fresh={...held,id:'new',midi:64,finger:3,time:1,attackStart:.98,release:1.2,releaseEnd:1.25,duration:.2};
  const notes=[held,fresh],accepted=mechanicalClip(notes);
  await module.validateRecitalMotion(accepted.score,performerSHA,accepted.clip);
  for(const fault of ['frame','proof','held-proof','held-frame','event-kind'] as const) {
    const {score,clip}=mechanicalClip(notes),hand=clip.hands.find(hand=>hand.side==='right')!,proof=clip.collisionDomain!.skinFKProof!;
    if(fault==='frame')hand.frames=hand.frames.filter(frame=>frame.time!==1.25);
    if(fault==='proof')clip.collisionDomain!.skinFKProof=proof.filter(entry=>entry.hand!=='right'||entry.time!==1.2);
    if(fault==='held-proof')proof.find(entry=>entry.hand==='right'&&entry.time===1.25)!.contactIDs=['new'];
    if(fault==='held-frame')hand.frames.find(frame=>frame.time===1.25)!.contacts[0]=null;
    if(fault==='event-kind')proof.find(entry=>entry.hand==='right'&&entry.time===1.25)!.events=[{kind:'attack-end',occurrenceID:'new'}];
    await assert.rejects(module.validateRecitalMotion(score,performerSHA,clip),module.RecitalMotionQualityError,fault);
  }
});
test('production frame contact retains both same-key rearm identities and rejects an old singular id record',async()=>{
  const first={id:'old',midi:60,hand:'right' as const,finger:1,time:1,attackStart:.98,release:1.05,releaseEnd:1.075,duration:.05,velocity:80};
  const next={...first,id:'new',time:1.1,attackStart:1.075,release:1.15,releaseEnd:1.175};
  const {score,clip}=mechanicalClip([first,next]),frame=clip.hands.find(hand=>hand.side==='right')!.frames.find(frame=>frame.time===1.075)!;
  assert.deepEqual(frame.contacts[0]!.ids,['new','old']);await module.validateRecitalMotion(score,performerSHA,clip);
  const broken=mechanicalClip([first,next]),target=broken.clip.hands.find(hand=>hand.side==='right')!.frames.find(frame=>frame.time===1.075)!;
  target.contacts[0]={...target.contacts[0],id:'new',ids:undefined} as any;
  await assert.rejects(module.validateRecitalMotion(broken.score,performerSHA,broken.clip));
});
for(const [name,change] of [
  ['missing failure status',(clip:any)=>{delete clip.preparationFailures;}],
  ['malformed failure status',(clip:any)=>{clip.preparationFailures={};}],
  ['nonfinite failure',(clip:any)=>{clip.preparationFailures=[{...failure,residualMM:NaN}];}],
  ['malformed collision',(clip:any)=>{clip.preparationFailures=[{...failure,collisions:[{}]}];}],
  ['old version',(clip:any)=>{clip.version=1;}],
  ['missing motion timing contract',(clip:any)=>{delete clip.motionContract;}],
  ['altered motion timing contract',(clip:any)=>{clip.motionContract={...clip.motionContract,maximumPlaybackRate:1};}],
  ['nonunit local rotation',(clip:any)=>{clip.hands[0].frames[0].fingers[0][0]=[0,0,0,0];}],
  ['unordered frames',(clip:any)=>{clip.hands[0].frames[1].time=0;}],
] as const)test('shape rejects '+name,async()=>{const clip=fixture();change(clip);await assert.rejects(module.validateRecitalMotion(piece,performerSHA,clip));});
for(const [name,change] of [
  ['known preparation failure',(clip:any)=>{clip.preparationFailures=[failure];}],
  ['missing proof',(clip:any)=>{delete clip.collisionDomain;}],
  ['incidental search proof',(clip:any)=>{delete clip.collisionDomain.skinFKProofKind;}],
  ['missing selected endpoint',(clip:any)=>{clip.collisionDomain.skinFKProof.pop();}],
  ['unproven later contact group',(clip:any)=>{clip.hands[0].track.push({...clip.hands[0].track[0],time:.5});}],
  ['partial skin coverage',(clip:any)=>{clip.collisionDomain.skinFKProof[0].skinVertices=0;}],
  ['skin mismatch',(clip:any)=>{clip.collisionDomain.skinFKProof[0].maxMM=.002;}],
  ['unreachable wrist',(clip:any)=>{clip.collisionDomain.skinFKProof[0].wristResidualMM=.051;}],
] as const)test('production rejects '+name,async()=>{const clip=fixture();change(clip);await assert.rejects(module.validateRecitalMotion(piece,performerSHA,clip),module.RecitalMotionQualityError);});
for(const field of ['performer','performance','geometry'] as const)test('identity rejection cannot be caught as diagnostic quality: '+field,async()=>{
  const clip=fixture();clip.preparationFailures=[failure];clip.hashes[field]='0'.repeat(64);
  await assert.rejects(module.validateRecitalMotion(piece,performerSHA,clip),(error:unknown)=>error instanceof Error&&!(error instanceof module.RecitalMotionQualityError));
});

/** These contact fixtures exercise key-axis transport only; actual skin/path acceptance is reviewed independently. */
function transportFixture(midis:number[],fingers:number[],times:number[]=midis.map(()=>1)) {
  const notes=midis.map((midi,index)=>({id:'transport-'+index,occurrenceID:'transport-'+index,hand:'left' as const,
    midi,finger:fingers[index],time:times[index],duration:1,release:times[index]+1,
    attackStart:times[index]-.035,releaseEnd:times[index]+1.045,velocity:.6}));
  const gates=module.prepareKeyMotion(notes);
  const previous={parameters:[.1,.8,.24,.1,-.15,.03,...Array.from({length:25},(_,i)=>i*.001)],
    fingers:midis.map((midi,index)=>{
      const key=module.keys.get(midi)!,point=new Vector3(key.x+.001,key.top+.01,key.black?.06:.12),target=new Vector3(),rest=new Vector3();
      assert.equal(actualCaps.keySurfaceContact(midi,point,0,target,rest),true);
      return {number:fingers[index],rotations:[],contactRest:rest,residualMM:0};
    })};
  return {notes,gates,previous,at:(time:number)=>contact.mechanicalContacts(notes,time,gates)};
}
test('same-contact transport follows the actual white and black key axes and preserves every rotation parameter',()=>{
  for(const midi of [43,61,78]) {
    const fixture=transportFixture([midi],[5]),original=structuredClone(fixture.previous.parameters);
    for(const [from,to]of [[.965,1],[2,2.045]]) {
      const a=fixture.at(from),b=fixture.at(to),key=module.keys.get(midi)!,rest=fixture.previous.fingers[0].contactRest;
      const surface={...key,x:rest.x,contactRest:rest.toArray() as [number,number,number]};
      const delta=module.keyContact(surface,b[0].depth).sub(module.keyContact(surface,a[0].depth));
      const result=contact.transportedContactParameters(fixture.previous,a,b)!;
      assert.ok(result,'a common measured key displacement must be retained');
      assert.ok(new Vector3().fromArray(result).distanceTo(new Vector3().fromArray(original).add(delta))<1e-12);
      assert.deepEqual(result.slice(3),original.slice(3));
      assert.deepEqual(fixture.previous.parameters,original);
    }
  }
});
test('unchanged mixed-colour chord contact preserves the complete measured pose',()=>{
  const fixture=transportFixture([59,62,66],[5,3,1]);
  assert.deepEqual(contact.transportedContactParameters(fixture.previous,fixture.at(1),fixture.at(1.5)),fixture.previous.parameters);
  assert.equal(contact.transportedContactParameters(fixture.previous,fixture.at(.965),fixture.at(1)),undefined,
    'different actual white/black key displacements cannot rigidly move the entire hand');
});
test('mixed held/new contact rejects whole-hand transport without discarding the held identity',()=>{
  const fixture=transportFixture([78,81],[4,5],[1,1.5]),a=fixture.at(1.465),b=fixture.at(1.5);
  assert.equal(a.length,2);assert.equal(b.length,2);
  assert.equal(a[0].depth,1);assert.equal(b[0].depth,1);
  assert.equal(a[1].depth,0);assert.equal(b[1].depth,1);
  assert.equal(contact.transportedContactParameters(fixture.previous,a,b),undefined);
});
test('transport requires the same complete finger key and occurrence groups',()=>{
  const fixture=transportFixture([60],[1]),a=fixture.at(.965),b=fixture.at(1);
  for(const changed of [[{...b[0],finger:2}],[{...b[0],midi:62}],[{...b[0],ids:['different-occurrence']}],[]])
    assert.equal(contact.transportedContactParameters(fixture.previous,a,changed),undefined);
  assert.equal(contact.transportedContactParameters(fixture.previous,[],[]),undefined);
  assert.equal(contact.transportedContactParameters({...fixture.previous,fingers:[]},a,b),undefined);
});

/** Synthetic joint-budget fixtures exercise time/rotation constraints only, never physical skin acceptance. */
function futureBudgetFixture(left:boolean) {
  const fingers:import('./handContact.ts').FingerKinematics[]=Array.from({length:5},(_,index)=>({
    number:index+1,positions:[new Vector3((index-2)*.02,.08,0),new Vector3(0,.035,0),new Vector3(0,.025,0)],
    rotations:[new Quaternion(),new Quaternion(),new Quaternion()],scales:[new Vector3(1,1,1),new Vector3(1,1,1),new Vector3(1,1,1)],hingeMax:[1,1],pad:new Vector3(0,.02,0),normal:new Vector3(0,0,-1),
  }));
  const rotation=new Quaternion().setFromAxisAngle(new Vector3(1,0,0),-Math.PI/2);
  const parameters=[0,.795,.24,0,0,0,...Array.from({length:5},()=>[.2,0,0,0,0]).flat()];
  const problem=contact.contactProblem([],rotation,left,1,{},fingers),target=problem.forward(parameters);
  const next={seconds:.005,parameters:target.parameters,position:target.position,rotation:target.rotation,fingers:target.allRotations};
  const peak=(pose:import('./handContact.ts').ContactSolution)=>Math.max(...pose.allRotations!.flatMap((digit,index)=>digit.map((q,joint)=>
    module.interpolatedAngularTravel(q,next.fingers[index][joint])*module.wristMotionContract.maximumPlaybackRate/next.seconds)));
  return {fingers,rotation,problem,target,next,peak};
}
test('non-contact fingers retain actual angular budget to the next fixed event on both hands',()=>{
  for(const left of [true,false]) {
    const f=futureBudgetFixture(left),previous={parameters:f.target.parameters,planned:f.target.parameters,
      seconds:.1,fingers:f.target.allRotations};
    const before=contact.solveContactPose([],f.rotation,left,1,f.target,{continuation:true,previous},f.target,f.fingers);
    assert.ok(f.peak(before)>20,'the fixture must reproduce relaxed idle joints missing the fixed event');
    const guarded=contact.solveContactPose([],f.rotation,left,1,f.target,{continuation:true,previous,next:f.next},f.target,f.fingers);
    assert.equal(guarded.motionValid,true);
    assert.ok(f.peak(guarded)<=module.wristMotionContract.maximumFingerAngularRadiansPerSecond+1e-8);
  }
});
test('incompatible prior and fixed-event budgets are rejected without moving the event',()=>{
  for(const left of [true,false]) {
    const f=futureBudgetFixture(left),parameters=f.target.parameters.map((value,index)=>index<6?value:0);
    const previousPose=f.problem.forward(parameters),fixed=f.target.parameters.slice();
    assert.throws(()=>contact.solveContactPose([],f.rotation,left,1,previousPose,{continuation:true,
      previous:{parameters,planned:parameters,seconds:.005,fingers:previousPose.allRotations},next:f.next},previousPose,f.fingers),
      (error:unknown)=>error instanceof contact.ContactContinuityError);
    assert.deepEqual(f.target.parameters,fixed);
  }
});
test('fixed-event budget rejects non-positive and non-finite remaining music time',()=>{
  const f=futureBudgetFixture(true);
  for(const seconds of [0,-.01,NaN,Infinity])
    assert.throws(()=>contact.solveContactPose([],f.rotation,true,1,f.target,{continuation:true,next:{...f.next,seconds}},f.target,f.fingers),
      /positive remaining music time/);
});

for(const left of [true,false])for(const joint of [1,2])for(const side of ['previous','next'] as const)
test((left?'left':'right')+' '+(joint===1?'PIP':'DIP')+' keeps the actual '+side+' nlerp budget on both signed boundaries',()=>{
  for(const sign of [-1,1])for(const scale of [1,1.0000002,.9999998])for(const seconds of [.004375,.00625]) {
    const f=futureBudgetFixture(left);
    for(const finger of f.fingers)finger.rotations=Array.from({length:3},()=>{
      const q=new Quaternion().setFromAxisAngle(new Vector3(0,1,0),.15);
      return new Quaternion(q.x*scale,q.y*scale,q.z*scale,q.w*scale);
    }) as [Quaternion,Quaternion,Quaternion];
    const parameters=f.target.parameters.map((value,index)=>index<6?value:0),dimension=6+2*5+joint+2;
    const problem=contact.contactProblem([],f.rotation,left,1,{},f.fingers),reference=problem.forward(parameters);
    const initialParameters=[...parameters];initialParameters[dimension]=sign*12*seconds/1.25;
    const initial=problem.forward(initialParameters);
    const angularSpeed=(pose:import('./handContact.ts').ContactSolution)=>module.interpolatedAngularTravel(
      pose.allRotations![2][joint],reference.allRotations![2][joint])*1.25/seconds;
    assert.ok(angularSpeed(initial)>12+1e-8,'raw component radius must reproduce nlerp peak excess');
    const previous=side==='previous'?{parameters,planned:initialParameters,seconds,fingers:reference.allRotations}
      :{parameters:initialParameters,planned:initialParameters,seconds:.1,fingers:initial.allRotations};
    const next=side==='next'?{parameters,seconds,position:reference.position,rotation:reference.rotation,fingers:reference.allRotations}:undefined;
    const result=contact.solveContactPose([],f.rotation,left,1,initial,{continuation:true,previous,next},initial,f.fingers);
    assert.equal(result.motionValid,true,JSON.stringify({left,joint,side,sign,scale,seconds}));
    assert.ok(angularSpeed(result)<=12+1e-8);
    assert.equal(contact.contactPoseAccepted(result),true);
    const rebuilt=problem.forward(result.parameters);
    assert.deepEqual(rebuilt.allRotations!.map(digit=>digit.map(q=>q.toArray())),result.allRotations!.map(digit=>digit.map(q=>q.toArray())));
  }
});
test('a nlerp branch-switch gap does not discard a valid single-hinge interval',()=>{
  const f=futureBudgetFixture(true),parameters=f.target.parameters.map((value,index)=>index<6?value:0),dimension=19;
  const problem=contact.contactProblem([],f.rotation,true,1,{},f.fingers),target=problem.forward(parameters);
  const transition=2*Math.acos(.9995),travel=(transition+4*Math.tan(transition/4))/2;
  const low=(4*Math.atan(travel/4)+transition)/2,high=(transition+travel)/2,center=(low+high)/2;
  const priorParameters=[...parameters],initialParameters=[...parameters];
  priorParameters[dimension]=center;initialParameters[dimension]=high;
  const prior=problem.forward(priorParameters),initial=problem.forward(initialParameters),seconds=travel*1.25/12;
  const lowerParameters=[...parameters];lowerParameters[dimension]=low;
  assert.ok(module.interpolatedAngularTravel(problem.forward(lowerParameters).allRotations![2][1],target.allRotations![2][1])>travel);
  assert.ok(module.interpolatedAngularTravel(initial.allRotations![2][1],target.allRotations![2][1])<=travel);
  const result=contact.solveContactPose([],f.rotation,true,1,initial,{continuation:true,
    previous:{parameters:priorParameters,planned:initialParameters,seconds:(high-low)/2*1.25/12,fingers:prior.allRotations},
    next:{parameters,seconds,position:target.position,rotation:target.rotation,fingers:target.allRotations}},initial,f.fingers);
  assert.equal(result.motionValid,true);assert.equal(contact.contactPoseAccepted(result),true);
});
test('quintic predecessor finger motion retains its parameter-path budget',()=>{
  for(const left of [true,false])for(const joint of [1,2])for(const sign of [-1,1]) {
    const f=futureBudgetFixture(left),parameters=f.target.parameters.map((value,index)=>index<6?value:0),seconds=.00625;
    const problem=contact.contactProblem([],f.rotation,left,1,{},f.fingers),reference=problem.forward(parameters);
    const initialParameters=[...parameters];initialParameters[6+2*5+joint+2]=sign*12*seconds/(1.25*1.875);
    const initial=problem.forward(initialParameters),result=contact.solveContactPose([],f.rotation,left,1,initial,{continuation:true,
      previous:{parameters,planned:initialParameters,seconds,fingers:reference.allRotations,quintic:true}},initial,f.fingers);
    assert.equal(result.motionValid,true);
    assert.equal(contact.measureEventMotion(reference,result,left,seconds).speedValid,true);
  }
});

test('a complete feasible planned pose is retained before soft posture descent',()=>{
  for(const left of [true,false]) {
    const f=futureBudgetFixture(left),previous={parameters:f.target.parameters,planned:f.target.parameters,seconds:.005,fingers:f.target.allRotations};
    assert.equal(contact.contactPoseAccepted(f.target),true);
    const free=contact.solveContactPose([],f.rotation,left,1,f.target,{continuation:true,previous,next:f.next},f.target,f.fingers);
    assert.notDeepEqual(free.parameters,f.target.parameters,'the control must show the original idle-joint drift');
    const planned=contact.solveContactPose([],f.rotation,left,1,f.target,
      {continuation:true,previous,next:f.next,preferredParameters:f.target.parameters},f.target,f.fingers);
    assert.deepEqual(planned.parameters,f.target.parameters);
    assert.deepEqual(planned.allRotations!.map(digit=>digit.map(q=>q.toArray())),f.target.allRotations!.map(digit=>digit.map(q=>q.toArray())));
    assert.equal(planned.motionValid,true);assert.equal(contact.contactPoseAccepted(planned),true);
  }
});
test('a preferred pose still needs natural posture and the original parameter domain',()=>{
  const f=futureBudgetFixture(true),unnatural=[...f.target.parameters];unnatural[20]=.9;
  assert.equal(contact.contactPoseAccepted(f.problem.forward(unnatural)),false);
  for(const parameters of [unnatural,f.target.parameters.slice(1),f.target.parameters.map((value,index)=>index===19?NaN:value),
    f.target.parameters.map((value,index)=>index===19?2:value)]) {
    const result=contact.solveContactPose([],f.rotation,true,1,f.target,
      {continuation:true,preferredParameters:parameters},f.target,f.fingers);
    assert.notDeepEqual(result.parameters,parameters);
    assert.equal(contact.contactPoseAccepted(result),true);
  }
});
test('component-wise budget cannot admit a preferred multi-axis finger rotation',()=>{
  const f=futureBudgetFixture(true),parameters=f.target.parameters.map((value,index)=>index<6?value:0);
  const target=f.problem.forward(parameters),preferred=[...parameters];preferred.splice(16,3,.04,.04,.04);
  const candidate=f.problem.forward(preferred),seconds=.00625;
  const speed=module.interpolatedAngularTravel(candidate.allRotations![2][0],target.allRotations![2][0])*1.25/seconds;
  assert.ok(speed>12+1e-8,'all components fit the .06 rad box but the actual MCP rotation must fail');
  assert.equal(contact.contactPoseAccepted(candidate),true,'this fixture must isolate actual motion rather than posture');
  const result=contact.solveContactPose([],f.rotation,true,1,target,{continuation:true,preferredParameters:preferred,
    next:{parameters,position:target.position,rotation:target.rotation,fingers:target.allRotations,seconds}},target,f.fingers);
  assert.notDeepEqual(result.parameters,preferred);assert.equal(result.motionValid,true);assert.equal(contact.contactPoseAccepted(result),true);
});
test('planned-pose preservation still requires an actual surface inspection',()=>{
  const f=futureBudgetFixture(true);let inspections=0;
  const domain:NonNullable<import('./handContact.ts').ContactSearch['domain']>={skin:[],piano:actualCaps,depths:()=>new Map(),
    forearm:(position,rotation)=>({actualWrist:position.clone(),wristMatrix:new Matrix4().compose(position,rotation,new Vector3(1,1,1)),skinMatrix:new Matrix4(),matrix:new Matrix4().setPosition(position.clone()
      .addScaledVector(new Vector3(0,1,0).applyQuaternion(rotation),-.1))}),
    inspect:(pose,phase)=>{
      inspections++;
      const passed=Math.abs(pose.parameters[6]-f.target.parameters[6])>1e-9;
      return {hand:'left',phase,time:0,mesh:'surface-rejection-contract',passed,crossingPairs:passed?0:1,
        maximumUpwardExitMM:passed?0:1,unresolvedTriangles:[],addedWitnesses:0,witnessFKResidualMM:0,witnesses:[]};
    }};
  const result=contact.solveContactPose([],f.rotation,true,1,f.target,
    {continuation:true,skinSupport:true,domain,preferredParameters:f.target.parameters},f.target,f.fingers);
  assert.ok(inspections>=2,'the rejected preferred pose and fallback must each be inspected');
  assert.notDeepEqual(result.parameters,f.target.parameters);
  assert.equal(result.surfaceCheck?.passed,true);assert.equal(contact.contactPoseAccepted(result),true);
  assert.deepEqual(result.parameters.slice(0,6),f.target.parameters.slice(0,6),'paired-style correction preserves the complete requested wrist');
  assert.deepEqual(result.position.toArray(),f.target.position.toArray());assert.deepEqual(result.rotation.toArray(),f.target.rotation.toArray());
  assert.deepEqual(result.actualPosition?.toArray(),f.target.position.toArray());
});

test('two adjacent component budgets share the inherited rounding intersection on both hands',()=>{
  for(const left of [true,false])for(const reverse of [false,true]) {
    const f=futureBudgetFixture(left),zero=f.target.parameters.map((value,index)=>index<6?value:0),seconds=.016031746031746064;
    const pair=[-.26237884822468355,.045430675584840895];if(reverse)pair.reverse();
    const before=[...zero],after=[...zero];before[21]=pair[0];after[21]=pair[1];
    const a=f.problem.forward(before),b=f.problem.forward(after),step=12*seconds/1.25;
    const low=Math.max(before[21]-step,after[21]-step),high=Math.min(before[21]+step,after[21]+step);
    assert.ok(low>high&&low-high<1e-15,'the real V37 component boundaries must have only a floating-point seam');
    const seed=[...zero];seed[21]=low;const initial=f.problem.forward(seed);
    const result=contact.solveContactPose([],f.rotation,left,1,initial,{continuation:true,
      previous:{parameters:before,planned:seed,seconds,fingers:a.allRotations},
      next:{parameters:after,seconds,position:b.position,rotation:b.rotation,fingers:b.allRotations}},initial,f.fingers);
    assert.equal(result.motionValid,true);assert.equal(contact.contactPoseAccepted(result),true);
    for(const [from,to]of [[a,result],[result,b]])
      assert.ok(module.interpolatedAngularTravel(from.allRotations![3][0],to.allRotations![3][0])*1.25/seconds<=12+1e-8);
  }
});
test('component rounding reserve never relaxes the actual quaternion speed gate',()=>{
  const f=futureBudgetFixture(true),zero=f.target.parameters.map((value,index)=>index<6?value:0),seconds=.016031746031746064;
  const before=[...zero],after=[...zero];before[21]=-.26237884822468355;after[21]=.045430675584840895+5e-10;
  const a=f.problem.forward(before),b=f.problem.forward(after),seed=[...zero];seed[21]=after[21]-12*seconds/1.25;
  const initial=f.problem.forward(seed),result=contact.solveContactPose([],f.rotation,true,1,initial,{continuation:true,
    previous:{parameters:before,planned:seed,seconds,fingers:a.allRotations},
    next:{parameters:after,seconds,position:b.position,rotation:b.rotation,fingers:b.allRotations}},initial,f.fingers);
  assert.ok(module.interpolatedAngularTravel(a.allRotations![3][0],result.allRotations![3][0])*1.25/seconds>12+1e-8);
  assert.equal(result.motionValid,false);assert.equal(contact.contactPoseAccepted(result),false);
  after[21]+=1e-7;const outside=f.problem.forward(after);
  assert.throws(()=>contact.solveContactPose([],f.rotation,true,1,initial,{continuation:true,
    previous:{parameters:before,planned:seed,seconds,fingers:a.allRotations},
    next:{parameters:after,seconds,position:outside.position,rotation:outside.rotation,fingers:outside.allRotations}},initial,f.fingers),
    (error:unknown)=>error instanceof contact.ContactContinuityError);
});

/** Synthetic angular neighbourhoods exercise the optimiser and hard motion gates, not physical skin acceptance. */
for(const left of [false,true])for(const neighbour of ['previous','next','both'] as const)
test('wrist angular derivative recovers '+(left?'left':'right')+' '+neighbour+' constraints without clipping the actual budget',()=>{
  for(const quintic of [false,true])for(const norm of [1,.9999998,1.0000002])for(const flipNext of [false,true])
  for(const direction of [[.03,.02,-.01],[.01,-.03,.02]])for(const sign of [-1,1]) {
    const f=futureBudgetFixture(left),q=f.rotation;
    const rotation=new Quaternion(q.x*norm,q.y*norm,q.z*norm,q.w*norm);
    const parameters=f.target.parameters.map((value,index)=>index<6?value:0);
    const problem=contact.contactProblem([],rotation,left,1,{},f.fingers),target=problem.forward(parameters);
    const before=[...parameters],after=[...parameters],seed=[...parameters];
    for(let axis=0;axis<3;axis++) {
      before[axis+3]=direction[axis];after[axis+3]=-direction[axis];seed[axis+3]=sign*[1e-7,-1e-7,2e-7][axis];
    }
    const prior=problem.forward(before),next=problem.forward(after),initial=problem.forward(seed);
    const nextRotation=next.rotation.clone();if(flipNext)nextRotation.set(-nextRotation.x,-nextRotation.y,-nextRotation.z,-nextRotation.w);
    const previousSeconds=module.interpolatedAngularTravel(prior.rotation,target.rotation)*1.25*(quintic?1.875:1)/6*(1+1e-7);
    const nextSeconds=module.interpolatedAngularTravel(target.rotation,nextRotation)*1.25/6*(1+1e-7);
    const previous=neighbour==='next'?undefined:{parameters:before,planned:seed,seconds:previousSeconds,quintic,fingers:prior.allRotations};
    const following=neighbour==='previous'?undefined:{parameters:after,seconds:nextSeconds,position:next.position,rotation:nextRotation,fingers:next.allRotations};
    const peaks=(pose:import('./handContact.ts').ContactSolution)=>[
      previous?module.interpolatedAngularTravel(prior.rotation,pose.rotation)*1.25*(quintic?1.875:1)/previousSeconds:0,
      following?module.interpolatedAngularTravel(pose.rotation,nextRotation)*1.25/nextSeconds:0,
    ];
    // Both-sided cases start outside a real angular budget but have a strictly interior target.
    if(neighbour==='both')assert.ok(Math.max(...peaks(initial))>6+1e-8);
    const result=contact.solveContactPose([],rotation,left,1,undefined,{continuation:true,previous,next:following},initial,f.fingers);
    const context=JSON.stringify({left,neighbour,quintic,norm,flipNext,direction,sign,peaks:peaks(result)});
    assert.equal(result.motionValid,true,context);assert.equal(contact.contactPoseAccepted(result),true,context);
    assert.ok(peaks(result).every(value=>value<=6+1e-8),context);
    assert.deepEqual(problem.forward(result.parameters).rotation.toArray(),result.rotation.toArray(),'return the actual solved rotation, not a clipped speed');
    assert.deepEqual(initial.parameters,seed);assert.deepEqual(prior.parameters,before);assert.deepEqual(next.parameters,after);
  }
});
test('wrist angular derivative cannot move a fixed wrist or erase its genuine excess',()=>{
  for(const left of [false,true])for(const neighbour of ['previous','next','both'] as const) {
    const f=futureBudgetFixture(left),parameters=f.target.parameters.map((value,index)=>index<6?value:0);
    const problem=contact.contactProblem([],f.rotation,left,1,{},f.fingers),reference=problem.forward(parameters),fixed=[...parameters];fixed[3]=.2;
    const initial=problem.forward(fixed),seconds=.01;
    const previous=neighbour==='next'?undefined:{parameters,planned:fixed,seconds,quintic:true,fingers:reference.allRotations};
    const next=neighbour==='previous'?undefined:{parameters,seconds,position:reference.position,rotation:reference.rotation,fingers:reference.allRotations};
    const result=contact.solveContactPose([],f.rotation,left,1,initial,{continuation:true,previous,next},initial,f.fingers);
    assert.deepEqual(result.parameters.slice(0,6),fixed.slice(0,6));
    assert.ok(module.interpolatedAngularTravel(reference.rotation,result.rotation)*1.25/seconds>6+1e-8);
    assert.equal(result.motionValid,false);assert.equal(contact.contactPoseAccepted(result),false);
  }
});
test('wrist angular derivative retains rejection when previous and next neighbourhoods are disjoint',()=>{
  for(const left of [false,true]) {
    const f=futureBudgetFixture(left),parameters=f.target.parameters.map((value,index)=>index<6?value:0);
    const problem=contact.contactProblem([],f.rotation,left,1,{},f.fingers),initial=problem.forward(parameters),before=[...parameters],after=[...parameters];
    before[3]=.2;after[3]=-.2;
    const prior=problem.forward(before),next=problem.forward(after),seconds=.01;
    assert.ok(module.rotationDistance(prior.rotation,next.rotation)>6*seconds/(1.25*1.875)+6*seconds/1.25);
    const result=contact.solveContactPose([],f.rotation,left,1,undefined,{continuation:true,
      previous:{parameters:before,planned:parameters,seconds,quintic:true,fingers:prior.allRotations},
      next:{parameters:after,seconds,position:next.position,rotation:next.rotation,fingers:next.allRotations}},initial,f.fingers);
    const peak=Math.max(module.interpolatedAngularTravel(prior.rotation,result.rotation)*1.25*1.875/seconds,
      module.interpolatedAngularTravel(result.rotation,next.rotation)*1.25/seconds);
    assert.ok(peak>6+1e-8);assert.equal(result.motionValid,false);assert.equal(contact.contactPoseAccepted(result),false);
    assert.deepEqual(prior.parameters,before);assert.deepEqual(next.parameters,after);
  }
});

// Geometry tests use Three's actual skin as an independent oracle; they do not approve a performance pose.
for(const nonuniform of [false,true])for(const sign of [-1,1])test(`actual skin FK retains complete affine bind geometry ${nonuniform?'nonuniform':'imported'} q${sign}`,async(t)=>{
  const {scene}=await loadReviewGLB(await readFile('public/assets/r1/performer.glb'));
  for(const side of ['l','r'])for(const name of ['hand','thumb_1','thumb_2','thumb_3','index_1','index_2','index_3','middle_1','middle_2','middle_3','ring_1','ring_2','ring_3','little_1','little_2','little_3']){
    const bone=scene.getObjectByName(name+'_'+side)!;
    bone.quaternion.set(...bone.quaternion.toArray().map(value=>value*(1+sign*2e-7)) as [number,number,number,number]);
    if(nonuniform)bone.scale.multiply(new Vector3(.93,1.07,1.02));
  }
  scene.updateMatrixWorld(true);
  const {hands,missing}=module.readHandBindings(scene,[]);assert.deepEqual(missing,[]);contact.calibrateHandSurfaces(scene,hands);
  const readers=await server.ssrLoadModule('/src/scene/handContact.ts') as {
    __readHandSkin:(hand:typeof hands[number],all:import('./handContact.ts').SkinSample[])=>import('./handContact.ts').SkinSample[];
    __readDistalSurface:(digit:typeof hands[number]['digits'][number],digits:typeof hands[number]['digits'])=>NonNullable<import('./handContact.ts').FingerKinematics['surface']>;
  };
  const rest=new Map<Object3D,{q:Quaternion;p:Vector3}>();scene.traverse(node=>rest.set(node,{q:node.quaternion.clone(),p:node.position.clone()}));
  const {ExpressionMotion}=await server.ssrLoadModule('/src/scene/expression.ts') as typeof import('./expression.ts');
  const expression=new ExpressionMotion(scene,piece),wristTargets=hands.map(hand=>({position:hand.wrist.getWorldPosition(new Vector3()),rotation:hand.rotation.clone()}));
  assert.deepEqual(hands.map(hand=>hand.side).sort(),['left','right'],'cover both actual hand meshes');
  const surfaces=await server.ssrLoadModule('/src/scene/handSurfaces.ts') as typeof import('./handSurfaces.ts');
  const fixtures=hands.map(hand=>{
    const sources:{mesh:import('three').SkinnedMesh;index:number}[]=[];
    scene.getObjectByName('Performer_Hand_'+(hand.side==='left'?'l':'r'))!.traverse(node=>{
      const mesh=node as import('three').SkinnedMesh;if(!mesh.isSkinnedMesh)return;
      for(let index=0;index<mesh.geometry.attributes.position.count;index++)sources.push({mesh,index});
    });
    const vertexCount=sources.length;
    const skin:import('./handContact.ts').SkinSample[]=[];readers.__readHandSkin(hand,skin);
    assert.ok(vertexCount>0,'the actual hand mesh is nonempty');
    assert.deepEqual(skin.map(sample=>sample.index),Array.from({length:vertexCount},(_,index)=>index),'cover every actual vertex once, including UV splits');
    const mixedVertices=skin.filter(sample=>new Set(sample.influences.map(influence=>influence.finger+':'+influence.joint)).size>1).length;
    assert.ok(mixedVertices>0,'retain actual blended bone influences in the independent LBS oracle');
    const fingers:import('./handContact.ts').FingerKinematics[]=hand.digits.map(digit=>({number:digit.number,
      positions:digit.bones.map(bone=>bone.position.clone()) as [Vector3,Vector3,Vector3],
      rotations:digit.bones.map(bone=>bone.quaternion.clone()) as [Quaternion,Quaternion,Quaternion],
      scales:digit.bones.map(bone=>bone.scale.clone()) as [Vector3,Vector3,Vector3],
      pad:digit.padLocal.clone(),normal:digit.normalLocal.clone(),hingeMax:[1,1],surface:readers.__readDistalSurface(digit,hand.digits)}));
    assert.deepEqual(fingers.map(finger=>finger.number).sort(),[1,2,3,4,5],'cover all five digits on each hand');
    return {hand,skin,fingers,vertexCount,mixedVertices,sources};
  });
  const expectedPoints=fixtures.reduce((sum,fixture)=>sum+fixture.vertexCount*2,0);
  let maximumSkinError=0,maximumContactError=0,maximumNormalError=0,maximumFaceNormalError=0,points=0,contacts=0;
  for(const {hand,skin,fingers,sources}of fixtures)for(const phase of [0,1]){
    const mesh=hand.digits[0].surface!.mesh,measured:Vector3[]=[],contactPoints=new Map<number,Vector3>(),depth=phase as 0|1;
    if(nonuniform&&phase===1){
      mesh.bindMode='detached';mesh.position.add(new Vector3(.011,-.007,.013));
      mesh.quaternion.multiply(new Quaternion().setFromAxisAngle(new Vector3(0,1,0),.13));
      mesh.scale.multiply(new Vector3(1.03,.97,1.01));rest.set(mesh,{q:mesh.quaternion.clone(),p:mesh.position.clone()});scene.updateMatrixWorld(true);
    }
    const intendedMesh={position:mesh.position.toArray(),quaternion:mesh.quaternion.toArray(),scale:mesh.scale.toArray()};
    const targets=fingers.map((finger,index)=>{const key=module.keys.get(60+index)!;return {finger,key,x:key.x,depth};});
    const domain:NonNullable<import('./handContact.ts').ContactSearch['domain']>={skin,depths:()=>new Map(targets.map(t=>[t.key.midi,depth])),
      forearm:(position,rotation)=>{
        module.poseUpperBody(scene,hands,wristTargets.map((target,i)=>hands[i]===hand?{position,rotation}:target),rest,expression,phase);
        surfaces.completeHandSurface(hand).updateSources();
        const skinMatrix=mesh.matrixWorld.clone().multiply(mesh.bindMatrixInverse);
        if(nonuniform&&phase===1){
          assert.deepEqual(mesh.position.toArray(),intendedMesh.position);
          assert.deepEqual(mesh.quaternion.toArray(),intendedMesh.quaternion);
          assert.deepEqual(mesh.scale.toArray(),intendedMesh.scale);
          assert.ok(new Vector3().setFromMatrixPosition(skinMatrix).length()>.001,'detached translation survives the shared body replay');
          assert.ok(Math.abs(skinMatrix.elements[8])>.01,'detached rotation survives the shared body replay');
          t.diagnostic(JSON.stringify({hand:hand.side,phase,skinMatrix:skinMatrix.toArray(),mesh:intendedMesh}));
        }
        return {matrix:hand.forearm.matrixWorld.clone(),actualWrist:hand.wrist.getWorldPosition(new Vector3()),
          wristMatrix:hand.wrist.matrixWorld.clone(),skinMatrix};
      },
      piano:{contactRegionDistance:actualCaps.contactRegionDistance.bind(actualCaps),closestKeyCap:actualCaps.closestKeyCap.bind(actualCaps),closestKeyTop:actualCaps.closestKeyTop.bind(actualCaps),keySurfaceContact:(midi:number,point:Vector3,d:number,target:Vector3,rest?:Vector3)=>{
        contactPoints.set(midi,point.clone());return actualCaps.keySurfaceContact(midi,point,d,target,rest);},
        penetration:(point:Vector3)=>{measured.push(point.clone());return {depth:0,depthAccepted:true,midi:-1,surfacePenalty:0,interiorPenalty:0};}} as unknown as import('./pianoCollision.ts').PianoCollision};
    const parameters=[...wristTargets[hands.indexOf(hand)].position.toArray(),.09*phase,-.08*phase,.06*phase,
      ...fingers.flatMap(finger=>[.03*phase,-.02*phase*(finger.number-3),.01*phase,-.04*phase,.02*phase])];
    const actualProblem=contact.contactProblem(targets,hand.rotation,hand.side==='left',1,{skinSupport:true,domain},fingers);
    const result=actualProblem.forward(parameters);
    assert.deepEqual(result.actualPosition?.toArray(),hand.wrist.getWorldPosition(new Vector3()).toArray(),'retain the actual affine world position');
    assert.deepEqual(result.actualRotation?.toArray(),hand.wrist.getWorldQuaternion(new Quaternion()).toArray(),'retain the actual unnormalised matrix decomposition');
    hand.digits.forEach(digit=>digit.bones.forEach((bone,joint)=>bone.quaternion.copy(result.allRotations[digit.number-1][joint])));
    scene.updateMatrixWorld(true);mesh.skeleton.update();assert.equal(measured.length,skin.length);
    for(let i=0;i<skin.length;i++){
      const source=sources[skin[i].index];
      const actual=source.mesh.getVertexPosition(source.index,new Vector3()).applyMatrix4(source.mesh.matrixWorld);
      maximumSkinError=Math.max(maximumSkinError,actual.distanceTo(measured[i]));points++;
    }
    for(const target of targets){
      const digit=hand.digits.find(d=>d.number===target.finger.number)!,support=result.fingers.find(d=>d.number===digit.number)!;
      assert.notEqual(support.surfaceIndex,undefined);
      const index=support.surfaceIndex!,actual=mesh.getVertexPosition(index,new Vector3()).applyMatrix4(mesh.matrixWorld);
      maximumContactError=Math.max(maximumContactError,actual.distanceTo(contactPoints.get(target.key.midi)!));contacts++;
      const distal=mesh.skeleton.bones.findIndex(bone=>bone===digit.bones[2]),attrs=mesh.geometry.attributes;
      const weight=(index:number)=>[0,1,2,3].reduce((sum,channel)=>sum+(attrs.skinIndex.getComponent(index,channel)===distal?attrs.skinWeight.getComponent(index,channel):0),0);
      assert.equal(weight(index),1,'the exact rigid contact oracle requires an actual one-bone support');
      const full=mesh.matrixWorld.clone().multiply(mesh.bindMatrixInverse).multiply(digit.bones[2].matrixWorld)
        .multiply(mesh.skeleton.boneInverses[distal]).multiply(mesh.bindMatrix);
      const normalMatrix=new Matrix3().getNormalMatrix(full),normal=new Vector3().fromBufferAttribute(attrs.normal,index).applyNormalMatrix(normalMatrix);
      const angle=target.key.maxAngle*depth,expectedDot=normal.dot(new Vector3(0,Math.cos(angle),Math.sin(angle)));
      maximumNormalError=Math.max(maximumNormalError,Math.abs(expectedDot-support.normalDot!));
      const indices=mesh.geometry.index!;let faceChecked=false;
      for(let i=0;i<indices.count&&!faceChecked;i+=3){
        const ids=[indices.getX(i),indices.getX(i+1),indices.getX(i+2)];if(!ids.every(v=>weight(v)===1))continue;
        const original=ids.map(v=>new Vector3().fromBufferAttribute(attrs.position,v)) as [Vector3,Vector3,Vector3];
        const before=new Triangle(...original).getNormal(new Vector3());if(before.lengthSq()<.5)continue;
        const actualFace=ids.map(v=>mesh.getVertexPosition(v,new Vector3()).applyMatrix4(mesh.matrixWorld)) as [Vector3,Vector3,Vector3];
        const actualNormal=new Triangle(...actualFace).getNormal(new Vector3());
        maximumFaceNormalError=Math.max(maximumFaceNormalError,before.applyNormalMatrix(normalMatrix).distanceTo(actualNormal));faceChecked=true;
      }
      assert.ok(faceChecked,'independent rigid triangle cross-product witness');
    }
    // A finger-only difference reuses one fixed body context; wrist differences must refresh its actual matrix.
    for(const dimension of [6,18,30,0,3,5]) {
      const shifted=[...parameters];shifted[dimension]+=1e-6;
      const sparse=actualProblem.forward(shifted,true);
      const actualPosition=hand.wrist.getWorldPosition(new Vector3()),actualRotation=hand.wrist.getWorldQuaternion(new Quaternion());
      const fresh=contact.contactProblem(targets,hand.rotation,hand.side==='left',1,{skinSupport:true,domain},fingers).forward(shifted);
      assert.deepEqual(sparse.actualPosition?.toArray(),fresh.actualPosition?.toArray(),'sparse position cache '+dimension);
      assert.deepEqual(sparse.actualRotation?.toArray(),fresh.actualRotation?.toArray(),'sparse rotation cache '+dimension);
      assert.deepEqual(sparse.actualPosition?.toArray(),actualPosition.toArray());
      assert.deepEqual(sparse.actualRotation?.toArray(),actualRotation.toArray());
    }
    if(phase===1) {
      const other=wristTargets[hands.findIndex(candidate=>candidate!==hand)],saved=other.position.clone();
      const before=contact.contactProblem(targets,hand.rotation,hand.side==='left',1,{skinSupport:true,domain},fingers).forward(parameters);
      const priorPosition=before.actualPosition!.toArray(),priorRotation=before.actualRotation!.toArray();
      other.position.add(new Vector3(.11,.025,.04));
      // A changed opposite wrist is a new body context: rebuild the problem, never reuse its cached matrix.
      const paired=contact.contactProblem(targets,hand.rotation,hand.side==='left',1,{skinSupport:true,domain},fingers).forward(parameters);
      assert.deepEqual(paired.actualPosition?.toArray(),hand.wrist.getWorldPosition(new Vector3()).toArray());
      assert.deepEqual(paired.actualRotation?.toArray(),hand.wrist.getWorldQuaternion(new Quaternion()).toArray());
      assert.notDeepEqual([...paired.actualPosition!.toArray(),...paired.actualRotation!.toArray()],[...priorPosition,...priorRotation]);
      assert.deepEqual(before.actualPosition?.toArray(),priorPosition,'stored endpoint must not alias the mutable scene');
      assert.deepEqual(before.actualRotation?.toArray(),priorRotation);
      other.position.copy(saved);
      const restored=contact.contactProblem(targets,hand.rotation,hand.side==='left',1,{skinSupport:true,domain},fingers).forward(parameters);
      assert.deepEqual(restored.actualPosition?.toArray(),priorPosition);assert.deepEqual(restored.actualRotation?.toArray(),priorRotation);
    }
  }
  t.diagnostic(JSON.stringify({nonuniform,sign,points,expectedPoints,meshes:fixtures.map(({hand,vertexCount,mixedVertices})=>({hand:hand.side,vertexCount,mixedVertices})),contacts,maximumSkinError,maximumContactError,maximumNormalError,maximumFaceNormalError}));
  assert.equal(contacts,20);assert.equal(points,expectedPoints,'replay every actual vertex in both controlled poses');
  assert.ok(maximumSkinError<1e-12,`actual all-vertex LBS mismatch ${maximumSkinError} m`);
  assert.ok(maximumContactError<1e-12,`actual finite-support point mismatch ${maximumContactError} m`);
  assert.ok(maximumNormalError<1e-11,`geometric contact covector mismatch ${maximumNormalError}`);
  assert.ok(maximumFaceNormalError<1e-9,`actual triangle cross normal mismatch ${maximumFaceNormalError}`);
});

test('hand geometry rejects missing or singular local scales without an implicit unit fallback',()=>{
  for(const scales of [undefined,[],[new Vector3(1,1,1),new Vector3(0,1,1),new Vector3(1,1,1)],
    [new Vector3(1,NaN,1),new Vector3(1,1,1),new Vector3(1,1,1)]]) {
    const fixture=futureBudgetFixture(true),finger={...fixture.fingers[0],scales};
    assert.throws(()=>contact.contactProblem([],fixture.rotation,true,1,{},[finger] as import('./handContact.ts').FingerKinematics[]),
      /explicit finite nonzero local scales/);
  }
});
for(const reader of ['producer','reviewer'] as const)test('rigid '+reader+' contact rejects near-unit blended support explicitly',async()=>{
  const {scene}=await loadReviewGLB(await readFile('public/assets/r1/performer.glb'));
  const {hands}=module.readHandBindings(scene,[]);contact.calibrateHandSurfaces(scene,hands);
  const readers=await server.ssrLoadModule('/src/scene/handContact.ts');
  const {HandFrameReviewer}=await server.ssrLoadModule('/tools/r1-assets/hand-frame-review.ts');
  const hand=hands[0],digit=hand.digits[0],mesh=digit.surface!.mesh,attrs=mesh.geometry.attributes;
  const support=readers.__readDistalSurface(digit,hand.digits).contact[0],index=support.index;
  const channel=[0,1,2,3].find(c=>attrs.skinWeight.getComponent(index,c)===1)!;
  const other=(channel+1)%4,wrist=mesh.skeleton.bones.findIndex(bone=>bone===hand.wrist);
  attrs.skinWeight.setComponent(index,channel,.999995);attrs.skinWeight.setComponent(index,other,.000005);
  attrs.skinIndex.setComponent(index,other,wrist);
  const rest=new Map<Object3D,{q:Quaternion;p:Vector3}>();scene.traverse(node=>rest.set(node,{q:node.quaternion.clone(),p:node.position.clone()}));
  assert.throws(()=>reader==='producer'?readers.__readDistalSurface(digit,hand.digits):
    new HandFrameReviewer({piano:actualCapPiano,geometry:module.pianoGeometry,hands,rest}),/rigid contact witness contains blended bone weights/);
});

/** Invented rigid samples exercise the real contactProblem/cap query, not a hand or performance acceptance. */
function capRecoveryFixture(key:import('./pianoCollision.ts').Key,points:Vector3[],normals:Vector3[],left:boolean,depth=0) {
  const {fingers}=futureBudgetFixture(left),parameters=[0,.8,.24,0,0,0,...Array(25).fill(0)],rotation=new Quaternion();
  const finger=fingers[1],matrix=new Matrix4().makeTranslation(...parameters.slice(0,3) as [number,number,number]);
  for(let joint=0;joint<3;joint++)matrix.multiply(new Matrix4().compose(finger.positions[joint],finger.rotations[joint],finger.scales[joint]));
  const inverse=matrix.clone().invert();
  finger.surface={contact:points.map((point,index)=>({index,local:point.clone().applyMatrix4(inverse),normal:normals[index].clone()}))} as typeof finger.surface;
  const domain:NonNullable<import('./handContact.ts').ContactSearch['domain']>={skin:[],piano:actualCaps,depths:()=>new Map([[key.midi,depth]]),
    forearm:(position,q)=>({matrix:new Matrix4().compose(position.clone().add(new Vector3(0,-.2,0)),q,new Vector3(1,1,1)),actualWrist:position.clone(),
      wristMatrix:new Matrix4().compose(position,q,new Vector3(1,1,1)),skinMatrix:new Matrix4()})};
  const targets=[{finger,key,x:key.x,depth}],search={skinSupport:true,collisionWeight:0,domain,padNormalWeight:.012};
  const fresh=()=>contact.contactProblem(targets,rotation,left,1,search,fingers),problem=fresh();
  return {problem,parameters,finger,fingers,targets,search,rotation,fresh,value:(pose:ReturnType<typeof problem.forward>)=>Math.hypot(...pose.feasibilityResidual)};
}
for(const left of [true,false])test(`contact recovery stays continuous when an actual upper-rim witness first becomes covered (${left?'left':'right'})`,()=>{
  const key=module.keys.get(62)!,node=actualCapPiano.getObjectByName(key.node)!,z=.125;
  const ray=new Raycaster(new Vector3(key.x+.05,key.top-.001,z),new Vector3(-1,0,0)),edge=ray.intersectObject(node,true)[0].point.x,epsilon=1e-7;
  const points=[new Vector3(edge+epsilon,key.top+.0097,z),new Vector3(edge+.0037,key.top+.004,z-.002)];
  const fixture=capRecoveryFixture(key,points,points.map(()=>new Vector3(0,-1,0)),left);
  const before=fixture.problem.forward(fixture.parameters),afterParameters=[...fixture.parameters];afterParameters[0]-=2*epsilon;
  const after=fixture.problem.forward(afterParameters);
  assert.equal(before.fingers[0].surfaceIndex,1);assert.equal(before.fingers[0].capContactValid,false);
  assert.equal(after.fingers[0].surfaceIndex,0);assert.equal(after.fingers[0].capContactValid,true,'keep the original covered witness priority');
  assert.ok(after.maxResidualMM-before.maxResidualMM>3,'hard picked-witness diagnostics retain the real discontinuity');
  assert.ok(Math.abs(fixture.value(after)-fixture.value(before))<1e-6,
    JSON.stringify({before:fixture.value(before),after:fixture.value(after),hardBefore:before.maxResidualMM,hardAfter:after.maxResidualMM}));
});
test('restoration respects the actual contact tolerance without erasing finite notches or normal constraints',()=>{
  const key=module.keys.get(62)!,node=actualCapPiano.getObjectByName(key.node)!,down=new Vector3(0,-1,0),target=new Vector3();
  const z=.04,edge=new Raycaster(new Vector3(key.x+.05,key.top-.001,z),new Vector3(-1,0,0)).intersectObject(node,true)[0].point.x;
  for(const point of [new Vector3(edge+.00001,key.top-.00065,z),new Vector3(key.x,key.top,-.00001)]) {
    assert.equal(actualCaps.keySurfaceContact(key.midi,point,0,target),false);
    const fixture=capRecoveryFixture(key,[point],[down],true),pose=fixture.problem.forward(fixture.parameters);
    assert.ok(fixture.value(pose)>0,'a sub-tolerance outside distance is still a finite contact violation');
    assert.equal(pose.fingers[0].capContactValid,false);
  }
  for(const key of module.keys.values())for(const depth of [0,.5,1])for(const left of [true,false]) {
    assert.ok(actualCaps.keySurfaceContact(key.midi,new Vector3(key.x,key.top,key.front*.5),depth,target));
    for(const gap of [-.000039,1e-9,.0002,.000399,.000401]) {
      const point=target.clone().add(new Vector3(0,gap,0)),fixture=capRecoveryFixture(key,[point],[down],left,depth),pose=fixture.problem.forward(fixture.parameters);
      assert.equal(contact.contactPoseAccepted(pose),Math.abs(gap)<.0004);
      assert.equal(fixture.value(pose)===0,Math.abs(gap)<.0004,'only hard excess belongs in restoration');
      assert.ok(Math.hypot(...pose.residual)>0,'precise contact and posture remain ordinary objectives');
    }
  }
  const angle=key.maxAngle,point=module.keyContact(key,1).add(new Vector3(0,.0002,0));
  for(const kind of ['world','key'] as const)for(const delta of [-1e-7,0,5e-9,2e-8,1e-7]) {
    const y=-.2+delta,normal=new Vector3(0,y,(kind==='world'?-1:1)*Math.sqrt(1-y*y));
    if(kind==='key')normal.applyAxisAngle(new Vector3(1,0,0),angle);
    const fixture=capRecoveryFixture(key,[point],[normal],false,1),pose=fixture.problem.forward(fixture.parameters);
    const accepted=pose.fingers[0].capContactValid&&pose.fingers[0].normalDot!<=-.2+1e-8;
    assert.equal(contact.contactPoseAccepted(pose),accepted);
    assert.equal(fixture.value(pose)===0,accepted,'normal selection, restoration and final acceptance agree');
  }
});

for(const left of [true,false])test(`finite contact recovery keeps three independent spatial directions (${left?'left':'right'})`,()=>{
  // A point beyond the actual key's front corner must retain independent X/Y/Z recovery.
  // Collapsing its distance to one residual preserves the norm but loses this curvature.
  for(const key of module.keys.values())for(const depth of [0,.5,1]) {
    const point=new Vector3(key.x+key.width*.5+.03,key.top+.03,key.front+.03);
    const f=capRecoveryFixture(key,[point],[new Vector3(0,-1,0)],left,depth);
    const start=f.problem.forward(f.parameters),epsilon=1e-7;
    assert.equal(start.fingers[0].capContactValid,false);
    const columns=[0,1,2].map(axis=>{
      const parameters=[...f.parameters];parameters[axis]+=epsilon;
      const moved=f.problem.forward(parameters);
      return moved.feasibilityResidual.map((value,row)=>(value-start.feasibilityResidual[row])/epsilon);
    });
    const dot=(a:number[],b:number[])=>a.reduce((sum,value,i)=>sum+value*b[i],0);
    const g=columns.map(a=>columns.map(b=>dot(a,b)));
    const determinant=g[0][0]*(g[1][1]*g[2][2]-g[1][2]*g[2][1])
      -g[0][1]*(g[1][0]*g[2][2]-g[1][2]*g[2][0])
      +g[0][2]*(g[1][0]*g[2][1]-g[1][1]*g[2][0]);
    assert.ok(determinant/(g[0][0]*g[1][1]*g[2][2])>.5,
      'actual key '+key.midi+' at depth '+depth+' lost an independent recovery direction');
  }
});

test('actual wrist endpoints reject the measured first LH angular excess without changing requested motion',()=>{
  // V37/new-piano cold prefix .965 -> 1.0; actual quaternions are raw getWorldQuaternion results.
  const positions=[[-.2963566857540991,.830782202729433,.23149295160434843],[-.30491004387919785,.8232910366998595,.23610384773625995]];
  const actualPositions=[[-.2963567250393008,.8307821982946992,.23149301367566175],[-.30491008321151863,.8232910326948673,.23610391210655063]];
  const rotations=[[-.741945879101375,-.14637722112418655,-.14884516480050175,.6371303936683214],[-.7412285404722952,-.17934628572322894,-.11855158610525238,.6358936090404679]];
  const actualRotations=[[-.7419458410611364,-.14637719022257864,-.14884514723429246,.6371304073015539],[-.741228505561242,-.17934625008366575,-.11855156449635165,.6358936212026385]];
  const poses=positions.map((position,index)=>({parameters:[...position,0,0,0,...Array(25).fill(0)],position:new Vector3().fromArray(position),
    rotation:new Quaternion().fromArray(rotations[index]),actualPosition:new Vector3().fromArray(actualPositions[index]),actualRotation:new Quaternion().fromArray(actualRotations[index])}));
  const seconds=.03500000000000003,requested=poses.map(({actualPosition,actualRotation,...pose})=>pose);
  const nominal=contact.measureEventMotion(requested[0],requested[1],true,seconds);
  assert.equal(nominal.speedValid,true);assert.ok(Math.abs(nominal.peakRadiansPerWallSecond-6.0000000049325095)<1e-12);
  const measured=contact.measureEventMotion(poses[0],poses[1],true,seconds);
  assert.equal(measured.speedValid,false);assert.ok(Math.abs(measured.peakRadiansPerWallSecond-6.000000174125719)<1e-12);
  assert.equal(measured.requestedAngularTravel,nominal.angularTravel);
  assert.ok(measured.actualAngularTravel>measured.requestedAngularTravel);
  assert.equal(contact.wristContinuityViolation(poses[0],poses[1],seconds/1.875)?.kind,'wrist-angular');
  assert.deepEqual(poses.map(p=>p.actualRotation.toArray()),actualRotations,'do not normalise the measured endpoints');
});

test('actual wrist linear motion keeps the measured displacement and free-lift budget',()=>{
  const f=futureBudgetFixture(true),from={...f.target,actualPosition:f.target.position.clone(),actualRotation:f.target.rotation.clone()};
  const to={...from,position:from.position.clone().add(new Vector3(.001,0,0)),actualPosition:from.actualPosition.clone().add(new Vector3(.01,0,0))};
  for(const free of [false,true]) {
    const nominal=contact.measureEventMotion({...from,actualPosition:undefined,actualRotation:undefined},{...to,actualPosition:undefined,actualRotation:undefined},true,.002,free);
    const measured=contact.measureEventMotion(from,to,true,.002,free);
    assert.equal(nominal.speedValid,true);assert.equal(measured.speedValid,false);
    assert.equal(measured.requestedLinearTravel,nominal.linearTravel);assert.ok(measured.actualLinearTravel>measured.requestedLinearTravel);
    assert.equal(measured.liftHeight,nominal.liftHeight,'retain the actual requested interpolation lift');
  }
  assert.equal(contact.wristContinuityViolation(from,to,.002)?.kind,'wrist-linear');
});

test('actual wrist motion rejects incomplete or mixed measured endpoints',()=>{
  const f=futureBudgetFixture(true),pose={...f.target,actualPosition:f.target.position.clone(),actualRotation:f.target.rotation.clone()};
  const nominal={...f.target,actualPosition:undefined,actualRotation:undefined};
  assert.equal(contact.measureEventMotion(nominal,nominal,true,.1).speedValid,true);
  for(const bad of [nominal,{...pose,actualPosition:undefined},{...pose,actualRotation:undefined}])
    for(const pair of [[pose,bad],[bad,pose]])
      assert.throws(()=>contact.measureEventMotion(pair[0],pair[1],true,.1),/measured world wrist endpoints/);
});

/** Synthetic body mapping tests budget ownership only; real GLB world transforms are checked above. */
function actualWristBudgetFixture(left:boolean) {
  const f=futureBudgetFixture(left),domain:NonNullable<import('./handContact.ts').ContactSearch['domain']>={skin:[],depths:()=>new Map(),piano:actualCaps,
    forearm:(position,rotation)=>{
      const relative=new Euler().setFromQuaternion(rotation.clone().multiply(f.rotation.clone().invert()),'YXZ');
      const actualRotation=new Quaternion().setFromEuler(new Euler(relative.x*2,relative.y*2,relative.z*2,'YXZ')).multiply(f.rotation);
      const wristMatrix=new Matrix4().compose(position,actualRotation,new Vector3(1,1,1));
      return {actualWrist:position.clone(),wristMatrix,skinMatrix:new Matrix4(),
        matrix:new Matrix4().setPosition(position.clone().addScaledVector(new Vector3(0,1,0).applyQuaternion(actualRotation),-.1))};
    }};
  const problem=contact.contactProblem([],f.rotation,left,1,{skinSupport:true,domain},f.fingers);
  return {...f,domain,problem};
}
for(const left of [false,true])for(const neighbour of ['previous','next','both'] as const)
test('actual wrist solver retains '+(left?'left':'right')+' '+neighbour+' measured budgets',()=>{
  for(const quintic of [false,true])for(const fixed of [false,true]) {
    const f=actualWristBudgetFixture(left),center=f.target.parameters.map((v,i)=>i<6?v:0),before=[...center],after=[...center],seed=[...center];
    before[3]=-.02;after[3]=.02;seed[3]=neighbour==='next'?-.002:.002;
    const prior=f.problem.forward(before),following=f.problem.forward(after),target=f.problem.forward(center),initial=f.problem.forward(seed);
    const secondsBefore=module.interpolatedAngularTravel(prior.actualRotation!,target.actualRotation!)*1.25*(quintic?1.875:1)/6*(1+1e-7);
    const secondsAfter=module.interpolatedAngularTravel(target.actualRotation!,following.actualRotation!)*1.25/6*(1+1e-7);
    const previous=neighbour==='next'?undefined:{parameters:before,planned:seed,seconds:secondsBefore,quintic,
      actualPosition:prior.actualPosition,actualRotation:prior.actualRotation,fingers:prior.allRotations};
    const next=neighbour==='previous'?undefined:{parameters:after,seconds:secondsAfter,position:following.position,rotation:following.rotation,
      actualPosition:following.actualPosition,actualRotation:following.actualRotation,fingers:following.allRotations};
    const speeds=(pose:import('./handContact.ts').ContactSolution)=>[
      previous?module.interpolatedAngularTravel(prior.actualRotation!,pose.actualRotation!)*1.25*(quintic?1.875:1)/secondsBefore:0,
      next?module.interpolatedAngularTravel(pose.actualRotation!,following.actualRotation!)*1.25/secondsAfter:0];
    assert.ok(Math.max(...speeds(initial))>6+1e-8,'the measured constraint must be initially violated');
    const requestedPeak=Math.max(previous?module.interpolatedAngularTravel(prior.rotation,initial.rotation)*1.25*(quintic?1.875:1)/secondsBefore:0,
      next?module.interpolatedAngularTravel(initial.rotation,following.rotation)*1.25/secondsAfter:0);
    assert.ok(requestedPeak<6,'requested endpoints alone cannot find this excess');
    const solve=()=>contact.solveContactPose([],f.rotation,left,1,fixed?initial:undefined,
      {skinSupport:true,domain:f.domain,continuation:true,previous,next},initial,f.fingers);
    if(fixed&&previous&&!quintic) {
      assert.throws(solve,(error:unknown)=>error instanceof contact.ContactContinuityError);continue;
    }
    const result=solve();
    if(fixed) {
      assert.deepEqual(result.parameters.slice(0,6),seed.slice(0,6));assert.equal(result.motionValid,false);
      assert.equal(contact.contactPoseAccepted(result),false);
    } else {
      assert.equal(result.motionValid,true);assert.equal(contact.contactPoseAccepted(result),true);
      assert.ok(speeds(result).every(speed=>speed<=6+1e-8));
    }
    const rebuilt=f.problem.forward(result.parameters);
    assert.deepEqual(result.actualPosition?.toArray(),rebuilt.actualPosition?.toArray());
    assert.deepEqual(result.actualRotation?.toArray(),rebuilt.actualRotation?.toArray());
  }
});
test('actual wrist continuation requires both measured fields for every real-domain neighbour',()=>{
  for(const left of [false,true])for(const skinSupport of [false,true])for(const side of ['previous','next'] as const) {
    const f=actualWristBudgetFixture(left),pose=f.problem.forward(f.target.parameters);
    const previous={parameters:pose.parameters,planned:pose.parameters,seconds:.1,actualPosition:pose.actualPosition,actualRotation:pose.actualRotation,fingers:pose.allRotations,quintic:true};
    const next={parameters:pose.parameters,position:pose.position,rotation:pose.rotation,seconds:.1,actualPosition:pose.actualPosition,actualRotation:pose.actualRotation,fingers:pose.allRotations};
    for(const missing of ['actualPosition','actualRotation','both']) {
      const malformed={...({previous,next}[side]),...(missing!=='actualRotation'?{actualPosition:undefined}:{}),...(missing!=='actualPosition'?{actualRotation:undefined}:{})};
      assert.throws(()=>contact.solveContactPose([],f.rotation,left,1,undefined,{skinSupport,domain:f.domain,continuation:true,
        previous:side==='previous'?malformed as typeof previous:undefined,next:side==='next'?malformed as typeof next:undefined},pose,f.fingers),
        /measured world wrist endpoints/);
    }
  }
});

test('restoration continues below the weighted error cutoff until the existing hard gate is met',()=>{
  for(const continuation of [false,true]) {
    const forward=(parameters:number[])=>({parameters:[...parameters],residual:[parameters[0]*.01],
      feasibilityResidual:[Math.max(0,parameters[0])*.01]});
    const initial=7.973120427773317e-12,accepted=(pose:ReturnType<typeof forward>)=>pose.parameters[0]<=1e-12?0:undefined;
    assert.ok(forward([initial]).feasibilityResidual[0]**2<1e-24);
    assert.equal(accepted(forward([initial])),undefined);
    const result=contact.minimise(forward,[[-1,1]],[1],[[initial]],accepted,continuation);
    assert.notEqual(accepted(result),undefined);
    assert.ok(result.parameters[0]<initial);
  }
});
test('the successful stage retains its existing small-error early stop',()=>{
  let calls=0;
  const forward=(parameters:number[])=>{calls++;return {parameters:[...parameters],residual:[1e-7],feasibilityResidual:[0]};};
  const result=contact.minimise(forward,[[-1,1]],[1],[[.25]],()=>0,true);
  assert.equal(result.parameters[0],.25);
  assert.equal(calls,2);
});
function invalidActualWrists(pose:import('./handContact.ts').ContactSolution) {
  const valid={...pose,actualPosition:pose.position.clone(),actualRotation:pose.rotation.clone()};
  const invalid=[];
  for(const value of [NaN,Infinity,-Infinity]) {
    for(let index=0;index<3;index++) {
      const position=valid.actualPosition.clone();position.setComponent(index,value);
      invalid.push({...valid,actualPosition:position});
    }
    for(let index=0;index<4;index++) {
      const values=valid.actualRotation.toArray();values[index]=value;
      invalid.push({...valid,actualRotation:new Quaternion().fromArray(values)});
    }
  }
  invalid.push({...valid,actualRotation:new Quaternion(0,0,0,0)});
  invalid.push({...valid,actualRotation:new Quaternion(0,0,0,Number.MAX_VALUE)});
  return {valid,invalid};
}
test('actual wrist rejects nonfinite and zero measured endpoints in both helper directions',()=>{
  const {valid,invalid}=invalidActualWrists(futureBudgetFixture(true).target);
  for(const bad of invalid)for(const [from,to]of [[valid,bad],[bad,valid]]) {
    assert.throws(()=>contact.wristContinuityViolation(from,to,.1),/finite measured world wrist|non-finite wrist travel/);
    assert.throws(()=>contact.measureEventMotion(from,to,true,.1),/finite measured world wrist|non-finite wrist travel/);
  }
});
test('actual wrist solver rejects nonfinite and zero measurements in either neighbour',()=>{
  for(const left of [false,true])for(const side of ['previous','next'] as const)for(const quintic of [false,true]) {
    const f=actualWristBudgetFixture(left),pose=f.problem.forward(f.target.parameters),{invalid}=invalidActualWrists(pose);
    for(const bad of invalid) {
      const previous=side==='previous'?{parameters:pose.parameters,planned:pose.parameters,seconds:.1,quintic,
        actualPosition:bad.actualPosition,actualRotation:bad.actualRotation,fingers:pose.allRotations}:undefined;
      const next=side==='next'?{parameters:pose.parameters,seconds:.1,position:pose.position,rotation:pose.rotation,
        actualPosition:bad.actualPosition,actualRotation:bad.actualRotation,fingers:pose.allRotations}:undefined;
      assert.throws(()=>contact.solveContactPose([],f.rotation,left,1,undefined,
        {skinSupport:true,domain:f.domain,continuation:true,previous,next},pose,f.fingers),/finite measured world wrist|non-finite wrist travel/);
    }
  }
});
test('actual wrist rejects arithmetic overflow after finite nonzero measured inputs',()=>{
  const f=futureBudgetFixture(true),pose={...f.target,actualPosition:f.target.position.clone(),actualRotation:new Quaternion(0,0,0,1e80)};
  assert.ok(Number.isFinite(pose.actualRotation.lengthSq())&&pose.actualRotation.lengthSq()>0);
  assert.throws(()=>contact.wristContinuityViolation(pose,pose,.1),/non-finite wrist travel/);
  assert.throws(()=>contact.measureEventMotion(pose,pose,true,.1),/non-finite wrist travel/);
});
test('actual wrist finite validation preserves nonunit measured quaternions unchanged',()=>{
  const f=futureBudgetFixture(true);
  for(const scale of [.5,.9999998,1.0000002,2])for(const sign of [-1,1]) {
    const q=f.rotation.clone();q.set(q.x*scale*sign,q.y*scale*sign,q.z*scale*sign,q.w*scale*sign);
    const before=q.toArray(),pose={...f.target,actualPosition:f.target.position.clone(),actualRotation:q};
    assert.equal(contact.wristContinuityViolation(pose,pose,.1),undefined);
    assert.equal(contact.measureEventMotion(pose,pose,true,.1).speedValid,true);
    assert.deepEqual(q.toArray(),before);
  }
});

test('zero or tiny weighted error with an unreachable hard gate exits through bounded non-descent',()=>{
  for(const residual of [0,1e-13]) {
    let calls=0;
    const forward=(parameters:number[])=>{assert.ok(++calls<100,'A non-descending restoration must stop.');
      return {parameters:[...parameters],residual:[residual],feasibilityResidual:[residual]};};
    const result=contact.minimise(forward,[[-1,1]],[1],[[.25]],()=>undefined,true);
    assert.equal(result.parameters[0],.25);
    assert.ok(calls>2,'Do not report an early weighted-error success while the hard gate fails.');
  }
});

test('held-support seed maps recorded support at current depth on both hands and key colours',()=>{
  for(const side of ['left','right'] as const)for(const midi of [60,61,74])for(const depth of [0,.37,1]) {
    const f=transportFixture([midi,midi+4],[3,2],[1,1.5]);
    f.notes.forEach(note=>{(note as import('./motion.ts').ContactNote).hand=side;});
    const before=f.at(1.4),current=f.at(1.465).map(row=>row.finger===3?{...row,depth}:row);
    const seed={parameters:[...f.previous.parameters],fingers:f.previous.fingers.map(finger=>({...finger,contactRest:finger.contactRest.clone(),surfaceIndex:9}))};
    seed.fingers[0].contactRest.x+=side==='left'?-.001:.001;seed.fingers[0].contactRest.z-=.02;
    const saved=JSON.stringify({previous:f.previous,seed,before,current}),key=module.keys.get(midi)!;
    const point=(rest:Vector3)=>module.keyContact({...key,x:rest.x,contactRest:rest.toArray() as [number,number,number]},depth);
    const delta=point(f.previous.fingers[0].contactRest).sub(point(seed.fingers[0].contactRest));
    const result=contact.heldSupportSeedParameters(f.previous,seed,before,current,[f.notes[0].id])!;
    assert.ok(new Vector3().fromArray(result).distanceTo(new Vector3().fromArray(seed.parameters).add(delta))<1e-14);
    assert.deepEqual(result.slice(3),seed.parameters.slice(3),'orientation and all 25 finger parameters stay unchanged');
    assert.equal(JSON.stringify({previous:f.previous,seed,before,current}),saved);
  }
});
test('held-support seed counts each physical finger-key group once and ignores incoming attacks',()=>{
  const f=transportFixture([60,61,67],[2,3,5],[1,1,1.5]),before=f.at(1.4),current=f.at(1.465);
  before[0].ids.push('alias');current[0].ids.push('alias');
  const seed={parameters:[...f.previous.parameters],fingers:f.previous.fingers.map((finger,index)=>({...finger,contactRest:finger.contactRest.clone().add(new Vector3(0,0,-.01*(index+1)))}))};
  const occupied=[...before.flatMap(row=>row.ids)],deltas=before.map(row=>{
    const key=module.keys.get(row.midi)!,old=f.previous.fingers.find(finger=>finger.number===row.finger)!.contactRest,
      next=seed.fingers.find(finger=>finger.number===row.finger)!.contactRest;
    return module.keyContact({...key,x:old.x,contactRest:old.toArray()},1).sub(module.keyContact({...key,x:next.x,contactRest:next.toArray()},1));
  });
  const expected=deltas.reduce((sum,delta)=>sum.add(delta),new Vector3()).multiplyScalar(.5);
  const result=contact.heldSupportSeedParameters(f.previous,seed,before,current,occupied)!;
  assert.ok(new Vector3().fromArray(result).sub(new Vector3().fromArray(seed.parameters)).distanceTo(expected)<1e-14);
  assert.deepEqual(result.slice(3),seed.parameters.slice(3));
  assert.equal(contact.heldSupportSeedParameters({...f.previous,fingers:f.previous.fingers.slice(1)},seed,before,current,occupied),undefined,
    'a missing held support skips the complete re-anchoring seed rather than claiming a partial mean');
});
test('held-support seed never merges another occurrence or a changed finger-key identity',()=>{
  const f=transportFixture([60],[2]),before=f.at(1.2),current=f.at(1.4),id=f.notes[0].id;
  const seed={parameters:[...f.previous.parameters],fingers:f.previous.fingers.map(finger=>({...finger,contactRest:finger.contactRest.clone().add(new Vector3(0,0,-.02))}))};
  for(const changed of [[{...current[0],ids:['another-stroke']}],[{...current[0],finger:3}],[{...current[0],midi:62}],[]])
    assert.equal(contact.heldSupportSeedParameters(f.previous,seed,before,changed,[id]),undefined);
  assert.equal(contact.heldSupportSeedParameters(f.previous,seed,before,current,[]),undefined,'release-end-only contacts are not persistent occupancy');
  assert.equal(contact.heldSupportSeedParameters({...f.previous,fingers:[]},seed,before,current,[id]),undefined);
  assert.equal(contact.heldSupportSeedParameters(f.previous,{...seed,fingers:[]},before,current,[id]),undefined);
});
test('held-support seed leaves the prior recorded pose exact while key-depth transport remains separate',()=>{
  for(const midi of [60,61]) {
    const f=transportFixture([midi],[3]),before=f.at(.965),current=f.at(1);
    assert.deepEqual(contact.heldSupportSeedParameters(f.previous,f.previous,before,current,[f.notes[0].id]),f.previous.parameters);
    assert.notDeepEqual(contact.transportedContactParameters(f.previous,before,current),f.previous.parameters);
  }
});
test('held-support seed cannot override fixed wrist or the existing motion budget',()=>{
  for(const left of [true,false]) {
    const k=futureBudgetFixture(left),f=transportFixture([60],[2]),before=f.at(1.2),current=f.at(1.4);
    f.previous.parameters=[...k.target.parameters];
    const seed={parameters:[...k.target.parameters],fingers:f.previous.fingers.map(finger=>({...finger,contactRest:finger.contactRest.clone().add(new Vector3(0,0,-.02))}))};
    const parameters=contact.heldSupportSeedParameters(f.previous,seed,before,current,[f.notes[0].id])!,initial=k.problem.forward(parameters);
    const result=contact.solveContactPose([],k.rotation,left,1,k.target,{continuation:true,
      previous:{parameters:k.target.parameters,planned:parameters,seconds:.005,fingers:k.target.allRotations}},initial,k.fingers);
    assert.deepEqual(result.parameters.slice(0,6),k.target.parameters.slice(0,6));
    assert.equal(result.motionValid,true);
  }
});

test('held-support recovery preserves the actual-contact acceptance and recovery boundaries',async t=>{
  // Execute the exact private consumer tail. Fabricated lower-solver results test routing, never skin feasibility.
  const source=await readFile(new URL('./handContact.ts',import.meta.url),'utf8');
  const start=source.indexOf('      const actualResult=(pose:ContactSolution)');
  const end=source.indexOf('\n    };\n    for(const [index,boundary]of boundaries.entries())',start);
  assert.ok(start>=0&&end>start);
  const body=stripTypeScriptTypes('function run(){\n'+source.slice(start,end)+'\n}\n')+'return run();';
  type Case={name:string;accepted?:boolean;rejected?:boolean;fixed?:boolean;noPrevious?:boolean;noOccupied?:boolean;noCurrent?:boolean;zero?:boolean;clamped?:boolean;error?:Error};
  const cases:Case[]=[{name:'future-only failure is already accepted',accepted:true},{name:'accepted derived pose'},
    {name:'failed derived pose preserves the original rejection',rejected:true},{name:'fixed wrist',fixed:true},
    {name:'no previous event',noPrevious:true},{name:'no prior occupancy',noOccupied:true},{name:'no common occupancy',noCurrent:true},
    {name:'zero displacement',zero:true},{name:'clamped zero displacement',clamped:true},
    ...['Error','ContactContinuityError'].map(name=>({name:'propagate '+name,error:Object.assign(new Error('sentinel'),{name})}))];
  for(const c of cases)await t.test(c.name,()=>{
    type Pose=import('./handContact.ts').ContactSolution;
    const key=module.keys.get(74)!,parameters=[.1,.775,.2,.01,.02,.03,...Array.from({length:25},(_,i)=>.001*(i+1))];
    const pose=(z:number,collision:number):Pose=>({parameters:[...parameters],position:new Vector3().fromArray(parameters),
      rotation:new Quaternion(),actualPosition:new Vector3().fromArray(parameters),actualRotation:new Quaternion(),yaw:0,
      forearmAngle:.3,fingerPostureCost:0,wholeCollisionMM:collision,maxResidualMM:7,motionValid:true,
      fingers:[3,2,1].map(number=>({number,contactRest:new Vector3(key.x,key.top,z),rotations:[],surfaceIndex:number,
        residualMM:number===1?7:.01,normalDot:-1,capContactValid:true}))});
    const prior=pose(.09,0),original=pose(c.zero?.09:.03,c.accepted?0:1),derived=pose(.09,c.rejected?1:0);
    const previous=c.noPrevious?undefined:{time:1,pose:prior,occupiedIDs:c.noOccupied?[]:['held'],contactIDs:['held']};
    const event={time:2,occupiedIDs:c.noCurrent?['incoming']:['held','incoming'],contactIDs:['held','incoming']};
    const from=[{finger:3,midi:74,ids:['held'],depth:1}],to=[...from,{finger:2,midi:69,ids:['incoming'],depth:0}];
    const domain={skin:['original-witness'],seen:new Set(['original-seen'])},planned=[...parameters];
    const scope={domain,previous:{parameters:prior.parameters,actualPosition:prior.actualPosition,actualRotation:prior.actualRotation,planned,seconds:1}};
    const saved={scope,domain,previous:scope.previous,parameters:scope.previous.parameters,position:scope.previous.actualPosition,
      rotation:scope.previous.actualRotation,planned:scope.previous.planned,plannedValues:[...scope.previous.planned]};
    const unchanged=()=>{assert.equal(scope,saved.scope);assert.equal(scope.domain,saved.domain);assert.equal(scope.previous,saved.previous);
      assert.equal(scope.previous.parameters,saved.parameters);assert.equal(scope.previous.actualPosition,saved.position);assert.equal(scope.previous.actualRotation,saved.rotation);
      assert.equal(scope.previous.planned,saved.planned);assert.deepEqual(scope.previous.planned,saved.plannedValues);};
    const bounds=parameters.map((value,i)=>c.clamped&&i<3?[value,value]:[-2,2]);
    let calls=0;const attempts:{kind:string;pose:Pose}[]=[];
    const env={result:original,actual:[{finger:{number:3}},{finger:{number:2}}],previous,event,fixedWrist:!!c.fixed,scope,
      targets:[],hand:{rotation:new Quaternion(),side:'right'},kinematics:[],arm:undefined,kind:'original',handNotes:[],gates:new Map(),
      contactPoseAccepted:contact.contactPoseAccepted,heldSupportSeedParameters:contact.heldSupportSeedParameters,
      mechanicalContacts:(_notes:unknown,time:number)=>time===1?from:to,clamp:(v:number,l:number,h:number)=>Math.max(l,Math.min(h,v)),
      problem:{bounds,forward:(values:number[])=>({...original,parameters:values,position:new Vector3().fromArray(values)})},
      recordAttempt:(_event:unknown,kind:string,p:Pose)=>attempts.push({kind,pose:p}),
      solveContactPose:(...args:Parameters<typeof contact.solveContactPose>)=>{calls++;assert.equal(calls,1);assert.equal(args[5],scope);unchanged();
        assert.ok(domain.seen.has('original-seen'));assert.ok(domain.skin.includes('original-witness'));
        assert.deepEqual(args[6]!.parameters.slice(3),original.parameters.slice(3));
        if(c.error)throw c.error;
        domain.seen.add('derived-inspect');domain.skin.push('derived-witness');return derived;}};
    const execute=()=>new Function(...Object.keys(env),body)(...Object.values(env)) as Pose;
    if(c.error){assert.throws(execute,error=>error===c.error);assert.equal(calls,1);unchanged();return;}
    const result=execute();unchanged();
    const retry=!(c.accepted||c.fixed||c.noPrevious||c.noOccupied||c.noCurrent||c.zero||c.clamped);
    assert.equal(calls,retry?1:0);assert.deepEqual(result.fingers.map(f=>f.number),[3,2]);assert.equal(result.maxResidualMM,.01);
    if(retry&&!c.rejected){assert.equal(contact.contactPoseAccepted(result),true);assert.equal(result.parameters,derived.parameters);}
    else {assert.equal(result.parameters,original.parameters);assert.equal(result.actualPosition,original.actualPosition);assert.equal(result.actualRotation,original.actualRotation);}
    if(c.rejected){assert.equal(result,attempts.find(a=>a.kind==='original-held-support-source')!.pose);assert.equal(contact.contactPoseAccepted(result),false);}
    assert.equal(attempts.length,retry?2:0);
  });
});

/** Counts only real cap queries; fresh contactProblem instances remain the uncached comparison. */
function observeContactQueries(missingSupport=false) {
  const calls=new Map<PropertyKey,number>();
  const piano=new Proxy(actualCaps,{get(target,key){
    const value=Reflect.get(target,key);
    if(typeof value!=='function')return value;
    return (...args:unknown[])=>{
      calls.set(key,(calls.get(key)??0)+1);
      if(missingSupport&&key==='keySurfaceContact')return false;
      if(missingSupport&&key==='closestKeyTop') {
        (args[3] as Vector3).copy(args[1] as Vector3);(args[4] as Vector3|undefined)?.copy(args[1] as Vector3);return Infinity;
      }
      return Reflect.apply(value,target,args);
    };
  }});
  return {piano,calls,reset:()=>calls.clear()};
}
for(const left of [true,false]) {
  test(`contact support cache preserves actual cap results and invalidates changed inputs (${left?'left':'right'})`,()=>{
    for(const midi of [60,61])for(const depth of [0,.5,1]) {
      const key=module.keys.get(midi)!,point=new Vector3(...key.contactRest).add(new Vector3(0,.0002,0));
      const f=capRecoveryFixture(key,[point,point.clone().add(new Vector3(.001,0,0))],[new Vector3(0,-1,0),new Vector3(0,-1,0)],left,depth);
      let observed=observeContactQueries();f.search.domain.piano=observed.piano;
      const check=(scans:number)=>{
        observed.reset();const pose=f.problem.forward(f.parameters);
        assert.equal(observed.calls.get('contactRegionDistance')??0,scans);
        assert.ok((observed.calls.get('keySurfaceContact')??0)>=1,'Every forward still checks the actual selected point.');
        assert.deepEqual(pose,f.fresh().forward(f.parameters));return pose;
      };
      const first=check(2),repeated=check(0);
      assert.notEqual(first.fingers[0],repeated.fingers[0]);assert.notEqual(first.fingers[0].collision,repeated.fingers[0].collision);
      f.parameters[6]+=.01;check(0); // A different digit leaves this target's actual matrix unchanged.
      f.parameters[11]+=.01;check(2);
      f.parameters[0]+=.0001;check(2);
      f.finger.scales[2].x*=1.01;check(2);
      f.search.padNormalWeight=.024;check(2);
      f.targets[0].depth=depth===.5?1:.5;check(2);
      f.finger.surface!.contact=[...f.finger.surface!.contact];check(2);
      f.finger.surface!.contact.push(f.finger.surface!.contact[0]);check(3);
      f.targets[0].key={...key};check(3);
      observed=observeContactQueries();f.search.domain.piano=observed.piano;check(3);
      f.finger.surface!.contact=[];assert.equal(check(0).fingers[0].surfaceIndex,undefined);
    }
  });
  test(`contact support cache retains undefined support fallback and final cap rejection (${left?'left':'right'})`,()=>{
    const key=module.keys.get(60)!,f=capRecoveryFixture(key,[new Vector3(...key.contactRest)],[new Vector3(0,-1,0)],left);
    const observed=observeContactQueries(true);f.search.domain.piano=observed.piano;
    for(const [step,scans]of [1,0,0].entries()) {
      if(step===2)f.finger.pad.x+=.001;
      observed.reset();const pose=f.problem.forward(f.parameters);
      assert.equal(observed.calls.get('contactRegionDistance')??0,scans);
      assert.ok((observed.calls.get('keySurfaceContact')??0)>=1);
      assert.equal(pose.fingers[0].surfaceIndex,undefined);assert.equal(pose.fingers[0].capContactValid,false);
      assert.deepEqual(pose,f.fresh().forward(f.parameters));
    }
  });
  test(`contact support cache never suppresses newly added skin collision witnesses (${left?'left':'right'})`,()=>{
    const key=module.keys.get(60)!,point=new Vector3(...key.contactRest).add(new Vector3(0,.001,0));
    const f=capRecoveryFixture(key,[point],[new Vector3(0,-1,0)],left),observed=observeContactQueries();
    f.search.domain.piano=observed.piano;f.search.collisionWeight=6;
    assert.equal(f.problem.forward(f.parameters).wholeCollisionMM,0);
    const local=f.finger.surface!.contact[0].local.clone();local.y-=.003;
    f.search.domain.skin.push({index:-1,owner:2,influences:[{finger:2,joint:2,local,weight:1}]});
    observed.reset();const pose=f.problem.forward(f.parameters);
    assert.equal(observed.calls.get('contactRegionDistance')??0,0);assert.equal(observed.calls.get('keySurfaceContact'),1);
    assert.ok((observed.calls.get('penetration')??0)>0);assert.ok(pose.wholeCollisionMM>1);
    assert.deepEqual(pose,f.fresh().forward(f.parameters));
  });
}

test('every already feasible actual motion budget contributes zero hard residual in both directions',()=>{
  for(const left of [true,false])for(const side of ['previous','next'] as const)for(const joint of [0,1,2]) {
    const f=futureBudgetFixture(left),referenceParameters=f.target.parameters.map((value,index)=>index<6?value:0);
    const reference=f.problem.forward(referenceParameters),parameters=[...referenceParameters],dimension=6+2*5+(joint===0?0:joint+2);
    parameters[dimension]=.01;const initial=f.problem.forward(parameters);
    const measured=module.interpolatedAngularTravel(reference.allRotations![2][joint],initial.allRotations![2][joint]);
    const nearSeconds=measured*1.25/(12+5e-9);
    const previous=side==='previous'?{parameters:referenceParameters,planned:parameters,seconds:nearSeconds,fingers:reference.allRotations}:undefined;
    const next=side==='next'?{parameters:referenceParameters,seconds:nearSeconds,position:reference.position,rotation:reference.rotation,fingers:reference.allRotations!}:undefined;
    const result=contact.solveContactPose([],f.rotation,left,1,initial,{continuation:true,previous,next,preferredParameters:parameters},initial,f.fingers);
    assert.equal(contact.contactPoseAccepted(result),true);
    assert.ok(result.jointAngularSpeed!<=12+1e-8);
    assert.ok(result.feasibilityResidual!.every(value=>value===0),'the final gate allows this numerical boundary');
  }
});
test('arm restoration uses the complete original accepted reach interval',()=>{
  const f=futureBudgetFixture(true),parameters=[...f.target.parameters];
  for(const errorMM of [.049,.0499,.0501]) {
    const domain:NonNullable<import('./handContact.ts').ContactSearch['domain']>={skin:[],piano:actualCaps,depths:()=>new Map(),
      forearm:(position,rotation)=>({matrix:new Matrix4().compose(position.clone().add(new Vector3(0,-.2,0)),rotation,new Vector3(1,1,1)),actualWrist:position.clone().add(new Vector3(0,errorMM/1000,0)),
        wristMatrix:new Matrix4().compose(position,rotation,new Vector3(1,1,1)),skinMatrix:new Matrix4()})};
    const pose=contact.contactProblem([],new Quaternion(),true,1,{skinSupport:true,domain},f.fingers).forward(parameters);
    assert.equal(Math.hypot(...pose.feasibilityResidual!)===0,pose.armReachMM!<.05);
    assert.equal(contact.contactPoseAccepted(pose),pose.armReachMM!<.05);
  }
});
test('a measured contact just outside an open gate restores inside without penalising its accepted outer interval',()=>{
  for(const left of [true,false])for(const midi of [60,61,62])for(const depth of [0,.5,1]) {
    const key=module.keys.get(midi)!,top=new Vector3();assert.ok(actualCaps.keySurfaceContact(midi,new Vector3(key.x,key.top,key.front*.5),depth,top));
    for(const gap of [.0003995,.0004+Number.EPSILON]) {
      const f=capRecoveryFixture(key,[top.clone().add(new Vector3(0,gap,0))],[new Vector3(0,-1,0)],left,depth),initial=f.problem.forward(f.parameters);
      if(gap<.0004) {
        assert.equal(contact.contactPoseAccepted(initial),true);assert.equal(f.value(initial),0);
      } else {
        assert.equal(contact.contactPoseAccepted(initial),false);assert.ok(f.value(initial)>0);
        const solved=contact.solveContactPose(f.targets,f.rotation,left,1,initial,{...f.search,continuation:true},initial,f.fingers);
        assert.equal(contact.contactPoseAccepted(solved),true,JSON.stringify({left,midi,depth,maxResidualMM:solved.maxResidualMM}));
        assert.ok(solved.maxResidualMM<.4);assert.equal(Math.hypot(...solved.feasibilityResidual!),0);
      }
    }
  }
});
test('real ray-boundary rejections have a measurable recovery direction and can restore contact',t=>{
  const records:{midi:number;depth:number;left:boolean;before:number;bestProbe:number;after:number}[]=[];
  for(const midi of [21,22,36,37,60,61,85,86,108]) {
    const key=module.keys.get(midi)!,node=actualCapPiano.getObjectByName(key.node)!;node.rotation.x=0;actualCapPiano.updateMatrixWorld(true);
    const inverse=node.matrixWorld.clone().invert(),points=new Map<string,Vector3>();
    node.traverse(object=>{
      const mesh=object as import('three').Mesh,positions=mesh.geometry?.attributes.position,index=mesh.geometry?.index;if(!positions)return;
      const toKey=inverse.clone().multiply(mesh.matrixWorld);
      for(let offset=0;offset<(index?.count??positions.count);offset+=3) {
        if(!actualCaps.isKeyCapFace(midi,mesh,offset/3))continue;
        const vertices=[0,1,2].map(i=>new Vector3().fromBufferAttribute(positions,index?index.getX(offset+i):offset+i).applyMatrix4(toKey));
        for(const point of [...vertices,...vertices.map((p,i)=>p.clone().add(vertices[(i+1)%3]).multiplyScalar(.5))])points.set(point.toArray().join(','),point);
      }
    });
    try {
      search:for(const depth of [0,.37,1]) {
        node.rotation.x=key.maxAngle*depth;actualCapPiano.updateMatrixWorld(true);
        for(const local of points.values()) {
          const point=local.clone().applyMatrix4(node.matrixWorld);point.y+=.0001995;
          const raw=actualCaps.contactRegionDistance(midi,point,depth,.000399),target=new Vector3();
          if(raw.distanceSquared!==0||raw.footprintSquared!==0||actualCaps.keySurfaceContact(midi,point,depth,target))continue;
          for(const left of [true,false]) {
            const f=capRecoveryFixture(key,[point],[new Vector3(0,-1,0)],left,depth),initial=f.problem.forward(f.parameters);
            if(initial.fingers[0].capContactValid)continue; // Reconstructing local doubles can cross the original ray's floating boundary.
            const before=f.value(initial);assert.ok(before>1e-16,'a constant EPS floor is not a useful restoration direction');
            let bestProbe=before;
            for(const dimension of [11,12,13,14,15])for(const sign of [-1,1]) {
              const parameters=[...f.parameters];parameters[dimension]+=sign*1e-7;
              const pose=f.problem.forward(parameters);bestProbe=Math.min(bestProbe,f.value(pose));
            }
            assert.ok(bestProbe<before,'a measured finite difference must descend toward real covered contact');
            const solved=contact.solveContactPose(f.targets,f.rotation,left,1,initial,{...f.search,continuation:true},initial,f.fingers);
            assert.equal(contact.contactPoseAccepted(solved),true,JSON.stringify({midi,depth,left,before,maxResidualMM:solved.maxResidualMM,normalDot:solved.fingers[0].normalDot,capContactValid:solved.fingers[0].capContactValid}));
            assert.equal(Math.hypot(...solved.feasibilityResidual!),0);
            records.push({midi,depth,left,before,bestProbe,after:solved.maxResidualMM});
          }
          if(records.some(row=>row.midi===midi))break search;
        }
      }
    } finally {node.rotation.x=0;actualCapPiano.updateMatrixWorld(true);}
  }
  assert.ok(records.length>=8,'retain actual reconstructed rejections across the keyboard');
  assert.ok(records.some(row=>module.keys.get(row.midi)!.black)&&records.some(row=>!module.keys.get(row.midi)!.black));
  assert.ok(records.some(row=>row.left)&&records.some(row=>!row.left));
  t.diagnostic(JSON.stringify({kind:'real-cap-boundary-rigid-contract-fixture',records}));
});
test('triangle-interior restoration never turns a real accepted shared edge into a hard violation',t=>{
  let shared=0,outerTargetGap=0;let minimumArea=Infinity,minimumProjectedAltitude=Infinity;
  for(const key of module.keys.values()) {
    const node=actualCapPiano.getObjectByName(key.node)!;node.rotation.x=0;actualCapPiano.updateMatrixWorld(true);
    const inverse=node.matrixWorld.clone().invert(),edges=new Map<string,{count:number;point:Vector3}>();
    node.traverse(object=>{
      const mesh=object as import('three').Mesh,positions=mesh.geometry?.attributes.position,index=mesh.geometry?.index;if(!positions)return;
      const toKey=inverse.clone().multiply(mesh.matrixWorld);
      for(let offset=0;offset<(index?.count??positions.count);offset+=3) {
        if(!actualCaps.isKeyCapFace(key.midi,mesh,offset/3))continue;
        const vertices=[0,1,2].map(i=>new Vector3().fromBufferAttribute(positions,index?index.getX(offset+i):offset+i).applyMatrix4(toKey));
        const triangle=new Triangle(...vertices as [Vector3,Vector3,Vector3]),projected=vertices.map(p=>new Vector3(p.x,0,p.z));
        const twiceArea=new Triangle(...projected as [Vector3,Vector3,Vector3]).getArea()*2,maxEdge=Math.max(...projected.map((p,i)=>p.distanceTo(projected[(i+1)%3])));
        minimumArea=Math.min(minimumArea,triangle.getArea());minimumProjectedAltitude=Math.min(minimumProjectedAltitude,twiceArea/maxEdge);
        for(let i=0;i<3;i++) {
          const key=[vertices[i].toArray().join(','),vertices[(i+1)%3].toArray().join(',')].sort().join('|'),prior=edges.get(key);
          if(prior)prior.count++;else edges.set(key,{count:1,point:vertices[i].clone().add(vertices[(i+1)%3]).multiplyScalar(.5)});
        }
      }
    });
    try {for(const depth of [0,.37,1]) {
      node.rotation.x=key.maxAngle*depth;actualCapPiano.updateMatrixWorld(true);
      for(const edge of edges.values())if(edge.count===2) {
        const point=edge.point.clone().applyMatrix4(node.matrixWorld);point.y+=.0001995;
        for(const left of [true,false]) {
          const f=capRecoveryFixture(key,[point],[new Vector3(0,-1,0)],left,depth),pose=f.problem.forward(f.parameters);
          if(!pose.fingers[0].capContactValid||pose.maxResidualMM>=.4)continue;
          assert.equal(contact.contactPoseAccepted(pose),true);assert.equal(f.value(pose),0,'the internal target slit is not an acceptance constraint');
          const interior=actualCaps.contactRegionDistance(key.midi,point,depth,.000399,1e-6);
          if(interior.distanceSquared>0)outerTargetGap++;shared++;
        }
      }
    }} finally {node.rotation.x=0;actualCapPiano.updateMatrixWorld(true);}
  }
  assert.ok(shared>1000&&outerTargetGap>100,'exercise real accepted seams lying outside independently inset triangles');
  assert.ok(minimumArea>0&&minimumProjectedAltitude>0);
  t.diagnostic(JSON.stringify({shared,outerTargetGap,minimumArea,minimumProjectedAltitude}));
});

/** These poses test candidate ownership and rollback only, not actual contact or anatomy. */
function eventCandidatePose(value:number) {
  return {parameters:[value,...Array(30).fill(0)],position:new Vector3(0,.8,0),rotation:new Quaternion(),yaw:0,
    fingers:[],maxResidualMM:0,wholeCollisionMM:0,armReachMM:0,selfConstraintMM:0,jointAngularSpeed:0,
    forearmAngle:0,fingerPostureCost:0};
}
test('event candidates require both fresh static acceptance and the complete transition validator',()=>{
  const original=eventCandidatePose(0),candidates=[
    {source:'unchanged',parameters:[...original.parameters]},
    {source:'short-prefix',parameters:[0]},
    ...[1,2,3].map(value=>({source:'input-'+value,parameters:eventCandidatePose(value).parameters})),
  ];
  const event={time:1,events:[],contactIDs:[],occupiedIDs:[],pose:original,candidates},replayed:string[]=[],transitions:number[]=[];
  const selected=contact.tryEventCandidates(event,candidate=>{
    replayed.push(candidate.source);
    if(candidate.parameters.length!==31)return undefined;
    const pose=eventCandidatePose(candidate.parameters[0]);if(pose.parameters[0]===1)pose.wholeCollisionMM=1;
    return pose;
  },()=>{transitions.push(event.pose.parameters[0]);return event.pose.parameters[0]===3;});
  assert.equal(selected,candidates[4]);assert.equal(event.pose.parameters[0],3);
  assert.deepEqual(replayed,['short-prefix','input-1','input-2','input-3']);
  assert.deepEqual(transitions,[2,3]);assert.equal(original.parameters[0],0);
});
test('failed event candidates restore the exact original pose and exhaust only the finite supplied proposals',()=>{
  for(const originalValid of [false,true])for(const mode of ['empty','missing','static','replay-failure','interval-failure','interval-false']) {
    const original=eventCandidatePose(0);if(!originalValid)original.maxResidualMM=1;
    const candidates=mode==='empty'?[]:[1,2].map(value=>({source:'input-'+value,parameters:eventCandidatePose(value).parameters}));
    const event={time:1,events:[],contactIDs:[],occupiedIDs:[],pose:original,candidates};let calls=0,accepted=0;
    const rejection=()=>new contact.ContactContinuityError({kind:'parameter',dimension:0,seconds:.01,speed:2.5,
      previous:0,requested:1,requestedBounds:[0,1],permittedBounds:[0,.02],intersection:[]});
    const result=contact.tryEventCandidates(event,candidate=>{
      calls++;assert.equal(event.pose,original);
      if(mode==='missing')return undefined;
      if(mode==='replay-failure')throw rejection();
      const pose=eventCandidatePose(candidate.parameters[0]);if(mode==='static')pose.wholeCollisionMM=1;
      return pose;
    },()=>{accepted++;assert.notEqual(event.pose,original);if(mode==='interval-failure')throw rejection();return false;});
    assert.equal(result,undefined);assert.equal(event.pose,original);assert.equal(calls,candidates.length);
    assert.equal(accepted,['interval-failure','interval-false'].includes(mode)?candidates.length:0);
    assert.deepEqual(candidates.map(candidate=>candidate.parameters[0]),mode==='empty'?[]:[1,2]);
  }
});
test('unexpected candidate replay or transition errors propagate after rollback without trying another candidate',()=>{
  for(const stage of ['replay','transition']) {
    const original=eventCandidatePose(0),failure=new Error('independent evaluator failed');
    const event={time:1,events:[],contactIDs:[],occupiedIDs:[],pose:original,candidates:[1,2].map(value=>({source:String(value),parameters:eventCandidatePose(value).parameters}))};
    let calls=0;
    assert.throws(()=>contact.tryEventCandidates(event,candidate=>{
      calls++;if(stage==='replay')throw failure;return eventCandidatePose(candidate.parameters[0]);
    },()=>{throw failure;}),error=>error===failure);
    assert.equal(event.pose,original);assert.equal(calls,1);
  }
});

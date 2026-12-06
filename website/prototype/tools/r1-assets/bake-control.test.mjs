// These control-flow tests use the exact private production function, real Three interpolation,
// and deterministic solver/inspector doubles. Real skin feasibility is checked by the independent GLB replay.
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';
import assert from 'node:assert/strict';
import test,{after} from 'node:test';
import {fileURLToPath} from 'node:url';
import {createServer} from 'vite';
import {Vector3,Quaternion,Object3D} from 'three';
const project=fileURLToPath(new URL('../../',import.meta.url));
const server=await createServer({root:project,logLevel:'silent',server:{middlewareMode:true,ws:false,hmr:false,watch:null},appType:'custom'});
after(async()=>server.close());
const motion=await server.ssrLoadModule('/src/scene/motion.ts');
const source=await readFile(new URL('../../src/scene/handContact.ts',import.meta.url),'utf8');
const start=source.includes('interface BakedFrameInspection')?source.indexOf('interface BakedFrameInspection'):source.indexOf('function bakeHandFrames(');
const reader=/\n(?:export )?function readHandSkin\(/g;reader.lastIndex=start;
const end=reader.exec(source)?.index??-1;
assert.ok(start>=0&&end>start,'The exact production bake body must be available to the control fixture.');
const candidateStart=source.indexOf('export function tryEventCandidates('),candidateEnd=source.indexOf('\nexport function mechanicalContacts(',candidateStart);
assert.ok(candidateStart>=0&&candidateEnd>candidateStart,'The production candidate transaction must be available.');
const candidateBody=stripTypeScriptTypes(source.slice(candidateStart,candidateEnd)).replace('export function','function');
const nodeDeclaration='  const eventAt=new Map(events.map(event=>[event.time,event])),nodes:BakedNode[]=[];';
assert.equal(source.slice(start,end).split(nodeDeclaration).length,2);
const body=stripTypeScriptTypes(source.slice(start,end).replace(nodeDeclaration,nodeDeclaration+' observeNodes(nodes); observeTimeline(preferredTimes,ordered);'));
function fixture(config={}) {
 const times=config.times??[0,.5,1],duration=times.at(-1),endAngle=config.endAngle??.2,solveCalls=[],samples=[],forwardCalls=[],budgetCalls=[];let observedNodes,observedTimeline;
 const params=(time,angle)=>[time*.001,.8,.2,0,0,0,angle,...Array(24).fill(0)];
 const pose=(values,accepted=true)=>({parameters:[...values],position:new Vector3(...values.slice(0,3)),rotation:new Quaternion(),actualPosition:new Vector3(...values.slice(0,3)),actualRotation:new Quaternion(),yaw:0,
  fingers:[],maxResidualMM:accepted?0:1,wholeCollisionMM:0,armReachMM:0,motionValid:true,jointAngularSpeed:0,wristLinearSpeed:0,wristAngularSpeed:0,
  allRotations:Array.from({length:5},(_,finger)=>Array.from({length:3},(_,joint)=>new Quaternion().setFromAxisAngle(new Vector3(1,0,0),finger===0&&joint===0?values[6]:0)))});
 const events=(config.eventTimes??[0,duration]).map(time=>({time,events:[],occupiedIDs:[],contactIDs:[],pose:pose(params(time,time?endAngle:0)),
  intervalMotion:{liftHeight:0,tag:'original-'+time},violations:[]}));
 const candidateEvent=events.find(event=>event.time===(config.candidateTime??duration));
 if(config.candidates)candidateEvent.candidates=config.candidates.map((value,index)=>({source:'proposal-'+index,parameters:Array.isArray(value)?value:params(candidateEvent.time,value)}));
 const same=(a,b)=>Math.abs(a-b)<1e-14;
 class Continuity extends Error {constructor(details){super(details.kind);this.name='ContactContinuityError';this.details=details;}}
 const inspect=(frame,interval)=>{
  const angle=2*Math.atan2(Math.abs(frame.fingers[0][0].x),Math.abs(frame.fingers[0][0].w));
  samples.push({time:frame.time,angle,left:interval.left.time,right:interval.right.time});
  const bad=config.invalidFixed&&same(frame.time,duration)||config.obstacle&&frame.time>.55&&frame.time<(config.obstacleEnd??duration)&&angle<(config.minimumAngle??.1)-1e-12;
  return {failures:bad?['actual test surface intersection']:[],naturalCost:1,wristResidualMM:0,fingerFlexions:[],assessment:{},
   actualPosition:config.omitActual?undefined:config.actualPositionAt?.(frame.time)??frame.position.clone(),
   actualRotation:config.omitActual?undefined:config.actualRotationAt?.(frame.time)??frame.rotation.clone()};
 };
 const domainAt=time=>({time,inspect:()=>({passed:true,addedWitnesses:0})});
 const environment={Vector3,observeNodes:value=>{observedNodes=value;},observeTimeline:(preferredTimes,ordered)=>{observedTimeline={preferredTimes,ordered};},keys:new Map(),fingerAngularSpeed:motion.fingerAngularSpeed,wristMotionContract:motion.wristMotionContract,
  interpolatedAngularTravel:motion.interpolatedAngularTravel,interpolateHandFrame:motion.interpolateHandFrame,
  frameTimes:(_notes,chosen)=>[...new Set([...times,...(config.additionalFrameTimes?.(chosen)??[])])].sort((a,b)=>a-b),mechanicalContacts:()=>[],handTrajectory:(_hand,chosen)=>time=>{
   const right=chosen.findIndex(event=>event.time>time);
   if(right<0)return {parameters:[...chosen.at(-1).pose.parameters]};
   if(!right)return {parameters:[...chosen[0].pose.parameters]};
   const from=chosen[right-1],to=chosen[right],u=(time-from.time)/(to.time-from.time);
   return {parameters:from.pose.parameters.map((value,index)=>value+(to.pose.parameters[index]-value)*u)};
  },
  eventMotionViolations:(_hand,from,to)=>{
   budgetCalls.push({from:from.time,to:to.time,angle:from.pose.parameters[6]});
   return {motion:{liftHeight:0,tag:from.pose.parameters[6]+'→'+to.pose.parameters[6]},violations:[]};
  },
  contactProblem:()=>({bounds:config.bounds??Array.from({length:31},()=>[-10,10]),forward:values=>{forwardCalls.push([...values]);return pose(values);}}),
  solveContactPose:(_targets,_rotation,_left,_phase,_anchor,scope,initial)=>{
   const time=scope.domain.time,backward=!scope.previous;
   solveCalls.push({time,backward,previous:scope.previous?.parameters,next:scope.next?.parameters});
   if(backward&&config.backwardError)throw config.backwardError;
   if(backward&&config.candidateBackwardError&&candidateEvent.pose.parameters[6]===.8)throw config.candidateBackwardError;
   const rejected=backward?config.rejectBackward!==undefined&&same(time,config.rejectBackward):config.rejectForward!==undefined&&same(time,config.rejectForward);
   const angle=backward?(scope.next?.parameters[6]??endAngle):config.forwardAngleAt?.(time)??0;return pose(params(time,angle),!rejected);
  },
  contactPoseAccepted:value=>value.maxResidualMM<.4,postureCost:()=>1,diagnosticPose:value=>({parameters:value.parameters,maxResidualMM:value.maxResidualMM}),
  witnessesChanged:()=>false,wristContinuityViolation:()=>undefined,ContactContinuityError:Continuity,console:{info(){}}};
 const bake=new Function(...Object.keys(environment),candidateBody+'\n'+body+'\nreturn bakeHandFrames;')(...Object.values(environment));
 const hand={side:'left',rotation:new Quaternion(),upper:new Object3D(),lengths:[.3,.3],digits:Array.from({length:5},(_,i)=>({number:i+1,kinematics:{number:i+1}}))};
 return {run:()=>bake(hand,[],events,duration,{},domainAt,new Map(),[],inspect),solveCalls,samples,events,Continuity,forwardCalls,budgetCalls,nodes:()=>observedNodes,timeline:()=>observedTimeline};
}
test('a rejected preferred node can be omitted only after its entire direct event edge passes, including the omitted time',()=>{
 const f=fixture({rejectForward:.5});const result=f.run();
 assert.deepEqual(result.frames.map(frame=>frame.time),[0,1]);
 assert.ok(f.samples.some(sample=>sample.time===.5&&sample.left===0&&sample.right===1));
 assert.equal(result.recoveries[0].kind,'direct-event-edge');
 assert.equal(result.frames.at(-1).fingers[0][0][0],f.events[1].pose.allRotations[0][0].x);
});
test('an actual bad connecting edge forces a pending backward suffix and preserves the earlier accepted prefix',()=>{
 const f=fixture({times:[0,.25,.5,.75,1],rejectForward:.75,obstacle:true}),result=f.run();
 assert.deepEqual(result.frames.map(frame=>frame.time),[0,.25,.5,.75,1]);
 assert.equal(result.frames[1].fingers[0][0][0],0);
 assert.ok(result.frames[2].fingers[0][0][0]>.09,'The old unsafe non-event pose must be replaced only by a fully connected pending suffix.');assert.ok(result.frames[3].fingers[0][0][0]>.09);
 assert.equal(result.recoveries[0].kind,'backward-suffix');assert.equal(result.recoveries[0].joinedAt,.25);
 assert.ok(f.solveCalls.filter(call=>call.backward).length===2);
});
test('a failed pending suffix is not committed and a failed pose never becomes the next forward predecessor',()=>{
 const f=fixture({times:[0,.25,.5,.75,1],rejectForward:.75,rejectBackward:.5,obstacle:true});
 assert.throws(()=>f.run(),error=>error instanceof f.Continuity&&error.context.recovery.rejection.time===.5);
 assert.ok(f.solveCalls.every(call=>call.previous===undefined||call.previous[0]!==.00075));
});
test('an invalid fixed event remains a rejection instead of being skipped by recovery',()=>{
 const f=fixture({times:[0,.25,.5,.75,1],invalidFixed:true});assert.throws(()=>f.run(),f.Continuity);
});
test('near-angle subdivision does not discard a valid direct SLERP edge or omit actual midpoint inspection',()=>{
 const duration=.01125,angle=.10799999,q0=new Quaternion(),q1=new Quaternion().setFromAxisAngle(new Vector3(1,0,0),angle),qm=q0.clone().slerp(q1,.5);
 assert.ok(motion.interpolatedAngularTravel(q0,q1)*1.25/duration<12);
 assert.ok(motion.interpolatedAngularTravel(q0,qm)*1.25/(duration/2)>12);
 const f=fixture({times:[0,duration/2,duration],endAngle:angle,forwardAngleAt:time=>angle*time/duration,rejectForward:duration/2}),result=f.run();
 assert.deepEqual(result.frames.map(frame=>frame.time),[0,duration]);
 assert.ok(f.samples.some(sample=>sample.time===duration/2&&sample.left===0&&sample.right===duration));
});
test('the interval lookup preserves exact knots, clamping and the incoming edge',()=>{
 const frames=[0,.1,.25,1,1.1,2.2].map(time=>({time})),hand={frames};
 const actual=motion.handFrameInterval?time=>motion.handFrameInterval(frames,time):time=>motion.RecitalMotion.prototype.frameInterval.call({},hand,time);
 const cases=[[-1,0,0],[0,0,0],[.025,0,1],[.1,0,1],[.10000000000000002,1,2],[.25,1,2],[.5,2,3],
  [1,2,3],[1.0000000000000002,3,4],[1.1,3,4],[2.2,4,5],[3,4,5]];
 for(const [time,left,right]of cases){const interval=actual(time);assert.equal(interval.left,frames[left]);assert.equal(interval.right,frames[right]);
  assert.equal(interval.u,right===left?0:Math.max(0,Math.min(1,(time-frames[left].time)/(frames[right].time-frames[left].time))));}
});

test('an actual wrist speed failure is rejected without treating it as a geometric subdivision request',()=>{
 const f=fixture({actualPositionAt:time=>new Vector3(time>0?3:0,.8,.2)});
 let rejected;
 try{f.run();}catch(error){rejected=error;}
 assert.ok(rejected instanceof f.Continuity);
 assert.ok(rejected.details.interval.motionFailures.includes('actual baked wrist linear speed'));
 assert.equal(rejected.context.recovery.rejection.stage,'backward-join');
 assert.equal(rejected.context.recovery.rejection.fixedStart,true);
 assert.ok(rejected.context.recovery.attempts.length,'An unjoined pending suffix must retain its attempts when rethrowing the original failure.');
 assert.deepEqual(f.solveCalls.map(call=>[call.time,call.backward]),[[.5,false],[.5,true]],'A motion failure must not create midpoint solves.');
});
test('missing or invalid actual wrist observations cannot become an assumed zero-rate pass',()=>{
 for(const config of [{omitActual:true},{actualPositionAt:()=>new Vector3(NaN,0,0)},
  {actualRotationAt:()=>new Quaternion(0,0,0,0)},{actualRotationAt:()=>new Quaternion(1e308,0,0,1e308)}]) {
  const f=fixture(config);assert.throws(()=>f.run(),/actual.*wrist measurements|required/i);
  assert.equal(f.solveCalls.length,0);
 }
});
test('an unexpected backward projection error is rethrown without replacing its identity',()=>{
 const expected=new TypeError('broken actual replay input');
 const f=fixture({times:[0,.25,.5,.75,1],rejectForward:.75,obstacle:true,backwardError:expected});
 assert.throws(()=>f.run(),error=>error===expected);
 assert.equal(f.solveCalls.at(-1).backward,true);
});

test('a statically valid endpoint alternative is committed only after its whole suffix connects and both event budgets refresh',()=>{
 const duration=2,invalid=[.001,.8,.2,0,0,0,.8,...Array(24).fill(0)],notFinite=[...invalid],outOfBounds=[...invalid];
 notFinite[6]=NaN;outOfBounds[6]=100;
 const f=fixture({times:[0,.25,.5,.75,1,1.25,1.5,duration],eventTimes:[0,1,duration],candidateTime:1,
  rejectForward:.75,obstacle:true,obstacleEnd:1,minimumAngle:.3,additionalFrameTimes:chosen=>chosen[1].pose.parameters[6]===.8?[.21375,.61375,1.375]:[],candidates:[[.001],notFinite,outOfBounds,.8,1]});
 const original=f.events[1].pose,following=f.events[2].intervalMotion,result=f.run();
 assert.ok(result.frames.some(frame=>frame.time===1.375));
 assert.ok([.21375,.61375].every(time=>f.samples.some(sample=>sample.time===time)),'New preferred times also recheck the retained part of the segment.');
 assert.equal(result.candidateSelections.length,1);assert.equal(result.candidateSelections[0].source,'proposal-3');
 assert.equal(f.events[1].pose.parameters[6],.8);assert.notEqual(f.events[1].pose,original);
 assert.equal(f.events[1].intervalMotion.tag,'0→0.8');assert.equal(f.events[2].intervalMotion.tag,'0.8→0.2');
 assert.notEqual(f.events[2].intervalMotion,following);
 assert.ok(f.forwardCalls.every(values=>values.length===31&&values.every(Number.isFinite)&&values.every(value=>Math.abs(value)<=10)));
 assert.ok(!f.forwardCalls.some(values=>values[6]===1),'No proposal after the accepted complete transition may run.');
 assert.deepEqual(result.frames.slice(0,2).map(frame=>[frame.time,frame.fingers[0][0][0]]),[[0,0],[.25,0]]);
 assert.ok(f.samples.some(sample=>sample.time>.55&&sample.time<1&&sample.angle>=.3));
});
test('exhausted endpoint alternatives restore both adjacent budgets, accepted nodes and the original failure',()=>{
 const config={times:[0,.25,.5,.75,1,1.25,1.5,2],eventTimes:[0,1,2],candidateTime:1,rejectForward:.75,
  additionalFrameTimes:chosen=>chosen[1].pose.parameters[6]!==.2?[.21375,.61375,1.375]:[],
  obstacle:true,obstacleEnd:1,minimumAngle:.3};
 const baseline=fixture(config);let originalError;try{baseline.run();}catch(error){originalError=error;}
 const f=fixture({...config,candidates:[.25,.26]}),original=f.events[1].pose,budgets=f.events.map(event=>[event.intervalMotion,event.violations]);
 let failure;try{f.run();}catch(error){failure=error;}
 assert.ok(failure instanceof f.Continuity);assert.deepEqual(failure.details,originalError.details);assert.deepEqual(failure.context,originalError.context);
 assert.equal(f.events[1].pose,original);f.events.forEach((event,index)=>{assert.equal(event.intervalMotion,budgets[index][0]);assert.equal(event.violations,budgets[index][1]);});
 assert.deepEqual(f.nodes().map(node=>[node.time,node.pose.parameters]),baseline.nodes().map(node=>[node.time,node.pose.parameters]));
 assert.deepEqual(f.timeline(),baseline.timeline());
 assert.ok(f.budgetCalls.length>=4,'Both sides of both rejected candidates were exercised.');
});
test('a non-feasibility error during a candidate suffix restores its transaction and escapes unchanged',()=>{
 const failure=new TypeError('broken candidate replay'),f=fixture({times:[0,.25,.5,.75,1,1.25,1.5,2],eventTimes:[0,1,2],
  candidateTime:1,rejectForward:.75,obstacle:true,obstacleEnd:1,minimumAngle:.3,candidates:[.8,1],candidateBackwardError:failure});
 const original=f.events[1].pose,budgets=f.events.map(event=>[event.intervalMotion,event.violations]);
 assert.throws(()=>f.run(),error=>error===failure);
 assert.equal(f.events[1].pose,original);
 f.events.forEach((event,index)=>{assert.equal(event.intervalMotion,budgets[index][0]);assert.equal(event.violations,budgets[index][1]);});
 assert.deepEqual(f.nodes().map(node=>node.time),[0,.25,.5]);assert.ok(!f.forwardCalls.some(values=>values[6]===1));
});

test('a measured canonical rest pose is not rejected merely for lying outside the optimiser search box',()=>{
 const f=fixture({times:[0,1],endAngle:0,bounds:Array.from({length:31},()=>[-.01,.01])});
 const result=f.run();assert.deepEqual(result.frames.map(frame=>frame.time),[0,1]);
 assert.equal(result.candidateSelections.length,0);assert.equal(f.events[0].pose.parameters[1],.8);
});

test('continuous alternatives preserve all six planned wrist parameters before any candidate forward replay',()=>{
 const parameters=[.001,.8,.2,0,0,0,.8,...Array(24).fill(0)];
 const changedWrists=parameters.slice(0,6).map((_,axis)=>{const candidate=[...parameters];candidate[axis]+=1e-6;return candidate;});
 const config={times:[0,.25,.5,.75,1,1.25,1.5,2],eventTimes:[0,1,2],candidateTime:1,
  rejectForward:.75,obstacle:true,obstacleEnd:1,minimumAngle:.3};
 const baseline=fixture(config);let originalError;try{baseline.run();}catch(error){originalError=error;}
 const rejected=fixture({...config,candidates:changedWrists}),originalPose=rejected.events[1].pose;
 assert.throws(()=>rejected.run(),error=>error instanceof rejected.Continuity&&JSON.stringify(error.details)===JSON.stringify(originalError.details)
  &&JSON.stringify(error.context)===JSON.stringify(originalError.context));
 assert.equal(rejected.events[1].pose,originalPose);assert.deepEqual(rejected.timeline(),baseline.timeline());
 assert.deepEqual(rejected.nodes().map(node=>node.pose.parameters),baseline.nodes().map(node=>node.pose.parameters));
 const accepted=fixture({...config,candidates:[...changedWrists,.8]}),result=accepted.run();
 assert.equal(result.candidateSelections.length,1);assert.equal(result.candidateSelections[0].source,'proposal-6');
 assert.deepEqual(accepted.events[1].pose.parameters.slice(0,6),parameters.slice(0,6));
 for(const f of [rejected,accepted])assert.ok(changedWrists.every(candidate=>!f.forwardCalls.some(values=>values.length===candidate.length
  &&values.every((value,index)=>value===candidate[index]))),'A changed wrist must not be tried against a domain whose paired tracks have not been jointly rebuilt.');
});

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
const body=stripTypeScriptTypes(source.slice(start,end));
function fixture(config={}) {
 const times=config.times??[0,.5,1],duration=times.at(-1),endAngle=config.endAngle??.2,solveCalls=[],samples=[];
 const params=(time,angle)=>[time*.001,.8,.2,0,0,0,angle,...Array(24).fill(0)];
 const pose=(values,accepted=true)=>({parameters:[...values],position:new Vector3(...values.slice(0,3)),rotation:new Quaternion(),actualPosition:new Vector3(...values.slice(0,3)),actualRotation:new Quaternion(),yaw:0,
  fingers:[],maxResidualMM:accepted?0:1,wholeCollisionMM:0,armReachMM:0,motionValid:true,jointAngularSpeed:0,wristLinearSpeed:0,wristAngularSpeed:0,
  allRotations:Array.from({length:5},(_,finger)=>Array.from({length:3},(_,joint)=>new Quaternion().setFromAxisAngle(new Vector3(1,0,0),finger===0&&joint===0?values[6]:0)))});
 const events=[{time:0,events:[],occupiedIDs:[],contactIDs:[],pose:pose(params(0,0))},{time:duration,events:[],occupiedIDs:[],contactIDs:[],pose:pose(params(duration,endAngle))}];
 const same=(a,b)=>Math.abs(a-b)<1e-14;
 class Continuity extends Error {constructor(details){super(details.kind);this.name='ContactContinuityError';this.details=details;}}
 const inspect=(frame,interval)=>{
  const angle=2*Math.atan2(Math.abs(frame.fingers[0][0].x),Math.abs(frame.fingers[0][0].w));
  samples.push({time:frame.time,angle,left:interval.left.time,right:interval.right.time});
  const bad=config.invalidFixed&&same(frame.time,duration)||config.obstacle&&frame.time>.55&&frame.time<duration&&angle<.1-1e-12;
  return {failures:bad?['actual test surface intersection']:[],naturalCost:1,wristResidualMM:0,fingerFlexions:[],assessment:{},
   actualPosition:config.omitActual?undefined:config.actualPositionAt?.(frame.time)??frame.position.clone(),
   actualRotation:config.omitActual?undefined:config.actualRotationAt?.(frame.time)??frame.rotation.clone()};
 };
 const domainAt=time=>({time,inspect:()=>({passed:true,addedWitnesses:0})});
 const environment={Vector3,keys:new Map(),fingerAngularSpeed:motion.fingerAngularSpeed,wristMotionContract:motion.wristMotionContract,
  interpolatedAngularTravel:motion.interpolatedAngularTravel,interpolateHandFrame:motion.interpolateHandFrame,
  frameTimes:()=>times,mechanicalContacts:()=>[],handTrajectory:()=>time=>({parameters:params(time,endAngle*time/duration)}),
  contactProblem:()=>({forward:values=>pose(values)}),
  solveContactPose:(_targets,_rotation,_left,_phase,_anchor,scope,initial)=>{
   const time=scope.domain.time,backward=!scope.previous;
   solveCalls.push({time,backward,previous:scope.previous?.parameters,next:scope.next?.parameters});
   if(backward&&config.backwardError)throw config.backwardError;
   const rejected=backward?config.rejectBackward!==undefined&&same(time,config.rejectBackward):config.rejectForward!==undefined&&same(time,config.rejectForward);
   const angle=backward?endAngle:config.forwardAngleAt?.(time)??0;return pose(params(time,angle),!rejected);
  },
  contactPoseAccepted:value=>value.maxResidualMM<.4,postureCost:()=>1,diagnosticPose:value=>({parameters:value.parameters,maxResidualMM:value.maxResidualMM}),
  witnessesChanged:()=>false,wristContinuityViolation:()=>undefined,ContactContinuityError:Continuity,console:{info(){}}};
 const bake=new Function(...Object.keys(environment),body+'\nreturn bakeHandFrames;')(...Object.values(environment));
 const hand={side:'left',rotation:new Quaternion(),upper:new Object3D(),lengths:[.3,.3],digits:Array.from({length:5},(_,i)=>({number:i+1,kinematics:{number:i+1}}))};
 return {run:()=>bake(hand,[],events,duration,{},domainAt,new Map(),[],inspect),solveCalls,samples,events,Continuity};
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

import { createHash } from 'node:crypto';
import { createServer } from 'vite';
import { Vector3 } from 'three';

const digest = value => createHash('sha256').update(value).digest('hex');
/** Reuse the current contact solver to produce explicitly unaccepted whole-piece marker poses. */
export async function prepareEndpointPreview(scene, performer, label) {
const server = await createServer({logLevel:'silent',server:{middlewareMode:true,ws:false,hmr:false,watch:null},appType:'custom'});
try {
  const music = await server.ssrLoadModule('/src/music.ts');
  const motion = await server.ssrLoadModule('/src/scene/motion.ts');
  const contact = await server.ssrLoadModule('/src/scene/handContact.ts');
  const piece = music.pieces[0];
  const { hands, missing } = motion.readHandBindings(scene,piece.notes);
  if (missing.length) throw new Error('Missing rig: '+missing.join(', '));
  contact.calibrateHandSurfaces(scene,hands);
  const gates=motion.prepareKeyMotion(piece.notes);
  const notes=new Map(piece.notes.map(note=>[motion.noteIdentity(note),note]));
  const result={kind:'diagnostic-marker-endpoints',performer,label,performance:digest(JSON.stringify(piece.notes)),geometry:digest(JSON.stringify(motion.pianoGeometry)),duration:piece.duration,hands:[],maxMarkerResidualMM:0,failedMarkerEndpoints:0,solvedEndpoints:0};
  const X=new Vector3(1,0,0),Y=new Vector3(0,1,0);
  for (const hand of hands) {
    const fingers=hand.digits.map(digit=>{
      const points=digit.bones.map(bone=>bone.getWorldPosition(new Vector3()));
      const proximal=points[1].clone().sub(points[0]).normalize(),middle=points[2].clone().sub(points[1]).normalize();
      const distal=Y.clone().applyQuaternion(digit.bones[2].getWorldQuaternion(digit.bones[2].quaternion.clone()));
      const straighten=(a,b,bone)=>Math.max(0,-Math.atan2(a.clone().cross(b).dot(X.clone().applyQuaternion(bone.getWorldQuaternion(bone.quaternion.clone()))),a.dot(b)));
      return {number:digit.number,hingeMax:[straighten(proximal,middle,digit.bones[1]),straighten(middle,distal,digit.bones[2])],
        positions:digit.bones.map(bone=>bone.position.clone()),rotations:digit.bones.map(bone=>bone.quaternion.clone()),scales:digit.bones.map(bone=>bone.scale.clone()),pad:digit.padLocal.clone(),normal:digit.normalLocal.clone()};
    });
    const restPosition=hand.wrist.getWorldPosition(new Vector3());
    const rest={time:0,position:restPosition.toArray(),rotation:hand.rotation.toArray(),fingers:fingers.map(f=>f.rotations.map(q=>q.toArray()))};
    const frames=[rest],cache=new Map();
    let initial={parameters:[...restPosition.toArray(),0,0,0,...Array(25).fill(0)]};
    const events=motion.handMechanicalEvents(piece.notes,hand.side,gates);
    let count=0;
    for(const event of events) {
      if(event.time<=0||event.time>=piece.duration) continue;
      const byFinger=new Map();
      for(const id of [...event.occupiedIDs,...event.contactIDs]) {
        const note=notes.get(id);
        if(note&&!byFinger.has(note.finger)) byFinger.set(note.finger,note);
      }
      const targets=[...byFinger.values()].sort((a,b)=>a.finger-b.finger).map(note=>{
        const key=motion.keys.get(note.midi);
        return {finger:fingers[note.finger-1],key,x:key.x,depth:motion.keyDepression(note,event.time,gates.get(motion.noteIdentity(note)))};
      });
      if(!targets.length)continue;
      const signature=targets.map(t=>[t.finger.number,t.key.midi,t.depth.toFixed(5)].join(':')).join(',');
      let pose=cache.get(signature);
      if(!pose) {
        pose=contact.solveContactPose(targets,hand.rotation,hand.side==='left',1,undefined,{skinSupport:false,continuation:true},initial,fingers,{origin:hand.upper.getWorldPosition(new Vector3()),lengths:hand.lengths});
        if(!Number.isFinite(pose.maxResidualMM)||!pose.position.toArray().every(Number.isFinite)||!pose.allRotations.flat().every(q=>q.toArray().every(Number.isFinite))) throw new Error('Nonfinite pose at '+event.time);
        cache.set(signature,pose);
        result.solvedEndpoints++;
        result.maxMarkerResidualMM=Math.max(result.maxMarkerResidualMM,pose.maxResidualMM);
        if(pose.maxResidualMM>.5)result.failedMarkerEndpoints++;
      }
      initial=pose;
      frames.push({time:event.time,position:pose.position.toArray(),rotation:pose.rotation.toArray(),fingers:pose.allRotations.map(digit=>digit.map(q=>q.toArray()))});
      if(++count%50===0)console.log(hand.side,count,'/',events.length,'unique',cache.size,'worst mm',result.maxMarkerResidualMM.toFixed(2));
    }
    frames.push({...rest,time:piece.duration});
    result.hands.push({side:hand.side,frames});
  }

  console.log(JSON.stringify({kind:result.kind,performer:result.performer,frames:result.hands.map(h=>[h.side,h.frames.length]),solvedEndpoints:result.solvedEndpoints,maxMarkerResidualMM:result.maxMarkerResidualMM,failedMarkerEndpoints:result.failedMarkerEndpoints}));
  return result;
} finally {await server.close();}
}

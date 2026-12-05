import { Object3D, Quaternion, Vector3, MathUtils, type SkinnedMesh } from 'three';
import { aim, worldRotation, solveTwoLink, pianoGeometry } from './motion.ts';

/** Mechanical travel about the exact MIDI controller timestamp; all visible pedal consumers share this. */
export function pedalDepth(events: readonly { time: number; value: number }[], seconds: number): number {
  if (!Number.isFinite(seconds)) return 0;
  let before = 0;
  for (let index = 0; index < events.length; index++) {
    const event = events[index];
    // Share the interval between successive controller changes: a rapid re-pedal must not jump.
    const start = Math.max(event.time - 0.04,
      index ? (events[index - 1].time + event.time) / 2 : -Infinity);
    const end = Math.min(event.time + 0.03,
      events[index + 1] ? (event.time + events[index + 1].time) / 2 : Infinity);
    if (seconds < start) return before;
    if (seconds < end) {
      const t = MathUtils.clamp((seconds - start) / (end - start), 0, 1);
      return MathUtils.lerp(before, event.value, t * t * (3 - 2 * t));
    }
    before = event.value;
  }
  return before;
}
const position = (node: Object3D) => node.getWorldPosition(new Vector3());

/** Ground the actual shoe surface and keep its forefoot on the rotating pedal without changing bone lengths. */
export class LowerBodyMotion {
  private legs: { thigh: Object3D; shin: Object3D; foot: Object3D; lengths: [number, number]; restPosition: Vector3; rotation: Quaternion }[];
  private heel?: Object3D;
  private contact?: Object3D;
  private span = 0;
  private rightSurface: Vector3[] = [];
  private padOffset = new Vector3();
  private floorClearance = .001;
  readonly ready: boolean;
  constructor(private root: Object3D) {
    root.updateMatrixWorld(true);
    this.legs = ['l', 'r'].flatMap((suffix) => {
      const thigh = root.getObjectByName('thigh_' + suffix), shin = root.getObjectByName('shin_' + suffix), foot = root.getObjectByName('foot_' + suffix);
      if (!thigh || !shin || !foot) return [];
      return [{ thigh, shin, foot, lengths: [position(thigh).distanceTo(position(shin)), position(shin).distanceTo(position(foot))] as [number, number],
        restPosition: position(foot), rotation: foot.getWorldQuaternion(new Quaternion()) }];
    });
    this.heel = root.getObjectByName('heel_r');
    this.contact = root.getObjectByName('pedal_contact_r');
    this.ready = this.legs.length === 2 && !!this.heel && !!this.contact;
    if (!this.ready) return;
    const [left, right] = this.legs;
    let lowest = Infinity;
    const rightOrigin = position(right.foot);
    root.traverse((node) => {
      const mesh = node as SkinnedMesh;
      if (!mesh.isSkinnedMesh) return;
      const leftBone = mesh.skeleton.bones.findIndex((candidate) => candidate === left.foot);
      const rightBone = mesh.skeleton.bones.findIndex((candidate) => candidate === right.foot);
      if (leftBone < 0 && rightBone < 0) return;
      mesh.skeleton.update();
      const attributes = mesh.geometry.attributes, vertex = new Vector3();
      for (let index = 0; index < attributes.position.count; index++) {
        let leftWeight = 0, rightWeight = 0;
        for (let channel = 0; channel < 4; channel++) {
          const bone = attributes.skinIndex.getComponent(index, channel);
          const weight = attributes.skinWeight.getComponent(index, channel);
          if (bone === leftBone) leftWeight += weight;
          if (bone === rightBone) rightWeight += weight;
        }
        if (Math.max(leftWeight, rightWeight) < .999) continue;
        mesh.getVertexPosition(index, vertex).applyMatrix4(mesh.matrixWorld);
        if (leftWeight >= .999) lowest = Math.min(lowest, vertex.y);
        if (rightWeight >= .999) this.rightSurface.push(vertex.clone().sub(rightOrigin));
      }
    });
    if (!Number.isFinite(lowest) || !this.rightSurface.length) throw new Error('The authored shoes have no usable rigid contact surfaces.');
    left.restPosition.y += this.floorClearance - lowest;
    const heel = position(this.heel!), pad = position(this.contact!);
    this.padOffset.copy(pad).sub(rightOrigin);
    this.span = pad.distanceTo(heel);
    const pedal = pianoGeometry.sustain.contactRest;
    const rise = pedal[1] - this.floorClearance;
    if (this.span <= rise) throw new Error('The authored foot cannot reach the pedal with its heel grounded.');
  }
  pose(depth: number) {
    if (!this.ready) return;
    const left = this.legs[0];
    this.solveLeg(left, left.restPosition, left.rotation, -1);
    const pedal = pianoGeometry.sustain;
    const angle = pedal.maxAngle * MathUtils.clamp(depth, 0, 1);
    const dy = pedal.contactRest[1] - pedal.pivot[1], dz = pedal.contactRest[2] - pedal.pivot[2];
    const planeY = pedal.pivot[1] + dy * Math.cos(angle) - dz * Math.sin(angle);
    const planeZ = pedal.pivot[2] + dy * Math.sin(angle) + dz * Math.cos(angle);
    // Keep the visible forefoot on the finite pedal contact, while the rounded heel rolls naturally.
    // Fixing an interior heel marker in XZ would slide the forefoot backwards into the pedal leaf.
    const sample = (pitch: number) => {
      const cosine = Math.cos(pitch), sine = Math.sin(pitch);
      let minimumY = Infinity;
      for (const vertex of this.rightSurface)
        minimumY = Math.min(minimumY, vertex.y * cosine - vertex.z * sine);
      const ankleY = planeY - (this.padOffset.y * cosine - this.padOffset.z * sine);
      const ankleZ = planeZ - (this.padOffset.y * sine + this.padOffset.z * cosine);
      return { ankleY, ankleZ, residual: ankleY + minimumY - this.floorClearance };
    };
    let low = 0, high = Math.PI / 3;
    if (sample(low).residual < 0 || sample(high).residual > 0)
      throw new Error('The authored shoe cannot contact this pedal with its sole grounded.');
    for (let iteration = 0; iteration < 24; iteration++) {
      const middle = (low + high) / 2;
      if (sample(middle).residual > 0) low = middle; else high = middle;
    }
    const pitch = (low + high) / 2, solution = sample(pitch);
    const turn = new Quaternion().setFromAxisAngle(new Vector3(1, 0, 0), pitch);
    const right = this.legs[1];
    const rotation = turn.clone().multiply(right.rotation);
    const ankle = new Vector3(pedal.contactRest[0] - this.padOffset.x, solution.ankleY, solution.ankleZ);
    this.solveLeg(right, ankle, rotation, 1);
    this.root.updateMatrixWorld(true);
  }
  private solveLeg(leg: typeof this.legs[number], ankle: Vector3, rotation: Quaternion, side: number) {
    const hip = position(leg.thigh);
    const knee = solveTwoLink(hip, ankle, new Vector3(side * 0.17, 0.55, 0.11), ...leg.lengths);
    aim(leg.thigh, leg.shin, knee.joint);
    aim(leg.shin, leg.foot, knee.end);
    worldRotation(leg.foot, rotation);
  }
  measure() {
    if (!this.ready) return { ready: false };
    return { ready: true, heel: position(this.heel!).toArray(), contact: position(this.contact!).toArray(), span: this.span };
  }
}

import { MathUtils, Object3D, Quaternion, Vector3, type Mesh } from 'three';
import geometry from '../../public/assets/r1/piano-geometry.json' with { type: 'json' };
import { noteRelease, noteSoundOff, type NoteEvent, type Piece } from '../music.ts';

const keys = new Map(geometry.keys.map((key) => [key.midi, key]));
const clamp = MathUtils.clamp;
const smooth = (x: number) => {
  const u = clamp(x, 0, 1);
  return clamp(u * u * u * (u * (u * 6 - 15) + 10), 0, 1);
};

export const expressionLimits = Object.freeze({
  pelvisRise: .0012, spinePitch: .008, chestPitch: .018, chestRoll: .007,
  neckAngle: .12, headAngle: .40, eyeAngle: .32, brow: .12, jaw: .06,
});

interface FocusPoint {
  time: number;
  position: readonly [number, number, number];
  velocity: number;
  noteIDs: readonly string[];
}
export interface ExpressionCue {
  kind: 'entrance' | 'melody-gap' | 'tempo-change' | 'dynamic-change';
  start: number; peak: number; end: number; amount: number;
  noteIDs: readonly string[];
  tempoIndex?: number;
}
interface Blink {
  start: number; closed: number; reopen: number; end: number; cueIndex: number;
}
export interface ExpressionPlan {
  interpretation: 'derived-performance-expression';
  duration: number; firstOnset: number; tailStart: number;
  focus: readonly FocusPoint[];
  cues: readonly ExpressionCue[];
  blinks: readonly Blink[];
  ignoredNoteIDs: readonly string[];
}
export interface ExpressionFrame {
  focus: readonly [number, number, number] | undefined;
  attention: number; energy: number; breath: number; tempoChange: number;
  pelvisRise: number; spinePitch: number; chestPitch: number; chestRoll: number;
  blink: number; brow: number; jaw: number;
}

/** The native gate, not the shorter pedal-assisted finger transfer, defines a melodic gap. */
function nativeEnd(note: NoteEvent) {
  return Number.isFinite(note.nativeTime) && Number.isFinite(note.nativeRelease)
    ? note.time + Math.max(0, note.nativeRelease! - note.nativeTime!)
    : noteRelease(note);
}

/**
 * Visual interpretation of the existing performance, never an added MusicXML phrase fact.
 * One onset group gives one expression target, so a four-note chord is not four body impulses.
 */
export function prepareExpression(piece: Piece): ExpressionPlan {
  const notes = piece.notes.filter((note) =>
    Number.isFinite(note.time) && note.time >= 0 && Number.isFinite(note.velocity) &&
    Number.isFinite(nativeEnd(note)) && Number.isFinite(noteSoundOff(note)) && keys.has(note.midi))
    .toSorted((a, b) => a.time - b.time || a.id.localeCompare(b.id));
  const accepted = new Set(notes.map((note) => note.id));
  const groups: NoteEvent[][] = [];
  for (const note of notes) {
    const previous = groups.at(-1);
    if (previous && Math.abs(previous[0].time - note.time) < 1e-6) previous.push(note);
    else groups.push([note]);
  }
  // This arrangement uses the highest staff-one note as a melody heuristic, not a source annotation.
  // Playing-hand changes do not change that role; hand is a fallback only without staff metadata.
  const hasStaffMetadata = notes.some((note) => Number.isInteger(note.staff) && (note.staff ?? 0) > 0);
  const isUpper = (note: NoteEvent) => hasStaffMetadata ? note.staff === 1 : note.hand === 'right';
  const melody = groups.flatMap((group) => {
    const upper = group.filter(isUpper);
    return upper.length ? [upper.reduce((a, b) => a.midi >= b.midi ? a : b)] : [];
  });
  const focus = groups.map((group): FocusPoint => {
    const upper = group.filter(isUpper);
    const sustainedMelody = melody.findLast((note) => note.time <= group[0].time && nativeEnd(note) > group[0].time);
    const selected = upper.length ? [upper.reduce((a, b) => a.midi >= b.midi ? a : b)]
      : sustainedMelody ? [sustainedMelody] : group;
    const position: [number, number, number] = [0, 0, 0];
    for (const note of selected) {
      const contact = keys.get(note.midi)!.contactRest;
      position.forEach((_, axis) => { position[axis] += contact[axis] / selected.length; });
    }
    return {
      time: Math.max(0, group[0].time - .42), position,
      velocity: clamp(group.reduce((sum, note) => sum + note.velocity, 0) / group.length, 0, 1),
      noteIDs: selected.map((note) => note.id),
    };
  });
  // Zero-time onsets can share the same anticipation point; retain the last complete target.
  const uniqueFocus = focus.filter((point, index) => focus[index + 1]?.time !== point.time);
  const duration = Math.max(0, Number.isFinite(piece.duration) ? piece.duration : 0);
  const firstOnset = notes[0]?.time ?? 0;
  const lastSound = notes.reduce((end, note) => Math.max(end, noteSoundOff(note)), 0);
  const tailStart = Math.max(0, Math.min(lastSound, duration - .4));
  const cues: ExpressionCue[] = [];
  if (notes.length) {
    const start = Math.max(0, firstOnset - .75);
    cues.push({
      kind: 'entrance', start, peak: Math.max(start + .01, firstOnset - .08),
      end: firstOnset + 1.6, amount: .7, noteIDs: groups[0].map((note) => note.id),
    });
  }
  let previousMelodyEnd = -Infinity;
  let previousMelody: NoteEvent | undefined;
  for (const note of melody) {
    if (previousMelody && note.time - previousMelodyEnd >= .6) {
      cues.push({
        kind: 'melody-gap', start: Math.max(previousMelodyEnd, note.time - 1.15),
        peak: note.time - .08, end: note.time + 1.5,
        amount: clamp((note.time - previousMelodyEnd) / 2.5, .3, .85),
        noteIDs: [previousMelody.id, note.id],
      });
    }
    if (nativeEnd(note) >= previousMelodyEnd) previousMelody = note;
    previousMelodyEnd = Math.max(previousMelodyEnd, nativeEnd(note));
  }
  let previousTempo = Number.isFinite(piece.bpm) && piece.bpm > 0 ? piece.bpm : 72;
  piece.tempos.forEach((tempo, tempoIndex) => {
    if (!Number.isFinite(tempo.time) || !Number.isFinite(tempo.bpm) || tempo.bpm <= 0) return;
    const destination = tempo.endBPM ?? tempo.bpm;
    if (!Number.isFinite(destination) || destination <= 0) return;
    const amount = clamp((destination - previousTempo) / previousTempo, -1, 1);
    const endTime = Number.isFinite(tempo.endTime) ? Math.max(tempo.time, tempo.endTime!) : tempo.time;
    if (Math.abs(amount) >= .015) cues.push({
      kind: 'tempo-change', start: Math.max(0, tempo.time - .35),
      peak: endTime + .35, end: endTime + 2,
      amount, noteIDs: [], tempoIndex,
    });
    previousTempo = destination;
  });
  let lastDynamicCue = -Infinity;
  for (let index = 1; index < uniqueFocus.length; index++) {
    const current = uniqueFocus[index], previous = uniqueFocus[index - 1];
    const amount = current.velocity - previous.velocity;
    if (Math.abs(amount) < .10 || current.time - lastDynamicCue < 2) continue;
    const onset = current.time + .42;
    cues.push({
      kind: 'dynamic-change', start: Math.max(0, onset - .55), peak: onset + .25,
      end: onset + 1.8, amount, noteIDs: [...previous.noteIDs, ...current.noteIDs],
    });
    lastDynamicCue = current.time;
  }
  cues.sort((a, b) => a.start - b.start || a.peak - b.peak);
  const attacks = [0, ...groups.map((group) => group[0].time), duration];
  const blinks: Blink[] = [];
  // Blinks use actual attack-free intervals inside a musical transition; no recurring timer.
  cues.forEach((cue, cueIndex) => {
    if (cue.kind === 'dynamic-change' && cue.amount > 0) return;
    let best: { center: number; length: number } | undefined;
    for (let index = 1; index < attacks.length; index++) {
      const start = Math.max(attacks[index - 1] + .13, cue.start);
      const end = Math.min(attacks[index] - .13, cue.end, duration);
      if (end - start < .24) continue;
      const center = (start + end) / 2;
      if (center - (blinks.at(-1)?.start ?? -Infinity) < 2.8) continue;
      if (!best || end - start > best.length) best = { center, length: end - start };
    }
    if (best) {
      const start = best.center - .10;
      blinks.push({ start, closed: start + .055, reopen: start + .08, end: start + .20, cueIndex });
    }
  });
  return {
    interpretation: 'derived-performance-expression', duration, firstOnset, tailStart,
    focus: uniqueFocus, cues, blinks,
    ignoredNoteIDs: piece.notes.filter((note) => !accepted.has(note.id)).map((note) => note.id),
  };
}

function envelope(time: number, start: number, peak: number, end: number) {
  if (time <= start || time >= end) return 0;
  return time <= peak ? smooth((time - start) / Math.max(.001, peak - start))
    : 1 - smooth((time - peak) / Math.max(.001, end - peak));
}

function focusAt(points: readonly FocusPoint[], time: number) {
  let high = points.length, low = 0;
  while (low < high) {
    const mid = (low + high) >>> 1;
    if (points[mid].time <= time) low = mid + 1; else high = mid;
  }
  const a = points[Math.max(0, low - 1)], b = points[Math.min(points.length - 1, low)];
  if (!a || !b) return undefined;
  const u = a === b ? 0 : smooth((time - a.time) / Math.max(.001, b.time - a.time));
  return {
    position: a.position.map((value, axis) => MathUtils.lerp(value, b.position[axis], u)) as [number, number, number],
    velocity: MathUtils.lerp(a.velocity, b.velocity, u),
  };
}

export function sampleExpression(plan: ExpressionPlan, time: number): ExpressionFrame {
  const empty: ExpressionFrame = {
    focus: undefined, attention: 0, energy: 0, breath: 0, tempoChange: 0,
    pelvisRise: 0, spinePitch: 0, chestPitch: 0, chestRoll: 0, blink: 0, brow: 0, jaw: 0,
  };
  if (!Number.isFinite(time) || time < 0 || time > plan.duration || !plan.focus.length) return empty;
  const focus = focusAt(plan.focus, time)!;
  const entranceStart = Math.max(0, plan.firstOnset - .75);
  const attention = smooth((time - entranceStart) / Math.max(.001, plan.firstOnset - entranceStart))
    * (1 - smooth((time - plan.tailStart) / Math.max(.001, plan.duration - plan.tailStart)));
  let breath = 0, tempoChange = 0, dynamicChange = 0;
  for (const cue of plan.cues) {
    const value = envelope(time, cue.start, cue.peak, cue.end);
    if (cue.kind === 'entrance' || cue.kind === 'melody-gap') breath = Math.max(breath, value * cue.amount);
    else if (cue.kind === 'tempo-change') {
      tempoChange += value * cue.amount;
      if (cue.amount < 0) breath = Math.max(breath, value * Math.min(.45, -cue.amount * 2));
    } else dynamicChange += value * cue.amount;
  }
  breath = clamp(breath, 0, 1) * attention;
  tempoChange = clamp(tempoChange, -1, 1) * attention;
  const energy = clamp(focus.velocity + dynamicChange * .12 + tempoChange * .08, 0, 1) * attention;
  const activeBlink = plan.blinks.find((blink) => blink.start <= time && time < blink.end);
  const blink = activeBlink ? time <= activeBlink.closed
    ? smooth((time - activeBlink.start) / (activeBlink.closed - activeBlink.start))
    : time < activeBlink.reopen ? 1
      : 1 - smooth((time - activeBlink.reopen) / (activeBlink.end - activeBlink.reopen)) : 0;
  return {
    focus: focus.position, attention, energy, breath, tempoChange,
    pelvisRise: breath * expressionLimits.pelvisRise,
    spinePitch: clamp(breath * .006 - energy * .004, -expressionLimits.spinePitch, expressionLimits.spinePitch),
    chestPitch: clamp(breath * .014 - energy * .008 - tempoChange * .003,
      -expressionLimits.chestPitch, expressionLimits.chestPitch),
    chestRoll: clamp(focus.position[0] * energy * .015, -expressionLimits.chestRoll, expressionLimits.chestRoll),
    blink: blink * attention,
    brow: clamp(energy * .075 + Math.max(0, dynamicChange) * .07 * attention, 0, expressionLimits.brow),
    jaw: clamp(breath * .045 + Math.max(0, -tempoChange) * .012, 0, expressionLimits.jaw),
  };
}

/**
 * Assembly contract: rest reset → pose(time) → torso reach solve → look(time) → arm IK.
 * No hand/arm/leg transform, bone scale, key gate, or performance event is edited here.
 */
export class ExpressionMotion {
  readonly plan: ExpressionPlan;
  private readonly root: Object3D;
  private readonly pelvis?: Object3D;
  private readonly spine?: Object3D;
  private readonly chest?: Object3D;
  private readonly neck?: Object3D;
  private readonly head?: Object3D;
  private readonly eyes: Object3D[];
  private readonly faces: Mesh[] = [];
  private readonly rest = new Map<Object3D, Quaternion>();
  private readonly forwards = new Map<Object3D, Vector3>();
  private readonly pelvisY: number;

  constructor(root: Object3D, piece: Piece) {
    this.root = root;
    this.plan = prepareExpression(piece);
    this.pelvis = root.getObjectByName('pelvis');
    this.spine = root.getObjectByName('spine');
    this.chest = root.getObjectByName('chest');
    this.neck = root.getObjectByName('neck');
    this.head = root.getObjectByName('head');
    this.eyes = ['eye_l', 'eye_r'].flatMap((name) => root.getObjectByName(name) ?? []);
    this.pelvisY = this.pelvis?.position.y ?? 0;
    for (const node of [this.spine, this.chest, this.neck, this.head, ...this.eyes])
      if (node) this.rest.set(node, node.quaternion.clone().normalize());
    root.traverse((node) => {
      const mesh = node as Mesh;
      if (mesh.isMesh && mesh.morphTargetDictionary && mesh.morphTargetInfluences) this.faces.push(mesh);
    });
    root.updateMatrixWorld(true);
    // The exported eye bone +Y is the optical forward axis. Derive head/neck axes from it.
    if (this.eyes.length) {
      const forward = new Vector3();
      for (const eye of this.eyes)
        forward.add(new Vector3(0, 1, 0).applyQuaternion(eye.getWorldQuaternion(new Quaternion())));
      forward.normalize();
      for (const node of [this.neck, this.head])
        if (node) this.forwards.set(node,
          forward.clone().applyQuaternion(node.getWorldQuaternion(new Quaternion()).invert()));
      for (const eye of this.eyes) this.forwards.set(eye, new Vector3(0, 1, 0));
    }
  }

  pose(time: number) {
    const frame = sampleExpression(this.plan, time);
    if (this.pelvis) this.pelvis.position.y = this.pelvisY + frame.pelvisRise;
    if (this.spine) {
      this.spine.quaternion.copy(this.rest.get(this.spine)!);
      this.spine.rotateX(frame.spinePitch);
    }
    if (this.chest) {
      this.chest.quaternion.copy(this.rest.get(this.chest)!);
      this.chest.rotateX(frame.chestPitch);
      this.chest.rotateZ(frame.chestRoll);
    }
    for (const mesh of this.faces) {
      const values: Record<string, number> = {
        blink_l: frame.blink, blink_r: frame.blink, brow_up: frame.brow, jaw_open: frame.jaw,
      };
      for (const [name, value] of Object.entries(values)) {
        const index = mesh.morphTargetDictionary![name];
        if (index !== undefined) mesh.morphTargetInfluences![index] = value;
      }
    }
  }

  look(time: number) {
    const frame = sampleExpression(this.plan, time);
    for (const node of [this.neck, this.head, ...this.eyes])
      if (node) node.quaternion.copy(this.rest.get(node)!);
    this.root.updateMatrixWorld(true);
    if (!frame.focus || frame.attention === 0 || !this.eyes.length) return;
    const target = new Vector3(...frame.focus);
    const origin = () => this.eyes.reduce((sum, eye) =>
      sum.add(eye.getWorldPosition(new Vector3())), new Vector3()).divideScalar(this.eyes.length);
    this.aim(this.neck, target, origin(), .28 * frame.attention, expressionLimits.neckAngle * frame.attention);
    this.aim(this.head, target, origin(), .8 * frame.attention, expressionLimits.headAngle * frame.attention);
    for (const eye of this.eyes)
      this.aim(eye, target, eye.getWorldPosition(new Vector3()), frame.attention, expressionLimits.eyeAngle * frame.attention);
  }

  private aim(node: Object3D | undefined, target: Vector3, origin: Vector3, share: number, limit: number) {
    if (!node || !this.forwards.has(node)) return;
    const direction = target.clone().sub(origin);
    if (direction.lengthSq() < 1e-10) return;
    const world = node.getWorldQuaternion(new Quaternion()).normalize();
    const forward = this.forwards.get(node)!.clone().applyQuaternion(world).normalize();
    const rotation = new Quaternion().setFromUnitVectors(forward, direction.normalize());
    const angle = rotation.angleTo(new Quaternion());
    if (angle < 1e-8) return;
    const correction = new Quaternion().slerp(rotation, Math.min(share, limit / angle));
    const parent = node.parent?.getWorldQuaternion(new Quaternion()).normalize() ?? new Quaternion();
    node.quaternion.copy(parent.invert().multiply(correction).multiply(world)).normalize();
    node.updateWorldMatrix(false, true);
  }
}

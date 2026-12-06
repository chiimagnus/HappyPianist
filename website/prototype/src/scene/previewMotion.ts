import { Quaternion, Vector3, type Object3D } from 'three';
import type { Piece } from '../music.ts';
import { ExpressionMotion } from './expression.ts';
import { handFrameInterval, handMechanicalEvents, interpolateHandFrame, pianoGeometry, poseUpperBody, readHandBindings, type HandFrame, type PreparedRecital } from './motion.ts';

type Frame = Pick<PreparedRecital['hands'][number]['frames'][number], 'time' | 'position' | 'rotation' | 'fingers'>;
export interface EndpointPreview {
  kind: 'diagnostic-marker-endpoints';
  performer: string;
  label: string;
  performance: string;
  geometry: string;
  duration: number;
  hands: { side: 'left' | 'right'; frames: Frame[] }[];
  solvedEndpoints: number;
  failedMarkerEndpoints: number;
  maxMarkerResidualMM: number;
}

export async function validateEndpointPreview(data: EndpointPreview, piece: Piece, performer: string) {
  const digest = async (value: unknown) => Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',
    new TextEncoder().encode(JSON.stringify(value)))), b => b.toString(16).padStart(2, '0')).join('');
  const vector = (v: unknown, n: number): v is number[] => Array.isArray(v) && v.length === n && v.every(Number.isFinite);
  const quaternion = (v: unknown) => vector(v, 4) && Math.abs(v.reduce((sum, x) => sum + x*x, 0)-1) < .001;
  if (data?.kind !== 'diagnostic-marker-endpoints' || data.performer !== performer || !data.label
    || data.duration !== piece.duration || data.performance !== await digest(piece.notes)
    || data.geometry !== await digest(pianoGeometry) || !Array.isArray(data.hands) || data.hands.length !== 2
    || !Number.isSafeInteger(data.solvedEndpoints) || data.solvedEndpoints <= 0
    || !Number.isSafeInteger(data.failedMarkerEndpoints) || data.failedMarkerEndpoints < 0
    || data.failedMarkerEndpoints > data.solvedEndpoints || !Number.isFinite(data.maxMarkerResidualMM) || data.maxMarkerResidualMM < 0)
    throw new Error('实验动作与当前人物、曲谱或钢琴不匹配。');
  for (const side of ['left', 'right'] as const) {
    const frames = data.hands.find(hand => hand.side === side)?.frames;
    if (!Array.isArray(frames) || frames.length < 2 || frames[0].time !== 0 || frames.at(-1)!.time !== piece.duration)
      throw new Error('实验动作缺少完整时间范围。');
    const times = new Set(frames.map(frame => frame.time));
    if (handMechanicalEvents(piece.notes, side).some(event => event.time > 0 && event.time < piece.duration && !times.has(event.time)))
      throw new Error('实验动作遗漏演奏事件。');
    for (const [i, frame] of frames.entries()) {
      if (!Number.isFinite(frame.time) || (i > 0 && frame.time <= frames[i-1].time)
        || !vector(frame.position, 3) || !quaternion(frame.rotation)
        || !Array.isArray(frame.fingers) || frame.fingers.length !== 5
        || frame.fingers.some(digit => !Array.isArray(digit) || digit.length !== 3 || !digit.every(quaternion)))
        throw new Error('实验动作包含无效姿态。');
    }
  }
}

/** Only developer endpoint interpolation. It contains no measured skin/contact witnesses. */
export class EndpointPreviewMotion {
  private readonly hands;
  private readonly rest = new Map<Object3D, { q: Quaternion; p: Vector3 }>();
  private readonly expression;
  readonly missing: string[];

  constructor(private readonly root: Object3D, piece: Piece, data: EndpointPreview) {
    root.updateMatrixWorld(true);
    root.traverse(node => this.rest.set(node, { q: node.quaternion.clone(), p: node.position.clone() }));
    this.expression = new ExpressionMotion(root, piece);
    const bindings = readHandBindings(root, [...piece.notes]);
    this.hands = bindings.hands;
    this.missing = bindings.missing;
    for (const hand of this.hands) {
      const frames = data.hands.find(entry => entry.side === hand.side)!.frames;
      hand.frames = frames.map((frame): HandFrame => ({
        time: frame.time, position: new Vector3().fromArray(frame.position), rotation: new Quaternion().fromArray(frame.rotation),
        fingers: frame.fingers.map(digit => digit.map(q => new Quaternion().fromArray(q))), contacts: [null, null, null, null, null],
      }));
    }
  }

  pose(time: number) {
    if (!Number.isFinite(time)) return;
    const wrists = this.hands.map(hand => interpolateHandFrame(handFrameInterval(hand.frames, time), time));
    poseUpperBody(this.root, this.hands, wrists, this.rest, this.expression, time);
    this.hands.forEach((hand, index) => {
      for (const digit of hand.digits) for (let joint = 0; joint < 3; joint++)
        digit.bones[joint].quaternion.copy(wrists[index].fingers[digit.number-1][joint]);
    });
    this.root.updateMatrixWorld(true);
  }
}

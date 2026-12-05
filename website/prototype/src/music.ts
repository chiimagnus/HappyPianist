export type Mode = 'listen' | 'learn' | 'create';
export type Hand = 'left' | 'right';

export interface NoteEvent {
  id: string;
  midi: number;
  time: number;
  duration: number;
  velocity: number;
  hand: Hand;
}

export interface PerformanceClock {
  time: number;
  wallTime: number;
  playing: boolean;
  userNotes: Array<{ midi: number; startedAt: number }>;
  responseNotes: NoteEvent[];
  phase: 'idle' | 'your-turn' | 'responding';
}

export interface Piece {
  id: string;
  title: string;
  subtitle: string;
  composer: string;
  bpm: number;
  key: string;
  duration: number;
  notes: readonly NoteEvent[];
}

type MelodyBar = readonly (readonly [number, number])[];

// 原创短篇，不冒充商业录音或作曲家的正式曲谱。每个声部共享这份演奏事件。
function compose(
  id: string, title: string, subtitle: string, bpm: number, key: string,
  chords: readonly (readonly [number, number, number])[], melody: readonly MelodyBar[],
): Piece {
  const beat = 60 / bpm;
  const notes: NoteEvent[] = [];
  const add = (midi: number, start: number, length: number, velocity: number, hand: Hand) => {
    notes.push({ id: `${id}-${notes.length}`, midi, time: start * beat,
      duration: length * beat, velocity, hand });
  };
  for (let bar = 0; bar < melody.length; bar += 1) {
    const chord = chords[bar % chords.length];
    const start = bar * 4;
    const phrase = Math.sin((bar % 4) / 4 * Math.PI);
    add(chord[0] - 12, start, 2.8, 0.42, 'left');
    [0, 1, 2, 1].forEach((degree, index) => {
      add(chord[degree], start + index + 0.025, 1.35, 0.34 + phrase * 0.06, 'left');
    });
    let offset = 0;
    melody[bar].forEach(([pitch, length], index) => {
      if (pitch > 0) add(pitch, start + offset, length * 0.91,
        0.60 + phrase * 0.13 + (index === 0 ? 0.04 : 0), 'right');
      offset += length;
    });
  }
  const end = melody.length * 4;
  const final = chords[0];
  [final[0] - 12, final[0], final[1], final[2]].forEach((pitch, index) =>
    add(pitch, end + index * 0.045, 3.4, 0.38, 'left'));
  add(final[0] + 12, end + 0.04, 3.5, 0.56, 'right');
  notes.sort((a, b) => a.time - b.time || a.midi - b.midi);
  return { id, title, subtitle, bpm, key, composer: 'HappyPianist · 原创示范',
    duration: (end + 4.4) * beat, notes };
}

export const pieces: readonly Piece[] = [
  compose('stillwater', '静水', 'Stillwater', 68, 'C 大调',
    [[48, 55, 64], [45, 52, 60], [41, 48, 57], [43, 50, 59]], [
      [[76, 1.5], [74, 0.5], [72, 1], [67, 1]],
      [[69, 1], [72, 1], [76, 2]],
      [[77, 1.5], [76, 0.5], [72, 1], [69, 1]],
      [[71, 1], [74, 1], [79, 1], [74, 1]],
      [[76, 0.5], [79, 0.5], [84, 2], [79, 1]],
      [[81, 1], [76, 1], [72, 2]],
      [[77, 1], [76, 0.5], [74, 0.5], [72, 1], [69, 1]],
      [[71, 1], [74, 1], [72, 2]],
      [[79, 1.5], [76, 0.5], [74, 1], [72, 1]],
      [[76, 1], [72, 1], [69, 2]],
      [[69, 0.5], [72, 0.5], [77, 1], [76, 1], [74, 1]],
      [[74, 1], [71, 1], [67, 2]],
    ]),
  compose('first-light', '晨光', 'First light', 84, 'D 大调',
    [[50, 57, 66], [47, 54, 62], [43, 50, 59], [45, 52, 61]], [
      [[74, 0.5], [78, 0.5], [81, 1], [78, 1], [76, 1]],
      [[78, 1], [74, 0.5], [71, 0.5], [74, 2]],
      [[79, 1], [78, 1], [76, 0.5], [74, 0.5], [71, 1]],
      [[73, 1], [76, 1], [81, 2]],
      [[81, 0.5], [86, 1.5], [85, 1], [81, 1]],
      [[83, 1], [81, 0.5], [78, 0.5], [74, 2]],
      [[79, 1.5], [78, 0.5], [76, 1], [74, 1]],
      [[73, 1], [69, 1], [74, 2]],
      [[78, 1], [81, 1], [78, 1], [74, 1]],
      [[78, 0.5], [76, 0.5], [74, 1], [71, 2]],
      [[71, 1], [74, 1], [79, 2]],
      [[76, 1], [73, 1], [74, 2]],
    ]),
  compose('afterglow', '余晖', 'Afterglow', 60, 'A 小调',
    [[45, 52, 60], [41, 48, 57], [48, 55, 64], [43, 50, 59]], [
      [[76, 2], [72, 1], [71, 1]],
      [[69, 1.5], [72, 0.5], [77, 2]],
      [[76, 1], [74, 1], [72, 2]],
      [[71, 2], [67, 1], [69, 1]],
      [[72, 1], [76, 1], [81, 2]],
      [[79, 1.5], [77, 0.5], [76, 1], [72, 1]],
      [[74, 1], [76, 1], [79, 2]],
      [[74, 2], [71, 2]],
      [[76, 1.5], [74, 0.5], [72, 1], [69, 1]],
      [[72, 1], [69, 1], [65, 2]],
      [[67, 1], [72, 1], [76, 2]],
      [[74, 1], [71, 1], [69, 2]],
    ]),
];

export function activeNotesAt(notes: readonly NoteEvent[], time: number): NoteEvent[] {
  if (!Number.isFinite(time)) return [];
  return notes.filter((note) => note.time <= time && time < note.time + note.duration);
}

export function noteName(midi: number): string {
  const names = ['C', 'C♯', 'D', 'E♭', 'E', 'F', 'F♯', 'G', 'A♭', 'A', 'B♭', 'B'];
  return `${names[((Math.round(midi) % 12) + 12) % 12]}${Math.floor(midi / 12) - 1}`;
}

/** 把用户的一个音发展成短回应；固定规则演示，不代表 AI 或用户演奏评价。 */
export function makeResponse(midi: number, startTime: number): NoteEvent[] {
  if (!Number.isFinite(midi) || !Number.isFinite(startTime)) return [];
  const root = Math.max(48, Math.min(79, Math.round(midi)));
  return [0, 7, 12, 4, 7, 0].map((interval, index) => ({
    id: `response-${startTime}-${index}`, midi: root + interval,
    time: startTime + index * 0.32, duration: index === 5 ? 1.1 : 0.43,
    velocity: index === 0 || index === 5 ? 0.56 : 0.44, hand: 'right',
  }));
}

/** 唯一曲目时钟；now 使用 AudioContext.currentTime，不把渲染帧数当时间。 */
export class PerformanceTimeline {
  duration: number;
  rate = 1;
  playing = false;
  private offset = 0;
  private anchor = 0;

  constructor(duration: number) {
    this.duration = Math.max(0, Number.isFinite(duration) ? duration : 0);
  }

  position(now: number): number {
    const delta = Number.isFinite(now) ? Math.max(0, now - this.anchor) : 0;
    return Math.min(this.duration, this.offset + (this.playing ? delta * this.rate : 0));
  }

  play(now: number) {
    if (this.playing || !Number.isFinite(now) || this.duration === 0) return;
    if (this.offset >= this.duration) this.offset = 0;
    this.anchor = now;
    this.playing = true;
  }

  pause(now: number) {
    this.offset = this.position(now);
    this.playing = false;
  }

  seek(seconds: number, now: number) {
    if (!Number.isFinite(seconds) || !Number.isFinite(now)) return;
    this.offset = Math.max(0, Math.min(this.duration, seconds));
    this.anchor = now;
  }

  setRate(rate: number, now: number) {
    if (!Number.isFinite(rate) || !Number.isFinite(now)) return;
    this.offset = this.position(now);
    this.anchor = now;
    this.rate = Math.max(0.5, Math.min(1.25, rate));
  }
}

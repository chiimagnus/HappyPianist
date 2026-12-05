import { useCallback, useEffect, useRef, useState } from 'react';
import { makeResponse, PerformanceTimeline, pieces, type Mode, type PerformanceClock } from '../music.ts';
export type { PerformanceClock } from '../music.ts';

/** 小型双弦合成钢琴。无网络采样；音色用于交互验证，不声称达到采样钢琴品质。 */
class PianoAudio {
  readonly context = new AudioContext({ latencyHint: 'interactive' });
  private readonly master = this.context.createGain();
  private readonly dry = this.context.createGain();
  private readonly wave: PeriodicWave;
  private readonly impulse: AudioBuffer;
  private readonly wet = this.context.createGain();
  private room = this.context.createConvolver();
  private readonly voices = new Set<{ stop: () => void }>();

  constructor() {
    const ctx = this.context;
    const compressor = ctx.createDynamicsCompressor();
    compressor.threshold.value = -16;
    compressor.knee.value = 20;
    compressor.ratio.value = 4;
    compressor.attack.value = 0.004;
    compressor.release.value = 0.25;
    this.dry.gain.value = 0.9;
    this.dry.connect(this.master);
    this.master.gain.value = 0.7;
    this.master.connect(compressor);
    compressor.connect(ctx.destination);
    this.wave = ctx.createPeriodicWave(new Float32Array(9),
      new Float32Array([0, 1, 0.3, 0.14, 0.06, 0.025, 0.01, 0.006, 0.003]));
    const impulse = ctx.createBuffer(2, Math.round(ctx.sampleRate * 1.6), ctx.sampleRate);
    let seed = 31;
    for (let channel = 0; channel < 2; channel += 1) {
      const data = impulse.getChannelData(channel);
      for (let i = 0; i < data.length; i += 1) {
        seed = (Math.imul(seed, 1664525) + 1013904223) | 0;
        data[i] = (seed / 2147483648) * Math.exp(-6 * i / data.length) * 0.24;
      }
    }
    this.impulse = impulse;
    this.room.buffer = impulse;
    this.wet.gain.value = 0.13;
    this.dry.connect(this.room);
    this.room.connect(this.wet);
    this.wet.connect(this.master);
  }

  mute(muted: boolean) {
    const at = this.context.currentTime;
    this.master.gain.cancelScheduledValues(at);
    this.master.gain.setTargetAtTime(muted ? 0 : 0.7, at, 0.012);
  }

  note(midi: number, when: number, duration: number, velocity: number) {
    const ctx = this.context;
    if (ctx.state === 'closed' || !Number.isFinite(midi) || duration <= 0) return;
    const at = Math.max(ctx.currentTime, when);
    const end = at + Math.max(0.18, duration) + 0.75;
    const frequency = 440 * 2 ** ((midi - 69) / 12);
    const envelope = ctx.createGain();
    const gate = ctx.createGain();
    const filter = ctx.createBiquadFilter();
    filter.type = 'lowpass';
    filter.Q.value = 0.35;
    filter.frequency.setValueAtTime(Math.min(10000, frequency * 9), at);
    filter.frequency.exponentialRampToValueAtTime(Math.min(5000, frequency * 3.2), at + 0.3);
    const pan = ctx.createStereoPanner();
    pan.pan.value = Math.max(-0.65, Math.min(0.65, (midi - 64) / 56));
    const level = 0.16 * Math.max(0, Math.min(1, velocity)) * (midi < 48 ? 0.8 : 1);
    envelope.gain.setValueAtTime(0.0001, at);
    envelope.gain.exponentialRampToValueAtTime(Math.max(0.0002, level), at + 0.005);
    envelope.gain.exponentialRampToValueAtTime(Math.max(0.0001, level * 0.43), at + 0.16);
    envelope.gain.exponentialRampToValueAtTime(0.0001, end);
    filter.connect(envelope);
    envelope.connect(gate);
    gate.connect(pan);
    pan.connect(this.dry);
    const strings = [0, 2.3].map((detune) => {
      const oscillator = ctx.createOscillator();
      oscillator.setPeriodicWave(this.wave);
      oscillator.frequency.value = frequency;
      oscillator.detune.value = detune;
      oscillator.connect(filter);
      oscillator.start(at);
      oscillator.stop(end + 0.02);
      return oscillator;
    });
    let stopped = false;
    const voice = { stop: () => {
      if (stopped) return;
      stopped = true;
      const now = ctx.currentTime;
      gate.gain.setTargetAtTime(0, now, 0.004);
      strings.forEach((oscillator) => oscillator.stop(now + 0.025));
    } };
    this.voices.add(voice);
    strings[0].onended = () => {
      strings.forEach((oscillator) => oscillator.disconnect());
      filter.disconnect();
      envelope.disconnect();
      gate.disconnect();
      pan.disconnect();
      this.voices.delete(voice);
    };
  }

  stop() {
    this.voices.forEach((voice) => voice.stop());
    // 清掉旧房间的残响，切曲／暂停后不会把前一乐句带入新状态。
    this.dry.disconnect(this.room);
    this.room.disconnect();
    this.room = this.context.createConvolver();
    this.room.buffer = this.impulse;
    this.dry.connect(this.room);
    this.room.connect(this.wet);
  }
  dispose() {
    this.stop();
    this.context.onstatechange = null;
    void this.context.close().catch(() => undefined);
  }
}

interface Runtime {
  audio?: PianoAudio;
  timeline: PerformanceTimeline;
  pieceIndex: number;
  mode: Mode;
  muted: boolean;
  nextNote: number;
  nextResponse: number;
  generation: number;
  starting: boolean;
  mounted: boolean;
  audioError: string | null;
}

export function usePerformance() {
  const clock = useRef<PerformanceClock>({ time: 0, wallTime: 0, playing: false,
    userNotes: [], responseNotes: [], phase: 'idle' });
  const runtime = useRef<Runtime>({ timeline: new PerformanceTimeline(pieces[0].duration),
    pieceIndex: 0, mode: 'listen', muted: false, nextNote: 0, nextResponse: 0,
    generation: 0, starting: false, mounted: true, audioError: null });
  const [snapshot, setSnapshot] = useState({ pieceIndex: 0, mode: 'listen' as Mode,
    playing: false, elapsed: 0, muted: false, rate: 1,
    phase: 'idle' as PerformanceClock['phase'], audioError: null as string | null });

  const publish = useCallback(() => {
    const r = runtime.current;
    if (!r.mounted) return;
    const next = { pieceIndex: r.pieceIndex, mode: r.mode, playing: r.timeline.playing,
      elapsed: clock.current.time, muted: r.muted, rate: r.timeline.rate,
      phase: clock.current.phase, audioError: r.audioError };
    setSnapshot((previous) => previous.pieceIndex === next.pieceIndex
      && previous.mode === next.mode && previous.playing === next.playing
      && previous.elapsed === next.elapsed && previous.muted === next.muted
      && previous.rate === next.rate && previous.phase === next.phase
      && previous.audioError === next.audioError ? previous : next);
  }, []);

  const clearOutput = useCallback(() => {
    const r = runtime.current;
    r.generation += 1;
    r.starting = false;
    r.audio?.stop();
    clock.current.userNotes = [];
    clock.current.responseNotes = [];
    r.nextResponse = 0;
    clock.current.phase = r.mode === 'create' ? 'your-turn' : 'idle';
  }, []);

  const pause = useCallback(() => {
    const r = runtime.current;
    r.timeline.pause(r.audio?.context.currentTime ?? 0);
    clock.current.time = r.timeline.position(0);
    clock.current.playing = false;
    clearOutput();
    publish();
  }, [clearOutput, publish]);

  const ensureAudio = useCallback(async () => {
    const r = runtime.current;
    const generation = r.generation;
    try {
      if (!r.audio || r.audio.context.state === 'closed') {
        r.audio = new PianoAudio();
        r.audio.mute(r.muted);
        r.audio.context.onstatechange = () => {
          const active = r.timeline.playing || clock.current.responseNotes.length > 0
            || clock.current.userNotes.length > 0;
          if (r.mounted && active && r.audio?.context.state !== 'running') pause();
        };
      }
      const audio = r.audio;
      if (audio.context.state !== 'running') await audio.context.resume();
      if (!r.mounted || r.generation !== generation) return undefined;
      if (audio.context.state !== 'running') throw new Error('Audio context is not running');
      r.audioError = null;
      return audio;
    } catch {
      if (r.mounted && r.generation === generation) {
        r.audioError = '声音暂时无法启动，请再次点击播放，或检查浏览器的声音设置。';
        publish();
      }
      return undefined;
    }
  }, [pause, publish]);

  const prepareSchedule = useCallback(() => {
    const r = runtime.current;
    const now = r.audio?.context.currentTime ?? 0;
    const position = r.timeline.position(now);
    const notes = pieces[r.pieceIndex].notes;
    const next = notes.findIndex((note) => note.time >= position - 0.0001);
    r.nextNote = next < 0 ? notes.length : next;
    // 暂停／拖动后恢复当前延音；未来音符仍由同一个调度器安排。
    if (r.timeline.playing && r.audio) {
      notes.forEach((note) => {
        if (note.time < position - 0.0001 && note.time + note.duration > position) {
          r.audio!.note(note.midi, now, (note.time + note.duration - position) / r.timeline.rate, note.velocity);
        }
      });
    }
    clock.current.time = position;
    clock.current.playing = r.timeline.playing;
  }, []);

  const togglePlay = useCallback(async () => {
    const r = runtime.current;
    if (r.timeline.playing || r.starting) { pause(); return; }
    clearOutput();
    r.starting = true;
    const generation = r.generation;
    const audio = await ensureAudio();
    if (!audio || !r.mounted || r.generation !== generation || document.hidden) {
      if (r.generation === generation) r.starting = false;
      return;
    }
    r.starting = false;
    r.timeline.play(audio.context.currentTime);
    prepareSchedule();
    clock.current.phase = r.mode === 'create' ? 'responding' : 'idle';
    publish();
  }, [clearOutput, ensureAudio, pause, prepareSchedule, publish]);

  const seek = useCallback((seconds: number) => {
    if (!Number.isFinite(seconds)) return;
    const r = runtime.current;
    clearOutput();
    r.timeline.seek(seconds, r.audio?.context.currentTime ?? 0);
    prepareSchedule();
    if (r.mode === 'create' && r.timeline.playing) clock.current.phase = 'responding';
    publish();
  }, [clearOutput, prepareSchedule, publish]);

  const restart = useCallback(() => seek(0), [seek]);

  const selectPiece = useCallback((index: number) => {
    const r = runtime.current;
    if (!Number.isInteger(index) || index < 0 || index >= pieces.length || index === r.pieceIndex) return;
    pause();
    const rate = r.timeline.rate;
    r.pieceIndex = index;
    r.timeline = new PerformanceTimeline(pieces[index].duration);
    r.timeline.setRate(rate, 0);
    clock.current.time = 0;
    r.nextNote = 0;
    publish();
  }, [pause, publish]);

  const setMode = useCallback((mode: Mode) => {
    const r = runtime.current;
    if (!['listen', 'learn', 'create'].includes(mode) || r.mode === mode) return;
    pause();
    r.mode = mode;
    clock.current.phase = mode === 'create' ? 'your-turn' : 'idle';
    publish();
  }, [pause, publish]);

  const setMuted = useCallback((muted: boolean) => {
    const r = runtime.current;
    r.muted = muted;
    r.audio?.mute(muted);
    publish();
  }, [publish]);

  const setRate = useCallback((rate: number) => {
    if (!Number.isFinite(rate)) return;
    const r = runtime.current;
    clearOutput();
    r.timeline.setRate(rate, r.audio?.context.currentTime ?? 0);
    prepareSchedule();
    if (r.mode === 'create' && r.timeline.playing) clock.current.phase = 'responding';
    publish();
  }, [clearOutput, prepareSchedule, publish]);

  const playUserNote = useCallback(async (midi: number) => {
    if (!Number.isInteger(midi) || midi < 21 || midi > 108) return;
    const r = runtime.current;
    pause();
    const generation = r.generation;
    const audio = await ensureAudio();
    if (!audio || !r.mounted || r.generation !== generation || document.hidden) return;
    const now = performance.now() / 1000;
    audio.note(midi, audio.context.currentTime, 0.65, 0.68);
    clock.current.wallTime = now;
    clock.current.userNotes = [{ midi, startedAt: now }];
    if (r.mode === 'create') {
      clock.current.responseNotes = makeResponse(midi, now + 0.65);
      r.nextResponse = 0;
      clock.current.phase = 'your-turn';
    }
    publish();
  }, [ensureAudio, pause, publish]);

  useEffect(() => {
    const r = runtime.current;
    r.mounted = true;
    let frame = 0;
    let lastPublished = 0;
    const schedule = () => {
      const audio = r.audio;
      if (!audio || audio.context.state !== 'running' || document.hidden) return;
      const now = audio.context.currentTime;
      const rate = r.timeline.rate;
      const position = r.timeline.position(now);
      if (r.timeline.playing) {
        const notes = pieces[r.pieceIndex].notes;
        while (r.nextNote < notes.length && notes[r.nextNote].time < position + 0.12 * rate) {
          const note = notes[r.nextNote++];
          const lateness = Math.max(0, position - note.time);
          if (lateness < note.duration) {
            audio.note(note.midi, now + Math.max(0, note.time - position) / rate,
              (note.duration - lateness) / rate, note.velocity);
          }
        }
      }
      const wall = performance.now() / 1000;
      const response = clock.current.responseNotes;
      while (r.nextResponse < response.length && response[r.nextResponse].time < wall + 0.12) {
        const note = response[r.nextResponse++];
        const late = Math.max(0, wall - note.time);
        if (late < note.duration) audio.note(note.midi,
          now + Math.max(0, note.time - wall), note.duration - late, note.velocity);
      }
    };
    const tick = () => {
      const now = performance.now() / 1000;
      const c = clock.current;
      c.wallTime = now;
      c.time = r.timeline.position(r.audio?.context.currentTime ?? 0);
      c.playing = r.timeline.playing;
      if (r.timeline.playing && c.time >= r.timeline.duration) {
        pause();
      }
      if (r.mode === 'create') {
        const response = c.responseNotes;
        const last = response.at(-1);
        c.phase = r.timeline.playing || (response.length > 0 && now >= response[0].time
          && last !== undefined && now < last.time + last.duration) ? 'responding' : 'your-turn';
        if (last && now >= last.time + last.duration + 0.1) c.responseNotes = [];
      }
      c.userNotes = c.userNotes.filter((note) => now - note.startedAt < 1);
      if (now - lastPublished > 0.1) { publish(); lastPublished = now; }
      frame = requestAnimationFrame(tick);
    };
    const interval = window.setInterval(schedule, 25);
    frame = requestAnimationFrame(tick);
    const visibility = () => { if (document.hidden) pause(); };
    document.addEventListener('visibilitychange', visibility);
    return () => {
      r.mounted = false;
      r.generation += 1;
      r.starting = false;
      r.timeline.pause(r.audio?.context.currentTime ?? 0);
      r.audio?.dispose();
      r.audio = undefined;
      clock.current.playing = false;
      clock.current.responseNotes = [];
      clock.current.userNotes = [];
      window.clearInterval(interval);
      cancelAnimationFrame(frame);
      document.removeEventListener('visibilitychange', visibility);
    };
  }, [pause, publish]);

  return { ...snapshot, piece: pieces[snapshot.pieceIndex], clock,
    selectPiece, setMode, togglePlay, pause, restart, seek, setMuted, setRate, playUserNote };
}

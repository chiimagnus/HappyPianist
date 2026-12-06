import { useCallback, useEffect, useRef, useState } from 'react';
import {
  assertPerformanceFacts, noteSoundOff, pedalAt, PerformanceTimeline, pieces, scheduledNote, soundingNotesAt, type PerformanceClock, type Piece,
} from '../music.ts';
import { PianoAudio } from './PianoAudio.ts';
import type { SolverStudy } from '../scene/completePerformerPose.ts';
export type { PerformanceClock } from '../music.ts';

interface Runtime {
  audio?: PianoAudio;
  programs: readonly Piece[];
  studyRange?: [number, number];
  timeline: PerformanceTimeline;
  pieceIndex: number;
  muted: boolean;
  nextNote: number;
  generation: number;
  starting: boolean;
  loadProgress: number;
  mounted: boolean;
  audioError: string | null;
}

const clockNow = (r: Runtime) => r.studyRange ? performance.now() / 1000 : r.audio?.context.currentTime ?? 0;

function schedulePerformance(r: Runtime, now: number) {
  if (!r.timeline.playing || !r.audio) return;
  const position = r.timeline.position(now);
  const rate = r.timeline.rate;
  const notes = r.programs[r.pieceIndex].notes;
  while (r.nextNote < notes.length && notes[r.nextNote].time < position + .2 * rate) {
    const note = notes[r.nextNote];
    // A blocked main thread must not burst a backlog of attacks or silently skip score events.
    if ((position - note.time) / rate > .035) throw new Error('scheduler-stalled');
    const timing = scheduledNote(note, position, now, rate);
    if (timing) r.audio.note(note.id, note.midi, timing.when, timing.duration, note.velocity, timing.age);
    r.nextNote += 1;
  }
}

export function usePerformance(study?: SolverStudy) {
  const start = study?.range[0] ?? 0;
  const clock = useRef<PerformanceClock>({ time: start, playing: false, pedal: 0, rate: 1 });
  const [initial] = useState<Runtime>(() => {
    const programs = study ? [study.piece] : pieces;
    const timeline = new PerformanceTimeline(study?.range[1] ?? programs[0].duration);
    timeline.seek(start, 0);
    return { programs, studyRange: study?.range, timeline, pieceIndex: 0, muted: !!study,
      nextNote: 0, generation: 0, starting: false, loadProgress: 0, mounted: true, audioError: null };
  });
  const runtime = useRef(initial);
  const [snapshot, setSnapshot] = useState({ pieceIndex: 0, playing: false, elapsed: start,
    muted: !!study, rate: 1, loading: false, loadProgress: 0, audioError: null as string | null });

  const publish = useCallback(() => {
    const r = runtime.current;
    if (!r.mounted) return;
    const next = { pieceIndex: r.pieceIndex, playing: r.timeline.playing,
      elapsed: clock.current.time, muted: r.muted, rate: r.timeline.rate,
      loading: r.starting, loadProgress: r.loadProgress, audioError: r.audioError };
    setSnapshot((previous) => previous.pieceIndex === next.pieceIndex
      && previous.playing === next.playing && previous.elapsed === next.elapsed
      && previous.muted === next.muted && previous.rate === next.rate
      && previous.loading === next.loading && previous.loadProgress === next.loadProgress
      && previous.audioError === next.audioError ? previous : next);
  }, []);

  const syncClock = useCallback(() => {
    const r = runtime.current, c = clock.current;
    c.time = r.studyRange ? r.timeline.position(clockNow(r)) : r.timeline.presentationPosition(r.audio?.presentationTime() ?? 0);
    c.playing = r.timeline.playing;
    c.pedal = pedalAt(r.programs[r.pieceIndex].pedals, c.time);
    c.rate = r.timeline.rate;
  }, []);

  const clearOutput = useCallback((resetPositions = false) => {
    const r = runtime.current;
    r.generation += 1;
    r.starting = false;
    r.audio?.cancelLoading();
    r.audio?.stop(resetPositions);
  }, []);

  const stopPlayback = useCallback((immediate: boolean) => {
    const r = runtime.current;
    r.timeline.pause(clockNow(r), immediate);
    clearOutput();
    syncClock();
    publish();
  }, [clearOutput, syncClock, publish]);
  const pause = useCallback(() => stopPlayback(false), [stopPlayback]);
  const suspend = useCallback(() => stopPlayback(true), [stopPlayback]);

  const ensureAudio = useCallback(async () => {
    const r = runtime.current;
    const generation = r.generation;
    const notes = r.programs[r.pieceIndex].notes;
    r.audioError = null;
    r.loadProgress = 0;
    publish();
    try { assertPerformanceFacts(r.programs[r.pieceIndex]); }
    catch {
      r.starting = false;
      r.audioError = '演奏数据不完整或版本不匹配，请从曲谱重新生成并验收后播放。';
      publish();
      return undefined;
    }
    try {
      if (!r.audio || r.audio.context.state === 'closed') {
        const audio = new PianoAudio();
        r.audio = audio;
        audio.mute(r.muted);
        audio.context.onstatechange = () => {
          if (r.mounted && r.audio === audio && audio.context.state !== 'running') suspend();
        };
      }
      const audio = r.audio;
      // Resume is invoked in the originating click before asynchronous sample fetching.
      if (audio.context.state !== 'running') await audio.context.resume();
      if (!r.mounted || r.generation !== generation) return undefined;
      if (audio.context.state !== 'running') throw new Error('Audio context is not running');
      await audio.load(notes, (progress) => {
        if (r.mounted && r.generation === generation) {
          r.loadProgress = progress;
          publish();
        }
      });
      if (!r.mounted || r.generation !== generation || document.hidden) return undefined;
      if (audio.context.state !== 'running') throw new Error('Audio context was suspended');
      r.audioError = null;
      return audio;
    } catch {
      if (r.mounted && r.generation === generation) {
        r.starting = false;
        r.audioError = '钢琴采样或声音未能启动，请检查连接与浏览器声音设置，再点击播放重试。';
        publish();
      }
      return undefined;
    }
  }, [suspend, publish]);

  const prepareSchedule = useCallback(() => {
    const r = runtime.current;
    const now = clockNow(r);
    const position = r.timeline.position(now);
    const piece = r.programs[r.pieceIndex];
    const next = piece.notes.findIndex((note) => note.time >= position - .0001);
    r.nextNote = next < 0 ? piece.notes.length : next;
    try {
      if (r.timeline.playing && r.audio) {
        for (const note of soundingNotesAt(piece.notes, position)) {
          if (note.time >= position - .0001) continue;
          const timing = scheduledNote(note, position, now, r.timeline.rate);
          if (timing) r.audio.note(note.id, note.midi, timing.when, timing.duration, note.velocity, timing.age);
        }
        schedulePerformance(r, now);
      }
    } catch {
      r.audioError = '演奏调度发生中断，已暂停。请再次点击播放继续。';
      suspend();
      return;
    }
    syncClock();
  }, [suspend, syncClock]);

  const togglePlay = useCallback(async () => {
    const r = runtime.current;
    if (r.timeline.playing || r.starting) { pause(); return; }
    if (r.studyRange) {
      const now = clockNow(r);
      if (r.timeline.position(now) >= r.studyRange[1]) r.timeline.seek(r.studyRange[0], now);
      r.timeline.play(now);
      syncClock(); publish(); return;
    }
    clearOutput(r.timeline.position(clockNow(r)) >= r.timeline.duration);
    r.starting = true;
    const generation = r.generation;
    const audio = await ensureAudio();
    if (!audio || !r.mounted || r.generation !== generation || document.hidden) {
      if (r.generation === generation) { r.starting = false; publish(); }
      return;
    }
    r.starting = false;
    r.timeline.play(audio.context.currentTime);
    prepareSchedule();
    publish();
  }, [clearOutput, ensureAudio, pause, prepareSchedule, publish, syncClock]);

  const seek = useCallback((seconds: number) => {
    if (!Number.isFinite(seconds)) return;
    const r = runtime.current;
    clearOutput(true);
    r.timeline.seek(Math.max(r.studyRange?.[0] ?? 0, seconds), clockNow(r));
    prepareSchedule();
    publish();
  }, [clearOutput, prepareSchedule, publish]);
  const restart = useCallback(() => seek(runtime.current.studyRange?.[0] ?? 0), [seek]);

  const selectPiece = useCallback((index: number) => {
    const r = runtime.current;
    if (!Number.isInteger(index) || index < 0 || index >= r.programs.length || index === r.pieceIndex) return;
    suspend();
    clearOutput(true);
    const rate = r.timeline.rate;
    r.pieceIndex = index;
    r.timeline = new PerformanceTimeline(r.programs[index].duration);
    r.timeline.setRate(rate, 0);
    clock.current.time = 0;
    clock.current.pedal = 0;
    r.nextNote = 0;
    r.loadProgress = 0;
    r.audioError = null;
    publish();
  }, [clearOutput, suspend, publish]);

  const setMuted = useCallback((muted: boolean) => {
    const r = runtime.current;
    if (r.studyRange) return;
    r.muted = muted;
    r.audio?.mute(muted);
    publish();
  }, [publish]);

  const setRate = useCallback((rate: number) => {
    if (!Number.isFinite(rate)) return;
    const r = runtime.current;
    const nextRate = Math.max(.5, Math.min(1.25, rate));
    if (nextRate === r.timeline.rate) return;
    const now = clockNow(r);
    try {
      if (r.timeline.playing && r.audio) {
        schedulePerformance(r, now);
        r.timeline.setRate(nextRate, now);
        const position = r.timeline.position(now);
        r.audio.retime(new Map(soundingNotesAt(r.programs[r.pieceIndex].notes, position)
          .map((note) => [note.id, (noteSoundOff(note) - position) / nextRate])));
      } else {
        clearOutput();
        r.timeline.setRate(nextRate, now);
      }
      prepareSchedule();
    } catch {
      r.audioError = '演奏调度发生中断，已暂停。请再次点击播放继续。';
      suspend();
    }
    publish();
  }, [clearOutput, suspend, prepareSchedule, publish]);

  useEffect(() => {
    const r = runtime.current;
    r.mounted = true;
    let frame = 0;
    let lastPublished = 0;
    const schedule = () => {
      const audio = r.audio;
      if (!audio || audio.context.state !== 'running' || document.hidden) return;
      try {
        schedulePerformance(r, audio.context.currentTime);
      } catch {
        r.audioError = '浏览器暂时未能及时调度演奏，已暂停；点击播放可从当前位置继续。';
        suspend();
      }
    };
    const tick = () => {
      const now = performance.now() / 1000;
      syncClock();
      const c = clock.current;
      if (r.timeline.playing && c.time >= r.timeline.duration) pause();
      if (now - lastPublished > .1) { publish(); lastPublished = now; }
      frame = requestAnimationFrame(tick);
    };
    const interval = window.setInterval(schedule, 25);
    frame = requestAnimationFrame(tick);
    const visibility = () => { if (document.hidden) suspend(); };
    document.addEventListener('visibilitychange', visibility);
    window.addEventListener('pagehide', suspend);
    return () => {
      r.mounted = false;
      r.generation += 1;
      r.starting = false;
      r.timeline.pause(clockNow(r), true);
      r.audio?.dispose();
      r.audio = undefined;
      clock.current.playing = false;
      window.clearInterval(interval);
      cancelAnimationFrame(frame);
      document.removeEventListener('visibilitychange', visibility);
      window.removeEventListener('pagehide', suspend);
    };
  }, [pause, suspend, syncClock, publish]);

  return { ...snapshot, piece: runtime.current.programs[snapshot.pieceIndex], programs: runtime.current.programs, clock,
    selectPiece, togglePlay, pause, suspend, restart, seek, setMuted, setRate };
}

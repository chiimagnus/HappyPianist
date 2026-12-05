import bank from '../../public/assets/audio/salamander/manifest.json' with { type: 'json' };

export type PianoSample = (typeof bank.samples)[number];

/** The bank follows the upstream minor-third pitch grid and four retained velocity layers. */
export function selectPianoSample(midi: number, velocity: number): PianoSample {
  if (!Number.isInteger(midi) || midi < 21 || midi > 108 || !Number.isFinite(velocity))
    throw new RangeError('Invalid piano note');
  const pitch = 21 + Math.round((midi - 21) / 3) * 3;
  const strength = Math.max(1, Math.min(127, Math.round(velocity * 127)));
  const candidates = bank.samples.filter((sample) => sample.midi === pitch);
  return candidates.reduce((best, sample) =>
    Math.abs(sample.velocity - strength) < Math.abs(best.velocity - strength) ? sample : best);
}

/** Transport rate is deliberately absent: tempo must never detune the instrument. */
export function samplePlaybackRatio(midi: number, sampleMidi: number, tuneCents: number): number {
  return 2 ** ((midi - sampleMidi) / 12 + tuneCents / 1200);
}

export class PianoAudio {
  readonly context = new AudioContext({ latencyHint: 'interactive' });
  private readonly master = this.context.createGain();
  private readonly dry = this.context.createGain();
  private readonly wet = this.context.createGain();
  private readonly impulse: AudioBuffer;
  private room = this.context.createConvolver();
  private readonly voices = new Map<string, {
    at: number; stop: (immediate?: boolean) => void; retime: (remaining: number) => void;
  }>();
  // Per-occurrence audio age survives pause; musical tempo must not rewrite an existing decay.
  private readonly cursors = new Map<string, { age: number; at: number | null }>();
  private readonly buffers = new Map<string, AudioBuffer>();
  private loading?: AbortController;
  private disposed = false;

  constructor() {
    const ctx = this.context;
    const compressor = ctx.createDynamicsCompressor();
    compressor.threshold.value = -10;
    compressor.knee.value = 12;
    compressor.ratio.value = 4;
    compressor.attack.value = .003;
    compressor.release.value = .18;
    this.dry.gain.value = .94;
    this.dry.connect(this.master);
    this.master.gain.value = .52;
    this.master.connect(compressor);
    compressor.connect(ctx.destination);
    const impulse = ctx.createBuffer(2, Math.round(ctx.sampleRate * 1.45), ctx.sampleRate);
    let seed = 31;
    for (let channel = 0; channel < 2; channel += 1) {
      const data = impulse.getChannelData(channel);
      for (let i = 0; i < data.length; i += 1) {
        seed = (Math.imul(seed, 1664525) + 1013904223) | 0;
        data[i] = (seed / 2147483648) * Math.exp(-7 * i / data.length) * .2;
      }
    }
    this.impulse = impulse;
    this.room.buffer = impulse;
    this.wet.gain.value = .075;
    this.dry.connect(this.room);
    this.room.connect(this.wet);
    this.wet.connect(this.master);
  }

  /** Device-output estimate in the source scheduling timebase; never an independently accumulated clock. */
  presentationTime(wallTime = performance.now()): number {
    const ctx = this.context, now = ctx.currentTime;
    if (ctx.state !== 'running') return now;
    const latency = (value: number) => Number.isFinite(value) && value > 0 ? value : 0;
    let output = now - latency(ctx.baseLatency) - latency(ctx.outputLatency);
    try {
      const stamp = ctx.getOutputTimestamp?.();
      const contextTime = stamp?.contextTime, performanceTime = stamp?.performanceTime;
      const elapsed = typeof performanceTime === 'number' ? (wallTime - performanceTime) / 1000 : NaN;
      // Zero is the specified pre-first-block sentinel. Stale/invalid estimates use reported latency.
      if (typeof contextTime === 'number' && Number.isFinite(contextTime) && contextTime >= 0
        && contextTime <= now && typeof performanceTime === 'number' && performanceTime > 0
        && Math.abs(elapsed) <= .25) output = contextTime + elapsed;
    } catch { /* A route change or an older implementation can temporarily lack a timestamp. */ }
    // W3C Web Audio §1.19.4 specifies a 6 ms DynamicsCompressor pre-delay.
    // This is the graph's specified delay, not a measured speaker/device latency.
    // https://www.w3.org/TR/webaudio-1.0/#DynamicsCompressorNode
    return Math.max(0, Math.min(now, output) - .006);
  }

  async load(notes: readonly { midi: number; velocity: number }[], progress: (value: number) => void) {
    this.cancelLoading();
    const controller = new AbortController();
    this.loading = controller;
    const required = [...new Map(notes.map((note) => {
      const sample = selectPianoSample(note.midi, note.velocity);
      return [sample.file, sample] as const;
    })).values()];
    const pending = required.filter((sample) => !this.buffers.has(sample.file));
    let completed = required.length - pending.length;
    let next = 0;
    progress(required.length ? completed / required.length : 1);
    const worker = async () => {
      while (next < pending.length) {
        controller.signal.throwIfAborted();
        const sample = pending[next++];
        const response = await fetch(`${import.meta.env?.BASE_URL ?? '/'}assets/audio/salamander/${sample.file}`,
          { signal: controller.signal, credentials: 'same-origin' });
        if (!response.ok) throw new Error(`Piano sample HTTP ${response.status}`);
        const buffer = await this.context.decodeAudioData(await response.arrayBuffer());
        controller.signal.throwIfAborted();
        if (this.disposed) throw new DOMException('Disposed audio', 'AbortError');
        if (buffer.numberOfChannels !== 2 || buffer.duration < .3) throw new Error('Invalid piano sample');
        this.buffers.set(sample.file, buffer);
        completed += 1;
        progress(completed / required.length);
      }
    };
    try {
      await Promise.all(Array.from({ length: Math.min(4, pending.length) }, worker));
    } catch (error) {
      controller.abort();
      throw error;
    } finally {
      if (this.loading === controller) this.loading = undefined;
    }
  }

  cancelLoading() { this.loading?.abort(); this.loading = undefined; }

  mute(muted: boolean) {
    const at = this.context.currentTime;
    this.master.gain.cancelScheduledValues(at);
    this.master.gain.setTargetAtTime(muted ? 0 : .52, at, .012);
  }

  /** duration and age are real audio seconds; the source's pitch rate stays independent. */
  note(id: string, midi: number, when: number, duration: number, velocity: number, age = 0) {
    const ctx = this.context;
    if (this.disposed || ctx.state !== 'running' || !Number.isFinite(when)
      || !Number.isFinite(duration) || !Number.isFinite(age) || duration <= 0) return;
    if (this.voices.has(id)) return;
    const sample = selectPianoSample(midi, velocity);
    const buffer = this.buffers.get(sample.file);
    if (!buffer) throw new Error('Piano sample was not prepared');
    const pitchRate = samplePlaybackRatio(midi, sample.midi, sample.tuneCents);
    const cursor = this.cursors.get(id);
    const elapsed = cursor ? cursor.age + (cursor.at === null ? 0 : Math.max(0, ctx.currentTime - cursor.at))
      : Math.max(0, age);
    const at = Math.max(ctx.currentTime, when);
    this.cursors.set(id, { age: elapsed, at });
    const offset = elapsed * pitchRate;
    if (offset >= buffer.duration) return; // Keep the cursor: a decayed sample must not revive on resume.
    const release = .22 + (108 - midi) / 87 * .3;
    const naturalEnd = at + (buffer.duration - offset) / pitchRate;
    let end = Math.min(at + Math.max(.012, duration) + release, naturalEnd);
    const source = ctx.createBufferSource();
    source.buffer = buffer;
    source.playbackRate.value = pitchRate;
    const envelope = ctx.createGain();
    const gate = ctx.createGain();
    const level = Math.min(1.55, Math.max(.05, (velocity * 127 / sample.velocity) ** .65));
    envelope.gain.setValueAtTime(0, at);
    envelope.gain.linearRampToValueAtTime(level, Math.min(end, at + .008));
    envelope.gain.setValueAtTime(level, Math.min(end, at + Math.max(.012, duration)));
    envelope.gain.exponentialRampToValueAtTime(.00001, end);
    source.connect(envelope);
    envelope.connect(gate);
    gate.connect(this.dry); // Preserve the original stereo microphone image.
    source.start(at, offset);
    source.stop(end + .01);
    let stopped = false;
    const voice = { at, stop: (immediate = false) => {
      if (stopped) return;
      stopped = true;
      const now = ctx.currentTime;
      if (immediate || at > now) source.stop(now);
      else {
        gate.gain.setTargetAtTime(0, now, .004);
        source.stop(now + .025);
      }
    }, retime: (remaining: number) => {
      const now = ctx.currentTime;
      if (stopped || now >= end || !Number.isFinite(remaining) || remaining <= 0) return;
      end = Math.min(now + Math.max(.012, remaining) + release, naturalEnd);
      envelope.gain.cancelAndHoldAtTime(now);
      if (now < at + .008) envelope.gain.linearRampToValueAtTime(level, Math.min(end, at + .008));
      envelope.gain.setValueAtTime(level, Math.min(end, now + Math.max(.012, remaining)));
      envelope.gain.exponentialRampToValueAtTime(.00001, end);
      // The Web Audio contract replaces an earlier scheduled stop; the source itself stays running.
      source.stop(end + .01);
    } };
    this.voices.set(id, voice);
    source.onended = () => {
      source.disconnect();
      envelope.disconnect();
      gate.disconnect();
      if (this.voices.get(id) === voice) this.voices.delete(id);
    };
  }

  /** Reschedule release gates in place; only not-yet-started attacks need replacement. */
  retime(remainingByID: ReadonlyMap<string, number>) {
    const now = this.context.currentTime;
    for (const [id, voice] of this.voices) {
      if (voice.at > now) {
        voice.stop(true);
        this.voices.delete(id);
        this.cursors.delete(id);
      } else {
        const remaining = remainingByID.get(id);
        if (remaining !== undefined) voice.retime(remaining);
      }
    }
  }

  stop(resetPositions = false) {
    const now = this.context.currentTime;
    for (const [id, cursor] of this.cursors) {
      if (resetPositions || (cursor.at !== null && cursor.at > now)) this.cursors.delete(id);
      else if (cursor.at !== null) {
        cursor.age += Math.max(0, now - cursor.at);
        cursor.at = null;
      }
    }
    this.voices.forEach((voice) => voice.stop());
    this.voices.clear();
    if (this.context.state === 'closed') return;
    this.dry.disconnect(this.room);
    this.room.disconnect();
    this.room = this.context.createConvolver();
    this.room.buffer = this.impulse;
    this.dry.connect(this.room);
    this.room.connect(this.wet);
  }

  dispose() {
    this.disposed = true;
    this.cancelLoading();
    this.stop(true);
    this.buffers.clear();
    this.context.onstatechange = null;
    void this.context.close().catch(() => undefined);
  }
}

/* Test-tab injection only. This file is never imported by the app or copied into public/. */
(() => {
  if (window.__hpAudioProbe) return { installed: true, reused: true };
  const OriginalAudioContext = window.AudioContext;
  const contexts = [];
  const statsByContext = new WeakMap();
  const bufferIDs = new WeakMap();
  let nextBuffer = 1;
  let nextSource = 1;
  const events = [];
  let discardedEvents = 0;
  const record = (event) => {
    events.push({ wall: performance.now(), ...event });
    if (events.length > 4096) { events.shift(); discardedEvents++; }
  };
  const bufferID = (buffer) => {
    if (!buffer) return null;
    if (!bufferIDs.has(buffer)) bufferIDs.set(buffer, nextBuffer++);
    return bufferIDs.get(buffer);
  };

  class ProbedAudioContext extends OriginalAudioContext {
    constructor(options) {
      super(options);
      const stats = { id: contexts.length, context: this, analyzers: [], sources: 0,
        decoded: [], live: new Map(), data: new Float32Array(2048) };
      contexts.push(stats);
      statsByContext.set(this, stats);
      record({ type: 'context-created', context: stats.id, state: this.state });
      this.addEventListener('statechange', () =>
        record({ type: 'context-state', context: stats.id, state: this.state, audioTime: this.currentTime }));
    }

    decodeAudioData(...args) {
      return super.decodeAudioData(...args).then((buffer) => {
        const stats = statsByContext.get(this);
        stats.decoded.push({ id: bufferID(buffer), duration: buffer.duration,
          length: buffer.length, channels: buffer.numberOfChannels, sampleRate: buffer.sampleRate });
        return buffer;
      });
    }

    createDynamicsCompressor() {
      const node = super.createDynamicsCompressor();
      const connect = node.connect.bind(node);
      const context = this;
      let analyzer;
      node.connect = function (destination, ...args) {
        if (destination === context.destination) {
          if (!analyzer) {
            analyzer = context.createAnalyser();
            analyzer.fftSize = 2048;
            analyzer.smoothingTimeConstant = 0;
            connect(analyzer);
            analyzer.connect(destination);
            statsByContext.get(context).analyzers.push(analyzer);
          }
          return destination;
        }
        return connect(destination, ...args);
      };
      return node;
    }

    createBufferSource() {
      const source = super.createBufferSource();
      const context = this;
      const stats = statsByContext.get(this);
      const id = nextSource++;
      const start = source.start.bind(source);
      const stop = source.stop.bind(source);
      source.start = (...args) => {
        start(...args);
        stats.sources += 1;
        stats.live.set(id, { source, when: args[0] ?? 0, offset: args[1] ?? 0 });
        record({ type: 'source-start', id, context: stats.id,
          audioTime: context.currentTime, when: args[0] ?? 0, offset: args[1] ?? 0,
          pitchRate: source.playbackRate.value, buffer: bufferID(source.buffer) });
      };
      source.stop = (...args) => {
        stop(...args);
        record({ type: 'source-stop', id, context: stats.id,
          audioTime: context.currentTime, when: args[0] ?? 0 });
      };
      source.addEventListener('ended', () => {
        if (stats.live.delete(id)) stats.sources -= 1;
        record({ type: 'source-ended', id, context: stats.id, audioTime: context.currentTime });
      });
      return source;
    }

    close() {
      return super.close().then(() => {
        const stats = statsByContext.get(this);
        stats.analyzers.length = 0;
        // Closing a context need not dispatch ended for its unfinished sources.
        stats.live.clear(); stats.sources = 0;
      });
    }
  }

  window.AudioContext = ProbedAudioContext;
  const levels = () => contexts.map((stats) => {
    let peak = 0;
    let energy = 0;
    let count = 0;
    for (const analyzer of stats.analyzers) {
      analyzer.getFloatTimeDomainData(stats.data);
      for (const value of stats.data) {
        peak = Math.max(peak, Math.abs(value));
        energy += value * value;
        count += 1;
      }
    }
    return { id: stats.id, state: stats.context.state, time: stats.context.currentTime,
      activeSources: stats.sources, peak, rms: Math.sqrt(energy / Math.max(1, count)),
      baseLatency: stats.context.baseLatency, outputLatency: stats.context.outputLatency,
      outputTimestamp: stats.context.getOutputTimestamp?.(),
      liveSources: [...stats.live].map(([id, item]) => ({ id, when: item.when, offset: item.offset,
        pitchRate: item.source.playbackRate.value, buffer: bufferID(item.source.buffer),
        queued: item.when > stats.context.currentTime })),
      decodedBuffers: stats.decoded.length,
      decodedBytes: stats.decoded.reduce((sum, item) => sum + item.length * item.channels * 4, 0) };
  });
  const presentation = () => {
    const element = document.querySelector('.spatial-viewport');
    const key = element && Object.keys(element).find((name) => name.startsWith('__reactFiber$'));
    let fiber = key ? element[key] : null;
    for (let depth = 0; fiber && depth < 12; depth++, fiber = fiber.return) {
      const clock = fiber.memoizedProps?.clock;
      if (clock?.current && Number.isFinite(clock.current.time)) return { ...clock.current };
    }
    throw Error('The actual scene clock could not be observed.');
  };
  window.__hpAudioProbe = {
    snapshot: () => ({ wall: performance.now(), clock: presentation(), contexts: levels(), events: [...events] }),
    audioSnapshot: () => ({ contexts: levels(), events: [...events] }),
    clockSnapshot: presentation,
    clearEvents: () => { events.length = 0; },
    mark: (label) => record({ type: 'mark', label, audioTimes: contexts.map((stats) => stats.context.currentTime) }),
    suspend: (id = 0) => contexts[id].context.suspend(),
    recordCanvas: async (seconds = 8, captureMotion = false) => {
      const stats = contexts.find((item) => item.context.state === 'running' && item.analyzers.length);
      const canvas = document.querySelector('canvas');
      if (!stats || !canvas || document.hidden) throw Error('A visible live scene and running audio output are required.');
      const mimeType = ['video/webm;codecs=vp9,opus', 'video/webm;codecs=vp8,opus']
        .find((value) => MediaRecorder.isTypeSupported(value));
      if (!mimeType) throw Error('This Helium instance has no supported video/audio recorder.');
      const audio = stats.context.createMediaStreamDestination(), analyzer = stats.analyzers[0];
      let video, recorder, stopTimer, audioConnected = false;
      const chunks = [], frameTimes = [], audioClocks = [];
      let frameRequest, observing = true, lastAudioWall = -Infinity;
      const clockSample = () => {
        const wall = performance.now(), clock = presentation(), context = stats.context;
        let outputTimestamp = null, timestampError = null;
        try { outputTimestamp = context.getOutputTimestamp?.() ?? null; }
        catch (error) { timestampError = String(error); }
        audioClocks.push({ wall, readEndWall: performance.now(), music: clock.time, rate: clock.rate,
          playing: clock.playing, state: context.state, contextTime: context.currentTime,
          baseLatency: context.baseLatency, outputLatency: context.outputLatency, outputTimestamp, timestampError });
        lastAudioWall = wall;
      };
      const frame = (time) => {
        frameTimes.push(time);
        if (performance.now() - lastAudioWall >= 100) clockSample();
        if (observing) frameRequest = requestAnimationFrame(frame);
      };
      const discardedEventsAtStart = discardedEvents;
      const start = { wall: performance.now(), audio: stats.context.currentTime, music: presentation().time };
      try {
        analyzer.connect(audio); audioConnected = true;
        video = canvas.captureStream(60);
        const stream = new MediaStream([...video.getVideoTracks(), ...audio.stream.getAudioTracks()]);
        recorder = new MediaRecorder(stream, { mimeType, videoBitsPerSecond: 6000000, audioBitsPerSecond: 192000 });
        const finished = new Promise((resolve, reject) => {
          recorder.addEventListener('dataavailable', (event) => { if (event.data.size) chunks.push(event.data); });
          recorder.addEventListener('stop', resolve, { once: true });
          recorder.addEventListener('error', (event) => reject(event.error ?? Error('MediaRecorder failed')), { once: true });
        });
        clockSample();
        frameRequest = requestAnimationFrame(frame);
        const requestedSeconds = Math.min(240, Math.max(2, seconds));
        recorder.start(1000);
        const deadline = new Promise((resolve) => { stopTimer = setTimeout(() => resolve('deadline'), requestedSeconds * 1000); });
        const stopReason = await Promise.race([finished.then(() => 'recorder-stopped'), deadline]);
        if (recorder.state !== 'inactive') recorder.stop();
        await finished;
        observing = false; cancelAnimationFrame(frameRequest);
        const end = { wall: performance.now(), audio: stats.context.currentTime, music: presentation().time };
        clockSample();
        const motion = captureMotion ? window.__hpMotionProbe.stop() : undefined;
        const audioObservation = {
          method: 'Raw Web Audio output timestamps and the actual scene clock sampled during RAF at most 10 Hz, plus recording boundaries. These are API estimates, not speaker or physical display measurements. The bounded source-event log can include earlier actions; use its wall/audio timestamps and recording boundaries.',
          contextID: stats.id, sampleRate: stats.context.sampleRate, clocks: audioClocks,
          capturedWall: performance.now(), decodedBuffers: stats.decoded.map(buffer => ({ ...buffer })), events: [...events],
          discardedEventsAtStart, discardedEventsAtEnd: discardedEvents,
        };
        const blob = new Blob(chunks, { type: mimeType });
        if (!blob.size) throw Error('No live media was captured.');
        const dataURL = await new Promise((resolve, reject) => {
          const reader = new FileReader(); reader.onload = () => resolve(reader.result); reader.onerror = reject;
          reader.readAsDataURL(blob);
        });
        return { data: dataURL.slice(dataURL.lastIndexOf(',') + 1), bytes: blob.size, mimeType, start, end, motion,
          requestedSeconds, stopReason,
          frameTimes, source: 'Live Helium canvas.captureStream plus the actual Web Audio output graph',
          audio: true, acousticOutputMeasured: false, audioObservation };
      } finally {
        observing = false; cancelAnimationFrame(frameRequest); clearTimeout(stopTimer);
        if (captureMotion) window.__hpMotionProbe?.stop();
        if (recorder && recorder.state !== 'inactive') recorder.stop();
        video?.getTracks().forEach((track) => track.stop());
        audio.stream.getTracks().forEach((track) => track.stop());
        if (audioConnected) analyzer.disconnect(audio);
      }
    },
    sample: (milliseconds = 1000) => new Promise((resolve) => {
      const snapshots = [];
      const start = performance.now();
      const timer = setInterval(() => {
        snapshots.push({ wall: performance.now(), clock: presentation(), contexts: levels() });
        if (performance.now() - start >= Math.min(10000, Math.max(100, milliseconds))) {
          clearInterval(timer);
          resolve(snapshots);
        }
      }, 50);
    }),
    restoreConstructor: () => { window.AudioContext = OriginalAudioContext; },
  };
  return { installed: true, contextsBeforeGesture: contexts.length };
})();

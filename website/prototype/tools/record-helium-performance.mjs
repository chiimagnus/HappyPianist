#!/usr/bin/env node
/**
 * Capture an owned, prewarmed Helium recital through the web-access Skill only.
 * The existing probes observe the app; this tool never advances its music clock.
 */
import { execFile } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import * as fs from 'node:fs/promises';
import { homedir } from 'node:os';
import { dirname, isAbsolute, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs, promisify } from 'node:util';

const runFile = promisify(execFile);
const officialScript = join(homedir(), '.codex/skills/automation/web-access/scripts/helium-remote.mjs');
const self = fileURLToPath(import.meta.url);
const chunkSize = 262144;
const playSelector = '[aria-label="播放演奏"]';
const publicAssets = ['performer.glb', 'piano.glb', 'piano-geometry.json', 'recital-motion.json'];
const probeNames = { audio: '__hpAudioProbe', motion: '__hpMotionProbe' };
const hash = (bytes) => createHash('sha256').update(bytes).digest('hex');
const callSource = (fn, ...args) => '(' + fn.toString() + ')(' + args.map(value => JSON.stringify(value)).join(',') + ')';
const delay = (ms) => new Promise(resolveDelay => setTimeout(resolveDelay, ms));
const inside = (root, path) => { const value = relative(root, path); return value === '' || (!value.startsWith('..' + sep) && value !== '..' && !isAbsolute(value)); };
const usage = 'node tools/record-helium-performance.mjs --owned-tab --tab ID --snapshot /absolute/frozen --install-probes\n'
  + 'node tools/record-helium-performance.mjs --owned-tab --tab ID --snapshot /absolute/frozen --output /absolute/recital.webm --seconds 210 [--partial]';

export function parseOptions(args) {
  const { values } = parseArgs({ args, strict: true, allowPositionals: false, options: {
    'owned-tab': { type: 'boolean' }, tab: { type: 'string' }, snapshot: { type: 'string' },
    output: { type: 'string' }, seconds: { type: 'string' }, 'install-probes': { type: 'boolean' },
    partial: { type: 'boolean' }, help: { type: 'boolean' },
  } });
  if (values.help) return { help: true };
  if (!values['owned-tab'] || !values.tab?.trim() || !isAbsolute(values.snapshot ?? ''))
    throw Error('An explicitly owned tab and absolute frozen snapshot are required.\n' + usage);
  if (values['install-probes']) {
    if (values.output || values.seconds || values.partial) throw Error('Probe installation does not record or start playback.');
    return { tab: values.tab, snapshot: values.snapshot, install: true };
  }
  const seconds = Number(values.seconds);
  if (!isAbsolute(values.output ?? '') || !values.output.endsWith('.webm') || !Number.isFinite(seconds) || seconds < 2 || seconds > 240)
    throw Error('Recording requires an absolute .webm output and explicit 2–240 seconds.\n' + usage);
  return { tab: values.tab, snapshot: values.snapshot, output: values.output, seconds, partial: values.partial === true };
}

export async function readSnapshot(path) {
  const root = await fs.realpath(path);
  const manifestBytes = await fs.readFile(join(root, 'review-source.json'));
  const manifest = JSON.parse(manifestBytes.toString('utf8'));
  if (!manifest || Array.isArray(manifest) || !Object.keys(manifest).length) throw Error('Invalid frozen source manifest.');
  for (const [name, expected] of Object.entries(manifest)) {
    if (isAbsolute(name) || name.split(/[\\/]/).includes('..') || !/^[a-f0-9]{64}$/.test(expected))
      throw Error('Invalid frozen source entry: ' + name);
    const target = await fs.realpath(join(root, name));
    if (!inside(root, target) || hash(await fs.readFile(target)) !== expected) throw Error('Frozen source changed: ' + name);
  }
  const piecePath = 'src/data/satie-gymnopedie-1.json';
  const probePaths = { audio: 'tools/audio-probe.js', motion: 'tools/live-motion-probe.js' };
  for (const name of [piecePath, ...Object.values(probePaths), ...publicAssets.map(name => 'public/assets/r1/' + name)])
    if (!manifest[name]) throw Error('The frozen manifest omits ' + name);
  const piece = JSON.parse(await fs.readFile(join(root, piecePath), 'utf8'));
  if (!piece.id || !Number.isFinite(piece.duration) || piece.duration <= 0 || !piece.notes?.length
    || piece.notes.some(note => !Number.isFinite(note.attackStart) || !Number.isFinite(note.releaseEnd)))
    throw Error('The frozen piece must contain explicit mechanical gates for every note.');
  const entry = (await fs.readFile(join(root, 'dist/index.html'), 'utf8')).match(/<script\b[^>]*\bsrc=["']([^"']+)["']/)?.[1];
  if (!entry?.startsWith('/assets/') || entry.includes('..') || /[?#]/.test(entry)) throw Error('No frozen production entry was found.');
  const served = { [entry]: hash(await fs.readFile(join(root, 'dist', entry))) };
  for (const name of publicAssets) {
    const url = '/assets/r1/' + name;
    served[url] = manifest['public' + url];
    if (hash(await fs.readFile(join(root, 'dist', url))) !== served[url]) throw Error('Built public asset differs from its source: ' + name);
  }
  const stageBytes = await fs.readFile(join(root, 'review-stage.json')).catch(error => { if (error.code === 'ENOENT') return null; throw error; });
  const probes = {};
  for (const [name, pathName] of Object.entries(probePaths)) probes[name] = await fs.readFile(join(root, pathName));
  return { root, piece, probes, served, provenance: {
    immutableSnapshot: true, manifestSHA256: hash(manifestBytes), entry,
    ...(stageBytes ? { stage: JSON.parse(stageBytes.toString('utf8')), stageSHA256: hash(stageBytes) } : {}),
    servedSHA256: served, sourceFileCount: Object.keys(manifest).length,
  } };
}

export function taggedProbeSource(bytes, name) {
  const source = bytes.toString('utf8');
  if (!Buffer.from(source).equals(bytes)) throw Error('Probe source must be valid UTF-8.');
  return callSource(async (name, source, sourceSHA256, sourceBytes) => {
    const before = window[name];
    const result = await (0, eval)(source);
    const after = window[name];
    if (after && after !== before) Object.defineProperty(after, '__hpReviewProvenance', { enumerable: true,
      value: Object.freeze({ sourceSHA256, sourceBytes, installedWallMS: performance.now(), documentTimeOrigin: performance.timeOrigin }) });
    if (!after || after.__hpReviewProvenance?.sourceSHA256 !== sourceSHA256
      || after.__hpReviewProvenance.documentTimeOrigin !== performance.timeOrigin)
      throw Error('Unknown or different probe bytes. Use a fresh owned tab and install before its first playback.');
    return { created: after !== before, result, provenance: after.__hpReviewProvenance };
  }, name, source, hash(bytes), bytes.length);
}

export function pageState(key) {
  const query = selector => document.querySelector(selector);
  const main = query('main.recital-room'), audio = window.__hpAudioProbe, job = key ? window[key] : undefined;
  return { url: location.href, documentTimeOrigin: performance.timeOrigin, userAgent: navigator.userAgent,
    visibility: document.visibilityState, focused: document.hasFocus(), ready: query('.spatial-viewport')?.dataset.ready,
    piece: main?.dataset.piece, playing: main?.dataset.playing, view: main?.dataset.view,
    rate: Number(query('[aria-label="播放速度"]')?.value), duration: Number(query('[aria-label="演奏进度"]')?.max),
    muted: Boolean(query('[aria-label="开启声音"]')), canvas: [...document.querySelectorAll('canvas')].map(c => [c.width, c.height]),
    controls: ['播放演奏', '暂停演奏', '取消准备'].filter(label => { const element = query('[aria-label="' + label + '"]'); return element && !element.disabled; }),
    alerts: [...document.querySelectorAll('#load-error,.audio-error[role="alert"],.render-error[role="alert"]')].map(element => element.textContent),
    scripts: [...document.scripts].map(script => script.src).filter(Boolean),
    clock: audio?.clockSnapshot() ?? null,
    contexts: audio?.audioSnapshot().contexts.map(({ id, state, time, activeSources, decodedBuffers, decodedBytes }) =>
      ({ id, state, time, activeSources, decodedBuffers, decodedBytes })) ?? [],
    probes: { audio: audio?.__hpReviewProvenance, motion: window.__hpMotionProbe?.__hpReviewProvenance },
    job: job ? { id: job.id, phase: job.phase, error: job.error, documentTimeOrigin: job.documentTimeOrigin,
      observations: job.observations, discardedObservations: job.discardedObservations,
      mediaMetadataLength: job.mediaMetadata?.length ?? 0, motionMetadataLength: job.motionMetadata?.length ?? 0 } : null };
}

export function assertReady(state, snapshot, recording) {
  const url = new URL(state.url);
  if (url.protocol !== 'http:' || !['127.0.0.1', 'localhost', '[::1]'].includes(url.hostname))
    throw Error('Only the explicitly owned local recital tab may be recorded.');
  if (state.ready !== 'true' || state.visibility !== 'visible' || state.alerts.length || state.canvas.length !== 1
    || state.canvas[0].some(size => !Number.isFinite(size) || size <= 0) || state.piece !== snapshot.piece.id
    || !Number.isFinite(state.duration) || Math.abs(state.duration - snapshot.piece.duration) > 1e-6
    || !state.scripts.some(source => { const script = new URL(source); return script.origin === url.origin && script.pathname === snapshot.provenance.entry; }))
    throw Error('The visible, ready tab does not match the frozen recital, or reports an error.');
  if (state.playing !== 'false' || !state.controls.includes('播放演奏') || state.muted)
    throw Error('Start from the owned, unmuted, paused recital.');
  if (!recording) return;
  if (!state.clock || state.clock.playing !== false || !Number.isFinite(state.clock.time) || Math.abs(state.clock.time) > 1e-6
    || ![.5, .75, 1, 1.25].includes(state.rate) || state.clock.rate !== state.rate)
    throw Error('Restart the paused recital to music time 0 before recording.');
  const contexts = state.contexts.filter(context => context.state !== 'closed');
  if (contexts.length !== 1 || contexts[0].state !== 'running' || contexts[0].activeSources !== 0 || contexts[0].decodedBuffers <= 0)
    throw Error('Prewarm through the real play button, pause, and restart. A single running, idle, sampled AudioContext is required.');
  for (const name of Object.keys(probeNames)) {
    if (state.probes[name]?.sourceSHA256 !== hash(snapshot.probes[name])
      || state.probes[name]?.documentTimeOrigin !== state.documentTimeOrigin)
      throw Error('Install the frozen probes before the first playback in this owned document.');
  }
}

export function startPageCapture(key, id, seconds, timeOrigin, expectedProbes) {
  if (performance.timeOrigin !== timeOrigin || window[key]) throw Error('The owned capture document changed.');
  const existing = window.__hpActivePerformanceCapture;
  if (existing && window[existing] && !['ready', 'failed'].includes(window[existing].phase)) throw Error('A capture is already active in this tab.');
  for (const [name, expected] of Object.entries(expectedProbes))
    if (window[name]?.__hpReviewProvenance?.sourceSHA256 !== expected) throw Error('Probe identity changed before recording.');
  const job = { id, phase: 'capturing', documentTimeOrigin: timeOrigin, observations: [], discardedObservations: 0 };
  window[key] = job; window.__hpActivePerformanceCapture = key;
  const observe = (type, detail) => {
    if (job.observations.length < 128) job.observations.push({ type, detail: String(detail).slice(0, 2000), wall: performance.now() });
    else job.discardedObservations++;
  };
  const error = event => observe('error', event.error?.stack ?? event.message);
  const rejection = event => observe('unhandledrejection', event.reason);
  const visibility = () => observe('visibilitychange', document.visibilityState);
  const pagehide = () => observe('pagehide', 'The capture document was hidden or replaced.');
  window.addEventListener('error', error); window.addEventListener('unhandledrejection', rejection);
  document.addEventListener('visibilitychange', visibility); window.addEventListener('pagehide', pagehide);
  // The official eval awaits returned promises. Retain this task on the page and return ordinary data immediately.
  job.task = (async () => {
    let motionStarted = false;
    try {
      window.__hpMotionProbe.start(); motionStarted = true;
      window.__hpAudioProbe.clearEvents(); window.__hpAudioProbe.mark('helium-performance-capture-start');
      job.media = await window.__hpAudioProbe.recordCanvas(seconds, true);
      const { data: mediaData, ...mediaMetadata } = job.media;
      job.mediaMetadata = JSON.stringify(mediaMetadata);
      job.phase = 'exporting-motion';
      job.motion = await window.__hpMotionProbe.export();
      const { data: motionData, ...motionMetadata } = job.motion;
      job.motionMetadata = JSON.stringify(motionMetadata);
      job.phase = 'ready';
    } catch (failure) {
      job.phase = 'failed'; job.error = String(failure?.stack ?? failure);
      if (motionStarted) window.__hpMotionProbe.stop();
    } finally {
      window.removeEventListener('error', error); window.removeEventListener('unhandledrejection', rejection);
      document.removeEventListener('visibilitychange', visibility); window.removeEventListener('pagehide', pagehide);
      if (window.__hpActivePerformanceCapture === key) delete window.__hpActivePerformanceCapture;
    }
  })();
  return { id, phase: job.phase, documentTimeOrigin: timeOrigin };
}

export async function downloadBase64(getChunk, length, output, expectedBytes, signature) {
  if (!Number.isSafeInteger(expectedBytes) || expectedBytes <= 0 || expectedBytes > 512 * 1024 * 1024
    || length !== 4 * Math.ceil(expectedBytes / 3)) throw Error('Invalid captured payload size.');
  const temporary = output + '.part', file = await fs.open(temporary, 'wx'), checksum = createHash('sha256');
  let written = 0;
  try {
    for (let offset = 0; offset < length; offset += chunkSize) {
      const encoded = await getChunk(offset, Math.min(offset + chunkSize, length));
      if (typeof encoded !== 'string' || encoded.length !== Math.min(chunkSize, length - offset)) throw Error('Incomplete payload chunk.');
      const bytes = Buffer.from(encoded, 'base64');
      if (bytes.toString('base64') !== encoded) throw Error('Noncanonical or corrupt base64 chunk.');
      if (offset === 0 && signature !== undefined && (bytes.length < 4 || bytes.readUInt32BE(0) !== signature)) throw Error('Unexpected capture file signature.');
      await file.writeFile(bytes); checksum.update(bytes); written += bytes.length;
      if (offset > 0 && offset % (chunkSize * 32) === 0) console.error(JSON.stringify({ transferring: output, bytes: written, expectedBytes }));
    }
    if (written !== expectedBytes) throw Error('Captured byte count changed in transfer.');
    await file.close();
    // A hard link publishes atomically without ever replacing an existing evidence file.
    await fs.link(temporary, output); await fs.unlink(temporary);
    return { bytes: written, sha256: checksum.digest('hex') };
  } finally { await file.close().catch(() => {}); }
}

function cadence(values) {
  const gaps = values.slice(1).map((value, index) => value - values[index]).sort((a, b) => a - b);
  const percentile = value => gaps[Math.min(gaps.length - 1, Math.floor(gaps.length * value))] ?? null;
  return { samples: values.length, medianGapMS: percentile(.5), p95GapMS: percentile(.95), p99GapMS: percentile(.99),
    maximumGapMS: gaps.at(-1) ?? null, gapsOver50MS: gaps.filter(gap => gap > 50).length, gapsOver100MS: gaps.filter(gap => gap > 100).length };
}

export function assessCapture(media, motion, bytes, piece, rate, observations, partial) {
  const failures = [], fail = reason => failures.push(reason);
  const epsilon = 1e-4; // Float32 at the current 200 s scale has ~15 microsecond resolution.
  const animationFrames = Array.isArray(media.frameTimes) ? media.frameTimes : [];
  if (animationFrames.length < 2 || animationFrames.some((value, index) => !Number.isFinite(value)
    || index > 0 && value <= animationFrames[index - 1])) fail('The animation-frame timestamps are incomplete or reversed.');
  if ([media.start.wall, media.end.wall, media.start.music, media.end.music, media.requestedSeconds].some(value => !Number.isFinite(value))
    || !media.audio || media.acousticOutputMeasured !== false || media.stopReason !== 'deadline'
    || media.end.wall - media.start.wall < media.requestedSeconds * 1000 - 100) fail('Media recording stopped early or lacks actual audio output evidence.');
  const clocks = media.audioObservation?.clocks ?? [], discarded = (media.audioObservation?.discardedEventsAtEnd ?? NaN) - (media.audioObservation?.discardedEventsAtStart ?? NaN);
  if (discarded !== 0) fail('The bounded audio event log discarded data.');
  if (clocks.length < 2 || clocks.some((clock, index) => clock.state !== 'running' || clock.rate !== rate
    || [clock.contextTime, clock.wall, clock.music].some(value => !Number.isFinite(value)) || index > 0 && (clock.wall < clocks[index - 1].wall || clock.contextTime < clocks[index - 1].contextTime)))
    fail('The recorded audio clock is incomplete or changed state/rate.');
  if (!Number.isInteger(motion.frames) || motion.frames < 2 || motion.frames > 16000 || !Number.isInteger(motion.stride)
    || motion.stride < 7 || motion.stride > 10000 || bytes.length !== motion.frames * motion.stride * 4
    || motion.bytes !== bytes.length || motion.type !== 'Float32' || motion.littleEndian !== true
    || motion.channels?.slice(0, 7).join(',') !== 'elapsedWallMS,musicSeconds,rate,playing,pedalDepth,renderFrame,cameraFov')
    throw Error('Invalid recorded pose layout.');
  const walls = [], music = [], renderFrames = [];
  let played = false;
  for (let frame = 0; frame < motion.frames; frame++) {
    const row = Array.from({ length: 7 }, (_, index) => bytes.readFloatLE((frame * motion.stride + index) * 4));
    if (row.some(value => !Number.isFinite(value)) || row[2] !== rate || ![0, 1].includes(row[3])
      || frame > 0 && (row[0] <= walls.at(-1) || row[1] + epsilon < music.at(-1) || row[5] <= renderFrames.at(-1)))
      fail('Invalid, reversed or changed recorded pose clock at frame ' + frame);
    if (played && row[3] === 0 && row[1] < piece.duration - epsilon) fail('Playback paused before the performance ended at frame ' + frame);
    played ||= row[3] === 1;
    walls.push(row[0]); music.push(row[1]); renderFrames.push(row[5]);
  }
  if (!played || Math.abs(media.start.music) > epsilon || Math.abs(motion.startClock?.time ?? Infinity) > epsilon) fail('Capture did not start before playback at music time 0.');
  if (observations.discardedObservations || observations.observations.length) fail('Capture observed a page error, visibility change, or discarded page observations.');
  const firstAttack = Math.min(...piece.notes.map(note => note.attackStart)), lastRelease = Math.max(...piece.notes.map(note => note.releaseEnd));
  const fullPerformanceCovered = music[0] <= firstAttack + epsilon && music.at(-1) >= lastRelease - epsilon
    && media.end.music >= piece.duration - epsilon && clocks.at(-1)?.music >= piece.duration - epsilon;
  if (!partial && !fullPerformanceCovered) fail('Recorded time range does not cover the complete mechanical and audio performance.');
  return { scope: partial ? 'partial-diagnostic' : 'full-performance', fullPerformanceCovered, performanceAccepted: false,
    failures: [...new Set(failures)], firstMusicSeconds: music[0], lastMusicSeconds: music.at(-1), mediaEndMusicSeconds: media.end.music,
    expected: { duration: piece.duration, firstAttackStart: firstAttack, lastReleaseEnd: lastRelease, rate },
    audioEventsDiscarded: discarded, audioSourceEvents: Object.fromEntries(['source-start', 'source-stop', 'source-ended']
      .map(type => [type, (media.audioObservation?.events ?? []).filter(event => event.type === type).length])),
    recordedPoses: cadence(walls), animationFrames: cadence(animationFrames),
    renderFrames: { first: renderFrames[0], last: renderFrames.at(-1), sampled: renderFrames.length, allRenderedFramesCaptured: false },
    limits: ['Pose sampling is capped at 60 Hz; cadence gaps are reported, not invented dropped-frame counts.',
      'Actual GLB surface/FK review and visual/listening acceptance remain required.',
      'Web Audio timestamps do not measure physical speaker/display synchronization.'] };
}

async function main() {
  const options = parseOptions(process.argv.slice(2));
  if (options.help) { console.log(usage); return; }
  const snapshot = await readSnapshot(options.snapshot);
  const transportSHA256 = hash(await fs.readFile(officialScript)), adapterSHA256 = hash(await fs.readFile(self));
  const official = async (command, ...args) => {
    if (!['info', 'activate', 'eval', 'click'].includes(command)) throw Error('Unsupported official Helium operation.');
    const { stdout } = await runFile(process.execPath, [officialScript, command, options.tab, ...args], {
      encoding: 'utf8', maxBuffer: 2 * 1024 * 1024, timeout: 35000,
    });
    return JSON.parse(stdout);
  };
  const evaluate = expression => official('eval', expression);
  const key = '__hpPerformanceCapture_' + randomUUID().replaceAll('-', '');
  const receipt = { version: 1, captureID: key, startedUTC: new Date().toISOString(), tab: options.tab, snapshot: snapshot.root,
    requestedSeconds: options.seconds, scope: options.partial ? 'partial-diagnostic' : 'full-performance',
    performanceAccepted: false, phase: 'preflight', observations: [], artifacts: {}, errors: [] };
  let initial, playbackOwned = false, outputReady = false;
  const state = () => evaluate(callSource(pageState, key));
  try {
    if (!options.install) {
      const parent = await fs.realpath(dirname(options.output));
      if (inside(snapshot.root, parent)) throw Error('Recordings must be outside the served frozen snapshot.');
      options.output = join(parent, options.output.slice(options.output.lastIndexOf(sep) + 1));
      for (const suffix of ['', '.json', '.motion.f32', '.motion.json', '.capture.json', '.part', '.motion.f32.part'])
        if (await fs.lstat(options.output + suffix).catch(error => { if (error.code === 'ENOENT') return null; throw error; }))
          throw Error('Evidence output already exists: ' + options.output + suffix);
      outputReady = true;
    }
    const info = await official('info'), url = new URL(info.url);
    if (url.protocol !== 'http:' || !['127.0.0.1', 'localhost', '[::1]'].includes(url.hostname)) throw Error('The specified tab is not the local owned recital.');
    await official('activate');
    initial = await state(); assertReady(initial, snapshot, !options.install);
    for (const [path, expected] of Object.entries(snapshot.served)) {
      const actual = await evaluate(callSource(async path => {
        const response = await fetch(path, { cache: 'no-store' });
        if (!response.ok) throw Error('Frozen resource is unavailable: ' + path);
        return [...new Uint8Array(await crypto.subtle.digest('SHA-256', await response.arrayBuffer()))].map(value => value.toString(16).padStart(2, '0')).join('');
      }, path));
      if (actual !== expected) throw Error('The tab serves different frozen bytes: ' + path);
    }
    if (options.install) {
      const probes = {};
      for (const [name, bytes] of Object.entries(snapshot.probes)) probes[name] = await evaluate(taggedProbeSource(bytes, probeNames[name]));
      console.log(JSON.stringify({ installed: true, tab: options.tab, provenance: snapshot.provenance, probes, state: await state(),
        next: 'Use official Helium clicks to play until samples are ready, pause, then restart to 0 before recording.' }, null, 2));
      return;
    }
    if (!options.partial && options.seconds < Math.ceil(snapshot.piece.duration / initial.rate) + 3)
      throw Error('The requested capture budget cannot cover the full performance plus startup. Use an explicit partial diagnostic for a smoke test.');
    const provenance = { ...snapshot.provenance, probes: initial.probes,
      runtime: { node: process.version, helium: { userAgent: initial.userAgent }, transport: { path: officialScript, sha256: transportSHA256 } },
      capture: { adapterSHA256, captureID: key, tab: options.tab, documentTimeOrigin: initial.documentTimeOrigin, initialState: initial } };
    receipt.provenance = provenance;
    await evaluate(callSource(startPageCapture, key, key, options.seconds, initial.documentTimeOrigin,
      Object.fromEntries(Object.entries(snapshot.probes).map(([name, bytes]) => [probeNames[name], hash(bytes)]))));
    let current = await state();
    receipt.captureStart = current;
    assertReady(current, snapshot, true);
    if (current.job?.phase !== 'capturing' || current.documentTimeOrigin !== initial.documentTimeOrigin)
      throw Error(current.job?.error ?? 'Capture did not start in the verified document.');
    receipt.phase = 'capturing'; playbackOwned = true;
    receipt.playClick = await official('click', playSelector);
    const deadline = Date.now() + (options.seconds + 45) * 1000;
    let lastProgress = 0;
    while (true) {
      current = await state();
      receipt.observations.push({ observedUTC: new Date().toISOString(), ...current });
      if (current.documentTimeOrigin !== initial.documentTimeOrigin || current.job?.id !== key) throw Error('The capture document was replaced.');
      if (current.alerts.length || current.muted || current.visibility !== 'visible') receipt.errors.push('The live recital reported an alert, muted audio, or became hidden.');
      if (current.piece !== initial.piece || current.rate !== initial.rate || Object.keys(probeNames).some(name =>
        current.probes[name]?.sourceSHA256 !== initial.probes[name].sourceSHA256)) receipt.errors.push('The live piece, rate, or probe identity changed.');
      if (['ready', 'failed'].includes(current.job.phase)) break;
      if (Date.now() > deadline) throw Error('Timed out waiting for the bounded page capture; any retained page payload is diagnostic only.');
      if (Date.now() - lastProgress > 15000) { console.error(JSON.stringify({ phase: current.job.phase, musicSeconds: current.clock?.time, playing: current.clock?.playing })); lastProgress = Date.now(); }
      await delay(2000);
    }
    receipt.pageCapture = current.job;
    receipt.phase = 'transferring';
    const payload = 'window[' + JSON.stringify(key) + ']';
    const metadata = {};
    for (const kind of ['media', 'motion']) {
      const length = current.job[kind + 'MetadataLength'];
      if (!length) continue;
      if (!Number.isSafeInteger(length) || length > 16 * 1024 * 1024) throw Error('Invalid capture metadata size.');
      const chunks = [];
      for (let offset = 0; offset < length; offset += chunkSize) {
        const value = await evaluate(payload + '.' + kind + 'Metadata.slice(' + offset + ',' + Math.min(length, offset + chunkSize) + ')');
        if (typeof value !== 'string' || value.length !== Math.min(chunkSize, length - offset)) throw Error('Incomplete capture metadata.');
        chunks.push(value);
      }
      metadata[kind] = JSON.parse(chunks.join(''));
      const output = options.output + (kind === 'motion' ? '.motion.f32' : '');
      const expression = payload + '.' + kind + '.data';
      const encodedLength = await evaluate(expression + '.length');
      receipt.artifacts[output] = await downloadBase64((start, end) => evaluate(expression + '.slice(' + start + ',' + end + ')'),
        encodedLength, output, metadata[kind].bytes, kind === 'media' ? 0x1a45dfa3 : undefined);
      const metadataOutput = options.output + (kind === 'motion' ? '.motion.json' : '.json');
      const bytes = Buffer.from(JSON.stringify({ ...metadata[kind], provenance }, null, 2) + '\n');
      await fs.writeFile(metadataOutput, bytes, { flag: 'wx' });
      receipt.artifacts[metadataOutput] = { bytes: bytes.length, sha256: hash(bytes) };
      console.error(JSON.stringify({ saved: output, ...receipt.artifacts[output] }));
    }
    if (current.job.phase === 'failed') throw Error(current.job.error);
    if (metadata.media.requestedSeconds !== options.seconds) throw Error('The page recorded a different duration budget.');
    receipt.coverage = assessCapture(metadata.media, metadata.motion, await fs.readFile(options.output + '.motion.f32'),
      snapshot.piece, initial.rate, current.job, options.partial);
    receipt.errors.push(...receipt.coverage.failures);
    const after = await readSnapshot(snapshot.root);
    if (JSON.stringify(after.provenance) !== JSON.stringify(snapshot.provenance)
      || hash(await fs.readFile(officialScript)) !== transportSHA256 || hash(await fs.readFile(self)) !== adapterSHA256)
      throw Error('Frozen inputs or capture tooling changed during recording.');
    if (receipt.errors.length) throw Error('Capture requires review: ' + [...new Set(receipt.errors)].join(' '));
    receipt.phase = 'saved';
    await evaluate('delete window[' + JSON.stringify(key) + ']; true');
  } catch (error) {
    receipt.phase = 'failed'; receipt.errors.push(String(error?.stack ?? error)); throw error;
  } finally {
    if (playbackOwned) {
      try {
        const current = await state();
        if (current.documentTimeOrigin === initial.documentTimeOrigin) {
          const label = current.controls.find(value => value === '暂停演奏' || value === '取消准备');
          if (label) receipt.pauseClick = await official('click', '[aria-label="' + label + '"]');
        }
      } catch (error) { receipt.errors.push('Owned playback cleanup failed: ' + String(error)); receipt.phase = 'failed'; }
    }
    if (outputReady) {
      receipt.finishedUTC = new Date().toISOString();
      await fs.writeFile(options.output + '.capture.json', JSON.stringify(receipt, null, 2) + '\n', { flag: 'wx' });
      console.log(JSON.stringify({ receipt: options.output + '.capture.json', phase: receipt.phase, coverage: receipt.coverage }, null, 2));
      if (receipt.phase !== 'saved') process.exitCode = 1;
    }
  }
}

if (process.argv[1] && resolve(process.argv[1]) === self) main().catch(error => { console.error(error.stack ?? String(error)); process.exitCode = 1; });

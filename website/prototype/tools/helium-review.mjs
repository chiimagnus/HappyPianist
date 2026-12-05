#!/usr/bin/env node
// Review an existing Helium tab. Capture only activates the verified running application.
import fs from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';

const [command, targetId, outputPath, secondsArgument] = process.argv.slice(2);
if ((!targetId && !['window', 'isolated'].includes(command)) || !['state', 'capture', 'evaluate', 'record', 'window', 'isolated', 'canvas', 'resize', 'inject', 'record-canvas', 'interact', 'inspect', 'background'].includes(command)) {
  throw new Error('Usage: node tools/helium-review.mjs state|capture|evaluate|interact|inject|record|record-canvas|resize <targetId> [file] [seconds]');
}
function inspectHeliumListener() {
  const run = (file, args) => execFileSync(file, args, { encoding: 'utf8' }).trim();
  const listeners = run('/usr/sbin/lsof', ['-nP', '-iTCP:9222', '-sTCP:LISTEN', '-Fp']);
  const pids = [...new Set(listeners.split('\n').filter(line => /^p[1-9]\d*$/.test(line)).map(line => Number(line.slice(1))))];
  if (pids.length !== 1) throw new Error('Port 9222 must have exactly one verified existing Helium listener.');
  const pid = pids[0], executable = run('/bin/ps', ['-ww', '-p', String(pid), '-o', 'comm=']);
  const commandLine = run('/bin/ps', ['-ww', '-p', String(pid), '-o', 'command=']);
  const required = '/Applications/Helium.app/Contents/MacOS/Helium';
  if (executable !== required || !commandLine.startsWith(required + ' ')
    || !/(?:^|\s)--remote-debugging-port(?:=|\s+)9222(?:\s|$)/.test(commandLine))
    throw new Error('The actual port 9222 listener is not the existing Helium debugging process. No fallback browser is permitted.');
  const plist = '/Applications/Helium.app/Contents/Info.plist';
  const bundle = Object.fromEntries(['CFBundleIdentifier', 'CFBundleExecutable', 'CFBundleShortVersionString', 'CFBundleVersion']
    .map(key => [key, run('/usr/libexec/PlistBuddy', ['-c', 'Print :' + key, plist])]));
  if (bundle.CFBundleIdentifier !== 'net.imput.helium' || bundle.CFBundleExecutable !== 'Helium')
    throw new Error('The listener executable does not have the expected Helium bundle identity.');
  return { pid, executable, commandLine, port: 9222, bundle };
}
const heliumRuntime = inspectHeliumListener();
const version = JSON.parse(execFileSync('/usr/bin/curl', ['--fail', '--silent', '--show-error', '--max-time', '15', '--noproxy', '*', 'http://localhost:9222/json/version'], { encoding: 'utf8' }));
const debuggerURL = new URL(version.webSocketDebuggerUrl);
if (debuggerURL.protocol !== 'ws:' || !['localhost', '127.0.0.1', '[::1]'].includes(debuggerURL.hostname) || debuggerURL.port !== '9222')
  throw new Error('The verified Helium listener returned a nonlocal debugging endpoint.');
const ws = new WebSocket(debuggerURL);
await new Promise((resolve, reject) => { ws.addEventListener('open', resolve, { once: true }); ws.addEventListener('error', reject, { once: true }); });
let id = 0;
const pending = new Map();
const errors = [];
let screencast;
ws.addEventListener('message', ({ data }) => {
  const message = JSON.parse(String(data));
  if (message.method === 'Page.screencastFrame') { screencast?.(message.params, message.sessionId); return; }
  if (message.method === 'Runtime.exceptionThrown') errors.push(message.params.exceptionDetails);
  if (message.method === 'Runtime.consoleAPICalled' && message.params.type === 'error') errors.push(message.params.args.map((arg) => arg.description ?? arg.value));
  if (message.method === 'Log.entryAdded' && message.params.entry.level === 'error') errors.push(message.params.entry);
  if (!message.id) return;
  const entry = pending.get(message.id);
  if (!entry) return;
  pending.delete(message.id); clearTimeout(entry.timer);
  if (message.error) entry.reject(new Error(JSON.stringify(message.error))); else entry.resolve(message.result ?? {});
});
function send(method, params = {}, sessionId, timeoutMS = 12000) {
  return new Promise((resolve, reject) => {
    const key = ++id;
    const timer = setTimeout(() => { pending.delete(key); reject(new Error('Helium timeout: ' + method + (method === 'Runtime.evaluate' ? ' ' + String(params.expression).slice(0,80) : ''))); }, timeoutMS);
    pending.set(key, { resolve, reject, timer });
    ws.send(JSON.stringify({ id: key, method, params, ...(sessionId ? { sessionId } : {}) }));
  });
}
let session;
let focusChanged = false;
let liveMotionStarted = false;
let ownedPlaybackStarted = false;
let backgroundTarget;
const exportedPayloadKey = '__hpReviewExport_' + Date.now();
async function evaluate(expression, timeoutMS) {
  const result = await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true, userGesture: ['interact', 'record-canvas', 'background'].includes(command) }, session, timeoutMS);
  if (result.exceptionDetails) throw new Error(result.exceptionDetails.exception?.description ?? JSON.stringify(result.exceptionDetails));
  return result.result?.value;
}

function taggedProbeSource(bytes, name) {
  const source = bytes.toString('utf8');
  if (!Buffer.from(source, 'utf8').equals(bytes)) throw new Error('Probe source must be valid UTF-8.');
  const sourceSHA256 = createHash('sha256').update(bytes).digest('hex');
  const script = `(async () => {
    const name = ${JSON.stringify(name)}, before = window[name];
    const result = await (0, eval)(${JSON.stringify(source)});
    const after = window[name];
    if (after && after !== before) Object.defineProperty(after, '__hpReviewProvenance', {
      value: Object.freeze({ sourceSHA256: ${JSON.stringify(sourceSHA256)}, sourceBytes: ${bytes.length},
        installedWallMS: performance.now(), documentTimeOrigin: performance.timeOrigin }), enumerable: true
    });
    if (!after || after.__hpReviewProvenance?.sourceSHA256 !== ${JSON.stringify(sourceSHA256)})
      throw Error('The existing ' + name + ' has unknown or different source bytes; reinject/reload this owned review tab.');
    return { created: after !== before, result, provenance: after.__hpReviewProvenance };
  })()`;
  return { script, sourceSHA256 };
}
async function probeProvenance(name, expectedSHA256) {
  const provenance = await evaluate(`window[${JSON.stringify(name)}]?.__hpReviewProvenance ?? null`);
  if (!provenance || provenance.sourceSHA256 !== expectedSHA256)
    throw new Error('The existing ' + name + ' has unknown or different source bytes; run inject on this owned review tab before recording.');
  return provenance;
}

// Large recordings exceed the reliable single-message size of this Helium CDP connection.
async function downloadBase64(expression, path, expectedBytes, signature) {
  const length = await evaluate(`(${expression}).length`);
  if (!Number.isInteger(length) || length <= 0 || length % 4 !== 0) throw new Error('Invalid captured payload length');
  const temporary = path + '.part';
  let written = 0;
  const file = await fs.open(temporary, 'w');
  try {
    for (let offset = 0; offset < length; offset += 262144) {
      const encoded = await evaluate(`(${expression}).slice(${offset},${offset + 262144})`);
      if (encoded.length !== Math.min(262144, length - offset)) throw new Error('Incomplete captured payload');
      const bytes = Buffer.from(encoded, 'base64');
      if (offset === 0 && signature !== undefined && bytes.readUInt32BE(0) !== signature)
        throw new Error('The captured payload has an unexpected file signature');
      await file.writeFile(bytes);
      written += bytes.length;
    }
    if (written !== expectedBytes) throw new Error('The captured payload byte count changed in transfer');
    await file.close();
    await fs.rename(temporary, path);
  } finally {
    await file.close().catch(() => {});
    await fs.unlink(temporary).catch(() => {});
  }
}
// Keep a captured frame immutable while transferring bounded CDP responses.
async function captureCanvas(path) {
  const key = '__hpCanvasCapture_' + Date.now();
  try {
    const length = await evaluate(`new Promise((resolve,reject)=>{const timer=setTimeout(()=>reject(Error('No live WebGL frame received')),5000);requestAnimationFrame(()=>{clearTimeout(timer);try{const canvas=document.querySelector('canvas');if(!canvas)throw Error('No live canvas');window[${JSON.stringify(key)}]=canvas.toDataURL('image/png');resolve(window[${JSON.stringify(key)}].length);}catch(error){reject(error);}});})`);
    const chunks = [];
    for (let offset = 0; offset < length; offset += 262144)
      chunks.push(await evaluate(`window[${JSON.stringify(key)}].slice(${offset},${offset + 262144})`));
    const url = chunks.join('');
    if (url.length !== length || !url.startsWith('data:image/png;base64,')) throw new Error('Incomplete live canvas image');
    const bytes = Buffer.from(url.slice(url.indexOf(',') + 1), 'base64');
    if (bytes.readUInt32BE(0) !== 0x89504e47) throw new Error('The captured frame is not a PNG');
    await fs.writeFile(path, bytes);
    return { bytes: bytes.length };
  } finally {
    await evaluate(`delete window[${JSON.stringify(key)}]`, 2000).catch(() => {});
  }
}
try {
  const cdpRuntime = await send('Browser.getVersion');
  if (command === 'isolated' || command === 'window') {
    const context = command === 'isolated'
      ? await send('Target.createBrowserContext', { disposeOnDetach: false }) : {};
    const created = await send('Target.createTarget', { url: 'http://127.0.0.1:5174/', ...context,
      ...(command === 'window' ? { newWindow: true, width: 1440, height: 1000, background: false } : { background: true }) });
    console.log(JSON.stringify({ ...created, ...context }));
    ws.close();
    process.exit(0);
  }
  const info = await send('Target.getTargetInfo', { targetId });
  if (!info.targetInfo.url.startsWith('http://127.0.0.1:5173/') && !info.targetInfo.url.startsWith('http://127.0.0.1:5174/')) throw new Error('Only the owned local HappyPianist tab can be reviewed.');
  session = (await send('Target.attachToTarget', { targetId, flatten: true })).sessionId;
  await send('Runtime.enable', {}, session);
  if (command === 'state') {
    const window = await send('Browser.getWindowForTarget', { targetId });
    const state = await evaluate(`({title:document.title,visibility:document.visibilityState,focused:document.hasFocus(),ready:document.querySelector('.spatial-viewport')?.dataset.ready,error:document.querySelector('#load-error')?.innerText,canvas:[...document.querySelectorAll('canvas')].map(c=>[c.width,c.height]),body:document.body.innerText.slice(-900)})`);
    console.log(JSON.stringify({ window, state, errors }, null, 2));
  } else if (command === 'background') {
    execFileSync('/usr/bin/open', ['-a', '/Applications/Helium.app']);
    await send('Target.activateTarget', { targetId });
    await send('Page.bringToFront', {}, session);
    const { windowId } = await send('Browser.getWindowForTarget', { targetId });
    const observe = `({visibility:document.visibilityState,playing:document.querySelector('main')?.dataset.playing,...window.__hpAudioProbe.snapshot()})`;
    await evaluate(`window.__hpVisibilityEvents=[];window.__hpVisibilityListener=()=>window.__hpVisibilityEvents.push({wall:performance.now(),hidden:document.hidden,clock:window.__hpAudioProbe.clockSnapshot()});document.addEventListener('visibilitychange',window.__hpVisibilityListener);true`);
    ownedPlaybackStarted = await evaluate(`document.querySelector('main')?.dataset.playing !== 'true'`);
    await evaluate(`(async()=>{if(document.hidden)throw Error('The actual review tab is not visible');document.querySelector('[aria-label="播放演奏"]')?.click();for(let i=0;i<60&&document.querySelector('main')?.dataset.playing!=='true';i++)await new Promise(r=>setTimeout(r,50));if(document.querySelector('main')?.dataset.playing!=='true')throw Error('Playback did not start');await new Promise(r=>setTimeout(r,300));})()`);
    const before = await evaluate(observe);
    backgroundTarget = (await send('Target.createTarget', { url: 'about:blank', newWindow: false, background: false })).targetId;
    const backgroundWindow = await send('Browser.getWindowForTarget', { targetId: backgroundTarget });
    if (backgroundWindow.windowId !== windowId) throw new Error('The temporary tab did not open in the owned review window.');
    await send('Target.activateTarget', { targetId: backgroundTarget });
    await evaluate(`(async()=>{for(let i=0;i<30&&!document.hidden;i++)await new Promise(r=>setTimeout(r,100));if(!document.hidden)throw Error('Helium did not actually hide the review tab');await new Promise(r=>setTimeout(r,400));})()`);
    const hidden = await evaluate(observe);
    await send('Target.activateTarget', { targetId });
    await send('Page.bringToFront', {}, session);
    await evaluate(`(async()=>{for(let i=0;i<30&&document.hidden;i++)await new Promise(r=>setTimeout(r,100));if(document.hidden)throw Error('Helium did not restore the visible review tab');await new Promise(r=>setTimeout(r,300));})()`);
    const restored = await evaluate(observe);
    await evaluate(`(async()=>{document.querySelector('[aria-label="播放演奏"]')?.click();for(let i=0;i<60&&document.querySelector('main')?.dataset.playing!=='true';i++)await new Promise(r=>setTimeout(r,50));await new Promise(r=>setTimeout(r,400));})()`);
    const resumed = await evaluate(observe);
    const events = await evaluate('window.__hpVisibilityEvents');
    const passed = hidden.visibility === 'hidden' && hidden.playing === 'false' && hidden.contexts.every(c => c.activeSources === 0)
      && restored.visibility === 'visible' && restored.playing === 'false' && Math.abs(restored.clock.time-hidden.clock.time) < .001
      && resumed.playing === 'true' && resumed.clock.time > restored.clock.time + .2;
    console.log(JSON.stringify({ targetId, before, hidden, restored, resumed, events, passed, errors }, null, 2));
    if (!passed) throw new Error('Real background / resume acceptance failed.');
  } else if (command === 'inspect') {
    execFileSync('/usr/bin/open', ['-a', '/Applications/Helium.app']);
    const review = JSON.parse(await fs.readFile(outputPath, 'utf8'));
    await send('Target.activateTarget', { targetId });
    await send('Page.bringToFront', {}, session);
    await send('Emulation.setFocusEmulationEnabled', { enabled: true }, session);
    focusChanged = true;
    if (review.viewport) {
      const { width, height } = review.viewport;
      if (!Number.isInteger(width) || !Number.isInteger(height) || width < 320 || width > 2560 || height < 480 || height > 1600)
        throw new Error('Review viewport must be 320–2560 by 480–1600 pixels.');
      await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false }, session);
    }
    if (review.media) {
      if (!['reduce', 'no-preference'].includes(review.media)) throw new Error('Expected reduce or no-preference');
      await send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-reduced-motion', value: review.media }] }, session);
    }
    await evaluate(`document.dispatchEvent(new Event('visibilitychange')); true`);
    if (review.beforeScript) await evaluate(await fs.readFile(review.beforeScript, 'utf8'));
    if (review.input) {
      if (!Array.isArray(review.input) || review.input.length > 40) throw new Error('At most 40 pointer events per review');
      for (const event of review.input) await send('Input.dispatchMouseEvent', event, session);
    }
    if (review.keys) {
      if (!Array.isArray(review.keys) || review.keys.length > 40) throw new Error('At most 40 keyboard events per review');
      for (const event of review.keys) await send('Input.dispatchKeyEvent', event, session);
    }
    const state = await evaluate(await fs.readFile(review.script, 'utf8'), 45000);
    if (review.screenshot) {
      if (review.capture === 'canvas') {
        await captureCanvas(review.screenshot);
      } else {
        const { data } = await send('Page.captureScreenshot', { format: 'png', fromSurface: true }, session);
        await fs.writeFile(review.screenshot, Buffer.from(data, 'base64'));
      }
    }
    console.log(JSON.stringify({ targetId, viewport: review.viewport, media: review.media, screenshot: review.screenshot,
      screenshotKind: review.capture === 'canvas' ? 'live WebGL frame without UI' : 'page', state, errors }, null, 2));
  } else if (command === 'evaluate' || command === 'interact') {
    if (command === 'interact') {
      execFileSync('/usr/bin/open', ['-a', '/Applications/Helium.app']);
      await send('Target.activateTarget', { targetId });
      await send('Page.bringToFront', {}, session);
      await send('Emulation.setFocusEmulationEnabled', { enabled: true }, session);
      focusChanged = true;
      await evaluate(`document.dispatchEvent(new Event('visibilitychange')); true`);
    }
    const expression = await fs.readFile(outputPath, 'utf8');
    console.log(JSON.stringify(await evaluate(expression), null, 2));
  } else if (command === 'inject') {
    const probe = taggedProbeSource(await fs.readFile(outputPath), '__hpAudioProbe');
    await send('Page.enable', {}, session);
    const injection = await send('Page.addScriptToEvaluateOnNewDocument', { source: probe.script }, session);
    await send('Page.reload', { ignoreCache: true }, session);
    let installed = false;
    for (let attempt = 0; attempt < 40 && !installed; attempt++) {
      await new Promise((resolve) => setTimeout(resolve, 100));
      try { installed = (await probeProvenance('__hpAudioProbe', probe.sourceSHA256)).sourceSHA256 === probe.sourceSHA256; } catch { /* Navigation replaced the execution context or the old probe is unverified. */ }
    }
    if (!installed) throw new Error('The new Helium document did not create the verified audio probe; an older unmarked injection must be removed before reloading this owned tab.');
    const state = await evaluate(`new Promise(resolve=>{const start=performance.now();function check(){const error=document.querySelector('#load-error,.render-error[role="alert"]');const ready=document.querySelector('.spatial-viewport')?.dataset.ready==='true';if(error||ready||performance.now()-start>9000)resolve({ready,error:error?.textContent,loading:Boolean(document.querySelector('.scene-loading')),injectedWebGLUnavailable:window.__hpInjectedWebGLUnavailable===true,canvases:document.querySelectorAll('canvas').length,playing:document.querySelector('main')?.dataset.playing??null,audio:window.__hpAudioProbe?.audioSnapshot?.(),body:document.body.innerText.slice(-900)});else setTimeout(check,50);}check();})`);
    if (secondsArgument) {
      await send('Target.activateTarget', { targetId });
      await send('Page.bringToFront', {}, session);
      const { data } = await send('Page.captureScreenshot', { format: 'png', fromSurface: true }, session);
      await fs.writeFile(secondsArgument, Buffer.from(data, 'base64'));
    }
    console.log(JSON.stringify({ injection, targetId, reloaded: true, installed,
      provenance: await probeProvenance('__hpAudioProbe', probe.sourceSHA256),
      runtime: { node: process.version, helium: heliumRuntime, cdp: cdpRuntime }, state, errors }, null, 2));
  } else if (command === 'record-canvas') {
    if (!outputPath) throw new Error('A WebM output path is required');
    await send('Target.activateTarget', { targetId });
    await send('Page.bringToFront', {}, session);
    await send('Emulation.setFocusEmulationEnabled', { enabled: true }, session);
    focusChanged = true;
    const seconds = Math.min(240, Math.max(2, Number(secondsArgument) || 8));
    let provenance = { immutableSnapshot: false };
    if (info.targetInfo.url.startsWith('http://127.0.0.1:5174/')) {
      const snapshot = '/tmp/happypianist-r1-review/';
      const manifest = await fs.readFile(snapshot + 'review-source.json');
      const stage = JSON.parse(await fs.readFile(snapshot + 'review-stage.json', 'utf8'));
      const entry = (await fs.readFile(snapshot + 'dist/index.html', 'utf8')).match(/<script[^>]+src="([^"]+)"/)?.[1];
      const scripts = await evaluate('[...document.scripts].map(script => script.src).filter(Boolean)');
      if (!entry || !scripts.some(url => new URL(url).pathname === entry))
        throw new Error('The tab does not contain the currently frozen build; reload before recording.');
      provenance = { immutableSnapshot: true, manifestSHA256: createHash('sha256').update(manifest).digest('hex'), stage, entry };
    }
    const captureMotion = process.argv[6] === 'motion';
    const audioSource = await fs.readFile(new URL('./audio-probe.js', import.meta.url));
    const audio = await probeProvenance('__hpAudioProbe', createHash('sha256').update(audioSource).digest('hex'));
    let motion;
    if (captureMotion) {
      const probe = taggedProbeSource(await fs.readFile(new URL('./live-motion-probe.js', import.meta.url)), '__hpMotionProbe');
      await evaluate(probe.script);
      motion = await probeProvenance('__hpMotionProbe', probe.sourceSHA256);
    }
    provenance = { ...provenance, runtime: { node: process.version, helium: heliumRuntime, cdp: cdpRuntime },
      probes: { audio, ...(motion ? { motion } : {}) } };
    ownedPlaybackStarted = await evaluate(`document.querySelector('main')?.dataset.playing !== 'true'`);
    await evaluate(`(async()=>{document.dispatchEvent(new Event('visibilitychange')); if(document.querySelector('main')?.dataset.playing!=='true')document.querySelector('[aria-label="播放演奏"]')?.click();for(let i=0;i<60&&document.querySelector('main')?.dataset.playing!=='true';i++)await new Promise(r=>setTimeout(r,50));if(document.querySelector('main')?.dataset.playing!=='true')throw Error('The actual performance did not start for recording.');})()`);
    if (captureMotion) {
      await evaluate('window.__hpMotionProbe.start()');
      liveMotionStarted = true;
    }
    const payload = `window[${JSON.stringify(exportedPayloadKey)}]`;
    const metadata = await evaluate(`(async()=>{${payload}=await window.__hpAudioProbe.recordCanvas(${seconds},${captureMotion});const {data,...metadata}=${payload};return metadata;})()`, (seconds + 20) * 1000);
    metadata.provenance = provenance;
    await downloadBase64(payload + '.data', outputPath, metadata.bytes, 0x1a45dfa3);
    await evaluate(`delete ${payload}`);
    await fs.writeFile(outputPath + '.json', JSON.stringify(metadata, null, 2));
    if (captureMotion) {
      const poses = await evaluate(`(async()=>{${payload}=await window.__hpMotionProbe.export();const {data,...metadata}=${payload};return metadata;})()`, 30000);
      if (poses.bytes !== poses.frames * poses.stride * 4)
        throw new Error('The actual pose stream has an unexpected frame layout.');
      await downloadBase64(payload + '.data', outputPath + '.motion.f32', poses.bytes);
      await evaluate(`delete ${payload}`);
      await fs.writeFile(outputPath + '.motion.json', JSON.stringify({ ...poses, provenance }, null, 2));
    }
    console.log(JSON.stringify({ path: outputPath, bytes: metadata.bytes, frames: metadata.frameTimes.length,
      audio: metadata.audio, start: metadata.start, end: metadata.end, errors }));
  } else if (command === 'resize') {
    const { windowId } = await send('Browser.getWindowForTarget', { targetId });
    await send('Browser.setWindowBounds', { windowId, bounds: { windowState: 'normal' } });
    await send('Browser.setWindowBounds', { windowId, bounds: { left: 70, top: 65, width: 1440, height: 1000 } });
    await send('Target.activateTarget', { targetId });
    console.log(JSON.stringify(await send('Browser.getWindowForTarget', { targetId })));
  } else if (command === 'canvas') {
    if (!outputPath) throw new Error('A screenshot path is required');
    execFileSync('/usr/bin/open', ['-a', '/Applications/Helium.app']);
    await send('Target.activateTarget', { targetId });
    await send('Page.bringToFront', {}, session);
    await send('Emulation.setFocusEmulationEnabled', { enabled: true }, session);
    focusChanged = true;
    await evaluate(`document.dispatchEvent(new Event('visibilitychange')); true`);
    const capture = await captureCanvas(outputPath);
    console.log(JSON.stringify({ path: outputPath, kind: 'live WebGL frame', ...capture, errors }));
  } else if (command === 'capture') {
    if (!outputPath) throw new Error('A screenshot path is required');
    // Helium's macOS compositor can be occluded in another full-screen Space.
    // Activate the already verified Helium application, without creating another browser instance.
    execFileSync('/usr/bin/open', ['-a', '/Applications/Helium.app']);
    await send('Target.activateTarget', { targetId });
    await send('Page.bringToFront', {}, session);
    await send('Emulation.setFocusEmulationEnabled', { enabled: true }, session);
    focusChanged = true;
    console.error('Helium capture: focus configured');
    const visibility = await evaluate(`({visibility:document.visibilityState,focused:document.hasFocus()})`);
    console.error('Helium capture: visibility ' + JSON.stringify(visibility));
    await evaluate(`document.dispatchEvent(new Event('visibilitychange')); true`);
    await evaluate(`new Promise(resolve=>{const start=performance.now();function check(){if(document.querySelector('.spatial-viewport')?.dataset.ready==='true'||document.querySelector('#load-error')||performance.now()-start>6000)resolve(true);else setTimeout(check,50);}check();})`);
    console.error('Helium capture: scene readiness checked');
    const { data } = await send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: false, fromSurface: true }, session);
    await fs.writeFile(outputPath, Buffer.from(data, 'base64'));
    console.log(JSON.stringify({ path: outputPath, kind: 'page', visibility, errors }));
  } else if (command === 'record') {
    if (!outputPath) throw new Error('An MP4 output path is required');
    const seconds = Math.min(30, Math.max(2, Number(secondsArgument) || 8));
    const directory = await fs.mkdtemp('/tmp/happypianist-recital-video-');
    const frames = [], writes = [], acknowledgements = [];
    let recording = true;
    screencast = (frame, frameSession) => {
      acknowledgements.push(send('Page.screencastFrameAck', { sessionId: frame.sessionId }, frameSession).catch((error) => errors.push(error.message)));
      if (!recording || frames.length >= 1800) return;
      const file = directory + '/frame-' + String(frames.length).padStart(5, '0') + '.jpg';
      frames.push({ file, timestamp: frame.metadata.timestamp });
      writes.push(fs.writeFile(file, Buffer.from(frame.data, 'base64')));
    };
    await send('Target.activateTarget', { targetId });
    await send('Page.bringToFront', {}, session);
    await send('Emulation.setFocusEmulationEnabled', { enabled: true }, session);
    focusChanged = true;
    await send('Page.startScreencast', { format: 'jpeg', quality: 88, maxWidth: 1600, maxHeight: 1000, everyNthFrame: 1 }, session);
    await new Promise((resolve) => setTimeout(resolve, seconds * 1000));
    await send('Page.stopScreencast', {}, session);
    recording = false;
    await Promise.all([...writes, ...acknowledgements]);
    if (frames.length < 2) throw new Error('Helium did not supply enough live frames for a recording.');
    const list = ['ffconcat version 1.0'];
    frames.forEach((frame, index) => {
      list.push("file '" + frame.file + "'");
      list.push('duration ' + Math.max(.001, (frames[index + 1]?.timestamp ?? frame.timestamp + 1 / 30) - frame.timestamp).toFixed(6));
    });
    list.push("file '" + frames.at(-1).file + "'");
    const manifest = directory + '/frames.ffconcat';
    await fs.writeFile(manifest, list.join('\n') + '\n');
    execFileSync('ffmpeg', ['-v', 'error', '-y', '-safe', '0', '-f', 'concat', '-i', manifest,
      '-vf', 'pad=ceil(iw/2)*2:ceil(ih/2)*2', '-fps_mode', 'vfr', '-c:v', 'libx264',
      '-preset', 'fast', '-crf', '18', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', outputPath]);
    const metadata = { targetId, path: outputPath, directory, seconds, frames: frames.length,
      startTimestamp: frames[0].timestamp, endTimestamp: frames.at(-1).timestamp,
      source: 'Live Helium Page.screencastFrame; original frame timing preserved', audio: false, errors };
    await fs.writeFile(outputPath + '.json', JSON.stringify(metadata, null, 2));
    console.log(JSON.stringify(metadata));
  }
} finally {
  if (session && command === 'record-canvas') await evaluate(`delete window[${JSON.stringify(exportedPayloadKey)}]`, 2000).catch(() => {});
  if (session && command === 'background') await evaluate(`document.removeEventListener('visibilitychange',window.__hpVisibilityListener);delete window.__hpVisibilityListener`, 2000).catch(() => {});
  if (backgroundTarget) await send('Target.closeTarget', { targetId: backgroundTarget }).catch(() => {});
  if (session && (ownedPlaybackStarted || command === 'record-canvas')) await evaluate(`document.querySelector('[aria-label="暂停演奏"],[aria-label="取消准备"]')?.click()`, 2000).catch(() => {});
  if (session && liveMotionStarted) await evaluate('window.__hpMotionProbe?.stop()', 2000).catch(() => {});
  if (session && focusChanged) await send('Emulation.setFocusEmulationEnabled', { enabled: false }, session).catch(() => {});
  if (session) await send('Target.detachFromTarget', { sessionId: session }).catch(() => {});
  for (const entry of pending.values()) clearTimeout(entry.timer);
  ws.close();
}

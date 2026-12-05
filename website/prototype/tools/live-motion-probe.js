/* Owned Helium test tab only. Records the actual submitted Three.js poses, never SSR poses. */
(async () => {
  if (window.__hpMotionProbe) return { installed: true, reused: true };
  const canvas = document.querySelector('canvas');
  if (!canvas || !window.__hpAudioProbe) throw Error('A ready scene and audio probe are required.');
  const fiberKey = Object.keys(canvas).find(key => key.startsWith('__reactFiber$'));
  let state, fiber = canvas[fiberKey];
  for (let depth = 0; fiber && !state && depth < 30; depth++, fiber = fiber.return) {
    for (let hook = fiber.memoizedState, count = 0; hook && count < 60; hook = hook.next, count++) {
      const value = hook.memoizedState?.current;
      if (value?.scene?.isScene && value?.camera?.isCamera && value.gl?.domElement === canvas) { state = value; break; }
    }
  }
  if (!state) throw Error('The actual R3F Canvas ref could not be observed.');
  const { scene, camera, gl } = state;
  window.__hpObservedScene = state;
  const performer = scene.getObjectByName('RecitalPerformer');
  const piano = scene.getObjectByName('PianoAssembly');
  const response = await fetch('/assets/r1/piano-geometry.json');
  if (!response.ok) throw Error('The actual keyboard geometry is unavailable.');
  const geometry = await response.json();
  const bones = [], meshes = [], morphs = [];
  performer?.traverse(object => {
    if (object.isBone) bones.push(object);
    if (object.isSkinnedMesh) meshes.push(object);
    if (object.morphTargetInfluences?.length) morphs.push(object);
  });
  const keys = geometry.keys.map(key => piano?.getObjectByName(key.node));
  const pedal = piano?.getObjectByName(geometry.sustain.node);
  if (bones.length !== 61 || keys.length !== 88 || keys.some(key => !key) || !pedal)
    throw Error('The live rig or keyboard does not match the review contract.');
  const channels = ['elapsedWallMS', 'musicSeconds', 'rate', 'playing', 'pedalDepth', 'renderFrame', 'cameraFov'];
  const objects = [camera, ...bones, ...meshes, ...keys, pedal];
  for (const object of objects) for (let index = 0; index < 16; index++) channels.push((object.name || 'camera') + '.worldMatrix.' + index);
  for (const mesh of morphs) for (const [name, index] of Object.entries(mesh.morphTargetDictionary)) channels.push(mesh.name + '.morph.' + index + '.' + name);
  if (new Set(channels).size !== channels.length) throw Error('Live pose channels must have unique names.');
  let active = false, previousRender, startWall = 0, lastWall = -Infinity, rows = [], startClock, failure;
  const sample = () => {
    const now = performance.now();
    if (now - startWall > 250000 || rows.length >= 16000) throw Error('Live pose capture exceeded its bounded recording window.');
    if (now - lastWall < 1000 / 60 - .5) return;
    lastWall = now;
    const clock = window.__hpAudioProbe.clockSnapshot();
    const row = new Float32Array(channels.length);
    row.set([now - startWall, clock.time, clock.rate, Number(clock.playing), clock.pedal, gl.info.render.frame, camera.fov]);
    let offset = 7;
    for (const object of objects) { row.set(object.matrixWorld.elements, offset); offset += 16; }
    for (const mesh of morphs) for (const index of Object.values(mesh.morphTargetDictionary)) row[offset++] = mesh.morphTargetInfluences[index];
    if (offset !== channels.length) throw Error('The live pose layout changed during recording.');
    rows.push(row);
  };
  const summary = () => ({ frames: rows.length, stride: channels.length, startWall, startClock,
    endMusicSeconds: rows.at(-1)?.[1], elapsedWallMS: rows.at(-1)?.[0], sampleLimitHz: 60 });
  window.__hpMotionProbe = {
    start() {
      if (active) throw Error('A live pose recording is already active.');
      rows = []; failure = undefined; startWall = performance.now(); lastWall = -Infinity;
      startClock = window.__hpAudioProbe.clockSnapshot();
      previousRender = scene.onAfterRender;
      active = true;
      scene.onAfterRender = function (renderer, renderedScene, renderedCamera) {
        previousRender.call(this, renderer, renderedScene, renderedCamera);
        if (active && renderedScene === scene && renderedCamera === camera) {
          try { sample(); } catch (error) { failure = String(error); window.__hpMotionProbe.stop(); }
        }
      };
      return { started: true, bones: bones.length, keys: keys.length, stride: channels.length };
    },
    stop() {
      if (active) { scene.onAfterRender = previousRender; active = false; }
      return summary();
    },
    async export() {
      if (active) throw Error('Stop the live pose recording before exporting it.');
      if (failure) throw Error(failure);
      if (!rows.length) throw Error('No actual render poses were captured.');
      const data = new Float32Array(rows.length * channels.length);
      rows.forEach((row, index) => data.set(row, index * channels.length));
      const url = await new Promise((resolve, reject) => {
        const reader = new FileReader(); reader.onload = () => resolve(reader.result); reader.onerror = reject;
        reader.readAsDataURL(new Blob([data.buffer], { type: 'application/octet-stream' }));
      });
      return { ...summary(), data: url.slice(url.lastIndexOf(',') + 1), bytes: data.byteLength,
        type: 'Float32', littleEndian: new Uint8Array(new Uint32Array([1]).buffer)[0] === 1, channels,
        source: 'Live Helium Three.js scene.onAfterRender world matrices and morph weights, sampled at most 60 Hz; not SSR',
        displayLatencyMeasured: false, scripts: [...document.scripts].map(script => script.src).filter(Boolean),
        canvas: [canvas.width, canvas.height], bones: bones.map(bone => ({ name: bone.name, parent: bone.parent?.name })),
        keys: geometry.keys.map(key => ({ name: key.node, midi: key.midi })), sustain: geometry.sustain.node,
        meshes: meshes.map(mesh => ({ name: mesh.name, worldMatrix: mesh.matrixWorld.toArray(), bindMatrix: mesh.bindMatrix.toArray(),
          bindMatrixInverse: mesh.bindMatrixInverse.toArray(), bones: mesh.skeleton.bones.map(bone => bone.name),
          boneInverses: mesh.skeleton.boneInverses.map(matrix => matrix.toArray()) })) };
    },
  };
  return { installed: true, bones: bones.length, keys: keys.length, morphMeshes: morphs.map(mesh => mesh.name), channels: channels.length };
})()

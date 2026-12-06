#!/usr/bin/env node
/** Export the actual React Room. Keep candidate output separate from application assets. */
import { createServer } from 'vite';
import { createHash, randomUUID } from 'node:crypto';
import { mkdir, readFile, readdir, realpath, writeFile } from 'node:fs/promises';
import { dirname, join, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';

const { values } = parseArgs({ options: {
  out: { type: 'string' }, atmosphere: { type: 'string', default: 'warm' },
  help: { type: 'boolean', default: false },
} });
if (values.help) {
  console.log('node tools/r1-assets/export-room.mjs --out <new-directory> [--atmosphere warm|night]\nOpen the printed local URL in Helium, then click Export. The parent directory must already exist.');
  process.exit(0);
}
if (!values.out || !['warm', 'night'].includes(values.atmosphere))
  throw Error('Provide --out <new-directory> and --atmosphere warm|night');
const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const repository = resolve(root, '../..');
const requested = resolve(values.out);
const out = join(await realpath(dirname(requested)), requested.slice(dirname(requested).length + 1));
if ((out === repository || out.startsWith(repository + sep)) && !out.startsWith(join(repository, '.build') + sep))
  throw Error('Repository exports must be inside .build; application sources and assets are not output directories');
const hash = bytes => createHash('sha256').update(bytes).digest('hex');
const inputNames = [
  'src/scene/Room.tsx', 'package.json', 'package-lock.json', 'tsconfig.json',
  'tools/r1-assets/export-room.mjs', 'tools/r1-assets/export-room.tsx',
  'node_modules/three/examples/jsm/exporters/GLTFExporter.js',
  'node_modules/three/examples/jsm/loaders/GLTFLoader.js',
  'node_modules/three/examples/jsm/exporters/EXRExporter.js',
  'node_modules/three/examples/jsm/loaders/EXRLoader.js',
  'node_modules/three/examples/jsm/libs/fflate.module.js',
  'node_modules/three/src/renderers/shaders/ShaderChunk/cube_uv_reflection_fragment.glsl.js',
  'node_modules/three/examples/jsm/geometries/RoundedBoxGeometry.js',
  ...(await readdir(join(root, 'public/assets/environment'))).sort().map(name => 'public/assets/environment/' + name),
];
const inputs = [];
for (const name of inputNames) {
  const bytes = await readFile(join(root, name));
  inputs.push({ file: name, bytes: bytes.length, sha256: hash(bytes) });
}
await mkdir(out);
const receipt = {
  state: 'waiting', scope: 'Source architecture export; not native or complete performance acceptance',
  atmosphere: values.atmosphere, node: process.version, platform: process.platform, arch: process.arch,
  inputs, outputs: [], nativeAcceptance: false,
};
const save = () => writeFile(join(out, 'receipt.json'), JSON.stringify(receipt, null, 2) + '\n');
const verifyInputs = async () => {
  for (const input of inputs)
    if (hash(await readFile(join(root, input.file))) !== input.sha256)
      throw Error('Source changed during export: ' + input.file);
};
const route = '/room-export/' + randomUUID() + '/';
const html = '<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>HappyPianist 房间资源导出</title><style>html,body,#root{margin:0;width:100%;height:100%;background:#26221c;color:#f4eee4;font:16px system-ui}header{position:absolute;z-index:2;left:24px;top:20px;max-width:660px;background:#181511dd;padding:16px 22px;border-radius:16px}h1{font-size:20px;margin:0 0 8px}p{margin:8px 0}button{font:inherit;padding:10px 14px;border-radius:8px;border:1px solid #a88b5b;background:#403225;color:#fff}button:disabled{opacity:.5}button:focus-visible{outline:3px solid #91c8ff}</style><div id="root"></div><script type="module" src="/tools/r1-assets/export-room.tsx"></script></html>';
let origin, server, settle, reject, busy = false;
const done = new Promise((yes, no) => { settle = yes; reject = no; });
const deadline = setTimeout(() => reject(Error('Export was not completed within five minutes')), 300000);
const stop = () => reject(Error('Export interrupted'));
process.once('SIGINT', stop);
process.once('SIGTERM', stop);
const plugin = { name: 'recital-room-output', configureServer(vite) {
  vite.middlewares.use(async (req, res, next) => {
    const path = new URL(req.url, 'http://localhost').pathname;
    if (req.method === 'GET' && path === route) {
      try {
        res.setHeader('Content-Type', 'text/html; charset=utf-8');
        res.end(await vite.transformIndexHtml(req.url, html));
      } catch (error) { res.statusCode = 500; res.end(String(error)); reject(error); }
      return;
    }
    const name = path.slice(route.length);
    if (req.method !== 'POST' || !path.startsWith(route)
      || !['environment.glb', 'environment.exr', 'environment-review.json'].includes(name)) { next(); return; }
    if (req.headers.origin !== origin || busy) {
      res.statusCode = 403; res.end('Invalid origin or concurrent export'); return;
    }
    busy = true;
    try {
      const chunks = []; let size = 0;
      for await (const chunk of req) {
        size += chunk.length;
        if (size > 128 * 1024 * 1024) throw Error('Export exceeds 128 MiB');
        chunks.push(chunk);
      }
      const bytes = Buffer.concat(chunks);
      await verifyInputs();
      if (name === 'environment.glb') {
        if (receipt.outputs.length || bytes.length < 20 || bytes.toString('ascii', 0, 4) !== 'glTF'
          || bytes.readUInt32LE(4) !== 2 || bytes.readUInt32LE(8) !== bytes.length)
          throw Error('Invalid or repeated GLB export');
      } else if (name === 'environment.exr') {
        if (receipt.outputs.length !== 1 || receipt.outputs[0].name !== 'environment.glb'
          || bytes.length < 16 || bytes.readUInt32LE(0) !== 20000630)
          throw Error('Invalid, repeated or unordered OpenEXR environment export');
      } else {
        const report = JSON.parse(bytes);
        const probe = receipt.outputs.find(output => output.name === 'environment.exr');
        if (!probe || report.environmentProbe?.sha256 !== probe.sha256 || report.environmentProbe?.bytes !== probe.bytes
          || report.environmentProbe?.width !== 1024 || report.environmentProbe?.height !== 512
          || report.environmentProbe?.roundTripMaximumError !== 0)
          throw Error('Missing or mismatched captured environment');
        const glb = receipt.outputs.find(output => output.name === 'environment.glb');
        if (!glb || report.state !== 'complete' || report.atmosphere !== values.atmosphere
          || report.sha256 !== glb.sha256 || report.bytes !== glb.bytes
          || !Number.isSafeInteger(report.meshes) || report.meshes <= 0
          || report.sourceMeshes?.length !== report.meshes
          || report.gltfRoundTrip?.meshes !== report.meshes
          || report.gltfRoundTrip?.allIndicesEqual !== true)
          throw Error('Incomplete or mismatched browser report');
        for (const key of ['maxPositionError', 'maxNormalError', 'maxUVError', 'maxWorldMatrixError'])
          if (!Number.isFinite(report.gltfRoundTrip[key]) || report.gltfRoundTrip[key] >= 1e-6)
            throw Error('Round-trip source mismatch: ' + key);
        receipt.meshes = report.meshes;
        receipt.triangles = report.triangles;
        receipt.renderComparison = report.renderComparison;
        receipt.environmentProbe = report.environmentProbe;
        receipt.inputsUnchanged = true;
        receipt.state = 'exported';
      }
      const file = join(out, name);
      await writeFile(file, bytes, { flag: 'wx' });
      const output = { name, bytes: size, sha256: hash(bytes) };
      receipt.outputs.push(output);
      await save();
      res.setHeader('Content-Type', 'application/json');
      res.end(JSON.stringify(output), () => { if (receipt.state === 'exported') settle(); });
    } catch (error) {
      res.statusCode = 500; res.end(String(error)); reject(error);
    } finally { busy = false; }
  });
} };
try {
  server = await createServer({ root, configFile: false, plugins: [plugin],
    cacheDir: join(out, 'vite-cache'), esbuild: { jsx: 'automatic' }, logLevel: 'warn',
    server: { host: '127.0.0.1', port: 0, strictPort: false, fs: { allow: [root] } },
  });
  await server.listen();
  origin = 'http://127.0.0.1:' + server.httpServer.address().port;
  receipt.url = origin + route + '?atmosphere=' + values.atmosphere;
  await save();
  console.log(JSON.stringify({ state: receipt.state, url: receipt.url, receipt: join(out, 'receipt.json') }));
  await done;
  console.log(JSON.stringify({ state: receipt.state, outputs: receipt.outputs,
    meshes: receipt.meshes, triangles: receipt.triangles, renderComparison: receipt.renderComparison }));
} catch (error) {
  receipt.state = 'failed'; receipt.error = String(error); await save(); throw error;
} finally {
  clearTimeout(deadline);
  process.removeListener('SIGINT', stop); process.removeListener('SIGTERM', stop);
  await server?.close();
}

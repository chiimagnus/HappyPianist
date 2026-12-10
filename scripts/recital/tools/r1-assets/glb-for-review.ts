import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';

/** Node inspection removes texture references only; geometry, morphs and skinning stay intact. */
export function loadReviewGLB(bytes: Buffer) {
  if (bytes.length < 28 || bytes.readUInt32LE(0) !== 0x46546c67 || bytes.readUInt32LE(4) !== 2
    || bytes.readUInt32LE(8) !== bytes.length || bytes.readUInt32LE(16) !== 0x4e4f534a)
    throw new Error('Expected a complete GLB 2 snapshot.');
  const jsonLength = bytes.readUInt32LE(12);
  if (20 + jsonLength > bytes.length) throw new Error('Incomplete GLB JSON chunk.');
  const json = JSON.parse(bytes.subarray(20, 20 + jsonLength).toString());
  const clean = (value: unknown) => {
    if (!value || typeof value !== 'object') return;
    for (const key of Object.keys(value)) {
      if (/Texture$/.test(key)) delete (value as Record<string, unknown>)[key];
      else clean((value as Record<string, unknown>)[key]);
    }
  };
  for (const material of json.materials ?? []) clean(material);
  delete json.images; delete json.textures; delete json.samplers;
  const encoded = Buffer.from(JSON.stringify(json));
  const padded = Buffer.alloc(Math.ceil(encoded.length / 4) * 4, 0x20);
  encoded.copy(padded);
  const binary = bytes.subarray(20 + jsonLength);
  const header = Buffer.alloc(20);
  header.writeUInt32LE(0x46546c67, 0); header.writeUInt32LE(2, 4);
  header.writeUInt32LE(20 + padded.length + binary.length, 8);
  header.writeUInt32LE(padded.length, 12); header.writeUInt32LE(0x4e4f534a, 16);
  const result = Buffer.concat([header, padded, binary]);
  return new GLTFLoader().parseAsync(result.buffer.slice(result.byteOffset, result.byteOffset + result.byteLength), '');
}

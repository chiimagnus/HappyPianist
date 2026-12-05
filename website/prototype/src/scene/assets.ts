import { GLTFLoader, type GLTF } from 'three/addons/loaders/GLTFLoader.js';

const assetHashes = new WeakMap<GLTF, string>();

/** Hash the exact bytes parsed by this loader, never a separately fetched copy. */
export class VerifiedGLTFLoader extends GLTFLoader {
  override parse(...args: Parameters<GLTFLoader['parse']>) {
    const [data, path, onLoad, onError] = args;
    const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : data;
    void crypto.subtle.digest('SHA-256', bytes).then((digest) => {
      const hash = Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('');
      super.parse(data, path, (asset) => { assetHashes.set(asset, hash); onLoad(asset); }, onError);
    }).catch((error: unknown) => onError?.(new ErrorEvent('error', { error, message: String(error) })));
  }
}

export function gltfHash(asset: GLTF): string {
  const hash = assetHashes.get(asset);
  if (!hash) throw new Error('三维资源缺少已验证的文件身份。');
  return hash;
}

import { useEffect, useMemo, useState, type RefObject } from 'react';
import { useFrame, useLoader } from '@react-three/fiber';
import { Mesh, type MeshStandardMaterial, type Skeleton, type SkinnedMesh } from 'three';
import { VerifiedGLTFLoader, gltfHash } from './assets.ts';
import { clone } from 'three/addons/utils/SkeletonUtils.js';
import type { PerformanceClock, Piece } from '../music.ts';
import { RecitalMotion, validateRecitalMotion, type PreparedRecital } from './motion.ts';
import { EndpointPreviewMotion, validateEndpointPreview, type EndpointPreview } from './previewMotion.ts';
import { LowerBodyMotion, pedalDepth } from './lowerBody.ts';

export type MotionReadiness = { piece: Piece; ready: boolean; experimental?: boolean; reason?: string };

type MotionCheck = { piece: Piece; hash: string; clip?: PreparedRecital; preview?: EndpointPreview; reason?: string };
async function readMotion<T>(path: string): Promise<T> {
  const response = await fetch(path, { cache: 'no-store', headers: { Accept: 'application/json' } });
  if (!response.ok) throw new Error('尚无对应的演奏轨道。');
  return response.json() as Promise<T>;
}

export function Performer({ piece, clock, onMotionChange }: {
  piece: Piece; clock: RefObject<PerformanceClock>; onMotionChange: (status: MotionReadiness) => void;
}) {
  const asset = useLoader(VerifiedGLTFLoader, '/assets/r1/performer.glb');
  const hash = gltfHash(asset);
  const [check, setCheck] = useState<MotionCheck>();
  const current = check?.piece === piece && check.hash === hash ? check : undefined;
  useEffect(() => {
    let active = true;
    const finish = (result: Omit<MotionCheck, 'piece' | 'hash'>) => {
      if (active) setCheck({ piece, hash, ...result });
    };
    void (async () => {
      try {
        const data = await readMotion<PreparedRecital | EndpointPreview>('/assets/r1/recital-motion.json');
        if ('kind' in data && data.kind === 'diagnostic-marker-endpoints') {
          if (!import.meta.env.DEV) throw new Error('当前仅有实验演奏轨道，尚未通过正式验收。');
          await validateEndpointPreview(data, piece, hash);
          finish({ preview: data, reason: `实验演奏 · ${data.label} ${hash.slice(0, 8)} · ${data.failedMarkerEndpoints}/${data.solvedEndpoints} 个独立端点误差超限；仅端点插值，非连续接触验收。` });
          return;
        }
        const clip = data as PreparedRecital;
        await validateRecitalMotion(piece, hash, clip);
        finish({ clip });
      } catch (error) {
        finish({ reason: error instanceof Error ? error.message : String(error) });
      }
    })();
    return () => { active = false; };
  }, [piece, hash]);
  const performer = useMemo(() => {
    const object = clone(asset.scene);
    object.name = 'RecitalPerformer';
    object.traverse((node) => {
      const mesh = node as Mesh;
      if (!mesh.isMesh) return;
      mesh.castShadow = mesh.receiveShadow = true;
      mesh.frustumCulled = false;
      mesh.material = Array.isArray(mesh.material) ? mesh.material.map((material) => material.clone()) : mesh.material.clone();
      const materials = Array.isArray(mesh.material) ? mesh.material : [mesh.material];
      for (const material of materials) {
        const standard = material as MeshStandardMaterial;
        if (standard.isMeshStandardMaterial) standard.envMapIntensity = 0.7;
      }
    });
    return object;
  }, [asset, piece]);
  const motion = useMemo(() => current?.clip ? new RecitalMotion(performer, piece, current.clip)
    : current?.preview ? new EndpointPreviewMotion(performer, piece, current.preview) : null, [current, performer, piece]);
  const lowerBody = useMemo(() => motion ? new LowerBodyMotion(performer) : null, [motion, performer]);
  useEffect(() => () => {
    const skeletons = new Set<Skeleton>();
    performer.traverse((node) => {
      const mesh = node as SkinnedMesh;
      if (mesh.isMesh) (Array.isArray(mesh.material) ? mesh.material : [mesh.material]).forEach((material) => material.dispose());
      if (mesh.isSkinnedMesh) skeletons.add(mesh.skeleton);
    });
    skeletons.forEach((skeleton) => skeleton.dispose());
  }, [performer]);
  useEffect(() => {
    if (motion && lowerBody) {
      if (!lowerBody.ready) throw new Error('Performer foot contact markers are missing.');
      if (motion.missing.length) throw new Error('Performer rig contract is incomplete: ' + motion.missing.join(', '));
    }
    const experimental = !!current?.preview;
    onMotionChange({ piece, ready: Boolean(motion && lowerBody), experimental, reason: current?.reason });
  }, [piece, motion, lowerBody, current, onMotionChange]);
  useFrame(() => {
    if (!motion || !lowerBody) return;
    const depth = pedalDepth(piece.pedals, clock.current.time);
    motion.pose(clock.current.time);
    lowerBody.pose(depth);
  }, -1);
  return <primitive object={performer} dispose={null} />;
}

import { use, useEffect, useMemo, useState, type RefObject } from 'react';
import { useFrame, useLoader } from '@react-three/fiber';
import { Mesh, type MeshStandardMaterial, type Skeleton, type SkinnedMesh } from 'three';
import { VerifiedGLTFLoader, gltfHash } from './assets.ts';
import { clone } from 'three/addons/utils/SkeletonUtils.js';
import type { PerformanceClock, Piece } from '../music.ts';
import { RecitalMotion, validateRecitalMotion } from './motion.ts';
import { LowerBodyMotion, pedalDepth } from './lowerBody.ts';

export type MotionReadiness = { piece: Piece; ready: boolean; reason?: string };

type Preview = { label: string; sha256: string };
const previewDirectory = '/.build/r1-current-preview/';
async function readPreview(): Promise<Preview | null> {
  const response = await fetch(previewDirectory + 'current.json', {
    cache: 'no-store', headers: { Accept: 'application/json' },
  });
  if (response.status === 404) return null;
  if (!response.ok) throw new Error('无法读取当前开发预览。');
  const value = await response.json() as Preview;
  if (typeof value.label !== 'string' || !/^[a-f0-9]{64}$/.test(value.sha256))
    throw new Error('当前开发预览缺少模型身份。');
  return value;
}
const previewSelection = import.meta.env.DEV && typeof window !== 'undefined'
  ? readPreview() : Promise.resolve(null);

export function Performer({ piece, clock, onMotionChange }: {
  piece: Piece; clock: RefObject<PerformanceClock>; onMotionChange: (status: MotionReadiness) => void;
}) {
  const preview = use(previewSelection);
  const asset = useLoader(VerifiedGLTFLoader, preview
    ? previewDirectory + preview.sha256 + '.glb' : '/assets/r1/performer.glb');
  const hash = gltfHash(asset);
  if (preview && hash !== preview.sha256) throw new Error('开发预览模型身份不匹配，请重新发布。');
  const [check, setCheck] = useState<{ piece: Piece; hash: string; error: string | null }>();
  const current = check?.piece === piece && check.hash === hash ? check : undefined;
  useEffect(() => {
    if (preview) return;
    let active = true;
    void validateRecitalMotion(piece, hash).then(
      () => { if (active) setCheck({ piece, hash, error: null }); },
      (error: unknown) => { if (active) setCheck({ piece, hash, error: error instanceof Error ? error.message : String(error) }); },
    );
    return () => { active = false; };
  }, [piece, hash, preview]);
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
  const verified = !preview && current?.error === null;
  const motion = useMemo(() => verified ? new RecitalMotion(performer, piece) : null, [verified, performer, piece]);
  const lowerBody = useMemo(() => verified ? new LowerBodyMotion(performer) : null, [verified, performer]);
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
    const reason = preview ? `开发候选 ${preview.label} · ${hash.slice(0, 8)}（仅预览，未验收演出）` : current?.error ?? undefined;
    onMotionChange({ piece, ready: Boolean(motion && lowerBody), reason });
  }, [piece, motion, lowerBody, current, preview, hash, onMotionChange]);
  useFrame(() => {
    if (!motion || !lowerBody) return;
    const depth = pedalDepth(piece.pedals, clock.current.time);
    motion.pose(clock.current.time, depth);
    lowerBody.pose(depth);
  }, -1);
  return <primitive object={performer} dispose={null} />;
}

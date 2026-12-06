import { useEffect, useMemo, useState, type RefObject } from 'react';
import { useFrame, useLoader } from '@react-three/fiber';
import { Mesh, type MeshStandardMaterial, type Skeleton, type SkinnedMesh } from 'three';
import { VerifiedGLTFLoader, gltfHash } from './assets.ts';
import { clone } from 'three/addons/utils/SkeletonUtils.js';
import type { PerformanceClock, Piece } from '../music.ts';
import { RecitalMotion, validateRecitalMotion } from './motion.ts';
import { LowerBodyMotion, pedalDepth } from './lowerBody.ts';

export type MotionReadiness = { piece: Piece; ready: boolean; reason?: string };

export function Performer({ piece, clock, onMotionChange }: {
  piece: Piece; clock: RefObject<PerformanceClock>; onMotionChange: (status: MotionReadiness) => void;
}) {
  const asset = useLoader(VerifiedGLTFLoader, '/assets/r1/performer.glb');
  const hash = gltfHash(asset);
  const [check, setCheck] = useState<{ piece: Piece; hash: string; error: string | null }>();
  const current = check?.piece === piece && check.hash === hash ? check : undefined;
  useEffect(() => {
    let active = true;
    void validateRecitalMotion(piece, hash).then(
      () => { if (active) setCheck({ piece, hash, error: null }); },
      (error: unknown) => { if (active) setCheck({ piece, hash, error: error instanceof Error ? error.message : String(error) }); },
    );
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
  const verified = current?.error === null;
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
    onMotionChange({ piece, ready: Boolean(motion && lowerBody), reason: current?.error ?? undefined });
  }, [piece, motion, lowerBody, current, onMotionChange]);
  useFrame(() => {
    if (!motion || !lowerBody) return;
    const depth = pedalDepth(piece.pedals, clock.current.time);
    motion.pose(clock.current.time, depth);
    lowerBody.pose(depth);
  }, -1);
  return <primitive object={performer} dispose={null} />;
}

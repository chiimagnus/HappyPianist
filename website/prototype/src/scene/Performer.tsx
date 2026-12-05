import { use, useEffect, useMemo, type RefObject } from 'react';
import { useFrame, useLoader } from '@react-three/fiber';
import { Mesh, type MeshStandardMaterial, type Skeleton, type SkinnedMesh } from 'three';
import { VerifiedGLTFLoader, gltfHash } from './assets.ts';
import { clone } from 'three/addons/utils/SkeletonUtils.js';
import type { PerformanceClock, Piece } from '../music.ts';
import { RecitalMotion, validateRecitalMotion } from './motion.ts';
import { LowerBodyMotion, pedalDepth } from './lowerBody.ts';

export function Performer({ piece, clock }: { piece: Piece; clock: RefObject<PerformanceClock> }) {
  const asset = useLoader(VerifiedGLTFLoader, '/assets/r1/performer.glb');
  use(validateRecitalMotion(piece, gltfHash(asset)));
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
  const motion = useMemo(() => new RecitalMotion(performer, piece), [performer, piece]);
  const lowerBody = useMemo(() => new LowerBodyMotion(performer), [performer]);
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
    if (!lowerBody.ready) throw new Error('Performer foot contact markers are missing.');
    if (motion.missing.length) throw new Error('Performer rig contract is incomplete: ' + motion.missing.join(', '));
  }, [motion, lowerBody]);
  useFrame(() => {
    const depth = pedalDepth(piece.pedals, clock.current.time);
    motion.pose(clock.current.time, depth);
    lowerBody.pose(depth);
  }, -1);
  return <primitive object={performer} dispose={null} />;
}

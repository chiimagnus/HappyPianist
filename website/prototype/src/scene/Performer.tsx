import { useEffect, useMemo, useState, type RefObject } from 'react';
import { useFrame, useLoader } from '@react-three/fiber';
import { Mesh, type MeshStandardMaterial, type Skeleton, type SkinnedMesh } from 'three';
import { VerifiedGLTFLoader, gltfHash } from './assets.ts';
import { clone } from 'three/addons/utils/SkeletonUtils.js';
import type { PerformanceClock, Piece } from '../music.ts';
import { RecitalMotion, validateRecitalMotion, type PreparedRecital } from './motion.ts';
import { CompletePerformerPose, type SolverStudy } from './completePerformerPose.ts';
import { LowerBodyMotion, pedalDepth } from './lowerBody.ts';

export type MotionReadiness = { piece: Piece; ready: boolean; experimental?: boolean; reason?: string };

type MotionCheck = { piece: Piece; hash: string; clip?: PreparedRecital; reason?: string };
async function readMotion<T>(path: string): Promise<T> {
  const response = await fetch(path, { cache: 'no-store', headers: { Accept: 'application/json' } });
  if (!response.ok) throw new Error('尚无对应的演奏轨道。');
  return response.json() as Promise<T>;
}

export function Performer({ piece, clock, onMotionChange, study }: {
  piece: Piece; clock: RefObject<PerformanceClock>; onMotionChange: (status: MotionReadiness) => void; study?: SolverStudy;
}) {
  const asset = useLoader(VerifiedGLTFLoader, '/assets/r1/performer.glb');
  const hash = gltfHash(asset);
  const [check, setCheck] = useState<MotionCheck>();
  const current = check?.piece === piece && check.hash === hash ? check : undefined;
  useEffect(() => {
    if (study) return;
    let active = true;
    const finish = (result: Omit<MotionCheck, 'piece' | 'hash'>) => {
      if (active) setCheck({ piece, hash, ...result });
    };
    void (async () => {
      try {
        const clip = await readMotion<PreparedRecital>('/assets/r1/recital-motion.json');
        await validateRecitalMotion(piece, hash, clip);
        finish({ clip });
      } catch (error) {
        finish({ reason: error instanceof Error ? error.message : String(error) });
      }
    })();
    return () => { active = false; };
  }, [piece, hash, study]);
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
    : null, [current, performer, piece]);
  const studyPose = useMemo(() => {
    if (!study) return null;
    if (!import.meta.env.DEV || study.hashes.performer !== hash) throw new Error('研究片段与人物不匹配。');
    const pose = new CompletePerformerPose(performer, study.binding.joints.map(joint => joint.name));
    if (JSON.stringify(pose.binding) !== JSON.stringify(study.binding)) throw new Error('研究片段骨骼绑定不匹配。');
    study.frames.forEach(frame => pose.validate(frame));
    return pose;
  }, [study, performer, hash]);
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
    if (study && studyPose) {
      onMotionChange({ piece, ready: study.frames.length > 1, experimental: true,
        reason: `${study.label} 求解器研究片段 · ${study.source.evaluations} 次评估 · ${study.range[0].toFixed(3)}–${study.range[1].toFixed(3)} 秒 · 接触残差 ${study.source.contactMM.toFixed(2)} mm · 穿透 ${study.source.pianoMM.toFixed(2)} mm · 未验收，无声音` });
      return;
    }
    onMotionChange({ piece, ready: Boolean(motion && lowerBody), reason: current?.reason });
  }, [piece, motion, lowerBody, current, study, studyPose, onMotionChange]);
  useFrame(() => {
    if (study && studyPose) { studyPose.sample(study.frames, clock.current.time); return; }
    if (!motion || !lowerBody) return;
    const depth = pedalDepth(piece.pedals, clock.current.time);
    motion.pose(clock.current.time);
    lowerBody.pose(depth);
  }, -1);
  return <primitive object={performer} dispose={null} />;
}

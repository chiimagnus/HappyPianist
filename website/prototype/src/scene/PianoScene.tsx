import { useEffect, useLayoutEffect, useMemo, useRef, type RefObject } from 'react';
import { createPortal, useFrame, useLoader } from '@react-three/fiber';
import { Color, Mesh, MeshStandardMaterial, TextureLoader, SRGBColorSpace, DoubleSide, type Group } from 'three';
import { VerifiedGLTFLoader, gltfHash } from './assets.ts';
import pianoManifest from '../../public/assets/r1/piano-manifest.json';
import type { PerformanceClock, Piece } from '../music.ts';
import { keyDepression, pianoGeometry, prepareKeyMotion, noteIdentity } from './motion.ts';
import { pedalDepth } from './lowerBody.ts';
import { scoreMeasureAt } from './scoreLayout.ts';
import { bindDamperAction } from './pianoAction.ts';

const scoreBorder = new Float32Array([-.5, -.5, 0, .5, -.5, 0, .5, .5, 0, -.5, .5, 0]);

function ScoreLeaf({ url, index, piece, clock }: {
  url: string; index: number; piece: Piece; clock: RefObject<PerformanceClock>;
}) {
  const source = useLoader(TextureLoader, url);
  const cursor = useRef<Group>(null);
  const texture = useMemo(() => { const copy = source.clone(); copy.colorSpace = SRGBColorSpace; copy.needsUpdate = true; return copy; }, [source]);
  useEffect(() => () => texture.dispose(), [texture]);
  useFrame(() => {
    const frame = cursor.current;
    if (!frame) return;
    const selected = scoreMeasureAt(piece, clock.current.time);
    frame.visible = selected?.region.page === index;
    if (!selected || !frame.visible) return;
    const { region, measure } = selected;
    frame.position.set((region.x + region.width / 2 - .5) * .205,
      (.5 - region.y - region.height / 2) * .29, .0002);
    frame.scale.set(region.width * .205, region.height * .29, 1);
    frame.userData.sourceMeasure = measure.number;
    frame.userData.performanceIndex = measure.index;
  }, -2);
  return <group name={`SourceScorePage${index + 1}`} position={[(index - .5) * .21, .152, .0085]}>
    <mesh castShadow>
      <planeGeometry args={[.205, .29]} />
      <meshStandardMaterial map={texture} color="#fffaf0" side={DoubleSide} roughness={.94} />
    </mesh>
    <group ref={cursor} name="ScoreMeasureCursor" visible={false}>
      <mesh>
        <planeGeometry args={[1, 1]} />
        <meshBasicMaterial color="#b79a65" transparent opacity={.11} depthWrite={false} toneMapped={false} />
      </mesh>
      <lineLoop position={[0, 0, .00002]}>
        <bufferGeometry>
          <bufferAttribute attach="attributes-position" args={[scoreBorder, 3]} />
        </bufferGeometry>
        <lineBasicMaterial color="#987542" transparent opacity={.88} depthWrite={false} toneMapped={false} />
      </lineLoop>
    </group>
  </group>;
}

export function PianoScene({ piece, clock, illuminate = false }: {
  piece: Piece; clock: RefObject<PerformanceClock>; illuminate?: boolean;
}) {
  const asset = useLoader(VerifiedGLTFLoader, '/assets/r1/piano.glb');
  if (gltfHash(asset) !== pianoManifest.sha256)
    throw new Error('钢琴资源与已验证的琴键几何不匹配，请重新生成并验收资产。');
  const piano = useMemo(() => {
    const object = asset.scene.clone(true);
    object.name = 'ConcertGrand';
    const required = [...pianoGeometry.keys.map((key) => key.node),
      pianoGeometry.sustain.node, pianoGeometry.dampers.node, 'music_desk'];
    const missing = required.filter((name) => !object.getObjectByName(name));
    if (pianoGeometry.keys.length !== 88 || missing.length)
      throw new Error('钢琴资源缺少必要演奏结构：' + (missing.join(', ') || '88 个独立琴键'));
    object.traverse((node) => {
      const mesh = node as Mesh;
      if (!mesh.isMesh) return;
      mesh.castShadow = mesh.receiveShadow = true;
      if (Array.isArray(mesh.material)) mesh.material = mesh.material.map((m) => m.clone());
      else mesh.material = mesh.material.clone();
    });
    return object;
  }, [asset]);
  const keyboard = useMemo(() => pianoGeometry.keys.map((key) => {
    const node = piano.getObjectByName(key.node);
    const materials: MeshStandardMaterial[] = [];
    node?.traverse((child) => {
      const mesh = child as Mesh;
      if (!mesh.isMesh) return;
      for (const material of Array.isArray(mesh.material) ? mesh.material : [mesh.material]) {
        const standard = material as MeshStandardMaterial;
        if (standard.isMeshStandardMaterial) materials.push(standard);
      }
    });
    return { key, node, materials };
  }), [piano]);
  const pedal = useMemo(() => piano.getObjectByName(pianoGeometry.sustain.node), [piano]);
  const damperAction = useRef<ReturnType<typeof bindDamperAction> | null>(null);
  useLayoutEffect(() => {
    const action = bindDamperAction(piano, pianoGeometry.dampers);
    damperAction.current = action;
    return () => { damperAction.current = null; action.dispose(); };
  }, [piano]);
  const depths = useMemo(() => new Float32Array(88), []);
  const gates = useMemo(() => prepareKeyMotion(piece.notes), [piece]);
  const keyColor = useMemo(() => new Color('#9e7d43'), []);
  useEffect(() => () => piano.traverse((node) => {
    const mesh = node as Mesh;
    if (mesh.isMesh) (Array.isArray(mesh.material) ? mesh.material : [mesh.material]).forEach((m) => m.dispose());
  }), [piano]);
  useFrame(() => {
    depths.fill(0);
    const t = clock.current.time;
    for (const note of piece.notes) {
      if (note.midi >= 21 && note.midi <= 108) depths[note.midi - 21] = Math.max(depths[note.midi - 21], keyDepression(note, t, gates.get(noteIdentity(note))));
    }
    for (const { key, node, materials } of keyboard) {
      if (!node) continue;
      const depth = depths[key.midi - 21];
      node.rotation.x = key.maxAngle * depth;
      for (const material of materials) {
        material.emissive.copy(keyColor);
        material.emissiveIntensity = illuminate ? depth * 0.2 : 0;
      }
    }
    const sustain = pedalDepth(piece.pedals, clock.current.time);
    if (pedal) pedal.rotation.x = pianoGeometry.sustain.maxAngle * sustain;
    damperAction.current?.update(depths, sustain);
  }, -2);
  const pages = piece.scorePages ?? [];
  const desk = piano.getObjectByName('music_desk');
  return <group name="PianoAssembly">
    <primitive object={piano} dispose={null} />
    {desk && createPortal(<group name="SourceScore">{pages.slice(0, 2).map((page, i) => <ScoreLeaf key={page} url={page} index={i} piece={piece} clock={clock} />)}</group>, desk)}
  </group>;
}

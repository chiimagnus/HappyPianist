import { useEffect, useMemo, useRef, type RefObject } from 'react';
import { useFrame } from '@react-three/fiber';
import { CanvasTexture, Color, DoubleSide, SRGBColorSpace, type Group, type Mesh } from 'three';
import type { Mode, PerformanceClock, Piece } from '../music.ts';
import { keyboardLayout } from './PianoScene.tsx';

const LEFT = '#8bc6bd';
const RIGHT = '#edc78e';
const keyByPitch = new Map(keyboardLayout.map((key) => [key.midi, key]));
const diatonic = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6];
function staffPosition(midi: number) {
  return Math.floor(midi / 12) * 7 + diatonic[midi % 12];
}

function makeScore() {
  const canvas = document.createElement('canvas');
  canvas.width = 1200;
  canvas.height = 320;
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  return { canvas, texture };
}

function drawScore(canvas: HTMLCanvasElement, piece: Piece, start: number) {
  const ctx = canvas.getContext('2d')!;
  const beat = 60 / piece.bpm;
  const span = 8 * beat;
  ctx.clearRect(0, 0, 1200, 320);
  ctx.fillStyle = 'rgba(21,29,28,0.94)';
  ctx.beginPath();
  ctx.roundRect(0, 0, 1200, 320, 30);
  ctx.fill();
  ctx.font = '22px -apple-system, sans-serif';
  ctx.fillStyle = '#d2dbd2';
  ctx.fillText('当前乐句  /  音高示意', 42, 38);
  ctx.font = '18px -apple-system, sans-serif';
  ctx.fillStyle = LEFT;
  ctx.fillText('左手', 44, 243);
  ctx.fillStyle = RIGHT;
  ctx.fillText('右手', 44, 119);
  for (const baseline of [126, 250]) {
    ctx.strokeStyle = 'rgba(218,226,211,0.27)';
    ctx.lineWidth = 1.5;
    for (let i = 0; i < 5; i++) {
      const y = baseline - i * 14;
      ctx.beginPath(); ctx.moveTo(126, y); ctx.lineTo(1154, y); ctx.stroke();
    }
  }
  for (let bar = 0; bar <= 2; bar++) {
    const x = 150 + bar * 490;
    ctx.strokeStyle = 'rgba(218,226,211,0.24)';
    ctx.beginPath(); ctx.moveTo(x, 70); ctx.lineTo(x, 250); ctx.stroke();
  }
  for (const note of piece.notes) {
    if (note.time < start - 0.001 || note.time >= start + span - 0.001) continue;
    const right = note.hand === 'right';
    const baseline = right ? 126 : 250;
    const bottomMidi = right ? 64 : 43;
    const y = baseline - (staffPosition(note.midi) - staffPosition(bottomMidi)) * 7;
    const x = 174 + (note.time - start) / span * 938;
    ctx.fillStyle = right ? RIGHT : LEFT;
    ctx.strokeStyle = ctx.fillStyle;
    ctx.lineWidth = 2;
    for (let ledger = baseline + 14; ledger <= y + 1; ledger += 14) {
      ctx.beginPath(); ctx.moveTo(x - 15, ledger); ctx.lineTo(x + 15, ledger); ctx.stroke();
    }
    for (let ledger = baseline - 70; ledger >= y - 1; ledger -= 14) {
      ctx.beginPath(); ctx.moveTo(x - 15, ledger); ctx.lineTo(x + 15, ledger); ctx.stroke();
    }
    ctx.beginPath(); ctx.ellipse(x, y, 9, 6, -0.35, 0, Math.PI * 2); ctx.fill();
    ctx.beginPath(); ctx.moveTo(x + 8, y); ctx.lineTo(x + 8, y - 31); ctx.stroke();
    if ([1, 3, 6, 8, 10].includes(note.midi % 12)) {
      ctx.font = '25px serif'; ctx.fillText('♯', x - 28, y + 8);
    }
  }
}

export function PerformanceGuide({ piece, mode, clock, reducedMotion }: {
  piece: Piece; mode: Mode; clock: RefObject<PerformanceClock>; reducedMotion: boolean;
}) {
  const notes = useRef<Group>(null);
  const hands = useRef<Group>(null);
  const scoreCursor = useRef<Mesh>(null);
  const duet = useRef<Group>(null);
  const score = useMemo(makeScore, []);
  const duetLabels = useMemo(() => ['你', '陪伴者'].map((label, index) => {
    const canvas = document.createElement('canvas'); canvas.width = 384; canvas.height = 96;
    const ctx = canvas.getContext('2d')!;
    ctx.font = '32px -apple-system, sans-serif'; ctx.textAlign = 'center';
    ctx.fillStyle = index === 0 ? LEFT : RIGHT; ctx.fillText(label, 192, 60);
    const texture = new CanvasTexture(canvas); texture.colorSpace = SRGBColorSpace;
    return texture;
  }), []);
  const phrase = useRef(-1);
  const previousPiece = useRef('');
  const color = useMemo(() => new Color(), []);

  useEffect(() => () => {
    score.texture.dispose(); duetLabels.forEach((texture) => texture.dispose());
  }, [score, duetLabels]);

  useFrame(({ camera }, delta) => {
    const { time, playing, wallTime, responseNotes, phase } = clock.current;
    const span = 8 * 60 / piece.bpm;
    const currentPhrase = Math.floor(time / span);
    if (mode === 'learn' && (phrase.current !== currentPhrase || previousPiece.current !== piece.id)) {
      phrase.current = currentPhrase;
      previousPiece.current = piece.id;
      drawScore(score.canvas, piece, currentPhrase * span);
      score.texture.needsUpdate = true;
    }
    if (scoreCursor.current) scoreCursor.current.position.x = (174 / 1200 - 0.5) * 1.13 + (time % span) / span * (938 / 1200) * 1.13;

    const responding = mode === 'create' && phase === 'responding' && !playing;
    const source = responding ? responseNotes : piece.notes;
    const now = responding ? wallTime : time;
    const show = playing || (mode === 'create' && phase === 'responding');
    let slot = 0;
    for (const note of source) {
      const ahead = note.time - now;
      if (ahead < -note.duration || ahead > 1.8 || slot >= 40) continue;
      const key = keyByPitch.get(note.midi);
      if (!key) continue;
      const object = notes.current?.children[slot++] as Mesh | undefined;
      if (!object) continue;
      object.visible = show && (mode !== 'listen' || ahead < 0.3);
      const travel = Math.max(0, ahead) / 1.8;
      const height = mode === 'learn' ? 0.72 : 0.2;
      object.position.set(key.x, 0.83 + travel * height, key.z);
      object.scale.set(mode === 'learn' ? 1 : 0.6, Math.max(0.3, note.duration * 1.2), 1);
      const material = object.material as import('three').MeshBasicMaterial;
      material.color.copy(color.set(note.hand === 'left' ? LEFT : RIGHT));
      material.opacity = mode === 'listen' ? 0.22 : 0.25 + (1 - travel) * 0.4;
    }
    for (let i = slot; i < (notes.current?.children.length ?? 0); i++) notes.current!.children[i].visible = false;

    duet.current?.children.forEach((station, index) => {
      const ring = station.children[0] as Mesh;
      const beacon = station.children[1] as Mesh;
      const label = station.children[2];
      const active = index === 1 ? phase === 'responding' : phase !== 'responding';
      const blend = reducedMotion ? 1 : 1 - Math.exp(-delta * 6);
      const material = ring.material as import('three').MeshBasicMaterial;
      material.opacity += ((active ? 0.8 : 0.23) - material.opacity) * blend;
      const beaconMaterial = beacon.material as import('three').MeshStandardMaterial;
      beaconMaterial.emissiveIntensity += ((active ? 0.8 : 0.08) - beaconMaterial.emissiveIntensity) * blend;
      label.quaternion.copy(camera.quaternion);
    });

    hands.current?.children.forEach((object, i) => {
      const hand = i === 0 ? 'left' : 'right';
      const next = source.find((n) => n.hand === hand && n.time + n.duration > now && n.time < now + 0.8);
      const key = next && keyByPitch.get(next.midi);
      object.visible = show && !!key;
      if (key) {
        const blend = reducedMotion ? 1 : 1 - Math.exp(-delta * 7);
        object.position.x += (key.x - object.position.x) * blend;
        object.position.y = 0.88;
        object.position.z = 0.66;
      }
    });
  });

  return (
    <group>
      <group ref={notes}>
        {Array.from({ length: 40 }, (_, i) => (
          <mesh key={i} visible={false}>
            <boxGeometry args={[0.012, 0.065, 0.009]} />
            <meshBasicMaterial transparent opacity={0.5} depthWrite={false} />
          </mesh>
        ))}
      </group>
      <group ref={hands}>
        {[LEFT, RIGHT].map((handColor, i) => (
          <group key={handColor} position={[i ? 0.2 : -0.2, 0.87, 0.66]} visible={false}>
            <mesh rotation={[-Math.PI / 2, 0, 0]}>
              <torusGeometry args={[0.036, 0.002, 8, 32, Math.PI * 1.6]} />
              <meshBasicMaterial color={handColor} transparent opacity={0.7} />
            </mesh>
            <mesh position={[0, 0.005, 0]}>
              <sphereGeometry args={[0.008, 12, 8]} />
              <meshBasicMaterial color={handColor} />
            </mesh>
          </group>
        ))}
      </group>
      <group position={[0, 1.29, 0.43]} rotation={[-0.16, 0, 0]} visible={mode === 'learn'}>
        <mesh>
          <planeGeometry args={[1.13, 0.3]} />
          <meshBasicMaterial map={score.texture} transparent side={DoubleSide} depthWrite={false} />
        </mesh>
        <mesh ref={scoreCursor} position={[-0.43, -0.005, 0.002]}>
          <planeGeometry args={[0.0018, 0.17]} />
          <meshBasicMaterial color="#e4d3aa" transparent opacity={0.55} />
        </mesh>
      </group>
      <group ref={duet} visible={mode === 'create'}>
        {[-1, 1].map((side, index) => (
          <group key={side} position={[side * 1.38, 0.015, 0.15]}>
            <mesh rotation={[-Math.PI / 2, 0, 0]}>
              <ringGeometry args={[0.38, 0.388, 80]} />
              <meshBasicMaterial color={side < 0 ? LEFT : RIGHT} transparent opacity={0.65} />
            </mesh>
            <mesh position={[0, 0.07, 0]}>
              <cylinderGeometry args={[0.012, 0.035, 0.10, 32]} />
              <meshStandardMaterial color={side < 0 ? LEFT : RIGHT}
                emissive={side < 0 ? LEFT : RIGHT} emissiveIntensity={0.3} roughness={0.35} metalness={0.6} />
            </mesh>
            <mesh position={[0, 0.25, 0]}>
              <planeGeometry args={[0.42, 0.105]} />
              <meshBasicMaterial map={duetLabels[index]} transparent depthWrite={false} />
            </mesh>
          </group>
        ))}
      </group>
    </group>
  );
}

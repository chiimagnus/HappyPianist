import { useFrame, type ThreeEvent } from '@react-three/fiber';
import { useEffect, useMemo, useRef, type RefObject } from 'react';
import {
  Color, Path, Quaternion, Shape, Vector3,
  type Group, type MeshPhysicalMaterial,
} from 'three';
import type { Mode, PerformanceClock, Piece } from '../music.ts';

const keyWidth = 1.224 / 52;
export const keyboardLayout: ReadonlyArray<{
  midi: number; black: boolean; x: number; y: number; z: number; width: number; depth: number;
}> = (() => {
  let white = 0;
  return Array.from({ length: 88 }, (_, index) => {
    const midi = index + 21;
    const black = [1, 3, 6, 8, 10].includes(midi % 12);
    const x = -0.612 + (black ? white : white + 0.5) * keyWidth;
    if (!black) white += 1;
    return {
      midi, black, x, y: black ? 0.82 : 0.79,
      z: black ? 0.46 : 0.51,
      width: black ? 0.0138 : keyWidth - 0.0008,
      depth: black ? 0.14 : 0.24,
    };
  });
})();

const lacquer = { color: '#111717', metalness: 0.08, roughness: 0.19, clearcoat: 1, clearcoatRoughness: 0.085 };
const brass = { color: '#b29461', metalness: 0.84, roughness: 0.28 };
const wood = { color: '#81603b', roughness: 0.5, metalness: 0.05 };

// The plan is in XY; rotating it onto XZ makes the keyboard face +Z.
function bodyShape() {
  const shape = new Shape();
  shape.moveTo(-0.755, -0.34);
  shape.lineTo(0.755, -0.34);
  shape.lineTo(0.755, 0.02);
  shape.bezierCurveTo(0.755, 0.4, 0.33, 0.64, 0.32, 1.03);
  shape.bezierCurveTo(0.32, 1.47, -0.04, 1.65, -0.55, 1.58);
  shape.bezierCurveTo(-0.73, 1.56, -0.755, 1.49, -0.755, 1.32);
  shape.closePath();
  return shape;
}

function Rod({ from, to, radius = 0.01, gold = true }: {
  from: [number, number, number]; to: [number, number, number]; radius?: number; gold?: boolean;
}) {
  const transform = useMemo(() => {
    const start = new Vector3(...from);
    const end = new Vector3(...to);
    const direction = end.clone().sub(start);
    return {
      position: start.add(end).multiplyScalar(0.5),
      rotation: new Quaternion().setFromUnitVectors(new Vector3(0, 1, 0), direction.clone().normalize()),
      length: direction.length(),
    };
  }, [from[0], from[1], from[2], to[0], to[1], to[2]]);
  return (
    <mesh position={transform.position} quaternion={transform.rotation} castShadow>
      <cylinderGeometry args={[radius, radius, transform.length, 10]} />
      <meshPhysicalMaterial {...(gold ? brass : lacquer)} />
    </mesh>
  );
}

function PianoBody() {
  const geometry = useMemo(() => {
    const full = bodyShape();
    const rim = bodyShape();
    const inner = new Path(full.getPoints(64).map((point) => point.clone().multiplyScalar(0.94)));
    rim.holes.push(inner);
    const strings: number[] = [];
    const grain: number[] = [];
    for (let index = 0; index < 56; index += 1) {
      const t = index / 55;
      const endZ = -1.37 + 0.85 * t;
      for (let strand = 0; strand < 2; strand += 1) {
        const offset = strand * 0.0028;
        strings.push(-0.59 + t * 1.14 + offset, 0.883, 0.17,
          -0.61 + t * 0.72 + offset, 0.883, endZ);
      }
    }
    for (let index = 0; index < 16; index += 1) {
      const x = -0.65 + index * 0.065;
      grain.push(x, 0.832, 0.22, x - 0.025, 0.832, -0.36);
    }
    return { full, rim, strings: new Float32Array(strings), grain: new Float32Array(grain) };
  }, []);

  return (
    <group>
      <mesh position={[0, 0.655, 0]} rotation={[-Math.PI / 2, 0, 0]} castShadow receiveShadow>
        <extrudeGeometry args={[geometry.rim, { depth: 0.35, bevelEnabled: true, bevelSegments: 3, steps: 1, bevelSize: 0.006, bevelThickness: 0.006, curveSegments: 40 }]} />
        <meshPhysicalMaterial {...lacquer} />
      </mesh>
      <mesh position={[0, 0.78, 0]} rotation={[-Math.PI / 2, 0, 0]} receiveShadow scale={[0.96, 0.96, 1]}>
        <extrudeGeometry args={[geometry.full, { depth: 0.05, bevelEnabled: false, curveSegments: 40 }]} />
        <meshPhysicalMaterial {...wood} />
      </mesh>
      <mesh position={[0, 0.995, 0]} rotation={[-Math.PI / 2, 0, 0]}>
        <extrudeGeometry args={[geometry.rim, { depth: 0.006, bevelEnabled: false, curveSegments: 40 }]} />
        <meshPhysicalMaterial {...brass} />
      </mesh>
      <lineSegments>
        <bufferGeometry><bufferAttribute attach="attributes-position" args={[geometry.strings, 3]} /></bufferGeometry>
        <lineBasicMaterial color="#d4ba83" transparent opacity={0.72} />
      </lineSegments>
      <lineSegments>
        <bufferGeometry><bufferAttribute attach="attributes-position" args={[geometry.grain, 3]} /></bufferGeometry>
        <lineBasicMaterial color="#382c1d" transparent opacity={0.24} />
      </lineSegments>
      <Rod from={[-0.65, 0.88, 0.23]} to={[0.64, 0.88, 0.23]} radius={0.025} />
      <Rod from={[-0.65, 0.87, 0.16]} to={[-0.64, 0.87, -1.38]} radius={0.024} />
      <Rod from={[-0.26, 0.9, 0.16]} to={[-0.54, 0.9, -1.32]} radius={0.018} />
      <Rod from={[0.13, 0.9, 0.16]} to={[-0.15, 0.9, -1.25]} radius={0.018} />
      <Rod from={[0.48, 0.9, 0.16]} to={[0.1, 0.9, -0.72]} radius={0.018} />
      <Rod from={[-0.58, 0.903, -0.93]} to={[0.07, 0.903, -0.51]} radius={0.019} />
      {Array.from({ length: 25 }, (_, index) => (
        <mesh key={index} position={[-0.57 + index * 0.046, 0.911, 0.19]}>
          <cylinderGeometry args={[0.0037, 0.0037, 0.015, 6]} />
          <meshStandardMaterial color="#b8b1a0" metalness={0.88} roughness={0.26} />
        </mesh>
      ))}

      <group position={[-0.755, 1.015, 0]} rotation={[0, 0, 0.43]}>
        <mesh position={[0.755, 0, 0]} rotation={[-Math.PI / 2, 0, 0]} castShadow>
          <extrudeGeometry args={[geometry.full, { depth: 0.027, bevelEnabled: true, bevelSegments: 3, bevelSize: 0.008, bevelThickness: 0.008, curveSegments: 40 }]} />
          <meshPhysicalMaterial {...lacquer} roughness={0.13} />
        </mesh>
        <mesh position={[0.755, -0.011, 0]} rotation={[Math.PI / 2, 0, Math.PI]} scale={[-0.96, 0.96, 1]}>
          <shapeGeometry args={[geometry.full, 40]} />
          <meshPhysicalMaterial color="#211d17" roughness={0.38} clearcoat={0.25} />
        </mesh>
        <Rod from={[0.02, 0.025, 0.21]} to={[0.02, 0.025, -1.39]} radius={0.007} />
      </group>
      <Rod from={[0.724, 0.999, -0.1]} to={[0.55, 1.015 + 1.305 * Math.tan(0.43) - 0.011 / Math.cos(0.43), -0.1]} radius={0.011} gold={false} />

      <mesh position={[0, 0.709, 0.496]} castShadow>
        <boxGeometry args={[1.51, 0.115, 0.37]} />
        <meshPhysicalMaterial {...lacquer} />
      </mesh>
      <mesh position={[0, 0.704, 0.684]}>
        <boxGeometry args={[1.49, 0.009, 0.006]} />
        <meshPhysicalMaterial {...brass} />
      </mesh>
      <mesh position={[0, 0.86, 0.347]} castShadow>
        <boxGeometry args={[1.42, 0.17, 0.05]} />
        <meshPhysicalMaterial {...lacquer} />
      </mesh>
      <mesh position={[0, 0.8, 0.381]}>
        <boxGeometry args={[1.23, 0.006, 0.008]} />
        <meshStandardMaterial color="#622c2b" roughness={0.95} />
      </mesh>
      {[-1, 1].map((side) => (
        <mesh key={side} position={[side * 0.676, 0.788, 0.505]} castShadow>
          <boxGeometry args={[0.11, 0.116, 0.36]} />
          <meshPhysicalMaterial {...lacquer} />
        </mesh>
      ))}
      <mesh position={[0, 0.9, 0.375]}>
        <boxGeometry args={[0.12, 0.004, 0.003]} />
        <meshPhysicalMaterial {...brass} />
      </mesh>
      <group position={[0, 1.005, 0.105]} rotation={[-0.25, 0, 0]}>
        <mesh position={[0, 0.08, 0]} castShadow>
          <boxGeometry args={[0.77, 0.16, 0.012]} />
          <meshPhysicalMaterial {...lacquer} />
        </mesh>
        <mesh position={[0, 0, 0.015]}>
          <boxGeometry args={[0.82, 0.009, 0.045]} />
          <meshPhysicalMaterial {...brass} />
        </mesh>
        {[-0.3, -0.15, 0, 0.15, 0.3].map((x) => (
          <mesh key={x} position={[x, 0.08, 0.008]}>
            <boxGeometry args={[0.001, 0.1, 0.001]} />
            <meshPhysicalMaterial {...brass} />
          </mesh>
        ))}
      </group>
      {([[-0.64, 0.47], [0.64, 0.47], [-0.45, -1.32]] as const).map(([x, z]) => (
        <group key={`${x}:${z}`} position={[x, 0, z]}>
          <mesh position={[0, 0.355, 0]} castShadow>
            <cylinderGeometry args={[0.055, 0.027, 0.65, 4]} />
            <meshPhysicalMaterial {...lacquer} />
          </mesh>
          <mesh position={[0, 0.043, 0]} castShadow>
            <cylinderGeometry args={[0.028, 0.033, 0.035, 16]} />
            <meshPhysicalMaterial {...brass} />
          </mesh>
          <mesh position={[0, 0.023, 0]} rotation={[Math.PI / 2, 0, 0]}>
            <cylinderGeometry args={[0.024, 0.024, 0.025, 16]} />
            <meshPhysicalMaterial {...brass} />
          </mesh>
        </group>
      ))}
      <Rod from={[-0.08, 0.66, 0.31]} to={[-0.08, 0.14, 0.38]} radius={0.013} gold={false} />
      <Rod from={[0.08, 0.66, 0.31]} to={[0.08, 0.14, 0.38]} radius={0.013} gold={false} />
      <mesh position={[0, 0.14, 0.38]} castShadow>
        <boxGeometry args={[0.25, 0.035, 0.09]} />
        <meshPhysicalMaterial {...lacquer} />
      </mesh>
      {[-0.068, 0, 0.068].map((x) => (
        <mesh key={x} position={[x, 0.125, 0.46]} rotation={[Math.PI / 2 - 0.12, 0, 0]} castShadow>
          <capsuleGeometry args={[0.015, 0.074, 3, 10]} />
          <meshPhysicalMaterial {...brass} />
        </mesh>
      ))}
      <group position={[0, 0, 1.13]}>
        <mesh position={[0, 0.433, 0]} castShadow>
          <boxGeometry args={[0.65, 0.055, 0.32]} />
          <meshPhysicalMaterial color="#292b26" roughness={0.67} clearcoat={0.2} />
        </mesh>
        <mesh position={[0, 0.402, 0]} castShadow>
          <boxGeometry args={[0.65, 0.025, 0.32]} />
          <meshPhysicalMaterial {...lacquer} />
        </mesh>
        {[-1, 1].flatMap((x) => [-1, 1].map((z) => (
          <mesh key={`${x}:${z}`} position={[x * 0.267, 0.205, z * 0.105]} castShadow>
            <boxGeometry args={[0.034, 0.39, 0.034]} />
            <meshPhysicalMaterial {...lacquer} />
          </mesh>
        )))}
        {[-0.21, 0, 0.21].flatMap((x) => [-0.075, 0.075].map((z) => (
          <mesh key={`${x}:${z}`} position={[x, 0.462, z]} rotation={[-Math.PI / 2, 0, 0]}>
            <circleGeometry args={[0.005, 8]} />
            <meshStandardMaterial color="#141613" roughness={0.85} />
          </mesh>
        )))}
      </group>
    </group>
  );
}

export function PianoScene({ piece, mode, clock, onNote }: {
  piece: Piece; mode: Mode; clock: RefObject<PerformanceClock>; onNote: (midi: number) => void;
}) {
  const pivots = useRef<Array<Group | null>>([]);
  const materials = useRef<Array<MeshPhysicalMaterial | null>>([]);
  const hover = useRef(-1);
  const active = useRef(new Uint8Array(128));
  const colors = useMemo(() => ({
    ivory: new Color('#f2ede1'), ebony: new Color('#151b1b'),
    warm: new Color('#dfbd80'), cool: new Color('#91c1b5'),
  }), []);
  useEffect(() => () => { document.body.style.cursor = ''; }, []);

  useFrame((_, delta) => {
    const current = clock.current;
    active.current.fill(0);
    if (current.playing) {
      for (const note of piece.notes) {
        if (current.time >= note.time && current.time < note.time + note.duration) {
          active.current[note.midi] = mode === 'learn' && note.hand === 'left' ? 2 : 1;
        }
      }
    }
    for (const note of current.userNotes) {
      if (current.wallTime - note.startedAt < 0.42) active.current[note.midi] = 2;
    }
    for (const note of current.responseNotes) {
      if (current.wallTime >= note.time && current.wallTime < note.time + note.duration) active.current[note.midi] = 1;
    }
    const damping = 1 - Math.exp(-25 * Math.min(delta, 0.1));
    keyboardLayout.forEach((key, index) => {
      const pivot = pivots.current[index];
      const material = materials.current[index];
      if (!pivot || !material) return;
      const pressed = active.current[key.midi];
      pivot.rotation.x += ((pressed ? 0.035 : 0) - pivot.rotation.x) * damping;
      const accent = pressed === 2 ? colors.cool : colors.warm;
      material.color.lerp(pressed ? accent : (key.black ? colors.ebony : colors.ivory), damping);
      material.emissive.copy(accent);
      const target = pressed ? 0.23 : (hover.current === key.midi ? 0.12 : 0);
      material.emissiveIntensity += (target - material.emissiveIntensity) * damping;
    });
  });

  const press = (event: ThreeEvent<PointerEvent>, midi: number) => {
    if (event.button !== 0) return;
    event.stopPropagation();
    onNote(midi);
  };
  return (
    <group name="grand-piano">
      <PianoBody />
      {keyboardLayout.map((key, index) => (
        <group key={key.midi} position={[key.x, key.y, 0.39]} ref={(node) => { pivots.current[index] = node; }}>
          <mesh
            name={`piano-key-${key.midi}`}
            position={[0, key.black ? -0.019 : -0.0125, key.depth / 2]}
            castShadow receiveShadow
            onPointerDown={(event) => press(event, key.midi)}
            onPointerOver={(event) => {
              event.stopPropagation();
              hover.current = key.midi;
              document.body.style.cursor = 'pointer';
            }}
            onPointerOut={() => { hover.current = -1; document.body.style.cursor = ''; }}
          >
            <boxGeometry args={[key.width, key.black ? 0.038 : 0.025, key.depth]} />
            <meshPhysicalMaterial
              ref={(node) => { materials.current[index] = node; }}
              color={key.black ? '#151b1b' : '#f2ede1'}
              roughness={key.black ? 0.24 : 0.32}
              clearcoat={0.45} clearcoatRoughness={0.22}
              emissive="#dfbd80" emissiveIntensity={0}
            />
          </mesh>
        </group>
      ))}
    </group>
  );
}

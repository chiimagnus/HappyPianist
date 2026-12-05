import { useEffect, useMemo, useRef, type RefObject } from 'react';
import { useFrame, useThree } from '@react-three/fiber';
import {
  Color, CanvasTexture, RepeatWrapping, SRGBColorSpace, PMREMGenerator,
  type MeshStandardMaterial, type PointLight, type SpotLight, type WebGLRenderer,
} from 'three';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import type { Mode, PerformanceClock } from '../music.ts';

export type Atmosphere = 'warm' | 'night';

function stoneTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 256;
  const ctx = canvas.getContext('2d')!;
  const pixels = ctx.createImageData(256, 256);
  let seed = 137;
  for (let i = 0; i < pixels.data.length; i += 4) {
    seed = (seed * 1664525 + 1013904223) >>> 0;
    const value = 125 + (seed >>> 29);
    pixels.data.set([value, value - 2, value - 5, 255], i);
  }
  ctx.putImageData(pixels, 0, 0);
  const texture = new CanvasTexture(canvas);
  texture.wrapS = texture.wrapT = RepeatWrapping;
  texture.repeat.set(12, 12);
  texture.colorSpace = SRGBColorSpace;
  return texture;
}

export function Room({ atmosphere, mode, clock, reducedMotion }: {
  atmosphere: Atmosphere;
  mode: Mode;
  clock: RefObject<PerformanceClock>;
  reducedMotion: boolean;
}) {
  const { gl, scene } = useThree();
  const floor = useMemo(stoneTexture, []);
  const wall = useRef<MeshStandardMaterial>(null);
  const keyLight = useRef<SpotLight>(null);
  const accent = useRef<PointLight>(null);
  const wallColor = useMemo(() => new Color(), []);
  const lightColor = useMemo(() => new Color(), []);

  useEffect(() => {
    const room = new RoomEnvironment();
    const pmrem = new PMREMGenerator(gl as WebGLRenderer);
    const environment = pmrem.fromScene(room, 0.04);
    scene.environment = environment.texture;
    scene.environmentIntensity = 0.7;
    room.dispose();
    pmrem.dispose();
    return () => {
      scene.environment = null;
      environment.dispose();
    };
  }, [gl, scene]);

  useEffect(() => () => floor.dispose(), [floor]);

  useFrame((_, delta) => {
    const mix = reducedMotion ? 1 : 1 - Math.exp(-delta * 2.4);
    wallColor.set(atmosphere === 'night' ? '#202831' : '#51483d');
    wall.current?.color.lerp(wallColor, mix);
    lightColor.set(atmosphere === 'night' ? '#c5dcf1' : '#ffdfa9');
    keyLight.current?.color.lerp(lightColor, mix);
    const energy = clock.current.playing && !reducedMotion
      ? Math.sin(clock.current.time * 1.6) * 0.09 : 0;
    if (keyLight.current) keyLight.current.intensity = 38 + energy * 8;
    if (accent.current) {
      accent.current.color.lerp(lightColor.set(mode === 'learn' ? '#a2d5cb' : '#e7bd7b'), mix);
      const target = mode === 'create' && clock.current.phase === 'responding' ? 6 : 2.4;
      accent.current.intensity += (target - accent.current.intensity) * mix;
    }
  });

  return (
    <group>
      <hemisphereLight args={['#e9e3d6', '#343b43', 0.75]} />
      <directionalLight position={[4, 6, 3]} intensity={1.65} color="#fff1d7"
        castShadow shadow-mapSize={[2048, 2048]} shadow-bias={-0.00025}
        shadow-normalBias={0.025} shadow-camera-left={-4} shadow-camera-right={4}
        shadow-camera-top={4} shadow-camera-bottom={-4} shadow-camera-far={18} />
      <spotLight ref={keyLight} position={[-2.2, 5.2, 1.6]} intensity={38}
        angle={0.6} penumbra={1} decay={2} distance={15} color="#ffdfa9" />
      <spotLight position={[2.4, 3.6, -3]} intensity={42} color="#c8dbed"
        angle={0.62} penumbra={0.8} decay={2} distance={14} />
      <pointLight ref={accent} position={[-0.4, 1.5, 0.1]} intensity={2.4}
        color="#e7bd7b" distance={4} decay={2} />
      <pointLight position={[-3, 1.3, -3]} intensity={10} color="#e4bb83" distance={8} />

      <mesh rotation={[-Math.PI / 2, 0, 0]} position={[0, -0.055, 0]} receiveShadow>
        <planeGeometry args={[60, 60]} />
        <meshStandardMaterial color="#2b302c" map={floor} roughness={0.36} metalness={0.2} />
      </mesh>
      <mesh position={[0, -0.023, -0.25]} receiveShadow>
        <cylinderGeometry args={[2.33, 2.36, 0.045, 128]} />
        <meshPhysicalMaterial color="#262d29" roughness={0.33} metalness={0.15}
          clearcoat={0.28} clearcoatRoughness={0.5} />
      </mesh>
      <mesh rotation={[-Math.PI / 2, 0, 0]} position={[0, 0.002, -0.25]}>
        <ringGeometry args={[2.31, 2.32, 128]} />
        <meshBasicMaterial color="#c4ab83" transparent opacity={0.28} />
      </mesh>

      <mesh position={[0, 2.7, -5.6]}>
        <boxGeometry args={[24, 5.5, 0.25]} />
        <meshStandardMaterial ref={wall} color="#51483d" roughness={0.95} />
      </mesh>
      {Array.from({ length: 58 }, (_, i) => (
        <mesh key={i} position={[(i - 28.5) * 0.235, 2.7, -5.41]} castShadow>
          <boxGeometry args={[0.048, 5.4, 0.09]} />
          <meshStandardMaterial color="#6c5c48" roughness={0.75} metalness={0.1} />
        </mesh>
      ))}
      <group position={[-0.45, 1.75, -5.24]}>
        <mesh>
          <circleGeometry args={[1.34, 128]} />
          <meshStandardMaterial color="#373b3a" roughness={0.92} />
        </mesh>
        <mesh position={[0, 0, 0.012]}>
          <torusGeometry args={[1.35, 0.012, 12, 160]} />
          <meshStandardMaterial color="#e4c18e" emissive="#d6ad79" emissiveIntensity={1.3}
            roughness={0.38} metalness={0.6} />
        </mesh>
        <mesh position={[0, 0, -0.01]}>
          <torusGeometry args={[1.38, 0.027, 12, 160]} />
          <meshStandardMaterial color="#b99c75" roughness={0.6} metalness={0.4} />
        </mesh>
      </group>

      <group position={[4, 0, -2.9]}>
        <mesh position={[0, 0.46, 0]} castShadow receiveShadow>
          <cylinderGeometry args={[0.39, 0.42, 0.92, 48]} />
          <meshStandardMaterial color="#4b4b46" roughness={0.8} map={floor} />
        </mesh>
        {[0, 1, 2].map((n) => (
          <mesh key={n} position={[(n - 1) * 0.18, 1.1 + n * 0.09, 0]}
            rotation={[0.24, n * 0.42, -0.18 + n * 0.14]} castShadow>
            <torusGeometry args={[0.32, 0.024, 12, 48, Math.PI * 1.65]} />
            <meshStandardMaterial color="#c4af88" metalness={0.82} roughness={0.25} />
          </mesh>
        ))}
      </group>
      <mesh rotation={[-Math.PI / 2, 0, 0]} position={[0, -0.049, -4.8]}>
        <planeGeometry args={[20, 0.025]} />
        <meshBasicMaterial color="#e5c393" transparent opacity={0.55} />
      </mesh>
    </group>
  );
}

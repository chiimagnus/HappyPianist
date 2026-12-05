import { Canvas, useFrame, useThree } from '@react-three/fiber';
import { useEffect, useMemo, useRef, useState, type RefObject } from 'react';
import { ACESFilmicToneMapping, PCFShadowMap, SRGBColorSpace, Vector3 } from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import type { Mode, PerformanceClock, Piece } from '../music.ts';
import { PianoScene } from './PianoScene.tsx';
import { Room, type Atmosphere } from './Room.tsx';
import { PerformanceGuide } from './PerformanceGuide.tsx';

export type CameraView = 'oblique' | 'front' | 'top' | 'close';
export const views: ReadonlyArray<{ id: CameraView; label: string }> = [
  { id: 'oblique', label: '侧前方' },
  { id: 'front', label: '正前方' },
  { id: 'top', label: '俯视' },
  { id: 'close', label: '近景' },
];
const positions: Record<CameraView, [number, number, number]> = {
  oblique: [3.35, 2.65, 4.5],
  front: [0, 2.3, 4.7],
  top: [0.01, 5.4, 0.75],
  close: [0.65, 1.65, 2.25],
};
const targets: Record<CameraView, [number, number, number]> = {
  oblique: [-0.24, 0.65, -0.25],
  front: [0, 0.65, -0.25],
  top: [0, 0.2, -0.25],
  close: [0, 0.82, 0.12],
};

function CameraRig({ view, revision, reducedMotion }: {
  view: CameraView; revision: number; reducedMotion: boolean;
}) {
  const { camera, gl, size } = useThree();
  const controls = useRef<OrbitControls | null>(null);
  const transition = useRef<{
    from: Vector3; to: Vector3; fromTarget: Vector3; toTarget: Vector3; elapsed: number;
  } | null>(null);
  const lower = useMemo(() => new Vector3(-0.85, 0.2, -0.8), []);
  const upper = useMemo(() => new Vector3(0.85, 1.2, 0.8), []);

  useEffect(() => {
    const orbit = new OrbitControls(camera, gl.domElement);
    orbit.enableDamping = true;
    orbit.dampingFactor = 0.065;
    orbit.enablePan = true;
    orbit.screenSpacePanning = false;
    orbit.panSpeed = 0.5;
    orbit.rotateSpeed = 0.55;
    orbit.zoomSpeed = 0.65;
    orbit.minPolarAngle = 0.05;
    orbit.maxPolarAngle = Math.PI * 0.47;
    orbit.minAzimuthAngle = -Math.PI * 0.47;
    orbit.maxAzimuthAngle = Math.PI * 0.47;
    orbit.minDistance = 1.6;
    orbit.maxDistance = 8;
    orbit.target.set(...targets.oblique);
    const takeOver = () => { transition.current = null; };
    orbit.addEventListener('start', takeOver);
    controls.current = orbit;
    return () => {
      orbit.removeEventListener('start', takeOver);
      orbit.dispose();
      controls.current = null;
    };
  }, [camera, gl]);

  useEffect(() => {
    const target = new Vector3(...targets[view]);
    const to = new Vector3(...positions[view]);
    const aspect = size.width / size.height;
    if (aspect < 1.15) {
      to.sub(target).multiplyScalar(Math.min(2.6, 1.15 / aspect)).add(target);
      target.y += 0.1;
    }
    const orbit = controls.current;
    if (!orbit) return;
    orbit.enableDamping = false;
    orbit.update();
    orbit.enableDamping = true;
    if (reducedMotion) {
      camera.position.copy(to);
      orbit.target.copy(target);
      orbit.update();
      transition.current = null;
    } else {
      transition.current = {
        from: camera.position.clone(), to,
        fromTarget: orbit.target.clone(), toTarget: target, elapsed: 0,
      };
    }
  }, [view, revision, reducedMotion, size.width, size.height, camera]);

  useFrame((_, delta) => {
    const orbit = controls.current;
    if (!orbit) return;
    const current = transition.current;
    if (current) {
      current.elapsed += Math.min(delta, 0.05);
      const t = Math.min(1, current.elapsed / 1.35);
      const ease = t * t * (3 - 2 * t);
      camera.position.lerpVectors(current.from, current.to, ease);
      orbit.target.lerpVectors(current.fromTarget, current.toTarget, ease);
      if (t === 1) transition.current = null;
    }
    orbit.target.clamp(lower, upper);
    orbit.update();
  });
  return null;
}

function Lifecycle({ onLost, onReady }: { onLost: () => void; onReady: () => void }) {
  const { gl, setFrameloop } = useThree();
  useEffect(() => {
    const canvas = gl.domElement;
    const lost = (event: Event) => { event.preventDefault(); onLost(); };
    const visibility = () => setFrameloop(document.hidden ? 'never' : 'always');
    canvas.addEventListener('webglcontextlost', lost);
    document.addEventListener('visibilitychange', visibility);
    onReady();
    return () => {
      canvas.removeEventListener('webglcontextlost', lost);
      document.removeEventListener('visibilitychange', visibility);
    };
  }, [gl, onLost, onReady, setFrameloop]);
  return null;
}

interface SpatialSceneProps {
  piece: Piece;
  mode: Mode;
  clock: RefObject<PerformanceClock>;
  view: CameraView;
  viewRevision: number;
  atmosphere: Atmosphere;
  reducedMotion: boolean;
  onNote: (midi: number) => void;
  onSuspend: () => void;
}

export function SpatialScene(props: SpatialSceneProps) {
  const [lost, setLost] = useState(false);
  const [ready, setReady] = useState(false);
  const onLost = useMemo(() => () => { props.onSuspend(); setLost(true); }, [props.onSuspend]);
  const onReady = useMemo(() => () => setReady(true), []);
  return (
    <div className="spatial-viewport" data-ready={ready} aria-label="可旋转和缩放的三维钢琴空间">
      <Canvas
        camera={{ position: positions.oblique, fov: 38, near: 0.05, far: 65 }}
        shadows={{ type: PCFShadowMap }}
        dpr={[1, 1.75]}
        gl={{ antialias: true, alpha: false, powerPreference: 'high-performance' }}
        onCreated={({ gl }) => {
          gl.outputColorSpace = SRGBColorSpace;
          gl.toneMapping = ACESFilmicToneMapping;
          gl.toneMappingExposure = 1.05;
        }}
        fallback={<div className="render-error">浏览器无法建立 3D 场景。请开启硬件加速后重新加载。</div>}
      >
        <color attach="background" args={['#292b29']} />
        <fog attach="fog" args={['#292b29', 10, 27]} />
        <Lifecycle onLost={onLost} onReady={onReady} />
        <CameraRig view={props.view} revision={props.viewRevision} reducedMotion={props.reducedMotion} />
        <Room atmosphere={props.atmosphere} mode={props.mode} clock={props.clock}
          reducedMotion={props.reducedMotion} />
        <PianoScene piece={props.piece} mode={props.mode} clock={props.clock} onNote={props.onNote} />
        <PerformanceGuide piece={props.piece} mode={props.mode} clock={props.clock}
          reducedMotion={props.reducedMotion} />
      </Canvas>
      {!ready && <div className="scene-loading" role="status"><span />正在点亮音乐室</div>}
      {lost && <div className="render-error" role="alert">
        <strong>场景连接已中断</strong><p>重新加载可恢复音乐室。</p>
        <button onClick={() => location.reload()}>重新加载</button>
      </div>}
    </div>
  );
}

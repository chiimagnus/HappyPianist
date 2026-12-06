import { Canvas, useFrame, useThree } from '@react-three/fiber';
import { Suspense, useEffect, useMemo, useRef, useState, type RefObject } from 'react';
import { ACESFilmicToneMapping, PCFSoftShadowMap, PerspectiveCamera, SRGBColorSpace, Vector3 } from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import type { PerformanceClock, Piece } from '../music.ts';
import { PianoScene } from './PianoScene.tsx';
import { Performer, type MotionReadiness } from './Performer.tsx';
import type { SolverStudy } from './completePerformerPose.ts';
import { Room, type Atmosphere } from './Room.tsx';

export type CameraView = 'audience' | 'portrait' | 'hands' | 'overhead' | 'pedal';
export const views: ReadonlyArray<{ id: CameraView; label: string; number: string }> = [
  { id: 'audience', label: '音乐厅', number: '01' },
  { id: 'portrait', label: '演奏者', number: '02' },
  { id: 'hands', label: '双手', number: '03' },
  { id: 'overhead', label: '俯视', number: '04' },
  { id: 'pedal', label: '踏板', number: '05' },
];
const positions: Record<CameraView, [number, number, number]> = {
  audience: [3.8, 2.08, 2.9], portrait: [1.7, 1.42, -0.24],
  hands: [0.12, 1.6, 0.28], overhead: [0.01, 3.15, 0.22], pedal: [0.45, 0.28, 0.38],
};
// 全景焦点位于琴体内部，保留乐器尺度的观察距离；手与踏板使用各自近景焦点。
const minimumDistances: Record<CameraView, number> = { audience: 2.2, portrait: .65, hands: .24, overhead: 1.4, pedal: .24 };
const targets: Record<CameraView, [number, number, number]> = {
  audience: [0, 0.78, -0.64], portrait: [0, 1.08, 0.55],
  hands: [-0.06, 0.75, 0.07], overhead: [0, 0.55, -0.2], pedal: [0.04, 0.1, -0.09],
};

function CameraRig({ view, revision, reducedMotion }: { view: CameraView; revision: number; reducedMotion: boolean }) {
  const { camera, gl, size } = useThree();
  const controls = useRef<OrbitControls | null>(null);
  const transition = useRef<{ from: Vector3; to: Vector3; fromTarget: Vector3; target: Vector3; fromFov: number; fov: number; elapsed: number } | null>(null);
  const lower = useMemo(() => new Vector3(-1.1, 0.08, -1.6), []);
  const upper = useMemo(() => new Vector3(1.1, 1.55, 0.9), []);
  const roomMin = useMemo(() => new Vector3(-4.45, 0.06, -5.1), []);
  const roomMax = useMemo(() => new Vector3(4.45, 4.45, 3.7), []);
  useEffect(() => {
    const orbit = new OrbitControls(camera, gl.domElement);
    orbit.enableDamping = true;
    orbit.dampingFactor = 0.07;
    orbit.screenSpacePanning = false;
    orbit.panSpeed = 0.35;
    orbit.rotateSpeed = 0.45;
    orbit.zoomSpeed = 0.55;
    orbit.minPolarAngle = 0.03;
    orbit.maxPolarAngle = Math.PI * 0.48;
    orbit.minDistance = 0.24;
    orbit.maxDistance = 7.5;
    orbit.target.set(...targets.audience);
    const takeOver = () => { transition.current = null; };
    orbit.addEventListener('start', takeOver);
    controls.current = orbit;
    return () => { orbit.removeEventListener('start', takeOver); orbit.dispose(); controls.current = null; };
  }, [camera, gl]);
  useEffect(() => {
    const orbit = controls.current;
    if (!orbit || !(camera instanceof PerspectiveCamera)) return;
    orbit.minDistance = minimumDistances[view];
    const target = new Vector3(...targets[view]);
    const offset = new Vector3(...positions[view]).sub(target);
    const fit = Math.max(1, 1.2 / (size.width / size.height));
    let distanceScale = Math.min(fit, orbit.maxDistance / offset.length());
    for (const axis of ['x', 'y', 'z'] as const) {
      if (Math.abs(offset[axis]) < 1e-8) continue;
      const boundary = offset[axis] > 0 ? roomMax[axis] : roomMin[axis];
      distanceScale = Math.min(distanceScale, (boundary - target[axis]) / offset[axis]);
    }
    // 窄屏先使用房间内的距离，剩余取景交给视野；不能把镜头移到墙外或屋顶上。
    const fov = 2 * Math.atan(Math.tan(20 * Math.PI / 180) * fit / distanceScale) * 180 / Math.PI;
    const to = offset.multiplyScalar(distanceScale).add(target);
    orbit.enableDamping = false; orbit.update(); orbit.enableDamping = true;
    if (reducedMotion) {
      camera.position.copy(to); camera.fov = fov; camera.updateProjectionMatrix();
      orbit.target.copy(target); orbit.update(); transition.current = null;
    } else transition.current = { from: camera.position.clone(), to, fromTarget: orbit.target.clone(), target,
      fromFov: camera.fov, fov, elapsed: 0 };
  }, [view, revision, reducedMotion, size.width, size.height, camera, roomMin, roomMax]);
  useFrame((_, delta) => {
    const orbit = controls.current;
    if (!orbit) return;
    const move = transition.current;
    if (move) {
      move.elapsed += Math.min(delta, 0.06);
      const t = Math.min(1, move.elapsed / 1.15);
      const u = t * t * t * (t * (t * 6 - 15) + 10);
      camera.position.lerpVectors(move.from, move.to, u);
      orbit.target.lerpVectors(move.fromTarget, move.target, u);
      if (camera instanceof PerspectiveCamera) {
        camera.fov = move.fromFov + (move.fov - move.fromFov) * u;
        camera.updateProjectionMatrix();
      }
      if (t === 1) transition.current = null;
    }
    orbit.target.clamp(lower, upper);
    orbit.update();
    camera.position.clamp(roomMin, roomMax);
    camera.lookAt(orbit.target);
  }, -3);
  return null;
}

function Lifecycle({ onLost }: { onLost: () => void }) {
  const { gl, setFrameloop } = useThree();
  useEffect(() => {
    const canvas = gl.domElement;
    const lost = (event: Event) => { event.preventDefault(); onLost(); };
    const visibility = () => setFrameloop(document.hidden ? 'never' : 'always');
    canvas.addEventListener('webglcontextlost', lost);
    document.addEventListener('visibilitychange', visibility);
    visibility();
    return () => { canvas.removeEventListener('webglcontextlost', lost); document.removeEventListener('visibilitychange', visibility); };
  }, [gl, onLost, setFrameloop]);
  return null;
}
function Ready({ complete }: { complete: () => void }) { useEffect(complete, [complete]); return null; }

interface SpatialSceneProps {
  piece: Piece;
  clock: RefObject<PerformanceClock>;
  view: CameraView;
  viewRevision: number;
  atmosphere: Atmosphere;
  reducedMotion: boolean;
  illuminate: boolean;
  onSuspend: () => void;
  onReadinessChange: (ready: boolean) => void;
  onMotionChange: (status: MotionReadiness) => void;
  study?: SolverStudy;
}
export function SpatialScene(props: SpatialSceneProps) {
  const [lost, setLost] = useState(false);
  const lostImmediately = useRef(false);
  const [ready, setReady] = useState(false);
  const [loadingTimedOut, setLoadingTimedOut] = useState(false);
  useEffect(() => {
    if (ready || lost) return;
    const timeout = window.setTimeout(() => setLoadingTimedOut(true), 30000);
    return () => window.clearTimeout(timeout);
  }, [ready, lost]);
  const onLost = useMemo(() => () => {
    lostImmediately.current = true;
    props.onSuspend(); props.onReadinessChange(false); setReady(false); setLost(true);
  }, [props.onSuspend, props.onReadinessChange]);
  const onReady = useMemo(() => () => {
    if (lostImmediately.current) return;
    setReady(true); props.onReadinessChange(true);
  }, [props.onReadinessChange]);
  return <div className="spatial-viewport" data-ready={ready} aria-label="三维钢琴音乐厅，可拖动观看完整演奏者">
    <Canvas camera={{ position: positions.audience, fov: 40, near: 0.015, far: 45 }}
      shadows={{ type: PCFSoftShadowMap }} dpr={[1, 1.65]}
      gl={{ antialias: true, alpha: false, powerPreference: 'high-performance' }}
      onCreated={({ gl }) => { gl.outputColorSpace = SRGBColorSpace; gl.toneMapping = ACESFilmicToneMapping; gl.toneMappingExposure = 1; }}
      fallback={<div className="render-error">无法建立三维场景。请检查 Helium 的 WebGL 支持并重新加载。</div>}>
      <color attach="background" args={['#b3a58f']} />
      <Lifecycle onLost={onLost} />
      <CameraRig view={props.view} revision={props.viewRevision} reducedMotion={props.reducedMotion} />
      <Suspense fallback={null}>
        <Room atmosphere={props.atmosphere} />
        <PianoScene piece={props.piece} clock={props.clock} illuminate={props.illuminate} />
        <Performer piece={props.piece} clock={props.clock} onMotionChange={props.onMotionChange} study={props.study} />
        <Ready complete={onReady} />
      </Suspense>
    </Canvas>
    {!ready && !lost && (loadingTimedOut
      ? <div className="render-error" role="alert"><strong>素材读取超时</strong><p>请确认本地服务仍在运行，然后重试。</p><button onClick={() => location.reload()}>重新加载</button></div>
      : <div className="scene-loading" role="status"><span />正在准备钢琴与演奏者<small>首次载入需要读取三维模型与材质</small></div>)}
    {lost && <div className="render-error" role="alert"><strong>三维场景连接已中断</strong><p>演奏已暂停。重新加载可恢复。</p><button onClick={() => location.reload()}>重新加载</button></div>}
  </div>;
}

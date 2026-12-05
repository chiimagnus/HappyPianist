import { useEffect, useLayoutEffect, useMemo, useRef } from 'react';
import { useLoader, useThree } from '@react-three/fiber';
import { Color, EquirectangularReflectionMapping, Matrix4, PMREMGenerator, RepeatWrapping, SRGBColorSpace, TextureLoader, Vector2, Vector3, type InstancedMesh, type WebGLRenderTarget } from 'three';
import { HDRLoader } from 'three/addons/loaders/HDRLoader.js';
import { RectAreaLightUniformsLib } from 'three/addons/lights/RectAreaLightUniformsLib.js';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';

export type Atmosphere = 'warm' | 'night';
const root = '/assets/environment/';
RectAreaLightUniformsLib.init();

type Block = {
  at: [number, number, number]; size: [number, number, number]; color: string;
  radius?: number; metalness?: number; roughness?: number;
};
const blocks: Block[] = [
  { at: [0, .12, -5.43], size: [10.8, .24, .12], color: '#5d4a37' },
  { at: [4.9, 2.5, -.8], size: [.3, 5, 10], color: '#b9ac96' },
  { at: [0, 4.95, -1.4], size: [10, .2, 9], color: '#bfb3a2' },
  ...Array.from({ length: 6 }, (_, i): Block => ({ at: [0, 4.72, -5 + i * 1.55], size: [9.8, .22, .12], color: '#715a42' })),
  { at: [.8, 2.08, -5.41], size: [4.9, 3.65, .18], color: '#433a31' },
  ...Array.from({ length: 33 }, (_, i): Block => ({ at: [-1.52 + i * .145, 2.08, -5.26], size: [.09, 3.5, .09],
    color: i % 3 === 0 ? '#725a40' : '#66513d', radius: .008 })),
  { at: [.8, .3, -5.02], size: [5.2, .12, .6], color: '#a58e6e' },
  { at: [.8, 3.94, -5.08], size: [5.2, .15, .48], color: '#9a8163' },
];
const windowPositions = [-3.85, -1.75, .35, 2.45];
windowPositions.forEach((z, i) => {
  blocks.push(
    { at: [-4.86, 2.5, z - 1.02], size: [.28, 5, .2], color: '#c5b9a3' },
    { at: [-4.86, .32, z], size: [.34, .64, 1.86], color: '#c0b198' },
    { at: [-4.85, 4.55, z], size: [.34, .9, 1.86], color: '#c0b198' },
    { at: [-4.71, 2.36, z], size: [.07, 3.55, .045], color: '#554e40', metalness: .62, roughness: .31 },
    { at: [-4.71, 2.43, z], size: [.07, .045, 1.88], color: '#554e40', metalness: .62, roughness: .31 },
    { at: [-4.68, .65, z], size: [.48, .075, 1.98], color: '#d7cdbb' },
  );
  if (i < 3) blocks.push({ at: [-4.56, 2.45, z + .96], size: [.22, 3.55, .17], color: '#a69983' });
});
const batches = new Map<string, Block[]>();
for (const block of blocks) {
  const key = JSON.stringify([block.size, block.color, block.radius ?? .012, block.metalness ?? 0, block.roughness ?? .7]);
  const batch = batches.get(key);
  if (batch) batch.push(block); else batches.set(key, [block]);
}
function BlockBatch({ items }: { items: Block[] }) {
  const mesh = useRef<InstancedMesh>(null);
  const { size, color, radius = .012, metalness = 0, roughness = .7 } = items[0];
  const geometry = useMemo(() => new RoundedBoxGeometry(...size, 2, radius), [items]);
  useLayoutEffect(() => {
    const matrix = new Matrix4();
    items.forEach((item, index) => mesh.current!.setMatrixAt(index, matrix.makeTranslation(...item.at)));
    mesh.current!.instanceMatrix.needsUpdate = true;
    mesh.current!.computeBoundingSphere();
  }, [items]);
  useEffect(() => () => geometry.dispose(), [geometry]);
  return <instancedMesh ref={mesh} args={[geometry, undefined, items.length]} castShadow receiveShadow>
    <meshStandardMaterial color={color} roughness={roughness} metalness={metalness} />
  </instancedMesh>;
}

/** Capture the actual architecture once per lighting state, excluding the moving performer and piano. */
export function Room({ atmosphere }: { atmosphere: Atmosphere }) {
  const { scene, gl } = useThree();
  const hdr = useLoader(HDRLoader, root + 'studio_small_09_1k.hdr');
  const maps = useLoader(TextureLoader, [
    'wood_floor_diff_1k.jpg', 'wood_floor_nor_gl_1k.jpg', 'wood_floor_rough_1k.jpg',
    'beige_wall_001_diff_1k.jpg', 'beige_wall_001_nor_gl_1k.jpg', 'beige_wall_001_rough_1k.jpg',
  ].map((name) => root + name));
  const textures = useMemo(() => maps.map((source, i) => {
    const texture = source.clone();
    texture.wrapS = texture.wrapT = RepeatWrapping;
    texture.repeat.set(i < 3 ? 12 : 3, i < 3 ? 12 : 1.5);
    texture.anisotropy = Math.min(8, gl.capabilities.getMaxAnisotropy());
    if (i === 0 || i === 3) texture.colorSpace = SRGBColorSpace;
    texture.needsUpdate = true;
    return texture;
  }), [maps, gl]);
  const night = atmosphere === 'night';
  useEffect(() => {
    hdr.mapping = EquirectangularReflectionMapping;
    scene.environment = hdr;
    scene.environmentRotation.set(0, 0.72, 0);
    scene.environmentIntensity = night ? 0.24 : 0.36;
    scene.background = new Color(night ? '#20272b' : '#c7bbaa');
    const hidden = ['PianoAssembly', 'RecitalPerformer'].flatMap((name) => {
      const object = scene.getObjectByName(name);
      return object ? [{ object, visible: object.visible }] : [];
    });
    const pmrem = new PMREMGenerator(gl);
    const lighting = pmrem.fromEquirectangular(hdr);
    scene.environment = lighting.texture;
    let reflection: WebGLRenderTarget | undefined;
    try {
      hidden.forEach(({ object }) => { object.visible = false; });
      scene.updateMatrixWorld(true);
      reflection = pmrem.fromScene(scene, 0, .08, 30, { size: 256, position: new Vector3(0, 1.1, -.65) });
      scene.environment = reflection.texture;
      scene.environmentRotation.set(0, 0, 0);
      scene.environmentIntensity = 1;
    } finally {
      hidden.forEach(({ object, visible }) => { object.visible = visible; });
      lighting.dispose();
      pmrem.dispose();
    }
    return () => {
      if (scene.environment === reflection?.texture) scene.environment = null;
      reflection?.dispose();
    };
  }, [scene, gl, hdr, night]);
  useEffect(() => () => textures.forEach((texture) => texture.dispose()), [textures]);

  return <group name="RecitalArchitecture">
    <hemisphereLight args={[night ? '#afbfcf' : '#e4e9eb', '#534638', night ? 0.14 : 0.18]} />
    <directionalLight position={[-4.15, 4.18, 0.7]} color={night ? '#c1d1e2' : '#fff0d5'}
      intensity={night ? 0.65 : 2.6} castShadow shadow-mapSize={[4096, 4096]}
      shadow-camera-left={-4} shadow-camera-right={4} shadow-camera-top={4} shadow-camera-bottom={-4}
      shadow-camera-near={0.5} shadow-camera-far={18} shadow-bias={-0.00004} shadow-normalBias={0.0015}
      shadow-radius={3} />
    <rectAreaLight position={[-3.9, 2.6, -0.6]} rotation={[0, -Math.PI / 2, 0]}
      width={3.7} height={3.3} intensity={night ? 0.65 : 1.4} color={night ? '#c6d5e5' : '#e8eeed'} />
    <rectAreaLight position={[3.2, 3.8, 1.4]} rotation={[-Math.PI / 3, Math.PI / 5, 0]}
      width={3.5} height={2.4} intensity={night ? 1.6 : 1.1} color="#ffe6c8" />
    <spotLight position={[1.8, 4.1, -2.2]} angle={0.6} penumbra={0.85} intensity={32}
      color="#ffe7c4" distance={12} decay={2} />

    <mesh name="OakFloor" rotation={[-Math.PI / 2, 0, 0]} position={[0, 0, -1]} receiveShadow>
      <planeGeometry args={[18, 18]} />
      <meshStandardMaterial color="#a48e70" map={textures[0]} normalMap={textures[1]} normalScale={new Vector2(0.24, 0.24)}
        roughnessMap={textures[2]} roughness={0.54} metalness={0.03} />
    </mesh>
    <mesh position={[0, 2.5, -5.65]} receiveShadow>
      <boxGeometry args={[11, 5, 0.3]} />
      <meshStandardMaterial color={night ? '#746c60' : '#d9cbb5'} map={textures[3]}
        normalMap={textures[4]} normalScale={new Vector2(0.15, 0.15)} roughnessMap={textures[5]} roughness={1} />
    </mesh>
    {/* Repeated beams and window reveals share draws; their source geometry and materials stay identical. */}
    {[...batches].map(([key, items]) => <BlockBatch key={key} items={items} />)}
    <mesh position={[0.8, 3.89, -5.08]} rotation={[Math.PI / 2, 0, 0]}>
      <planeGeometry args={[4.8, 0.13]} /><meshBasicMaterial color="#f5d7aa" />
    </mesh>
    <rectAreaLight position={[0.8, 3.87, -4.93]} rotation={[-0.5, 0, 0]}
      width={4.7} height={0.08} intensity={3} color="#ffd6a0" />

    {/* Window bays have physical reveals, bronze mullions and stone sills. */}
    {windowPositions.map(z => <group key={z}>
      <mesh position={[-4.99, 2.35, z]} rotation={[0, Math.PI / 2, 0]}>
        <planeGeometry args={[1.88, 3.44]} />
        <meshBasicMaterial color={night ? '#354551' : '#dde4df'} />
      </mesh>
    </group>)}
  </group>;
}

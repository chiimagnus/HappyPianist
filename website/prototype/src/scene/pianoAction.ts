import { BatchedMesh, Matrix4, Mesh, Object3D, Sphere, Vector3 } from 'three';

export type DamperGeometry = {
  node: string;
  lift: number;
  keyLiftStart: number;
  pedalLiftStart: number;
  pedalLiftEnd: number;
  action: { midi: number; node: string; restPosition: number[]; rotationY: number; stringTop: number }[];
};

/** Rigid action driven by the same key depths and sustain value as the performance. */
export function bindDamperAction(piano: Object3D, input: unknown) {
  const geometry = input as DamperGeometry;
  if (!geometry || !Array.isArray(geometry.action) || geometry.action.length !== 69 ||
      !Number.isFinite(geometry.lift) || geometry.lift <= 0 || geometry.lift > .02 ||
      !Number.isFinite(geometry.keyLiftStart) || geometry.keyLiftStart < 0 || geometry.keyLiftStart >= 1 ||
      !Number.isFinite(geometry.pedalLiftStart) || !Number.isFinite(geometry.pedalLiftEnd) ||
      geometry.pedalLiftStart < 0 || geometry.pedalLiftStart >= geometry.pedalLiftEnd || geometry.pedalLiftEnd > 1)
    throw new Error('钢琴缺少完整、有效的逐键制音器结构。');
  const parent = piano.getObjectByName(geometry.node);
  if (!parent) throw new Error('钢琴缺少制音器总成。');
  piano.updateWorldMatrix(true, true);
  const inverse = piano.matrixWorld.clone().invert();
  const actualRest = new Matrix4();
  const expectedRest = new Matrix4();
  const dampers = geometry.action.map((spec, index) => {
    const node = spec && parent.getObjectByName(spec.node);
    if (!spec || spec.midi !== 21 + index || spec.node !== `damper_${spec.midi}` || !node ||
        !Array.isArray(spec.restPosition) || spec.restPosition.length !== 3 || !spec.restPosition.every(Number.isFinite) ||
        !Number.isFinite(spec.rotationY) || !Number.isFinite(spec.stringTop))
      throw new Error('制音器音高、节点或实际几何不完整。');
    actualRest.multiplyMatrices(inverse, node.matrixWorld);
    expectedRest.makeRotationY(spec.rotationY).setPosition(new Vector3().fromArray(spec.restPosition));
    if (actualRest.elements.some((value, i) => Math.abs(value - expectedRest.elements[i]) > 1e-6))
      throw new Error('制音器静止位置或朝向与资产契约不符。');
    const meshes: Mesh[] = [];
    node.traverse((child) => { if ((child as Mesh).isMesh) meshes.push(child as Mesh); });
    if (meshes.length !== 3 || meshes.some((mesh) => Array.isArray(mesh.material) || !mesh.geometry.index))
      throw new Error('制音器应保留独立的毛毡、琴木和金属表面。');
    return { spec, node, meshes, restY: node.position.y, height: 0 };
  });
  // Preserve the authored geometry/materials; batching avoids 207 separate rigid draws.
  const groups = new Map<string, { mesh: Mesh; damper: typeof dampers[number] }[]>();
  for (const damper of dampers) for (const mesh of damper.meshes) {
    const name = Array.isArray(mesh.material) ? '' : mesh.material.name;
    const group = groups.get(name) ?? [];
    group.push({ mesh, damper });
    groups.set(name, group);
  }
  if (groups.size !== 3 || !['DamperFelt', 'Ebony', 'Steel'].every((name) => groups.has(name)))
    throw new Error('制音器材质与生成资产不符。');
  const batches: BatchedMesh[] = [];
  const instances: { batch: BatchedMesh; id: number; rest: Matrix4; damper: typeof dampers[number] }[] = [];
  for (const [name, parts] of groups) {
    const vertices = parts.reduce((sum, { mesh }) => sum + mesh.geometry.attributes.position.count, 0);
    const indices = parts.reduce((sum, { mesh }) => sum + mesh.geometry.index!.count, 0);
    const material = parts[0].mesh.material;
    if (Array.isArray(material)) throw new Error('制音器批次只接受单一材质。');
    const batch = new BatchedMesh(parts.length, vertices, indices, material);
    batch.name = `DamperSurface_${name}`;
    batch.castShadow = batch.receiveShadow = true;
    batch.userData.damperInstances = parts.map(({ mesh, damper }) => ({ node: damper.spec.node, midi: damper.spec.midi, sourceMesh: mesh.name }));
    for (const { mesh, damper } of parts) {
      const id = batch.addInstance(batch.addGeometry(mesh.geometry));
      const rest = new Matrix4().multiplyMatrices(inverse, mesh.matrixWorld);
      batch.setMatrixAt(id, rest);
      mesh.visible = false;
      instances.push({ batch, id, rest, damper });
    }
    batch.computeBoundingBox();
    batch.boundingBox!.max.y += geometry.lift;
    batch.boundingSphere = batch.boundingBox!.getBoundingSphere(new Sphere());
    piano.add(batch);
    batches.push(batch);
  }
  const matrix = new Matrix4();
  const clamp = (value: number) => Math.max(0, Math.min(1, value));
  return {
    update(depths: Float32Array, sustain: number) {
      if (depths.length !== 88 || !depths.every(Number.isFinite) || !Number.isFinite(sustain))
        throw new Error('制音器运动需要 88 个有限键深与有效踏板值。');
      const pedalLift = clamp((sustain - geometry.pedalLiftStart) / (geometry.pedalLiftEnd - geometry.pedalLiftStart));
      for (const damper of dampers) {
        const keyLift = clamp((depths[damper.spec.midi - 21] - geometry.keyLiftStart) / (1 - geometry.keyLiftStart));
        damper.height = geometry.lift * Math.max(keyLift, pedalLift);
        damper.node.position.y = damper.restY + damper.height;
      }
      for (const { batch, id, rest, damper } of instances) {
        matrix.copy(rest);
        matrix.elements[13] += damper.height;
        batch.setMatrixAt(id, matrix);
      }
    },
    dispose() {
      for (const batch of batches) { batch.removeFromParent(); batch.dispose(); }
      for (const damper of dampers) {
        damper.node.position.y = damper.restY;
        for (const mesh of damper.meshes) mesh.visible = true;
      }
    },
  };
}

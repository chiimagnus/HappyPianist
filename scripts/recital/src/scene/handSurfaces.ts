import { BufferAttribute, BufferGeometry, Matrix4, Mesh, Vector3, type Bone, type Skeleton, type SkinnedMesh } from 'three';
import type { HandRig } from './motion.ts';

/** Geometry queries need actual source deformation, not a second skin binding. */
export interface InspectableSkinSurface extends Mesh {
  readonly skeleton: Pick<Skeleton, 'bones' | 'update'>;
}
export interface HandSurfacePrimitive {
  mesh: SkinnedMesh;
  vertexOffset: number;
  triangleOffset: number;
  vertexCount: number;
  triangleCount: number;
  skinMatrix: Matrix4;
}

/** A read-only indexed view over every material primitive of one anatomical hand.
 * Positions are delegated to each original SkinnedMesh, preserving its bind matrices,
 * palette, four weights and morph state. The identity matrixWorld avoids reapplying
 * any source transform. The adapter is never inserted into or rendered by the scene.
 */
export class HandSurfaceCollection extends Mesh implements InspectableSkinSurface {
  readonly primitives: HandSurfacePrimitive[] = [];
  readonly skeleton: Pick<Skeleton, 'bones' | 'update'>;
  private readonly owners: Uint32Array;

  constructor(meshes: readonly SkinnedMesh[], name = 'Complete hand surface') {
    super(new BufferGeometry());
    if (!meshes.length || new Set(meshes).size !== meshes.length) throw new Error('Empty or duplicate hand primitives.');
    this.name = name;
    const bones: Bone[] = [], palette = new Map<Bone, number>();
    const positions: number[] = [], weights: number[] = [], joints: number[] = [], triangles: number[] = [], owners: number[] = [];
    for (const mesh of meshes) {
      const attrs = mesh.geometry.attributes, index = mesh.geometry.index;
      if (!mesh.isSkinnedMesh || !attrs.position || !index || index.count % 3
        || !attrs.skinIndex || !attrs.skinWeight || attrs.skinIndex.itemSize !== 4 || attrs.skinWeight.itemSize !== 4
        || attrs.skinIndex.count !== attrs.position.count || attrs.skinWeight.count !== attrs.position.count)
        throw new Error('Invalid indexed four-influence hand primitive: ' + mesh.name);
      const primitive: HandSurfacePrimitive = { mesh, vertexOffset: positions.length / 3, triangleOffset: triangles.length / 3,
        vertexCount: attrs.position.count, triangleCount: index.count / 3, skinMatrix: new Matrix4() };
      const owner = this.primitives.length; this.primitives.push(primitive);
      mesh.skeleton.update();
      for (let i = 0; i < attrs.position.count; i++) {
        const point = mesh.getVertexPosition(i, new Vector3()).applyMatrix4(mesh.matrixWorld);
        if (!point.toArray().every(Number.isFinite)) throw new Error('Nonfinite hand surface position: ' + mesh.name);
        positions.push(...point.toArray()); owners.push(owner);
        for (let channel = 0; channel < 4; channel++) {
          const weight = attrs.skinWeight.getComponent(i, channel), sourceJoint = attrs.skinIndex.getComponent(i, channel);
          const bone = mesh.skeleton.bones[sourceJoint];
          if (!Number.isFinite(weight) || weight < 0 || !bone) throw new Error('Invalid actual hand skin influence: ' + mesh.name);
          let joint = palette.get(bone);
          if (joint === undefined) { joint = bones.length; bones.push(bone); palette.set(bone, joint); }
          weights.push(weight); joints.push(joint);
        }
      }
      for (let i = 0; i < index.count; i++) {
        const vertex = index.getX(i);
        if (!Number.isInteger(vertex) || vertex < 0 || vertex >= attrs.position.count) throw new Error('Invalid hand triangle index.');
        triangles.push(primitive.vertexOffset + vertex);
      }
    }
    this.owners = new Uint32Array(owners);
    this.geometry.setAttribute('position', new BufferAttribute(new Float64Array(positions), 3));
    this.geometry.setAttribute('skinWeight', new BufferAttribute(new Float64Array(weights), 4));
    this.geometry.setAttribute('skinIndex', new BufferAttribute(new Uint32Array(joints), 4));
    this.geometry.setIndex(triangles);
    this.skeleton = { bones, update: () => this.updateSources() };
    this.updateSources();
  }

  updateSources() {
    const updated = new Set<Skeleton>();
    for (const primitive of this.primitives) {
      primitive.skinMatrix.copy(primitive.mesh.matrixWorld).multiply(primitive.mesh.bindMatrixInverse);
      if (!updated.has(primitive.mesh.skeleton)) { primitive.mesh.skeleton.update(); updated.add(primitive.mesh.skeleton); }
    }
  }

  vertexSource(index: number) {
    if (!Number.isInteger(index) || index < 0 || index >= this.owners.length) throw new Error('Invalid complete-hand vertex index.');
    const primitive = this.primitives[this.owners[index]];
    return { primitive, index: index - primitive.vertexOffset };
  }

  triangleSource(index: number) {
    if (!Number.isInteger(index) || index < 0 || index >= this.geometry.index!.count / 3) throw new Error('Invalid complete-hand triangle index.');
    const { primitive } = this.vertexSource(this.geometry.index!.getX(index * 3));
    const triangle = index - primitive.triangleOffset;
    return { mesh: primitive.mesh.name, parent: primitive.mesh.parent?.name ?? null, triangle,
      vertices: [0, 1, 2].map(i => primitive.mesh.geometry.index!.getX(triangle * 3 + i)) };
  }

  override getVertexPosition(index: number, target: Vector3) {
    const source = this.vertexSource(index);
    return source.primitive.mesh.getVertexPosition(source.index, target).applyMatrix4(source.primitive.mesh.matrixWorld);
  }

  provenance() {
    return this.primitives.map(part => ({ mesh: part.mesh.name, parent: part.mesh.parent?.name ?? null,
      vertexOffset: part.vertexOffset, vertexCount: part.vertexCount,
      triangleOffset: part.triangleOffset, triangleCount: part.triangleCount }));
  }
}

const completeHands = new WeakMap<HandRig, HandSurfaceCollection>();
/** Named anatomical node bounds collection; cuffs and other skeleton-sharing meshes stay separate. */
export function completeHandSurface(hand: HandRig) {
  let result = completeHands.get(hand);
  if (result) return result;
  let root = hand.wrist;
  while (root.parent) root = root.parent;
  const name = 'Performer_Hand_' + (hand.side === 'left' ? 'l' : 'r');
  const anchor = root.getObjectByName(name);
  if (!anchor) throw new Error('Missing anatomical hand surface node: ' + name);
  const meshes: SkinnedMesh[] = [];
  anchor.traverse(node => {
    if ((node as Mesh).isMesh && !(node as SkinnedMesh).isSkinnedMesh)
      throw new Error('Unskinned geometry inside the anatomical hand requires an explicit surface binding: ' + node.name);
    if ((node as SkinnedMesh).isSkinnedMesh) meshes.push(node as SkinnedMesh);
  });
  if (hand.digits.some(digit => !digit.surface || !meshes.includes(digit.surface.mesh)))
    throw new Error('A calibrated contact lies outside its anatomical hand surface node: ' + name);
  result = new HandSurfaceCollection(meshes, name + ' all primitives');
  completeHands.set(hand, result);
  return result;
}

"""Rebuild the actual glove, fingertips and cuff as a skinned outer surface."""
from collections import defaultdict

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import barycentric_transform


def limb_faces(mesh, deform, skin, glove, hand_groups, forearm):
    incident = defaultdict(list)
    pending = set()

    def key(face, vertex):
        return face.material_index, tuple(round(value, 6) for value in vertex.co)

    for face in mesh.faces:
        if face.material_index not in (skin, glove):
            continue
        for vertex in face.verts:
            incident[key(face, vertex)].append(face)
            weights = vertex[deform]
            if (sum(weights.get(group, 0.0) for group in hand_groups) > 0.6
                    or face.material_index == skin and weights.get(forearm, 0.0) > 0.45):
                pending.add(face)
    selected = set()
    while pending:
        face = pending.pop()
        selected.add(face)
        for vertex in face.verts:
            pending.update(neighbor for neighbor in incident.pop(key(face, vertex), []) if neighbor not in selected)
    return sorted(selected, key=lambda face: face.index)


def remesh_limb(mesh, selected, deform, uv, hand_groups):
    points, triangles, texcoords, weights, slots = [], [], [], [], []
    for face in selected:
        for offset in range(1, len(face.loops) - 1):
            loops = [face.loops[index] for index in (0, offset, offset + 1)]
            first, second, third = [loop.vert.co for loop in loops]
            if (second - first).cross(third - first).length_squared < 1e-20:
                continue
            triangles.append(tuple(range(len(points), len(points) + 3)))
            points.extend(loop.vert.co.copy() for loop in loops)
            texcoords.append([loop[uv].uv.copy() for loop in loops])
            weights.append([dict(loop.vert[deform]) for loop in loops])
            slots.append(face.material_index)
    if not triangles:
        raise ValueError("Peppermint is missing the authored limb surface")
    tree = BVHTree.FromPolygons(points, triangles, all_triangles=True)

    working = bmesh.new()
    vertices = [working.verts.new(point) for point in points]
    for triangle in triangles:
        working.faces.new([vertices[index] for index in triangle])
    bmesh.ops.remove_doubles(working, verts=list(working.verts), dist=0.000001)
    bmesh.ops.holes_fill(working, edges=[edge for edge in working.edges if edge.is_boundary])
    if any(edge.is_boundary for edge in working.edges):
        raise ValueError("Peppermint limb input must close before voxel remeshing")
    bmesh.ops.recalc_face_normals(working, faces=list(working.faces))
    data = bpy.data.meshes.new("Peppermint limb")
    working.to_mesh(data)
    working.free()
    obj = bpy.data.objects.new("Peppermint limb", data)
    bpy.context.collection.objects.link(obj)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    data.remesh_voxel_size = 0.0014
    bpy.ops.object.voxel_remesh()
    obj.select_set(False)

    remeshed = bmesh.new()
    remeshed.from_mesh(obj.data)
    remeshed.verts.index_update()
    for _ in range(2):
        bmesh.ops.smooth_vert(remeshed, verts=list(remeshed.verts), factor=0.35,
                              use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bmesh.ops.triangulate(remeshed, faces=list(remeshed.faces))
    coordinate_axes = (Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)))

    def barycentric(position, index):
        return barycentric_transform(position, *[points[corner] for corner in triangles[index]], *coordinate_axes)

    vertex_weights = {}
    for vertex in remeshed.verts:
        nearest, _, index, _ = tree.find_nearest(vertex.co)
        influence = defaultdict(float)
        for coefficient, source in zip(barycentric(nearest, index), weights[index]):
            for group, weight in source.items():
                influence[group] += max(0, coefficient) * weight
        vertex_weights[vertex] = influence
    for _ in range(6):
        smoothed = {}
        for vertex, original in vertex_weights.items():
            if sum(original[group] for group in hand_groups) < 0.8:
                smoothed[vertex] = original
                continue
            update = defaultdict(float, {group: value * 0.35 for group, value in original.items()})
            for edge in vertex.link_edges:
                for group, value in vertex_weights[edge.other_vert(vertex)].items():
                    if group in hand_groups and value > 0:
                        update[group] += 0.65 * value / len(vertex.link_edges)
            smoothed[vertex] = update
        vertex_weights = smoothed

    mapping = {}
    for vertex, influence in vertex_weights.items():
        strongest = sorted(influence.items(), key=lambda item: -item[1])[:4]
        total = sum(weight for _, weight in strongest)
        if total <= 0:
            raise ValueError("Peppermint rebuild produced an unweighted vertex")
        result = mesh.verts.new(vertex.co)
        for group, weight in strongest:
            result[deform][group] = weight / total
        mapping[vertex] = result
    for face in remeshed.faces:
        _, _, index, _ = tree.find_nearest(face.calc_center_median())
        result = mesh.faces.new([mapping[vertex] for vertex in face.verts])
        result.material_index = slots[index]
        result.smooth = True
        for loop in result.loops:
            coefficients = [max(0, min(1, value)) for value in barycentric(loop.vert.co, index)]
            denominator = sum(coefficients)
            loop[uv].uv = (sum((weight * source for weight, source in zip(coefficients, texcoords[index])),
                               Vector((0, 0))) / denominator if denominator else texcoords[index][0])
    remeshed.free()
    bpy.data.objects.remove(obj, do_unlink=True)


def rebuild_hands(body, rig):
    mesh = bmesh.new()
    mesh.from_mesh(body.data)
    uv = mesh.loops.layers.uv.active
    deform = mesh.verts.layers.deform.active
    labels = [group.name for group in body.vertex_groups]
    materials = [entry.name for entry in body.data.materials]
    skin = materials.index("MI_ch1000_NPR_SkinBody")
    glove = materials.index("MI_ch1000_NPR_jacket")
    remove = []
    for side in ("l", "r"):
        hand = rig.data.bones[f"{side}_hand"]
        names = {hand.name, *(bone.name for bone in hand.children_recursive)}
        groups = {index for index, name in enumerate(labels) if name in names}
        selected = limb_faces(mesh, deform, skin, glove, groups, labels.index(f"{side}_sup_forearm_01"))
        remesh_limb(mesh, selected, deform, uv, groups)
        remove.extend(selected)
    bmesh.ops.delete(mesh, geom=remove, context="FACES")
    mesh.to_mesh(body.data)
    mesh.free()
    bpy.context.view_layer.update()

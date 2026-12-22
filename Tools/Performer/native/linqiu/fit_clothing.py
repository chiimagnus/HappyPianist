from collections import defaultdict

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.interpolate import poly_3d_calc
from mathutils.kdtree import KDTree


def bind_clothing(body, sweater, shorts):
    points = [body.matrix_world @ vertex.co for vertex in body.data.vertices]
    groups = [group.name for group in body.vertex_groups]
    influences = [tuple((groups[group.group], group.weight) for group in vertex.groups if group.weight > 0)
                  for vertex in body.data.vertices]
    body.data.calc_loop_triangles()

    def surface(carrier):
        weights = [tuple((joint, weight) for name, weight in row if (joint := carrier(name))) for row in influences]
        supported = [sum(weight for _, weight in row) >= 0.5 for row in weights]
        triangles = [tuple(triangle.vertices) for triangle in body.data.loop_triangles
                     if all(supported[index] for index in triangle.vertices)]
        tree = BVHTree.FromPolygons(points, triangles, all_triangles=True)

        def weights_at(point):
            nearest, _, index, _ = tree.find_nearest(point)
            corners = triangles[index]
            factors = poly_3d_calc([points[corner] for corner in corners], nearest)
            combined = defaultdict(float)
            for corner, factor in zip(corners, factors):
                for name, weight in weights[corner]:
                    combined[name] += max(0.0, factor) * weight
            row = {name: weight for name, weight in combined.items() if weight > 0.000001}
            total = sum(row.values())
            return {name: weight / total for name, weight in row.items()}

        return weights_at

    def sleeve_carrier(name, side):
        if not name.endswith("_" + side):
            return None
        if name.startswith(("wrist_", "hand_")):
            return "lowerarm_twist_01_" + side
        return name if name.startswith(("clavicle_", "upperarm_", "lowerarm_")) else None

    torso = surface(lambda name: name if name.startswith(("pelvis", "spine_", "clavicle_")) else None)
    arms = {side: surface(lambda name, side=side: sleeve_carrier(name, side)) for side in ("l", "r")}
    hips = surface(lambda name: name if name.startswith(("pelvis", "spine_01", "thigh_")) else None)

    sleeve_materials = {"sleeves", "cuffs"}
    regions = defaultdict(set)
    for face in sweater.data.polygons:
        is_sleeve = sweater.data.materials[face.material_index].name in sleeve_materials
        for index in face.vertices:
            regions[tuple(sweater.data.vertices[index].co)].add(is_sleeve)
    shoulder_seam = [point for point, labels in regions.items() if len(labels) == 2]
    seam_tree = KDTree(len(shoulder_seam))
    for index, point in enumerate(shoulder_seam):
        seam_tree.insert(sweater.matrix_world @ Vector(point), index)
    seam_tree.balance()

    def sweater_weights(vertex, point):
        labels = regions[tuple(vertex.co)]
        _, _, distance = seam_tree.find(point)
        signed_distance = distance if True in labels else -distance
        blend = min(1.0, max(0.0, 0.5 + signed_distance / 0.12))
        arm = arms["l" if point.x > 0 else "r"]
        if blend == 0:
            return torso(point)
        if blend == 1:
            return arm(point)
        blend = blend * blend * (3 - 2 * blend)
        row = {name: (1 - blend) * weight for name, weight in torso(point).items()}
        for name, weight in arm(point).items():
            row[name] = row.get(name, 0.0) + blend * weight
        return row

    for garment, sample in ((sweater, sweater_weights), (shorts, lambda vertex, point: hips(point))):
        garment.vertex_groups.clear()
        garment_groups = {}
        for vertex in garment.data.vertices:
            row = sample(vertex, garment.matrix_world @ vertex.co)
            total = sum(row.values())
            for name, weight in row.items():
                if name not in garment_groups:
                    garment_groups[name] = garment.vertex_groups.new(name=name)
                garment_groups[name].add([vertex.index], weight / total, "REPLACE")


def fit_seated_clothing(body, sweater, shorts):
    skin = body.data
    fit_waist(skin)
    skin.calc_loop_triangles()
    skin_points = [vertex.co.copy() for vertex in skin.vertices]
    skin_triangles = [tuple(face.vertices) for face in skin.loop_triangles]
    surface = BVHTree.FromPolygons(skin_points, skin_triangles, all_triangles=True)
    adjustments = {}
    for vertex in shorts.data.vertices:
        key = tuple(vertex.co)
        if key not in adjustments:
            nearest, normal, _, distance = surface.find_nearest(vertex.co, .045)
            point = vertex.co.copy()
            if distance is not None:
                clearance = (point - nearest).dot(normal)
                point += normal * max(0.0, .004 - clearance)
            adjustments[key] = point
        vertex.co = adjustments[key]
    shorts.data.update()
    return fit_shoulders(body, sweater, surface, skin_points, skin_triangles)


def fit_cuffs(sweater, forearms):
    mesh = sweater.data
    fabric = defaultdict(set)
    for face in mesh.polygons:
        material = mesh.materials[face.material_index].name
        if material in ("sleeves", "cuffs"):
            for index in face.vertices:
                fabric[tuple(mesh.vertices[index].co)].add(material)

    adjusted = {}
    for elbow, wrist in forearms:
        axis = (wrist - elbow).normalized()
        offsets = {point: Vector(point) - wrist for point in fabric if point[0] * wrist.x > 0}
        along = {point: offset.dot(axis) for point, offset in offsets.items()}
        seam = min(along[point] for point in offsets if "cuffs" in fabric[point])
        for point, distance in along.items():
            fraction = min(1.0, max(0.0, 1 + (distance - seam) / .045))
            if fraction:
                radial = (offsets[point] - distance * axis).normalized()
                adjusted[point] = Vector(point) + fraction**2 * (3 - 2 * fraction) * (.009 * radial - .012 * axis)
    for vertex in mesh.vertices:
        point = adjusted.get(tuple(vertex.co))
        if point is not None:
            vertex.co = point
    mesh.update()


def fit_waist(body):
    coordinates = np.empty(len(body.vertices) * 3, dtype=np.float32)
    body.vertices.foreach_get("co", coordinates)
    points = coordinates.reshape(-1, 3)
    _, first, welded = np.unique(np.round(points, 5), axis=0, return_index=True, return_inverse=True)
    original = points[first]
    welded = welded.ravel()
    edges = np.empty(len(body.edges) * 2, dtype=np.int32)
    body.edges.foreach_get("vertices", edges)
    neighbors = welded[edges.reshape(-1, 2)]
    neighbors = np.unique(np.concatenate((neighbors, neighbors[:, ::-1])), axis=0)
    origins, targets = neighbors.T
    degree = np.bincount(origins, minlength=len(original)).clip(min=1)
    height = original[:, 2]
    hips_and_waist = np.clip((height - .37) / .07, 0, 1) * np.clip((.77 - height) / .06, 0, 1)
    relaxed = original.copy()
    for _ in range(8):
        neighbor_sum = np.zeros_like(relaxed)
        np.add.at(neighbor_sum, origins, relaxed[targets])
        relaxed += ((neighbor_sum / degree[:, None] - relaxed) * (.55 * hips_and_waist[:, None]))
    points += (relaxed - original)[welded]
    body.vertices.foreach_set("co", points.ravel())
    body.update()


def fit_shoulders(body, sweater, surface, skin_points, skin_triangles):
    def transition(value, lower, upper):
        ratio = min(1.0, max(0.0, (value - lower) / (upper - lower)))
        return ratio * ratio * (3 - 2 * ratio)

    skin_groups = [group.name for group in body.vertex_groups]
    cloth_groups = {group.name: group for group in sweater.vertex_groups}
    cloth_group_names = [group.name for group in sweater.vertex_groups]
    shared = {}
    for vertex in sweater.data.vertices:
        point = vertex.co.copy()
        amount = (transition(point.z, .82, .865) * transition(abs(point.x), .045, .095)
                  * transition(point.y, -.66, -.61) * (1 - transition(point.y, -.35, -.28)))
        if not amount:
            continue
        key = tuple(point)
        if key not in shared:
            nearest, normal, triangle, distance = surface.find_nearest(point)
            corners = skin_triangles[triangle]
            fractions = poly_3d_calc([skin_points[corner] for corner in corners], nearest)
            blended = defaultdict(float)
            for influence in vertex.groups:
                blended[cloth_group_names[influence.group]] += (1 - amount) * influence.weight
            for corner, fraction in zip(corners, fractions):
                for influence in body.data.vertices[corner].groups:
                    blended[skin_groups[influence.group]] += amount * max(0.0, fraction) * influence.weight
            weights = {name: weight for name, weight in blended.items() if weight > 0.000001}
            if distance <= .065:
                clearance = (point - nearest).dot(normal)
                point += normal * (max(0.0, .016 - clearance) * amount)
            shared[key] = (point, weights)
        vertex.co, weights = shared[key]
        old_groups = [influence.group for influence in vertex.groups]
        for group_index in old_groups:
            sweater.vertex_groups[group_index].remove([vertex.index])
        total = sum(weights.values())
        for name, weight in weights.items():
            if name not in cloth_groups:
                cloth_groups[name] = sweater.vertex_groups.new(name=name)
            cloth_groups[name].add([vertex.index], weight / total, "REPLACE")
    sweater.data.update()
    return max(len(vertex.groups) for vertex in sweater.data.vertices)

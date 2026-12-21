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

    def surface(allowed):
        weights = [tuple((name, weight) for name, weight in row if allowed(name)) for row in influences]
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

    torso = surface(lambda name: name.startswith(("pelvis", "spine_", "clavicle_")))
    arms = {side: surface(lambda name, side=side:
                          name.endswith("_" + side) and
                          name.startswith(("clavicle_", "upperarm_", "lowerarm_", "wrist_", "hand_")))
            for side in ("l", "r")}
    hips = surface(lambda name: name.startswith(("pelvis", "spine_01", "thigh_")))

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
    body.calc_loop_triangles()
    skin = BVHTree.FromPolygons(points, [tuple(face.vertices) for face in body.loop_triangles],
                                all_triangles=True)
    for garment, lower, padding in ((sweater, .88, .005), (shorts, 0, .004)):
        corrections = {}
        for vertex in garment.vertices:
            key = tuple(vertex.co)
            if key not in corrections:
                nearest, normal, _, distance = skin.find_nearest(vertex.co, .045)
                fade = min(1.0, max(0.0, (vertex.co.z - lower) / .04))
                if distance is None or fade == 0:
                    corrections[key] = vertex.co.copy()
                else:
                    clearance = (vertex.co - nearest).dot(normal)
                    corrections[key] = vertex.co + normal * (max(0.0, padding - clearance) * fade)
            vertex.co = corrections[key]
        garment.update()

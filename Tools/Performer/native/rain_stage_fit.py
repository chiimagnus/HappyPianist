"""Calibrate the authored Rain control rig against the actual metre-scale piano.

This is an offline static fit, not a playback solver or a dynamic contact contract.
"""
import json
import math

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from pxr import UsdGeom

from piano_asset import digest, mesh_arrays, open_stage, validate_geometry

FINGERS = ("Thumb", "Index", "Middle", "Ring", "Pinky")
HAND_BONES = ("DEF-Hand", *("DEF-" + name for name in FINGERS))


def evaluated_surface(name, weights=False):
    obj = bpy.data.objects["GEO-rain-" + name]
    evaluated = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    try:
        points = np.array([tuple(evaluated.matrix_world @ v.co) for v in mesh.vertices])
        if not weights:
            return points, None
        names = {group.index: group.name for group in obj.vertex_groups}
        groups = [{names[g.group]: g.weight for g in v.groups
                   if g.group in names and g.weight > 0} for v in mesh.vertices]
        return points, groups
    finally:
        evaluated.to_mesh_clear()


def piano_surface(stage, names):
    """Use the real USD triangle surfaces in world metres, not guessed boxes."""
    points, faces = [], []
    cache = UsdGeom.XformCache()
    for prim in stage.Traverse():
        if not prim.IsA(UsdGeom.Mesh) or not names.intersection(str(prim.GetPath()).split("/")):
            continue
        _, vertices, indices, _ = mesh_arrays(prim)
        world = np.asarray(cache.GetLocalToWorldTransform(prim))
        offset = len(points)
        points.extend((vertices @ world[:3, :3] + world[3, :3]).tolist())
        faces.extend((indices.reshape(-1, 3) + offset).tolist())
    if not faces:
        raise ValueError("Missing piano surface: " + ", ".join(sorted(names)))
    return BVHTree.FromPolygons(points, faces, all_triangles=True)


def clearance(points, surface):
    """Smallest vertical gap among vertices projected onto a finite surface."""
    result = None
    for vertex in points:
        hit, *_ = surface.ray_cast(Vector((vertex[0], 2, vertex[2])), Vector((0, -1, 0)), 3)
        if hit is not None:
            gap = float(vertex[1] - hit.y)
            if result is None or gap < result[0]:
                result = (gap, vertex.tolist())
    if result is None:
        raise ValueError("No vertices project onto the requested piano surface")
    return {"clearanceM": result[0], "pointM": result[1]}


def hand_vertices(points, groups, side, prefix=HAND_BONES, threshold=.15):
    return points[np.array([any(name.endswith("." + side) and name.startswith(prefix)
                                and weight > threshold for name, weight in group.items())
                            for group in groups])]


def fit_rain(rig, piano_path):
    geometry_path = piano_path.with_name("piano-geometry.json")
    geometry = json.loads(geometry_path.read_text())
    validate_geometry(geometry)
    piano = open_stage(piano_path)
    seat = piano_surface(piano, {"bench_Leather"})
    pedal = piano_surface(piano, {geometry["sustain"]["node"]})
    keys = piano_surface(piano, {key["node"] for key in geometry["keys"]})

    # The scalp crown and shoe sole define stature; hair is not height.
    bpy.context.scene.frame_set(1)
    head, _ = evaluated_surface("head")
    shoes, _ = evaluated_surface("shoes")
    source_height = float(head[:, 2].max() - shoes[:, 2].min())
    shift = .66

    def to_stage(points):
        return np.stack((-points[:, 0], points[:, 2],
                         points[:, 1]+shift), axis=1)

    def target(x, y, z):
        return Vector((-x, z-shift, y))

    def point(name):
        return rig.pose.bones[name].head.copy()

    def move(name, position, rotation=None):
        bone = rig.pose.bones[name]
        matrix = bone.matrix.copy()
        if rotation is not None:
            matrix = rotation.to_4x4() @ matrix
        matrix.translation = Vector(position)
        bone.matrix = matrix
        bpy.context.view_layer.update()

    def adjust_height(name, metres):
        move(name, point(name) + Vector((0, 0, metres)))

    def surface(name, weights=False):
        points, groups = evaluated_surface(name, weights)
        return to_stage(points), groups

    def shoe(side):
        points, _ = surface("shoes")
        return points[points[:, 0] < 0 if side == "L" else points[:, 0] > 0]

    def joint(name):
        return to_stage(np.asarray([tuple(point(name))]))[0]

    props = rig.pose.bones["Properties_IKFK"]
    props["ik_stretch_arms"] = 0.
    props["ik_stretch_legs"] = 0.
    props["ik_pole_follow_feet"] = 0.
    rig.update_tag()
    bpy.context.view_layer.update()
    standing_arm_lengths = {}
    for side in ("L", "R"):
        chain = [joint(name + "." + side) for name in ("DEF-Upperarm1", "DEF-Forearm1", "DEF-Hand")]
        standing_arm_lengths[side] = [float(np.linalg.norm(b-a)) for a, b in zip(chain, chain[1:])]

    pelvis = point("MSTR-Pelvis")
    pelvis.z -= .28
    move("MSTR-Pelvis", pelvis)
    chest = point("MSTR-Chest")
    chest.y -= .16
    move("MSTR-Chest", chest)
    for side, sign in (("L", -1), ("R", 1)):
        move("MSTR-Foot."+side, target(-.13, .0833, .20) if side == "L" else target(.10, .0959, .09),
             None if side == "L" else Matrix.Rotation(-math.radians(25.8), 3, "X"))
        move("IK-Pole-Shin."+side, target(sign*.13, .40, .04))
        move("IK-Pole-Forearm."+side, target(sign*.33, .76, .40))
        move("IK-Hand."+side, target(sign*.23, .80, .175),
             Matrix.Rotation(sign*math.pi/2, 3, "Z"))

    # Fit the actual clothed body, shoes and hand surfaces with small positive
    # clearances. The feet remain on the ground and the right toe on the pedal.
    for _ in range(3):
        for _ in range(8):
            gap = clearance(surface("jeans")[0], seat)["clearanceM"]
            if abs(gap-.001) < .0005:
                break
            adjust_height("MSTR-Pelvis", float(np.clip(.001-gap, -.025, .025)))
        for _ in range(4):
            left_floor = float(shoe("L")[:, 1].min())
            if abs(left_floor-.001) < .0005:
                break
            adjust_height("MSTR-Foot.L", .001-left_floor)
        for _ in range(10):
            right = shoe("R")
            floor = float(right[:, 1].min())
            gap = clearance(right, pedal)["clearanceM"]
            if abs(floor-.001) < .0005 and abs(gap-.001) < .0005:
                break
            adjust_height("MSTR-Foot.R", .001-floor)
            pitch = float(np.clip((gap-floor)/.15, -.13, .13))
            move("MSTR-Foot.R", point("MSTR-Foot.R"), Matrix.Rotation(pitch, 3, "X"))
        if abs(clearance(surface("jeans")[0], seat)["clearanceM"]-.001) < .001:
            break
    for side in ("L", "R"):
        for _ in range(7):
            points, groups = surface("body", True)
            gap = clearance(hand_vertices(points, groups, side), keys)["clearanceM"]
            if abs(gap-.004) < .0005:
                break
            adjust_height("IK-Hand."+side, float(np.clip(.004-gap, -.025, .025)))

    move("FK-Hair_Ponytail2", point("FK-Hair_Ponytail2"), Matrix.Rotation(-math.radians(58), 3, "X"))
    move("FK-Hair_Ponytail3", point("FK-Hair_Ponytail3"), Matrix.Rotation(-math.radians(17), 3, "X"))
    points, groups = surface("body", True)
    report = {
        "sourceStandingHeightM": source_height,
        "standingHeightM": source_height,
        "statureDefinition": "scalp crown to shoe sole, excluding hair",
        "uniformScale": 1.0,
        "pianoSHA256": digest(piano_path),
        "pianoGeometrySHA256": digest(geometry_path),
        "seat": clearance(surface("jeans")[0], seat),
        "floorClearanceM": {side: float(shoe(side)[:, 1].min()) for side in ("L", "R")},
        "sustainPedal": clearance(shoe("R"), pedal),
        "hands": {},
    }
    for side in ("L", "R"):
        shoulder, elbow, wrist = [joint(name + "." + side)
                                  for name in ("DEF-Upperarm1", "DEF-Forearm1", "DEF-Hand")]
        lengths = [float(np.linalg.norm(elbow-shoulder)), float(np.linalg.norm(wrist-elbow))]
        angle = math.degrees(math.acos(np.clip(np.dot(shoulder-elbow, wrist-elbow) /
                                               (lengths[0]*lengths[1]), -1, 1)))
        report["hands"][side] = {
            **clearance(hand_vertices(points, groups, side), keys),
            "wristM": wrist.tolist(),
            "elbowAngleDegrees": angle,
            "armSegmentLengthsM": lengths,
            "standingArmSegmentLengthsM": standing_arm_lengths[side],
            "digits": {finger: clearance(hand_vertices(points, groups, side,
                         ("DEF-"+finger+("3" if finger == "Thumb" else "4")+"."+side,), .35), keys)
                       for finger in FINGERS},
        }
        assert 95 < angle < 140, (side, angle)
        assert max(abs(a-b) for a,b in zip(lengths, standing_arm_lengths[side])) < .002
        assert .002 < report["hands"][side]["clearanceM"] < .006
        assert all(.001 < digit["clearanceM"] < .035 for digit in report["hands"][side]["digits"].values())
    assert -.0001 < report["seat"]["clearanceM"] < .003, report["seat"]
    assert all(0 <= gap < .003 for gap in report["floorClearanceM"].values())
    assert 0 <= report["sustainPedal"]["clearanceM"] < .003
    print("RAIN_STATIC_FIT", json.dumps(report), flush=True)
    return shift, report

"""Calibrate the authored Rain control rig against the actual metre-scale piano.

This is an offline static fit, not a playback solver or a dynamic contact contract.
"""
import json
import math

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from pxr import Usd, UsdGeom, UsdSkel

from check_seated_asset import check_support, overlaps, parts, place_bench
from piano_asset import digest, open_stage, validate_geometry

FINGERS = ("Thumb", "Index", "Middle", "Ring", "Pinky")
HAND_BONES = ("DEF-Hand", *("DEF-" + name for name in FINGERS))
SEATING = {"depthOffsetMM": -170, "seatHeightMM": 440}


def evaluated_surface(name, weights=False):
    obj = bpy.data.objects["GEO-rain-" + name]
    evaluated = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    try:
        local = np.empty(len(mesh.vertices) * 3, dtype=np.float32)
        mesh.vertices.foreach_get("co", local)
        world = np.asarray(evaluated.matrix_world, dtype=np.float64)
        points = local.reshape(-1, 3) @ world[:3, :3].T + world[:3, 3]
        if not weights:
            return points, None
        names = {group.index: group.name for group in obj.vertex_groups}
        groups = [{names[g.group]: g.weight for g in v.groups
                   if g.group in names and g.weight > 0} for v in mesh.vertices]
        return points, groups
    finally:
        evaluated.to_mesh_clear()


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


def torso_angle(pelvis, shoulders):
    rise = shoulders[1] - pelvis[1]
    if rise <= 0:
        raise ValueError("Shoulders must be above the pelvis")
    return math.degrees(math.atan2(pelvis[2] - shoulders[2], rise))


def posterior_vertices(jeans, hip):
    return jeans[(abs(jeans[:, 0] - hip[0]) <= .040) & (jeans[:, 2] >= hip[2]) & (jeans[:, 1] < hip[1])]


def piano_surface(instrument, names):
    selected = [part for part in instrument if names.intersection(str(part.path).split("/")[:-1])]
    if not selected:
        raise ValueError("Missing piano surface: " + ", ".join(sorted(names)))
    points, faces = [], []
    for part in selected:
        faces.extend((part.triangles + len(points)).tolist())
        points.extend(part.points.tolist())
    return BVHTree.FromPolygons(points, faces, all_triangles=True)


def fitted_piano(piano_path, geometry_path, seating):
    geometry = json.loads(geometry_path.read_text())
    validate_geometry(geometry)
    return place_bench(parts(piano_path), geometry, seating), geometry


def verify_exported_seating(model, piano_path, geometry_path, fit):
    instrument, geometry = fitted_piano(piano_path, geometry_path, fit["seating"])
    body = parts(model)
    collisions = overlaps(body, instrument)
    if collisions:
        raise ValueError(f"Rain intersects the piano or bench: {collisions}")

    stage = open_stage(model)
    skeleton, = (UsdSkel.Skeleton(prim) for prim in stage.Traverse() if prim.IsA(UsdSkel.Skeleton))
    root, = (UsdSkel.Root(prim) for prim in stage.Traverse() if prim.IsA(UsdSkel.Root))
    for attribute in (skeleton.GetRestTransformsAttr(), skeleton.GetBindTransformsAttr()):
        linear = np.asarray(attribute.Get())[:, :3, :3]
        error = np.max(abs(linear @ linear.transpose(0, 2, 1) - np.eye(3)))
        if error > 1e-10 or np.any(np.linalg.det(linear) <= 0):
            raise ValueError(f"Non-rigid Rain skeleton transforms in {attribute.GetName()}: {error:.3g}")
    cache = UsdSkel.Cache()
    cache.Populate(root, Usd.PrimDefaultPredicate)
    world = UsdGeom.XformCache().GetLocalToWorldTransform(skeleton.GetPrim())
    joints = {str(path).rsplit("/", 1)[-1]: np.asarray((matrix * world).ExtractTranslation())
              for path, matrix in zip(skeleton.GetJointsAttr().Get(),
                                      cache.GetSkelQuery(skeleton).ComputeJointSkelTransforms())}
    shoulders = (joints["DEF_Upperarm1_L"] + joints["DEF_Upperarm1_R"]) / 2
    angle = torso_angle(joints["DEF_Pelvis"], shoulders)
    if abs(angle) >= 1 or abs(angle - fit["torsoDegrees"]) > .01:
        raise ValueError(f"Unexpected Rain bind-pose torso pitch: {angle:.2f}°")

    jeans, = (part for part in body if part.path.name == "GEO_rain_jeans_001")
    cushions = [part for part in instrument if "bench_Leather" in str(part.path).split("/")[:-1]]
    supports = {}
    for side in ("L", "R"):
        contact = np.asarray(fit["posteriorSupport"][side]["pointM"])
        rear = posterior_vertices(jeans.points, joints["DEF_Thigh1_" + side])
        if not len(rear) or np.min(np.linalg.norm(rear - contact, axis=1)) > 1e-5:
            raise ValueError(f"{side} support does not belong to the exported posterior surface")
        supports[side] = check_support(contact, [jeans], cushions)

    shoes, = (part for part in body if part.path.name == "GEO_rain_shoes_001")
    soles = [shoes.points[shoes.points[:, 0] * sign > 0] for sign in (-1, 1)]
    floor = [float(points[:, 1].min()) for points in soles]
    pedal = clearance(soles[1], piano_surface(instrument, {geometry["sustain"]["node"]}))["clearanceM"]
    if not all(0 < gap < .003 for gap in (*floor, pedal)):
        raise ValueError(f"Export changed the floor or pedal clearance: {floor}, {pedal}")
    keys = piano_surface(instrument, {key["node"] for key in geometry["keys"]})
    skin, = (part for part in body if part.path.name == "GEO_rain_body_001")
    hands = {}
    for side in ("L", "R"):
        contact = np.asarray(fit["hands"][side]["pointM"])
        if np.min(np.linalg.norm(skin.points - contact, axis=1)) > 1e-5:
            raise ValueError(f"{side} nearest hand vertex is absent from the exported surface")
        hands[side] = clearance([contact], keys)["clearanceM"]
        if not .002 < hands[side] < .006:
            raise ValueError(f"Unexpected {side} hand clearance: {hands[side]}")
    return {"torsoDegrees": angle, "supports": supports, "floorClearanceM": floor,
            "pedalClearanceM": pedal, "handClearanceM": hands}


def fit_rain(rig, piano_path, *, forward_gaze=False):
    geometry_path = piano_path.with_name("piano-geometry.json")
    piano, geometry = fitted_piano(piano_path, geometry_path, SEATING)
    seat = piano_surface(piano, {"bench_Leather"})
    pedal = piano_surface(piano, {geometry["sustain"]["node"]})
    keys = piano_surface(piano, {key["node"] for key in geometry["keys"]})

    # The scalp crown and shoe sole define stature; hair is not height.
    bpy.context.scene.frame_set(1)
    head, _ = evaluated_surface("head")
    shoes, _ = evaluated_surface("shoes")
    source_height = float(head[:, 2].max() - shoes[:, 2].min())
    shift = .66
    for name in ("jeans", "body", "shoes"):
        for modifier in bpy.data.objects["GEO-rain-" + name].modifiers:
            if modifier.type == "SUBSURF":
                modifier.levels = min(modifier.render_levels, 1)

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

    move("MSTR-Pelvis", target(0, .563128, .510555), Matrix.Rotation(math.radians(-18), 3, "X"))
    for _ in range(5):
        shoulders = (joint("DEF-Upperarm1.L") + joint("DEF-Upperarm1.R")) / 2
        correction = joint("DEF-Pelvis")[2] - shoulders[2]
        if abs(correction) < .001:
            break
        move("MSTR-Chest", point("MSTR-Chest") + Vector((0, correction, 0)))
    for side, sign in (("L", -1), ("R", 1)):
        move("MSTR-Foot."+side, target(-.13, .0833, .20) if side == "L" else target(.10, .0959, .09),
             None if side == "L" else Matrix.Rotation(-math.radians(25.8), 3, "X"))
        move("IK-Pole-Shin."+side, target(sign*.13, .40, .04))
        move("IK-Pole-Forearm."+side, target(sign*.33, .76, .40))
        move("IK-Hand."+side, target(sign*.23, .80, .175),
             Matrix.Rotation(sign*math.pi/2, 3, "Z"))

    # Fit the actual clothed body, shoes and hand surfaces with small positive
    # clearances. The feet remain on the ground and the right toe on the pedal.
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
    for side in ("L", "R"):
        for _ in range(7):
            points, groups = surface("body", True)
            gap = clearance(hand_vertices(points, groups, side), keys)["clearanceM"]
            if abs(gap-.004) < .0005:
                break
            adjust_height("IK-Hand."+side, float(np.clip(.004-gap, -.025, .025)))

    move("FK-Hair_Ponytail2", point("FK-Hair_Ponytail2"), Matrix.Rotation(-math.radians(58), 3, "X"))
    move("FK-Hair_Ponytail3", point("FK-Hair_Ponytail3"), Matrix.Rotation(-math.radians(17), 3, "X"))
    gaze = None
    if forward_gaze:
        # The author's paired targets inherit the pelvis, and its seating
        # rotation carries the old sight line up. Position both rig targets
        # after seating, without rotating the skull or re-aiming the camera.
        def eyes():
            result = {}
            for side in ("L", "R"):
                bone = rig.pose.bones["DEF-Eye." + side]
                origin, end = to_stage(np.asarray([tuple(bone.head), tuple(bone.tail)]))
                direction = (end - origin) / np.linalg.norm(end - origin)
                result[side] = {"originM": origin.tolist(), "direction": direction.tolist(),
                    "pitchDegrees": math.degrees(math.asin(direction[1])),
                    "yawDegrees": math.degrees(math.atan2(direction[0], -direction[2]))}
            return result

        previous = eyes()
        midpoint = np.mean([value["originM"] for value in previous.values()], axis=0)
        focus = midpoint + np.array([0, -.035, -1.400])
        for side in previous:
            move("TGT-Eye." + side, target(*focus))
        measured = eyes()
        for side, value in measured.items():
            assert np.linalg.norm(np.asarray(value["originM"]) - previous[side]["originM"]) < 1e-6
            desired = focus - value["originM"]
            expected = desired / np.linalg.norm(desired)
            assert np.dot(value["direction"], expected) >= math.cos(math.radians(.2)), (side, value)
            assert -3 < value["pitchDegrees"] < 0 and abs(value["yawDegrees"]) < 3, value
        gaze = {"mode": "forwardNeutral", "focusM": focus.tolist(), "before": previous, "after": measured}

    points, groups = surface("body", True)
    jeans, _ = surface("jeans")
    shoulders = (joint("DEF-Upperarm1.L") + joint("DEF-Upperarm1.R")) / 2
    report = {
        "sourceStandingHeightM": source_height,
        "standingHeightM": source_height,
        "statureDefinition": "scalp crown to shoe sole, excluding hair",
        "uniformScale": 1.0,
        "pianoSHA256": digest(piano_path),
        "pianoGeometrySHA256": digest(geometry_path),
        "seating": SEATING,
        "torsoDegrees": torso_angle(joint("DEF-Pelvis"), shoulders),
        "posteriorSupport": {side: clearance(posterior_vertices(jeans, joint("DEF-Thigh1." + side)), seat)
                             for side in ("L", "R")},
        "floorClearanceM": {side: float(shoe(side)[:, 1].min()) for side in ("L", "R")},
        "sustainPedal": clearance(shoe("R"), pedal),
        "hands": {},
    }
    if gaze is not None:
        report["gaze"] = gaze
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
    assert all(0 <= gap < .003 for gap in report["floorClearanceM"].values())
    assert 0 <= report["sustainPedal"]["clearanceM"] < .003
    print("RAIN_STATIC_FIT", json.dumps(report), flush=True)
    return shift, report

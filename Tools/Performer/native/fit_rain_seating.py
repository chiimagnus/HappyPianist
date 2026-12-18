"""Compare the shipped neutral pose with an upright seated fit on the source rig."""
import hashlib
import itertools
import json
import math
from functools import lru_cache
from pathlib import Path
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

native_scripts = Path(__file__).resolve().parent
root = native_scripts.parents[2]
sys.path.insert(0, str(native_scripts))
from piano_asset import bench_surface, open_stage
from rain_stage_fit import clearance, evaluated_surface, fit_rain, hand_vertices, piano_surface

asset = root / "Resources/Piano/piano.usdz"
calibration = json.loads((root / "Resources/Performer/Rain/calibration.json").read_bytes())
assert hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest() == calibration["source"]["sha256"]
assert list(bpy.app.version) == calibration["source"]["converterBlender"]
rig = bpy.data.objects["RIG-rain"]
shift, original_fit = fit_rain(rig, asset)
assert original_fit == calibration["staticFit"]
for name in ("jeans", "body", "shoes"):
    for modifier in bpy.data.objects["GEO-rain-" + name].modifiers:
        if modifier.type == "SUBSURF":
            modifier.levels = min(modifier.render_levels, 1)
bpy.context.view_layer.update()

stage = open_stage(asset)
geometry = json.loads(asset.with_name("piano-geometry.json").read_bytes())
seat = piano_surface(stage, {"bench_Leather"})
seat_vertices, _ = bench_surface(asset)
stage_depths = -np.asarray(seat_vertices)[:, 1]
seat_front = stage_depths.min()
seat_depth = stage_depths.max() - seat_front
seat_left, seat_right = np.asarray(seat_vertices)[:, 0].min(), np.asarray(seat_vertices)[:, 0].max()
authored_height = geometry["bench"]["seatHeight"]
keys = piano_surface(stage, {key["node"] for key in geometry["keys"]})
pedal = piano_surface(stage, {geometry["sustain"]["node"]})
pelvis = rig.pose.bones["MSTR-Pelvis"]
chest = rig.pose.bones["MSTR-Chest"]
base = {bone.name: bone.matrix_basis.copy() for bone in (pelvis, chest)}
pelvis_matrix = pelvis.matrix.copy()

def update():
    bpy.context.view_layer.update()

def to_stage(points):
    points = np.asarray(points)
    return np.stack((-points[..., 0], points[..., 2], points[..., 1] + shift), axis=-1)

def point(name):
    return to_stage(tuple(rig.pose.bones[name].head))

def torso():
    hips = point("DEF-Pelvis")
    shoulder = (point("DEF-Upperarm1.L") + point("DEF-Upperarm1.R")) / 2
    return math.degrees(math.atan2(hips[2] - shoulder[2], shoulder[1] - hips[1]))

def pose(depth, height, pitch, recenter):
    for bone in (pelvis, chest):
        bone.matrix_basis = base[bone.name]
    update()
    matrix = Matrix.Rotation(math.radians(pitch), 4, "X") @ pelvis_matrix
    matrix.translation = pelvis_matrix.translation + Vector((0, depth, height))
    pelvis.matrix = matrix
    update()
    if recenter:
        for _ in range(5):
            shoulder_depth = (point("DEF-Upperarm1.L")[2] + point("DEF-Upperarm1.R")[2]) / 2
            correction = point("DEF-Pelvis")[2] - shoulder_depth
            if abs(correction) < 0.001:
                break
            matrix = chest.matrix.copy()
            matrix.translation.y += correction
            chest.matrix = matrix
            update()

@lru_cache(maxsize=1)
def read_pose(depth, height, pitch, baseline):
    pose(depth, height, pitch, not baseline)
    jeans = to_stage(evaluated_surface("jeans")[0])
    hips = [point("DEF-Thigh1." + side) for side in "LR"]
    angles = {}
    for side in "LR":
        shoulder, elbow, wrist = [point(name + "." + side) for name in
                                  ("DEF-Upperarm1", "DEF-Forearm1", "DEF-Hand")]
        upper = shoulder - elbow
        forearm = wrist - elbow
        angles[side] = math.degrees(math.acos(np.clip(
            np.dot(upper, forearm) / (np.linalg.norm(upper) * np.linalg.norm(forearm)), -1, 1)))
    return jeans, hips, angles, torso()

def evaluate(specification, baseline=False, full=False):
    depth, height, pitch, bench, *height_override = specification
    bench_height = height_override[0] if height_override else authored_height
    height_ratio = bench_height / authored_height

    def seat_coordinates(points):
        return (points - [0, 0, bench]) / [1, height_ratio, 1]

    def cushion_clearance(points):
        projected = seat_coordinates(points)
        projected = projected[(projected[:, 2] >= seat_front) & (projected[:, 2] <= seat_front + seat_depth)
                              & (projected[:, 0] >= seat_left) & (projected[:, 0] <= seat_right)]
        return clearance(projected, seat)

    jeans, hips, angles, torso_degrees = read_pose(depth, height, pitch, baseline)
    rear = {}
    support_margin = {}
    for side, hip in zip("LR", hips):
        points = jeans[(abs(jeans[:, 0] - hip[0]) <= .040) & (jeans[:, 2] >= hip[2])
                       & (jeans[:, 1] < hip[1])]
        try:
            result = cushion_clearance(points)
            rear[side] = result["clearanceM"] * height_ratio
            support_margin[side] = result["pointM"][2] - seat_front
        except ValueError:
            rear[side] = None
            support_margin[side] = None
    seat_gap = cushion_clearance(jeans)["clearanceM"] * height_ratio
    result = dict(pelvisDepthM=depth, pelvisHeightM=height, pelvisPitchDegrees=pitch, benchDepthM=bench,
                  benchHeightM=bench_height, torsoDegrees=torso_degrees, seatGapM=seat_gap, posteriorVertexGapsM=rear,
                  posteriorToFrontEdgeM=support_margin, seatDepthM=float(seat_depth),
                  posteriorSeatFractions={side: distance / seat_depth if distance is not None else None
                                          for side, distance in support_margin.items()}, elbowDegrees=angles)
    if full:
        feet = to_stage(evaluated_surface("shoes")[0])
        body, weights = evaluated_surface("body", True)
        body = to_stage(body)
        result["floorGapsM"] = {side: float(feet[feet[:, 0] * sign > 0, 1].min())
                                for side, sign in zip("LR", (-1, 1))}
        result["pedalGapM"] = clearance(feet[feet[:, 0] > 0], pedal)["clearanceM"]
        result["handGapsM"] = {side: clearance(hand_vertices(body, weights, side), keys)["clearanceM"]
                               for side in "LR"}
        result["armLengthsM"] = {
            side: [float(np.linalg.norm(right - left)) for left, right in
                   zip(arm, arm[1:])]
            for side in "LR"
            for arm in [[point(name + "." + side) for name in
                         ("DEF-Upperarm1", "DEF-Forearm1", "DEF-Hand")]]
        }
        result["legLengthsM"] = {
            side: [float(np.linalg.norm(right - left)) for left, right in zip(leg, leg[1:])]
            for side in "LR"
            for leg in [[point(name + "." + side) for name in ("DEF-Thigh1", "DEF-Shin1", "DEF-Foot")]]
        }
        for name in ("jeans", "body"):
            source = bpy.data.objects["GEO-rain-" + name]
            evaluated = source.evaluated_get(bpy.context.evaluated_depsgraph_get())
            mesh = evaluated.to_mesh()
            try:
                mesh.calc_loop_triangles()
                vertices = to_stage([tuple(evaluated.matrix_world @ vertex.co) for vertex in mesh.vertices])
                vertices = seat_coordinates(vertices)
                surface = BVHTree.FromPolygons(vertices.tolist(),
                    [tuple(triangle.vertices) for triangle in mesh.loop_triangles], all_triangles=True)
                result[name + "CushionTriangleHits"] = len(surface.overlap(seat))
            finally:
                evaluated.to_mesh_clear()
    return result

def score(result, minimum_margin=0, maximum_margin=1):
    rear = result["posteriorVertexGapsM"]
    if None in rear.values():
        return float("inf")
    return (max(abs(value - .001) for value in rear.values())
            + 4 * max(0, .001 - result["seatGapM"])
            + 3 * sum(max(0, minimum_margin - value) for value in result["posteriorToFrontEdgeM"].values())
            + 3 * sum(max(0, value - maximum_margin) for value in result["posteriorToFrontEdgeM"].values())
            + .003 * abs(result["torsoDegrees"])
            + .004 * sum(max(0, 95 - angle, angle - 140) for angle in result["elbowDegrees"].values()))

def sweep(specifications, minimum_margin=0, maximum_margin=1):
    observations = []
    invalid_probes = 0
    for specification in specifications:
        try:
            observations.append((specification, evaluate(specification)))
        except ValueError:
            invalid_probes += 1
    observations.sort(key=lambda item: score(item[1], minimum_margin, maximum_margin))
    return observations, invalid_probes

def export_static_candidate(output_path, measurements):
    import runpy
    import rain_stage_fit

    assert output_path.is_relative_to(root / ".build")
    finalist = json.loads(measurements.read_text())["finalists"][0]
    keys = ("pelvisDepthM", "pelvisHeightM", "pelvisPitchDegrees", "benchDepthM", "benchHeightM")
    candidate = evaluate(tuple(finalist[key] for key in keys), full=True)
    assert candidate["jeansCushionTriangleHits"] == candidate["bodyCushionTriangleHits"] == 0
    assert abs(candidate["torsoDegrees"]) < 1 and all(
        0 < gap < .012 for gap in candidate["posteriorVertexGapsM"].values()
    )
    assert all(1 / 3 <= fraction <= 1 / 2 for fraction in candidate["posteriorSeatFractions"].values())
    candidate.update({key: original_fit[key] for key in
                      ("sourceStandingHeightM", "uniformScale", "pianoSHA256", "pianoGeometrySHA256")})

    def measured_candidate(author_rig, piano):
        assert author_rig == rig and piano == asset
        return shift, candidate

    rain_stage_fit.fit_rain = measured_candidate
    runpy.run_path(str(native_scripts / "export_rain_preview.py"), run_name="__main__")
    profile = json.loads((root / "Tools/Build/stage-rain-v4.json").read_bytes())
    profile.update(id="rain-upright-preview", scope="localResearch")
    profile["performer"].update(rig=None, seating={
        "depthOffsetMM": round(candidate["benchDepthM"] * 1000),
        "seatHeightMM": round(candidate["benchHeightM"] * 1000),
    })
    for key, filename in (("model", "performer.usdz"), ("calibration", "calibration.json")):
        path = output_path / filename
        profile["performer"][key] = {"file": str(path.relative_to(root)),
                                     "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
    with (output_path / "stage.json").open("x") as output:
        json.dump(profile, output, indent=2, allow_nan=False)

arguments = sys.argv[sys.argv.index("--") + 1:]
output_path = Path(arguments[0]).resolve()
if len(arguments) == 3 and arguments[1] == "--export-static":
    export_static_candidate(output_path, Path(arguments[2]))
elif arguments[1:] == ["--forward-bench"]:
    control = (-.184, -.030, -12, -.080, .480)
    print("REFERENCE", json.dumps(evaluate(control, full=True)), flush=True)
    candidates = ((depth, round(height + bench_height - authored_height, 6), pitch, bench_depth, bench_height)
                  for depth, height, pitch, bench_height, bench_depth in itertools.product(
                      (-.180, -.165, -.150, -.135, -.120, -.105), (-.064, -.054, -.044, -.034, -.024),
                      (-24, -18, -12, -6, 0, 6), (.44, .46, .48, .50, .52),
                      (-.230, -.210, -.190, -.170, -.150, -.130, -.110, -.090)))
    specimens, rejected = sweep(candidates, seat_depth / 3, seat_depth / 2)
    eligible = [(specification, metrics) for specification, metrics in specimens
                if all(fraction is not None and 1 / 3 <= fraction <= 1 / 2
                       for fraction in metrics["posteriorSeatFractions"].values())
                and .0003 < metrics["seatGapM"] < .008
                and max(metrics["posteriorVertexGapsM"].values()) < .012
                and abs(metrics["torsoDegrees"]) < 1
                and all(95 <= angle <= 140 for angle in metrics["elbowDegrees"].values())]
    readbacks = [evaluate(specification, full=True) for specification, _ in eligible]
    finalists = [item for item in readbacks
                 if item["jeansCushionTriangleHits"] == item["bodyCushionTriangleHits"] == 0
                 and all(1 / 3 <= fraction <= 1 / 2 for fraction in item["posteriorSeatFractions"].values())
                 and all(0 < gap < .003 for gap in item["floorGapsM"].values())
                 and 0 < item["pedalGapM"] < .003 and all(.002 < gap < .006 for gap in item["handGapsM"].values())]
    with output_path.open("x") as output:
        json.dump(dict(validProbes=len(specimens), invalidProbes=rejected, fullReadbacks=len(readbacks),
                       finalists=finalists, leadingProbes=[value for _, value in specimens[:8]]), output,
                  indent=2, allow_nan=False)
    assert finalists
else:
    raise SystemExit("Usage after --: output.json --forward-bench | candidate-dir --export-static measures.json")

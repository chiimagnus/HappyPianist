"""Convert reviewed static R1 sources to native assets without changing geometry.

Run with Blender from the repository root. The output directory must be new:
  Blender --background --python-exit-code 1 --python Packages/RealityKitContent/export_recital_assets.py -- \
    --performer SOURCE_DIRECTORY --piano SOURCE_DIRECTORY --output OUTPUT_DIRECTORY

This entry exports rest assets only. It does not accept motion, establish rendered
performance acceptance, or install a default recital.
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import shutil
import sys
import tempfile

import bpy
from mathutils import Matrix
import numpy as np
from pxr import Sdf, Usd, UsdGeom, UsdSkel

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "website/prototype/tools/r1-assets"
PERFORMER_INPUTS = ("performer.blend", "performer.glb", "performer-rig.json")
PIANO_INPUTS = ("piano.glb", "piano-geometry.json", "piano-manifest.json")
ROOM_INPUTS = ("environment.glb", "environment.exr", "environment-review.json")


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def reference(path):
    return {"file": path.name, "sha256": digest(path)}


# Blender runs this file without adding its directory to Python's import path.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from recital_static_assets import export_static_glb, package
from recital_performer_assets import export_performer_glb, hierarchy


def source_json(path):
    def invalid_constant(value):
        raise ValueError("Non-finite source JSON: " + value)

    def unique_object(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError("Duplicate source JSON key: " + key)
            result[key] = value
        return result

    value = json.loads(path.read_text(), parse_constant=invalid_constant, object_pairs_hook=unique_object)
    if not isinstance(value, dict):
        raise ValueError("Source metadata must be an object: " + str(path))
    return value


def finite_number(value):
    return type(value) in (int, float) and np.isfinite(value)


def finite_vector(value, count):
    return isinstance(value, list) and len(value) == count and all(finite_number(v) for v in value)


def validate_geometry(geometry):
    """Validate the geometry fields consumed by RecitalPianoGeometry."""
    if (type(geometry.get("version")) is not int or geometry["version"] != 1
            or geometry.get("units") != "metres" or geometry.get("upAxis") != "Y"
            or geometry.get("pianistDirection") != "+Z"):
        raise ValueError("Unsupported piano geometry coordinates")
    keys, sustain, dampers = geometry["keys"], geometry["sustain"], geometry["dampers"]
    actions = dampers["action"]
    for entries, expected in ((keys, list(range(21, 109))), (actions, list(range(21, 90)))):
        if (not isinstance(entries, list) or len(entries) != len(expected)
                or any(not isinstance(entry, dict) or type(entry.get("midi")) is not int for entry in entries)
                or [entry["midi"] for entry in entries] != expected):
            raise ValueError("Incomplete piano geometry MIDI coverage")
    records = keys + [sustain] + actions
    names = [record.get("node") for record in records]
    if any(not isinstance(name, str) or not name for name in names) or len(set(names)) != len(names):
        raise ValueError("Ambiguous piano action nodes")
    for entry in keys + [sustain]:
        angle = entry.get("maxAngle")
        if not finite_number(angle) or not 0 < angle < .5 or not finite_vector(entry.get("pivot"), 3):
            raise ValueError("Invalid piano action pivot or travel")
    if not finite_vector(sustain.get("axis"), 3) or sustain["axis"] != [1, 0, 0]:
        raise ValueError("Unsupported sustain axis")
    if (not isinstance(dampers.get("node"), str) or not dampers["node"]
            or any(not finite_number(dampers.get(key)) for key in ("lift", "keyLiftStart", "pedalLiftStart", "pedalLiftEnd"))
            or not 0 < dampers["lift"] <= .02 or not 0 <= dampers["keyLiftStart"] < 1
            or not 0 <= dampers["pedalLiftStart"] < dampers["pedalLiftEnd"] <= 1
            or any(not finite_vector(entry.get("restPosition"), 3) or not finite_number(entry.get("rotationY")) for entry in actions)):
        raise ValueError("Invalid damper geometry")
    return records


def validate_rig(metadata, asset):
    nodes, root, _, world, joints, _, _, _ = hierarchy(asset)
    bones = metadata.get("bones")
    coordinates = {"units": "metres", "up": "+Y", "forward": "-Z", "left": "-X", "right": "+X"}
    # Version 2 changes hand authoring and motion bases, not the bone matrix schema.
    # Static conversion verifies every actual GLB frame; it never imports an old motion certificate.
    if (type(metadata.get("version")) is not int or metadata["version"] not in (1, 2)
            or metadata.get("coordinateSystem") != coordinates or metadata.get("root") != nodes[root]["name"]
            or not isinstance(bones, dict) or set(bones) != {nodes[joint]["name"] for joint in joints}):
        raise ValueError("Rig metadata does not describe the source GLB skeleton")
    parents = {child: index for index, node in enumerate(nodes) for child in node.get("children", [])}
    maximum = 0.0
    for joint in joints:
        record = bones[nodes[joint]["name"]]
        if (not isinstance(record, dict) or record.get("parent") != nodes[parents[joint]]["name"]
                or not finite_vector(record.get("restWorldMatrix"), 16)):
            raise ValueError("Rig metadata joint hierarchy or matrix differs")
        matrix = np.asarray(record["restWorldMatrix"], dtype=float).reshape(4, 4).T
        maximum = max(maximum, float(np.max(np.abs(matrix - world[joint]))))
    if maximum > 2e-6:
        raise ValueError("Rig metadata rest matrices differ from source GLB")
    return {"metadataVersion": metadata["version"], "joints": len(joints), "maximumRestWorldCoefficientError": maximum}


def piano(source, output, reader):
    glb = source / "piano.glb"
    geometry_path = source / "piano-geometry.json"
    stage_path = output / "piano.usdc"
    stage, source_nodes, frames, report = export_static_glb(glb, stage_path, reader)
    cache = UsdGeom.XformCache()
    nodes = {prim.GetName(): prim for prim in stage.Traverse() if prim.IsA(UsdGeom.Xform)}
    geometry = source_json(geometry_path)
    required = validate_geometry(geometry)
    maximum, pivot_error = 0.0, 0.0
    for record in required:
        name = record["node"]
        if name not in nodes or name not in source_nodes:
            raise RuntimeError("Missing piano action node: " + name)
        actual = np.array(cache.GetLocalToWorldTransform(nodes[name]), dtype=float).T
        expected = np.array(frames[source_nodes[name][0]], dtype=float)
        error = float(np.max(np.abs(actual - expected)))
        maximum = max(maximum, error)
        if error > 1e-6:
            raise RuntimeError(f"Piano action matrix changed: {name} / {error}")
        pivot = record["pivot"] if "pivot" in record else record["restPosition"]
        pivot_error = max(pivot_error, float(np.max(np.abs(expected[:3, 3] - pivot))))
    if pivot_error > 1e-6:
        raise RuntimeError("Piano geometry pivots differ from the source GLB")
    shutil.copyfile(geometry_path, output / "piano-geometry.json")
    report.update(geometrySha256=digest(geometry_path), actionNodes=len(required),
                  maximumActionMatrixError=maximum, maximumGeometryPivotError=pivot_error,
                  scope="All meshes and key/pedal/damper rest matrices; rendered action remains a native validation gate.")
    (output / "piano-usd-validation.json").write_text(json.dumps(report, indent=2) + "\n")
    return package(stage_path), report


def performer(source, output, merge, reader):
    blend, glb = source / "performer.blend", source / "performer.glb"
    before = {name: digest(source / name) for name in PERFORMER_INPUTS}
    bpy.ops.wm.open_mainfile(filepath=str(blend))
    rig = bpy.data.objects["PerformerRig"]
    for bone in rig.pose.bones:
        bone.matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH":
            obj.select_set(True)
    records, alignment = merge.authoring_skin_records(glb, align=True)
    neutral = merge.verify_authoring_skin_pose(records)
    report = export_performer_glb(glb, output / "performer.usdc", reader)
    stage = Usd.Stage.Open(str(output / "performer.usdc"))
    skeleton = next(UsdSkel.Skeleton(p) for p in stage.Traverse() if p.IsA(UsdSkel.Skeleton))
    translations, rotations, scales = UsdSkel.DecomposeTransforms(skeleton.GetRestTransformsAttr().Get())
    # ponytail: USD 保留源骨架根坐标；逐属性回读 GLB 蒙皮，运行时再核对局部 TRS。
    contract = [{"name": str(name).split("/")[-1],
                 "parent": str(name).split("/")[-2] if "/" in str(name) else None,
                 "translation": list(t), "rotation": list(q.GetImaginary()) + [q.GetReal()], "scale": list(s)}
                for name, t, q, s in zip(skeleton.GetJointsAttr().Get(), translations, rotations, scales)]
    report["nativeMeshes"] = [{"name": name, "nativeID": Sdf.Path(entry["path"]).name,
        "source": entry["source"], "vertices": entry["vertices"], "morphChannels": entry["morphChannels"],
        "triangles": sum(n-2 for n in UsdGeom.Mesh.Get(stage, entry["path"]).GetFaceVertexCountsAttr().Get())}
        for name, entry in sorted(report["meshes"].items())]
    (output / "performer-usd-validation.json").write_text(json.dumps(report, indent=2) + "\n")
    if before != {name: digest(source / name) for name in PERFORMER_INPUTS}:
        raise RuntimeError("Conversion modified the frozen performer source")
    (output / "performer-source-validation.json").write_text(json.dumps({
        "sources": before, "alignment": alignment, "neutral": neutral,
        "scope": "Immutable source identity and full skin conversion; not anatomical or full-performance acceptance."}, indent=2) + "\n")
    return package(output / "performer.usdc"), contract, report



def room(source, output, reader):
    glb, radiance, metadata = (source / name for name in ROOM_INPUTS)
    review = source_json(metadata)
    probe = review.get("environmentProbe", {})
    source_environment = review.get("sourceEnvironment", {})
    if not isinstance(probe, dict) or not isinstance(source_environment, dict):
        raise ValueError("Invalid captured room environment metadata")
    integer_fields = [(review, key) for key in ("bytes", "meshes", "triangles")]
    integer_fields += [(probe, key) for key in ("bytes", "floatBits", "width", "height")]
    if any(type(value.get(key)) is not int for value, key in integer_fields):
        raise ValueError("Room sizes and counts must be integers")
    if (review.get("state") != "complete" or review.get("atmosphere") not in ("warm", "night")
            or review.get("sha256") != digest(glb) or review.get("bytes") != glb.stat().st_size
            or review.get("coordinateSystem") != {"unit": "metre", "up": "+Y", "performerSide": "+Z"}
            or probe.get("sha256") != digest(radiance) or probe.get("bytes") != radiance.stat().st_size
            or probe.get("file") != "environment.exr" or probe.get("layout") != "equirectangular"
            or probe.get("colorSpace") != "linear-srgb" or probe.get("floatBits") != 32
            or probe.get("width") != 1024 or probe.get("height") != 512
            or not finite_number(probe.get("roundTripMaximumError")) or probe["roundTripMaximumError"] != 0
            or not finite_number(probe.get("alpha")) or probe["alpha"] != 1
            or not finite_vector(source_environment.get("capturePosition"), 3)
            or source_environment["capturePosition"] != [0, 1.1, -.65]
            or not finite_number(source_environment.get("finalPMREMIntensity"))
            or source_environment["finalPMREMIntensity"] != 1
            or source_environment.get("finalRotation") != [0, 0, 0, "XYZ"]):
        raise ValueError("Room and captured HDR must be a complete same-source browser export")
    if not 0 < review["meshes"] <= 512 or not 0 < review["triangles"] <= 2_000_000:
        raise ValueError("Captured room geometry exceeds the native archive budget")
    if radiance.stat().st_size > 32 * 1_048_576:
        raise ValueError("Captured room environment exceeds the native archive budget")
    image = bpy.data.images.load(str(radiance), check_existing=False)
    try:
        if tuple(image.size) != (1024, 512) or not image.is_float:
            raise ValueError("Captured room environment is not the declared floating-point image")
        pixels = np.empty(1024 * 512 * 4, dtype=np.float32)
        image.pixels.foreach_get(pixels)
        pixels = pixels.reshape(-1, 4)
        if not np.isfinite(pixels).all() or not np.all(pixels[:, 3] == 1) or np.min(pixels[:, :3]) < 0:
            raise ValueError("Captured room environment contains invalid radiance")
        decoded_range = [float(np.min(pixels[:, :3])), float(np.max(pixels[:, :3]))]
    finally:
        bpy.data.images.remove(image)
    lights = review.get("sourceLights", [])
    if not isinstance(lights, list) or any(not isinstance(value, dict) for value in lights):
        raise ValueError("Room source lights must be objects")
    suns = [value for value in lights if value.get("type") == "DirectionalLight"]
    accents = [value for value in lights if value.get("type") == "SpotLight"]
    if len(suns) != 1 or len(accents) != 1:
        raise ValueError("Room lighting profile requires one source sun and spotlight")
    def light(value, intensity):
        matrix, color, target = value.get("matrixWorld"), value.get("color"), value.get("targetWorld")
        if (not finite_vector(matrix, 16) or not finite_vector(color, 3) or not finite_vector(target, 3)
                or not all(0 <= x <= 1 for x in color) or not finite_number(intensity)
                or not 0 <= intensity <= 100_000 or matrix[12:15] == target
                or any(abs(x) > 100 for x in matrix[12:15] + target)):
            raise ValueError("Invalid source room light")
        return {"color": color, "position": matrix[12:15], "target": target, "intensity": intensity}
    sun, accent = suns[0], accents[0]
    angle, penumbra, distance = (accent.get(key) for key in ("angle", "penumbra", "distance"))
    if (not all(finite_number(x) for x in (angle, penumbra, distance))
            or not 0 < angle <= np.pi / 2 or not 0 <= penumbra <= 1 or not 0 < distance <= 100
            or not finite_number(accent.get("decay")) or accent["decay"] != 2
            or not finite_number(accent.get("intensity"))):
        raise ValueError("Invalid source spotlight cone or falloff")
    stage_path = output / "room.usdc"
    stage, _, _, report = export_static_glb(glb, stage_path, reader)
    triangles = sum(sum(UsdGeom.Mesh(prim).GetFaceVertexCountsAttr().Get()) // 3
                    for prim in stage.Traverse() if prim.IsA(UsdGeom.Mesh))
    if report["meshes"] != review.get("meshes") or triangles != review.get("triangles"):
        raise ValueError("Room export metadata differs from the actual converted meshes")
    room_file = package(stage_path)
    if room_file.stat().st_size > 64 * 1_048_576:
        raise ValueError("Converted room exceeds the native archive budget")
    probe_file = output / "room.exr"
    shutil.copyfile(radiance, probe_file)
    contract = {"room": reference(room_file), "radiance": reference(probe_file),
        "sourceSha256": report["sourceGlbSha256"], "meshCount": report["meshes"], "triangleCount": triangles,
        "radianceWidth": 1024, "radianceHeight": 512, "sun": light(sun, sun.get("intensity")),
        "accent": {"light": light(accent, accent["intensity"] * float(np.pi)),
            "innerAngleDegrees": angle * (1 - penumbra) * 180 / float(np.pi),
            "outerAngleDegrees": angle * 180 / float(np.pi), "attenuationRadius": distance}}
    report.update(sourceReportSha256=digest(metadata), sourceRadianceSha256=digest(radiance),
        atmosphere=review["atmosphere"], sourceLights=lights, sourceEnvironment=source_environment,
        sourcePixelGate=review.get("renderComparison", {}).get("conservativePixelGate"),
        decodedRadianceRange=decoded_range,
        lightingBoundary="Source sun magnitude is an initial native lux setting. Spotlight lumens follow Three SpotLight.power = intensity*pi. Captured radiance includes the source rectangle and hemisphere lights, but these are not native direct area emitters. Native exposure, shadows, materials and final pixels remain unaccepted.")
    (output / "room-usd-validation.json").write_text(json.dumps(report, indent=2) + "\n")
    return contract


def export_sources(source, piano_source, requested_output, room_source=None):
    if requested_output.exists() or requested_output.is_symlink():
        raise RuntimeError("Output must be a new isolated directory")
    source, piano_source, output = source.resolve(), piano_source.resolve(), requested_output.resolve()
    if source == output or piano_source == output or source in output.parents or piano_source in output.parents:
        raise RuntimeError("Output must be outside both frozen source directories")
    bundles = [(source, PERFORMER_INPUTS), (piano_source, PIANO_INPUTS)]
    if room_source is not None:
        room_source = room_source.resolve()
        if room_source == output or room_source in output.parents:
            raise RuntimeError("Output must be outside the frozen room source")
        bundles.append((room_source, ROOM_INPUTS))
    paths = {name: directory / name for directory, names in bundles for name in names}
    if any(not path.is_file() for path in paths.values()):
        raise ValueError("Incomplete performer, piano or requested room source bundle")
    before = {name: digest(path) for name, path in paths.items()}
    manifest = source_json(paths["piano-manifest.json"])
    if (manifest.get("sha256") != before["piano.glb"] or type(manifest.get("fileBytes")) is not int
            or manifest["fileBytes"] != paths["piano.glb"].stat().st_size):
        raise ValueError("Piano source manifest differs from actual GLB")
    validate_geometry(source_json(paths["piano-geometry.json"]))
    reader = module("r1_reader", TOOLS / "verify-performer-mechanics.py")
    rig_proof = validate_rig(source_json(paths["performer-rig.json"]), reader.load_glb(paths["performer.glb"])[0])
    merge = module("r1_merge", TOOLS / "merge-performer-appearance.py")
    output.parent.mkdir(parents=True, exist_ok=True)
    # ponytail: 转换只读取校验后的私有副本；全部原件与副本复核后才发布 contract。
    with tempfile.TemporaryDirectory(prefix="." + output.name + "-", dir=output.parent) as temp:
        staging = Path(temp)
        frozen_performer, frozen_piano, frozen_room, assets = (staging / name for name in ("performer", "piano", "room", "assets"))
        for folder in (frozen_performer, frozen_piano, frozen_room, assets):
            folder.mkdir()
        frozen = {}
        for name, path in paths.items():
            directory = frozen_performer if name in PERFORMER_INPUTS else frozen_piano if name in PIANO_INPUTS else frozen_room
            target = directory / name
            shutil.copyfile(path, target)
            frozen[name] = target
        if before != {name: digest(path) for name, path in frozen.items()}:
            raise RuntimeError("Source changed while freezing inputs")
        performer_file, joints, performer_report = performer(frozen_performer, assets, merge, reader)
        piano_file, piano_report = piano(frozen_piano, assets, reader)
        environment = room(frozen_room, assets, reader) if room_source is not None else None
        if (before != {name: digest(path) for name, path in paths.items()}
                or before != {name: digest(path) for name, path in frozen.items()}):
            raise RuntimeError("Source identity changed during conversion")
        contract = {"version": 2, "units": "metres", "upAxis": "Y", "pianistDirection": "+Z",
            "performer": reference(performer_file), "piano": reference(piano_file),
            "geometry": reference(assets / "piano-geometry.json"), "joints": joints,
            "performerSourceSha256": performer_report["sourceGlbSha256"],
            "rigSourceSha256": before["performer-rig.json"], "meshes": performer_report["nativeMeshes"],
            "pianoSourceSha256": piano_report["sourceGlbSha256"]}
        if environment is not None:
            contract["environment"] = environment
        proof = {"sources": {name: {"path": str(path), "sha256": before[name]} for name, path in paths.items()},
                 "allOriginalAndFrozenInputsUnchanged": True, "rigSkeleton": rig_proof,
                 "scope": "Static conversion only; rendered materials, deformation and complete performance require separate acceptance."}
        (assets / "source-validation.json").write_text(json.dumps(proof, indent=2) + "\n")
        contract_path = assets / "spatial-assets.json"
        contract_path.write_text(json.dumps(contract, indent=2) + "\n")
        # Exclusive creation never replaces an output that appeared during conversion.
        output.mkdir()
        for path in sorted(assets.iterdir()):
            if path != contract_path:
                path.rename(output / path.name)
        if before != {name: digest(path) for name, path in paths.items()}:
            raise RuntimeError("Source changed before publishing the spatial contract")
        # The contract is the final atomic publication marker; partial output cannot masquerade as success.
        contract_path.rename(output / contract_path.name)
    return contract


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--performer", type=Path, required=True)
    parser.add_argument("--piano", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--room", type=Path, help="Complete same-source browser room GLB, captured EXR and review directory")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    contract = export_sources(args.performer, args.piano, args.output, args.room)
    print("R1_NATIVE_ASSETS " + json.dumps({"output": str(args.output.resolve()), "performer": contract["performer"],
          "piano": contract["piano"], "joints": len(contract["joints"])}), flush=True)


if __name__ == "__main__":
    main()

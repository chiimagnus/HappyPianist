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



def export_sources(source, piano_source, requested_output):
    if requested_output.exists() or requested_output.is_symlink():
        raise RuntimeError("Output must be a new isolated directory")
    source, piano_source, output = source.resolve(), piano_source.resolve(), requested_output.resolve()
    if source == output or piano_source == output or source in output.parents or piano_source in output.parents:
        raise RuntimeError("Output must be outside both frozen source directories")
    bundles = [(source, PERFORMER_INPUTS), (piano_source, PIANO_INPUTS)]
    paths = {name: directory / name for directory, names in bundles for name in names}
    if any(not path.is_file() for path in paths.values()):
        raise ValueError("Incomplete performer or piano source bundle")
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
        frozen_performer, frozen_piano, assets = (staging / name for name in ("performer", "piano", "assets"))
        for folder in (frozen_performer, frozen_piano, assets):
            folder.mkdir()
        frozen = {}
        for name, path in paths.items():
            directory = frozen_performer if name in PERFORMER_INPUTS else frozen_piano
            target = directory / name
            shutil.copyfile(path, target)
            frozen[name] = target
        if before != {name: digest(path) for name, path in frozen.items()}:
            raise RuntimeError("Source changed while freezing inputs")
        performer_file, joints, performer_report = performer(frozen_performer, assets, merge, reader)
        piano_file, piano_report = piano(frozen_piano, assets, reader)
        if (before != {name: digest(path) for name, path in paths.items()}
                or before != {name: digest(path) for name, path in frozen.items()}):
            raise RuntimeError("Source identity changed during conversion")
        contract = {"version": 2, "units": "metres", "upAxis": "Y", "pianistDirection": "+Z",
            "performer": reference(performer_file), "piano": reference(piano_file),
            "geometry": reference(assets / "piano-geometry.json"), "joints": joints,
            "performerSourceSha256": performer_report["sourceGlbSha256"],
            "rigSourceSha256": before["performer-rig.json"], "meshes": performer_report["nativeMeshes"],
            "pianoSourceSha256": piano_report["sourceGlbSha256"]}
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
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    contract = export_sources(args.performer, args.piano, args.output)
    print("R1_NATIVE_ASSETS " + json.dumps({"output": str(args.output.resolve()), "performer": contract["performer"],
          "piano": contract["piano"], "joints": len(contract["joints"])}), flush=True)


if __name__ == "__main__":
    main()

"""Convert reviewed static R1 sources to native assets without changing geometry.

Run with Blender from the repository root. The output directory must be new:
  Blender --background --python-exit-code 1 --python Tools/Performer/native/export_recital_assets.py -- \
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

ROOT = Path(__file__).resolve().parents[3]
TOOLS = ROOT / "Tools/Performer"
PERFORMER_INPUTS = ("performer.blend", "performer.glb", "performer-rig.json")
PIANO_INPUTS = ("piano.usdz", "piano-geometry.json", "piano-manifest.json")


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
from recital_glb_support import package
from piano_asset import finite_vector, validate_geometry, validate_piano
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


def piano(source, output):
    path = source / "piano.usdz"
    geometry_path = source / "piano-geometry.json"
    report = validate_piano(path, source_json(geometry_path))
    artifact = output / "piano.usdz"
    shutil.copyfile(path, artifact)
    if digest(artifact) != report["sha256"]:
        raise RuntimeError("Piano copy changed the validated USDZ")
    shutil.copyfile(geometry_path, output / "piano-geometry.json")
    report["geometrySha256"] = digest(geometry_path)
    (output / "piano-usd-validation.json").write_text(json.dumps(report, indent=2) + "\n")
    return artifact, report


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



def export_configured_stage(configuration_path, asset_root, requested_output):
    if requested_output.exists() or requested_output.is_symlink():
        raise RuntimeError("Output must be a new isolated directory")
    installer = module("r1_stage_configuration", ROOT / "scripts/install-recital-stage.py")
    configuration = installer.read_configuration(configuration_path, allow_research=True)
    performer_config, piano_config = configuration["performer"], configuration["piano"]
    root = asset_root.resolve(strict=True)
    if performer_config["binding"] != "verifiedNativeBinding":
        raise ValueError("A spatial binding export requires an independently verified native import; static previews use the stage installer")
    selected = {}
    for owner, keys in ((performer_config, ("model", "rig", "calibration", "nativeImportContract")),
                        (piano_config, ("model", "geometry"))):
        for key in keys:
            if owner.get(key):
                selected[("performer" if owner is performer_config else "piano", key)] = installer.source_file(
                    owner[key], root, (256 if key == "model" else 1) << 20)
    native = source_json(selected[("performer", "nativeImportContract")])
    if (native["performerSHA256"] != performer_config["model"]["sha256"]
            or native["performerSourceSha256"] != performer_config["sourceSHA256"]
            or native["rigSourceSha256"] != performer_config["rig"]["sha256"]
            or native["pianoSHA256"] != piano_config["model"]["sha256"]
            or native["pianoSourceSha256"] != piano_config["sourceSHA256"]
            or native["geometrySHA256"] != piano_config["geometry"]["sha256"]
            or len(native["sourceJoints"]) != performer_config["jointCount"]):
        raise ValueError("Selected assets differ from the independent native import contract")
    output = requested_output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    output.mkdir()
    names = {("performer", "model"): "performer.usdz", ("piano", "model"): "piano.usdz",
             ("piano", "geometry"): "piano-geometry.json", ("performer", "rig"): "performer-rig.json",
             ("performer", "nativeImportContract"): "native-import-contract.json",
             ("performer", "calibration"): "calibration.json"}
    for key, source in selected.items():
        target = output / names[key]
        shutil.copyfile(source, target)
        owner = performer_config if key[0] == "performer" else piano_config
        if digest(target) != owner[key[1]]["sha256"]:
            raise RuntimeError("Selected asset changed during frozen export")
    contract = {"version": native["version"], "units": native["units"], "upAxis": native["upAxis"],
        "pianistDirection": native["pianistDirection"], "performer": reference(output / "performer.usdz"),
        "piano": reference(output / "piano.usdz"), "geometry": reference(output / "piano-geometry.json"),
        "performerSourceSha256": native["performerSourceSha256"], "rigSourceSha256": native["rigSourceSha256"],
        "pianoSourceSha256": native["pianoSourceSha256"], "joints": native["sourceJoints"],
        "meshes": native["sourceMeshes"], "stagePhysicalIdentity": installer.physical_identity(configuration)}
    (output / "spatial-assets.json").write_text(json.dumps(contract, indent=2) + "\n")
    return contract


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
    if (manifest.get("sha256") != before["piano.usdz"] or type(manifest.get("fileBytes")) is not int
            or manifest["fileBytes"] != paths["piano.usdz"].stat().st_size):
        raise ValueError("Piano source manifest differs from actual USDZ")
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
        piano_file, piano_report = piano(frozen_piano, assets)
        if (before != {name: digest(path) for name, path in paths.items()}
                or before != {name: digest(path) for name, path in frozen.items()}):
            raise RuntimeError("Source identity changed during conversion")
        contract = {"version": 2, "units": "metres", "upAxis": "Y", "pianistDirection": "+Z",
            "performer": reference(performer_file), "piano": reference(piano_file),
            "geometry": reference(assets / "piano-geometry.json"), "joints": joints,
            "performerSourceSha256": performer_report["sourceGlbSha256"],
            "rigSourceSha256": before["performer-rig.json"], "meshes": performer_report["nativeMeshes"],
            "pianoSourceSha256": piano_report["sha256"]}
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
    parser.add_argument("--performer", type=Path)
    parser.add_argument("--piano", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--stage-configuration", type=Path)
    parser.add_argument("--stage-asset-root", type=Path, default=ROOT)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    if args.stage_configuration:
        if args.performer or args.piano:
            parser.error("--stage-configuration freezes reviewed assets; use --performer/--piano separately for new conversion")
        contract = export_configured_stage(args.stage_configuration, args.stage_asset_root, args.output)
    else:
        if not args.performer or not args.piano:
            parser.error("provide --stage-configuration or both --performer and --piano")
        contract = export_sources(args.performer, args.piano, args.output)
    print("R1_NATIVE_ASSETS " + json.dumps({"output": str(args.output.resolve()), "performer": contract["performer"],
          "piano": contract["piano"], "joints": len(contract["joints"])}), flush=True)


if __name__ == "__main__":
    main()

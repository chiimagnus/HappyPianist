#!/usr/bin/env python3
"""Stage one reviewed recital configuration into an App's owned resource directory."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import tempfile


ASSET_LOCATIONS = (
    ("performer", "model", "Models/Performer/performer.usdz", 256 << 20),
    ("piano", "model", "Models/Piano/piano.usdz", 256 << 20),
    ("piano", "geometry", "Piano/piano-geometry.json", 1 << 20),
    ("performer", "rig", "Calibration/rig.json", 1 << 20),
    ("performer", "calibration", "Calibration/calibration.json", 1 << 20),
    ("performer", "nativeImportContract", "Contracts/native-import-contract.json", 1 << 20),
)


def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            result.update(block)
    return result.hexdigest()


def asset_file(name, root, limit):
    if not isinstance(name, str) or not name or name.startswith("/") or "\\" in name or ":" in name or any(part in ("", ".", "..") for part in name.split("/")):
        raise ValueError("invalid resource path")
    path = (root / name).resolve(strict=True)
    if not path.is_relative_to(root) or not path.is_file() or not 0 < path.stat().st_size <= limit:
        raise ValueError("resource escapes its root, is empty, or exceeds its size limit")
    return path


def source_file(reference, root, limit):
    path = asset_file(reference["file"], root, limit)
    if digest(path) != reference["sha256"]:
        raise ValueError(f"resource SHA-256 mismatch: {reference['file']}")
    return path


def physical_identity(value):
    performer, piano = value["performer"], value["piano"]
    assets = ":".join((performer["model"]["sha256"], performer["sourceSHA256"],
        (performer.get("rig") or {}).get("sha256", ""),
        (performer.get("calibration") or {}).get("sha256", ""),
        (performer.get("nativeImportContract") or {}).get("sha256", ""),
        piano["model"]["sha256"], piano["sourceSHA256"], piano["geometry"]["sha256"]))
    bench = performer.get("seating")
    if bench is None:
        return assets
    return f'{assets}:bench-v1:{int(bench["depthOffsetMM"])}:{int(bench["seatHeightMM"])}'


def read_stage_document(config_path):
    if not config_path.is_file() or not 0 < config_path.stat().st_size <= 1024 * 1024:
        raise ValueError("invalid stage configuration file")
    value = json.loads(config_path.read_text(encoding="utf-8"))
    if (not isinstance(value, dict) or type(value.get("version")) is not int or value["version"] != 1
            or not isinstance(value.get("id"), str) or not value["id"]):
        raise ValueError("unsupported stage configuration")
    return value


def validate_skeleton_joints(joints, performer):
    if (not isinstance(joints, list) or not 2 <= len(joints) <= 512
            or any(not isinstance(joint, str) or not joint or joint != joint.strip()
                   or len(joint.encode("utf-8")) > 512 for joint in joints)
            or len(set(joints)) != len(joints)):
        raise ValueError("invalid skeleton joint selection")
    if performer["binding"] != "verifiedNativeBinding":
        raise ValueError("skeleton presentation needs a verified native binding")


def validate_configuration(value):
    if "baseConfiguration" in value or "skeletonJoints" in value:
        raise ValueError("the base of a model variant must be a stage configuration")
    scope = value["scope"]
    if scope not in ("distribution", "localResearch"):
        raise ValueError("unknown stage scope")
    presentation = value["presentation"]
    if any(type(presentation[key]) not in (int, float) for key in ("scale", "yawRadians")) or not math.isfinite(presentation["scale"]) or not 0 < presentation["scale"] <= 1 or not math.isfinite(presentation["yawRadians"]) or abs(presentation["yawRadians"]) > math.pi:
        raise ValueError("invalid presentation scale or orientation")
    performer, piano = value["performer"], value["piano"]
    bench = performer.get("seating")
    if bench is not None:
        if not isinstance(bench, dict) or any(type(bench.get(key)) not in (int, float)
                or not lower <= bench[key] <= upper or int(bench[key]) != bench[key]
                for key, lower, upper in (("depthOffsetMM", -250, 250), ("seatHeightMM", 350, 600))):
            raise ValueError("invalid piano bench depth or seat height")
    if performer["binding"] not in ("staticPreview", "verifiedNativeBinding") or type(performer["jointCount"]) is not int or performer["jointCount"] < 0:
        raise ValueError("invalid performer binding")
    if performer["binding"] == "verifiedNativeBinding" and (performer["jointCount"] == 0
            or not performer.get("nativeImportContract") or not (performer.get("rig") or performer.get("calibration"))):
        raise ValueError("verified binding needs rig or calibration, and a native contract")
    if performer["binding"] == "staticPreview" and performer.get("nativeImportContract"):
        raise ValueError("static preview cannot declare a verified native contract")
    if "skeletonJoints" in presentation:
        validate_skeleton_joints(presentation["skeletonJoints"], performer)
    if value.get("researchMotions"):
        raise ValueError("stage profiles select physical assets only; import actions at runtime")
    if not performer["title"]:
        raise ValueError("missing performer title")
    for owner in (performer, piano):
        if not owner["id"] or not owner["license"] or not owner["model"]["file"].endswith(".usdz"):
            raise ValueError("incomplete asset provenance")
        source_hash = owner["sourceSHA256"]
        if len(source_hash) != 64 or any(c not in "0123456789abcdef" for c in source_hash):
            raise ValueError("invalid source asset identity")
    return value


def read_configuration(config_path):
    return validate_configuration(read_stage_document(config_path))


def stage_references(value):
    return [(reference, relative, limit) for owner, key, relative, limit in ASSET_LOCATIONS
            if (reference := value[owner].get(key))]


def read_model_list(model_list_path, root):
    if not model_list_path.is_file() or not 0 < model_list_path.stat().st_size <= 1 << 20:
        raise ValueError("invalid Mac model list file")
    selection = json.loads(model_list_path.read_text(encoding="utf-8"))
    if (not isinstance(selection, dict) or type(selection.get("version")) is not int
            or selection["version"] != 1 or not isinstance(selection.get("configurations"), list)):
        raise ValueError("invalid Mac model list")
    return [read_listed_model(name, root) for name in selection["configurations"]]


def read_listed_model(name, root):
    value = read_stage_document(asset_file(name, root, 1 << 20))
    if "baseConfiguration" not in value and "skeletonJoints" not in value:
        return [name], validate_configuration(value)
    if (set(value) != {"version", "id", "title", "baseConfiguration", "skeletonJoints"}
            or not isinstance(value["title"], str) or not value["title"].strip()):
        raise ValueError("invalid skeleton model variant")
    base_name = value["baseConfiguration"]
    base = read_configuration(asset_file(base_name, root, 1 << 20))
    validate_skeleton_joints(value["skeletonJoints"], base["performer"])
    base["id"] = value["id"]
    base["performer"].update(id=value["id"], title=value["title"])
    base["presentation"]["skeletonJoints"] = value["skeletonJoints"]
    return [name, base_name], base


def write_inputs(path, names):
    if any(any(character in name for character in "\n\r$") for name in names):
        raise ValueError("resource path cannot be represented in an Xcode file list")
    result = Path(str(path) + ".inputs.xcfilelist")
    content = "# Generated by install-recital-stage.py --write-xcode-inputs\n" + "".join(
        "$(R1_STAGE_ASSET_ROOT)/" + name + "\n" for name in dict.fromkeys(names))
    if not result.exists() or result.read_text(encoding="utf-8") != content:
        result.write_text(content, encoding="utf-8")
    return result


def write_input_file_list(configuration_path, asset_root=None):
    """Declare the selected files before Xcode constructs its script sandbox."""
    value = read_configuration(configuration_path)
    root = (asset_root or Path(__file__).resolve().parents[2]).resolve(strict=True)
    references = stage_references(value)
    for reference, _, limit in references:
        source_file(reference, root, limit)
    return write_inputs(configuration_path, [reference["file"] for reference, _, _ in references])


def write_model_input_file_list(model_list_path, root):
    root = root.resolve(strict=True)
    names = []
    for configurations, value in read_model_list(model_list_path, root):
        names.extend(configurations)
        for reference, _, limit in stage_references(value):
            source_file(reference, root, limit)
            names.append(reference["file"])
    return write_inputs(model_list_path, names)


def checked_stage(value, root):
    return [(source_file(reference, root, limit), reference, relative)
            for reference, relative, limit in stage_references(value)]


def write_stage(output, value, checked):
    output.mkdir(parents=True)
    for source, reference, relative in checked:
        destination = output / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, destination)
        reference["file"] = relative
    (output / "configuration.json").write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def install(source_root, resources_root, selection=None, asset_root=None, model_list=None, temporary_root=None):
    source_root = source_root.resolve(strict=True)
    root = (asset_root or source_root).resolve(strict=True)
    default = source_root / "Resources/Performer/LinQiu/stage.json"
    config_path = Path(selection).resolve(strict=True) if selection else default
    value = read_configuration(config_path)
    performer, piano = value["performer"], value["piano"]
    checked = checked_stage(value, root)
    alternates = {}
    if model_list is not None:
        def piano_identity(configuration):
            selected = configuration["piano"]
            return selected["model"]["sha256"], selected["geometry"]["sha256"], selected["sourceSHA256"]

        for _, alternate in read_model_list(model_list, root):
            model_id = alternate["performer"]["id"]
            if not isinstance(model_id, str) or not re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", model_id):
                raise ValueError("invalid Mac model ID")
            if model_id == performer["id"] or model_id in alternates:
                raise ValueError(f"duplicate Mac model ID: {model_id}")
            if piano_identity(alternate) != piano_identity(value):
                raise ValueError(f"Mac model must use the same piano: {model_id}")
            alternates[model_id] = (alternate, checked_stage(alternate, root))
    resources_root = resources_root.resolve()
    if not any(path.suffix == ".app" for path in (resources_root, *resources_root.parents)) or resources_root.is_relative_to(source_root / "Resources"):
        raise ValueError("destination must be a built App resource directory, outside source resources")
    resources_root.mkdir(parents=True, exist_ok=True)
    output = resources_root / "R1Stage.bundle"
    if output.is_symlink():
        raise ValueError("stage output must not be a symbolic link")
    if output.exists() and not output.is_dir():
        raise ValueError("unexpected stage output")
    with tempfile.TemporaryDirectory(dir=temporary_root or resources_root) as scratch:
        prepared = Path(scratch) / output.name
        write_stage(prepared, value, checked)
        for model_id, (alternate, references) in alternates.items():
            write_stage(prepared / "Alternates" / model_id, alternate, references)
        previous = Path(scratch) / "previous"
        if output.exists():
            output.rename(previous)
        try:
            prepared.rename(output)
        except OSError:
            if previous.exists():
                previous.rename(output)
            raise
    print(json.dumps({"id": value["id"], "scope": value["scope"],
                      "performerSHA256": performer["model"]["sha256"],
                      "pianoSHA256": piano["model"]["sha256"], "files": len(checked), "models": list(alternates)}, ensure_ascii=False))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", required=True, type=Path)
    parser.add_argument("--resources-root", type=Path)
    parser.add_argument("--stage-configuration", type=Path)
    parser.add_argument("--asset-root", type=Path)
    parser.add_argument("--model-list", type=Path)
    parser.add_argument("--temporary-root", type=Path)
    parser.add_argument("--write-xcode-inputs", action="store_true")
    args = parser.parse_args()
    selection = args.stage_configuration or (Path(os.environ["R1_STAGE_CONFIGURATION"]) if os.environ.get("R1_STAGE_CONFIGURATION") else None)
    asset_root = args.asset_root or (Path(os.environ["R1_STAGE_ASSET_ROOT"]) if os.environ.get("R1_STAGE_ASSET_ROOT") else None)
    if args.write_xcode_inputs:
        if args.model_list:
            print(write_model_input_file_list(args.model_list, asset_root or args.source_root))
        else:
            print(write_input_file_list(selection or args.source_root / "Resources/Performer/LinQiu/stage.json", asset_root or args.source_root))
    else:
        if not args.resources_root:
            parser.error("--resources-root is required when installing App resources")
        install(args.source_root, args.resources_root, selection, asset_root, args.model_list, args.temporary_root)


if __name__ == "__main__":
    main()

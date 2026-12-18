#!/usr/bin/env python3
"""Stage one reviewed recital configuration into an App's owned resource directory."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import shutil


MOTION_INTERPOLATION = "anatomical-parent-offset/slerp-anatomical-local-rotation/linear-morph"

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


def source_file(reference, root, limit):
    name = reference["file"]
    expected = reference["sha256"]
    if not isinstance(name, str) or not name or name.startswith("/") or "\\" in name or ":" in name or any(part in ("", ".", "..") for part in name.split("/")):
        raise ValueError("invalid resource path")
    path = (root / name).resolve(strict=True)
    if not path.is_relative_to(root) or not path.is_file() or not 0 < path.stat().st_size <= limit:
        raise ValueError("resource escapes its root, is empty, or exceeds its size limit")
    if digest(path) != expected:
        raise ValueError(f"resource SHA-256 mismatch: {name}")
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


def read_configuration(config_path, allow_research):
    if not config_path.is_file() or not 0 < config_path.stat().st_size <= 1024 * 1024:
        raise ValueError("invalid stage configuration file")
    value = json.loads(config_path.read_text(encoding="utf-8"))
    if type(value["version"]) is not int or value["version"] != 1 or not value["id"]:
        raise ValueError("unsupported stage configuration")
    scope = value["scope"]
    if scope not in ("distribution", "localResearch") or (not allow_research and scope != "distribution"):
        raise ValueError("local research assets cannot enter Release")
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
    if performer["binding"] == "verifiedNativeBinding" and (performer["jointCount"] == 0 or not performer.get("rig") or not performer.get("nativeImportContract")):
        raise ValueError("verified binding needs independent rig and native contract")
    if performer["binding"] == "staticPreview" and performer.get("nativeImportContract"):
        raise ValueError("static preview cannot declare a verified native contract")
    if value.get("researchMotions"):
        raise ValueError("source stage profiles select physical assets only; register motion versions under the corresponding music directory")
    if not performer["title"]:
        raise ValueError("missing performer title")
    for owner in (performer, piano):
        if not owner["id"] or not owner["license"] or not owner["model"]["file"].endswith(".usdz"):
            raise ValueError("incomplete asset provenance")
        source_hash = owner["sourceSHA256"]
        if len(source_hash) != 64 or any(c not in "0123456789abcdef" for c in source_hash):
            raise ValueError("invalid source asset identity")
    return value


def stage_references(value):
    return [(reference, relative, limit) for owner, key, relative, limit in ASSET_LOCATIONS
            if (reference := value[owner].get(key))]


def valid_id(value):
    return isinstance(value, str) and bool(value) and all(c in "abcdefghijklmnopqrstuvwxyz0123456789-" for c in value)


def registered_motion_files(music_root):
    candidates = []
    for motion in music_root.glob("*/motions/*/motion.json"):
        candidates.append((motion, motion.parent.parent.parent, motion.parent.name))
    for motion in music_root.glob("*/recital/*-motion.json"):
        candidates.append((motion, motion.parent.parent, motion.name.removesuffix("-motion.json")))
    seen = set()
    for motion, folder, identifier in sorted(candidates):
        if not valid_id(identifier) or not motion.resolve(strict=True).is_relative_to(folder.resolve()):
            raise ValueError("invalid motion location")
        scores = sorted(folder.glob("*.musicxml"))
        slug = folder.name if valid_id(folder.name) else hashlib.sha256(folder.name.encode()).hexdigest()[:16]
        candidate_id = slug + "--" + identifier
        if candidate_id in seen:
            raise ValueError("duplicate motion version")
        seen.add(candidate_id)
        yield motion, scores, candidate_id


def touch_file(motion):
    name = motion.name.removesuffix("motion.json") + "touches.json"
    path = motion.with_name(name)
    if path.is_symlink():
        raise ValueError("invalid touch track location")
    return path if path.is_file() else None


def motion_metadata(path, scores, *, expected_physical=None):
    """The trajectory itself owns its title and binding; no sidecar manifest."""
    if not 0 < path.stat().st_size <= 64 << 20:
        raise ValueError("invalid motion file size")
    data = path.read_bytes()
    document = json.loads(data)
    if document["version"] != 1 or document["kind"] != "research-local-trs/v1" or not document["title"].strip():
        raise ValueError("invalid research motion format")
    identities = document["identities"]
    if expected_physical is not None and identities["physicalConfiguration"] != expected_physical:
        return None
    if document.get("interpolation") != MOTION_INTERPOLATION:
        raise ValueError("unsupported research motion interpolation")
    if not any(identities["score"] == digest(score) for score in scores):
        raise ValueError("motion belongs to another score or edition")
    return {"title": document["title"], "identities": identities,
            "motion": {"file": "motion.json", "sha256": hashlib.sha256(data).hexdigest()}}


def discover_research_motions(music_root, stage):
    selected = []
    physical = physical_identity(stage)
    for motion, scores, candidate_id in registered_motion_files(music_root):
        candidate = motion_metadata(motion, scores, expected_physical=physical)
        if candidate is None:
            continue
        candidate["id"] = candidate_id
        touches = touch_file(motion)
        if touches:
            if not 0 < touches.stat().st_size <= 16 << 20:
                raise ValueError("invalid touch track size")
            data = touches.read_bytes()
            track = json.loads(data)
            if (track["version"] == 1 and track["motionSHA256"] == candidate["motion"]["sha256"]
                    and track["identities"] == candidate["identities"]):
                candidate["touches"] = {"file": touches.name, "sha256": hashlib.sha256(data).hexdigest()}
            else:
                print("Skipping stale touch track:", candidate_id)
        selected.append((motion, candidate))
    if selected and stage["performer"]["binding"] != "verifiedNativeBinding":
        raise ValueError("research motions require a verified native binding")
    return selected


def write_input_file_list(configuration_path, asset_root=None):
    """Declare the selected files before Xcode constructs its script sandbox."""
    value = read_configuration(configuration_path, allow_research=True)
    root = (asset_root or Path(__file__).resolve().parents[2]).resolve(strict=True)
    references = stage_references(value)
    for reference, _, limit in references:
        source_file(reference, root, limit)
        if any(character in reference["file"] for character in "\n\r$"):
            raise ValueError("resource path cannot be represented in an Xcode file list")
    result = Path(str(configuration_path) + ".inputs.xcfilelist")
    content = "# Generated by install-recital-stage.py --write-xcode-inputs\n" + "".join(
        "$(R1_STAGE_ASSET_ROOT)/" + reference["file"] + "\n" for reference, _, _ in references)
    if not result.exists() or result.read_text(encoding="utf-8") != content:
        result.write_text(content, encoding="utf-8")
    return result


def install(source_root, resources_root, configuration, selection=None, asset_root=None):
    source_root = source_root.resolve(strict=True)
    root = (asset_root or source_root).resolve(strict=True)
    default = source_root / "Tools/Build/stage-rain-v4.json"
    config_path = Path(selection).resolve(strict=True) if selection else default
    if configuration != "Debug" and config_path != default.resolve(strict=True):
        raise ValueError("Release accepts only the repository's reviewed default stage configuration")
    value = read_configuration(config_path, allow_research=configuration == "Debug")
    performer, piano = value["performer"], value["piano"]
    staged = value
    references = stage_references(staged)
    checked = [(source_file(reference, root, limit), reference, relative) for reference, relative, limit in references]
    motions = discover_research_motions(source_root / "Resources/Music", value) if configuration == "Debug" else []
    if motions:
        staged["scope"] = "localResearch"
        staged["researchMotions"] = [candidate for _, candidate in motions]
        for source, candidate in motions:
            checked.append((source, candidate["motion"], "Motion/" + candidate["id"] + ".json"))
            if touches := candidate.get("touches"):
                checked.append((source.with_name(touches["file"]), touches, "Touches/" + candidate["id"] + ".json"))
    resources_root = resources_root.resolve()
    if not any(path.suffix == ".app" for path in (resources_root, *resources_root.parents)) or resources_root.is_relative_to(source_root / "Resources"):
        raise ValueError("destination must be a built App resource directory, outside source resources")
    resources_root.mkdir(parents=True, exist_ok=True)
    output = resources_root / "R1Stage.bundle"
    if output.is_symlink():
        raise ValueError("stage output must not be a symbolic link")
    # This is a rebuildable product, not user data. Validate every source before
    # replacing only the declared build output; Xcode signs it after this phase.
    if output.exists():
        if output.resolve().parent != resources_root or not output.is_dir():
            raise ValueError("unexpected stage output")
        shutil.rmtree(output)
    output.mkdir()
    for source, target, relative in checked:
        destination = output / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, destination)
        target["file"] = relative
    (output / "configuration.json").write_text(json.dumps(staged, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"id": value["id"], "scope": staged["scope"], "configuration": configuration,
                      "performerSHA256": performer["model"]["sha256"],
                      "pianoSHA256": piano["model"]["sha256"], "files": len(checked)}, ensure_ascii=False))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", required=True, type=Path)
    parser.add_argument("--resources-root", type=Path)
    parser.add_argument("--configuration", required=True, choices=("Debug", "Release"))
    parser.add_argument("--stage-configuration", type=Path)
    parser.add_argument("--asset-root", type=Path)
    parser.add_argument("--write-xcode-inputs", action="store_true")
    args = parser.parse_args()
    selection = args.stage_configuration or (Path(os.environ["R1_STAGE_CONFIGURATION"]) if os.environ.get("R1_STAGE_CONFIGURATION") else None)
    asset_root = args.asset_root or (Path(os.environ["R1_STAGE_ASSET_ROOT"]) if os.environ.get("R1_STAGE_ASSET_ROOT") else None)
    if args.write_xcode_inputs:
        print(write_input_file_list(selection or args.source_root / "Tools/Build/stage-rain-v4.json", asset_root or args.source_root))
    else:
        if not args.resources_root:
            parser.error("--resources-root is required when installing App resources")
        install(args.source_root, args.resources_root, args.configuration, selection, asset_root)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Freeze an existing measured bone candidate as an explicitly bounded research clip.

This is an offline recovery adapter, not an animation solver. It preserves source
knots and rotations, the selected asset contract's rest translations/scales, and
the independently captured authored morph defaults. No missing interval is filled.
A declared calibration requires the same calibrationSHA256 in the original source;
an unrecorded calibration is never attributed to an existing candidate.
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import math
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("recital_stage_installer", ROOT / "scripts/install-recital-stage.py")
stage_installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stage_installer)


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def read_json(path: Path) -> dict:
    return json.loads(path.read_bytes())


def checked_file(root: Path, reference: dict) -> Path:
    relative = Path(reference["file"])
    if relative.is_absolute() or any(part in (".", "..") for part in relative.parts):
        raise ValueError("Asset reference must stay within the explicit root")
    path = (root / relative).resolve()
    if not path.is_relative_to(root.resolve()):
        raise ValueError("Asset reference escaped its root")
    if digest(path.read_bytes()) != reference["sha256"]:
        raise ValueError(f"Asset identity differs: {relative}")
    return path


def prepare(args: argparse.Namespace) -> dict:
    configuration = stage_installer.read_configuration(args.configuration, allow_research=True)
    if configuration["scope"] != "localResearch":
        raise ValueError("A research motion requires an explicit localResearch profile")
    performer, piano = configuration["performer"], configuration["piano"]
    for reference in [performer["model"], performer.get("rig"), performer.get("calibration"),
                      performer["nativeImportContract"], piano["model"], piano["geometry"]]:
        if reference:
            checked_file(args.asset_root, reference)
    contract = read_json(checked_file(args.asset_root, performer["nativeImportContract"]))
    source_bytes = args.source.read_bytes()
    source = json.loads(source_bytes)
    if source.get("calibrationSHA256") != (performer.get("calibration") or {}).get("sha256"):
        raise ValueError("Calibration is absent or different in the original source; do not invent its provenance")
    manifest = read_json(args.manifest)
    for field in ("score", "plan", "performance", "keyboard"):
        checked_file(args.manifest.parent, manifest[field])
    expected = {
        "performerSHA256": performer["model"]["sha256"],
        "pianoSHA256": piano["model"]["sha256"],
        "geometrySHA256": piano["geometry"]["sha256"],
        "performanceSHA256": manifest["performance"]["sha256"],
        "planSHA256": manifest["plan"]["sha256"],
    }
    if source["version"] != 1 or any(source.get(key) != value for key, value in expected.items()):
        raise ValueError("Frozen source belongs to different music or assets; hashes cannot be retargeted")
    times = source["times"]
    joints = contract["sourceJoints"]
    joint_count = len(joints)
    if source["jointNames"] != [joint["name"] for joint in joints]:
        raise ValueError("Frozen source joint order differs from the native import contract")
    if (len(source["pelvis"]) != len(times) * 3
            or len(source["rotations"]) != len(times) * joint_count * 4
            or not all(math.isfinite(t) for t in times)
            or any(a >= b for a, b in zip(times, times[1:]))):
        raise ValueError("Malformed source frame arrays")
    indexes = [index for index, time in enumerate(times) if args.start <= time <= args.end]
    if len(indexes) < 2 or times[indexes[0]] != args.start or times[indexes[-1]] != args.end:
        raise ValueError("Choose exact existing boundary knots; this adapter does not invent endpoint poses")
    root = next(index for index, joint in enumerate(joints)
                if joint["name"] == "pelvis" and joint.get("parent") is None)
    binding_joints = [{
        "name": joint["name"], "parent": joint.get("parent"),
        "rest": {"position": joint["translation"], "rotation": joint["rotation"], "scale": joint["scale"]},
    } for joint in joints]
    morph_bindings, defaults = [], []
    for mesh in contract["sourceMeshes"]:
        channels = mesh["morphChannels"]
        if not channels:
            continue
        matches = [group for model in contract["models"] for group in model["groups"]
                   if group["id"].startswith(mesh["nativeID"] + "/")
                   and set(group["names"]) == {channel["nativeName"] for channel in channels}]
        if len(matches) != 1:
            raise ValueError("Authored morph defaults are absent or ambiguous")
        values = dict(zip(matches[0]["names"], matches[0]["weights"], strict=True))
        defaults.append([values[channel["nativeName"]] for channel in channels])
        morph_bindings.append({"mesh": mesh["name"], "source": mesh["source"],
                               "names": [channel["name"] for channel in channels]})
    frames = []
    for index in indexes:
        transforms = []
        for joint_index, joint in enumerate(joints):
            offset = (index * joint_count + joint_index) * 4
            rotation = source["rotations"][offset:offset + 4]
            if not all(math.isfinite(value) for value in rotation) or abs(sum(v*v for v in rotation) - 1) > 0.0001:
                raise ValueError("Invalid source rotation")
            position = source["pelvis"][index*3:index*3+3] if joint_index == root else joint["translation"]
            transforms.append({"position": position, "rotation": rotation, "scale": joint["scale"]})
        frames.append({"time": times[index], "joints": transforms, "morphs": defaults})
    result = {
        "version": 1, "kind": "research-local-trs/v1", "title": args.title,
        "identities": {
            "score": manifest["score"]["sha256"], "plan": manifest["plan"]["sha256"],
            "performance": manifest["performance"]["sha256"],
            "physicalConfiguration": stage_installer.physical_identity(configuration),
        },
        "provenance": {
            "sourceMotionSHA256": digest(source_bytes),
            "method": "Existing source local bone rotations and pelvis samples; exact source knots only",
            "morphs": "Authored default weights from the independently captured native import contract; no dynamic morph evidence",
            "limitations": [
                "Research excerpt only; no complete skin-contact, collision, foot-pedal or artistic-quality acceptance",
                "Only source knots in the selected interval are included; no poses outside this interval are synthesized",
                "Playback stops at the excerpt boundary; source piano and pedal state is preserved without inventing a musical release",
            ],
        },
        "maximumFrameInterval": max(b["time"] - a["time"] for a, b in zip(frames, frames[1:])) + 1e-9,
        "binding": {"joints": binding_joints, "morphs": morph_bindings}, "frames": frames,
    }
    encoded = (json.dumps(result, ensure_ascii=False, separators=(",", ":"), allow_nan=False) + "\n").encode()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(encoded)
    if args.write_reference:
        configuration["researchMotion"] = {
            "file": args.output.resolve().relative_to(args.asset_root.resolve()).as_posix(),
            "sha256": digest(encoded),
        }
        args.configuration.write_text(json.dumps(configuration, ensure_ascii=False, indent=2) + "\n")
        stage_installer.write_input_file_list(args.configuration, args.asset_root)
    return {"sourceSHA256": digest(source_bytes), "outputSHA256": digest(encoded),
            "frames": len(frames), "joints": joint_count, "morphRows": len(defaults),
            "window": [args.start, args.end], "bytes": len(encoded)}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--configuration", type=Path, required=True)
    parser.add_argument("--asset-root", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--start", type=float, required=True)
    parser.add_argument("--end", type=float, required=True)
    parser.add_argument("--title", default="局部骨骼动作样例")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--write-reference", action="store_true",
                        help="Update this local profile's researchMotion file/hash after generation")
    args = parser.parse_args()
    print(json.dumps(prepare(args), ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()

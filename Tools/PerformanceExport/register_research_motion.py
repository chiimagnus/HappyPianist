#!/usr/bin/env python3
"""Register an actual research-local-trs/v1 file in its source music directory."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("stage_installer", ROOT / "scripts/install-recital-stage.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


def register(path: Path) -> Path:
    path = path.resolve(strict=True)
    folder = path.parent
    identifier = folder.name
    music_root = ROOT / "Resources/Music"
    scores = {directory: score for directory, score in installer.music_folders(music_root)}
    score = scores.get(folder.parent.parent)
    if (path.name != "motion.json" or folder.parent.name != "motions"
            or score is None or not installer.valid_id(identifier)):
        raise ValueError("use Resources/Music/<music-directory>/motions/<version>/motion.json")
    if not 0 < path.stat().st_size <= 64 << 20:
        raise ValueError("invalid motion file size")
    data = path.read_bytes()
    motion = json.loads(data)
    if motion["version"] != 1 or motion["kind"] != "research-local-trs/v1" or not motion["title"].strip():
        raise ValueError("invalid research motion format")
    identities = motion["identities"]
    if identities["score"] != score["sourceSHA256"]:
        raise ValueError("motion belongs to another score")
    for key in ("score", "plan", "performance"):
        if len(identities[key]) != 64 or any(c not in "0123456789abcdef" for c in identities[key]):
            raise ValueError("invalid music identity")
    if not identities["physicalConfiguration"]:
        raise ValueError("missing physical configuration identity")
    manifest = {"id": identifier, "title": motion["title"], "identities": identities,
                "motion": {"file": "motion.json", "sha256": hashlib.sha256(data).hexdigest()}}
    target = folder / "manifest.json"
    target.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    refresh_filelists()
    return target


def refresh_filelists() -> None:
    # The Xcode script sandbox requires the individual registered files.
    inputs, outputs = [], []
    for manifest, _, candidate_id in installer.registered_motion_manifests(ROOT / "Resources/Music"):
        motion = manifest.parent / "motion.json"
        if not motion.is_file():
            raise ValueError("missing registered motion: " + str(motion))
        for path in (manifest, motion):
            relative = path.relative_to(ROOT.resolve()).as_posix()
            if any(c in relative for c in "\n\r$"):
                raise ValueError("invalid Xcode input path")
            inputs.append("$(SRCROOT)/" + relative)
        outputs.append("$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/R1Stage.bundle/Motion/" + candidate_id + ".json")
    scripts = ROOT / "scripts"
    (scripts / "recital-motions.local.inputs.xcfilelist").write_text("\n".join(inputs) + "\n")
    (scripts / "recital-motions.local.outputs.xcfilelist").write_text("\n".join(outputs) + "\n")
    (scripts / "recital-motions.local.xcconfig").write_text(
        "R1_RESEARCH_MOTION_INPUTS = $(SRCROOT)/scripts/recital-motions.local.inputs.xcfilelist\n"
        "R1_RESEARCH_MOTION_OUTPUTS = $(SRCROOT)/scripts/recital-motions.local.outputs.xcfilelist\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("motion", type=Path, nargs="?", help="Omit to refresh lists after removing a candidate")
    args = parser.parse_args()
    if args.motion:
        print(register(args.motion))
    else:
        refresh_filelists()

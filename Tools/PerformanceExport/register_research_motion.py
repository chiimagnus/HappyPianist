#!/usr/bin/env python3
"""Register an actual research-local-trs/v1 file in its source music directory."""
import argparse
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("stage_installer", ROOT / "Tools/Build/install-recital-stage.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


def register(path: Path) -> Path:
    path = path.resolve(strict=True)
    music = ROOT / "Resources/Music"
    for motion, scores, _ in installer.registered_motion_files(music):
        if motion.resolve() == path:
            installer.motion_metadata(path, scores)
            refresh_filelists()
            return path
    raise ValueError("use Resources/Music/<music-directory>/recital/<version>-motion.json or motions/<version>/motion.json")


def refresh_filelists() -> None:
    # Xcode needs the exact input/output paths before constructing its sandbox.
    inputs, outputs = set(), set()
    music = ROOT / "Resources/Music"
    inputs.update("$(SRCROOT)/" + p.relative_to(ROOT).as_posix() for p in music.iterdir() if p.is_dir())
    for motion, scores, candidate_id in installer.registered_motion_files(music):
        touches = installer.touch_file(motion)
        paths = [motion, motion.parent, motion.parent.parent, *scores]
        if touches:
            paths.append(touches)
            outputs.add("$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/R1Stage.bundle/Touches/" + candidate_id + ".json")
        for path in paths:
            relative = path.resolve().relative_to(ROOT.resolve()).as_posix()
            if any(c in relative for c in "\n\r$"):
                raise ValueError("invalid Xcode input path")
            inputs.add("$(SRCROOT)/" + relative)
        outputs.add("$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/R1Stage.bundle/Motion/" + candidate_id + ".json")
    scripts = ROOT / "Tools/Build"
    (scripts / "recital-motions.local.inputs.xcfilelist").write_text("\n".join(sorted(inputs)) + "\n")
    (scripts / "recital-motions.local.outputs.xcfilelist").write_text("\n".join(sorted(outputs)) + "\n")
    (scripts / "recital-motions.local.xcconfig").write_text(
        "R1_RESEARCH_MOTION_INPUTS = $(SRCROOT)/Tools/Build/recital-motions.local.inputs.xcfilelist\n"
        "R1_RESEARCH_MOTION_OUTPUTS = $(SRCROOT)/Tools/Build/recital-motions.local.outputs.xcfilelist\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("motion", type=Path, nargs="?", help="Omit to refresh lists after removing a candidate")
    args = parser.parse_args()
    if args.motion:
        print(register(args.motion))
    else:
        refresh_filelists()

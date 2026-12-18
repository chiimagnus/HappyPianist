#!/usr/bin/env python3
"""Add a verified Study catalog to a disposable copy of the Mac Release app."""
import argparse
import filecmp
import json
from pathlib import Path
import plistlib
import runpy
import shutil
import subprocess
import tempfile

BUNDLE_ID = "com.chiimagnus.HappyPianistMac"
ARCHIVES = "R1Recitals.bundle"
STAGE = "R1Stage.bundle"
VARIANTS = "MacRecitalVariants.json"


def read(path):
    return json.loads(path.read_bytes())


def check(*cmd, **kwargs):
    return subprocess.run(cmd, check=True, **kwargs)


def add_study(release, study, destination):
    release, study = release.resolve(strict=True), study.resolve(strict=True)
    if destination.suffix != ".app" or destination.exists():
        raise ValueError("Use a new staging .app as the destination")
    for app in (release, study):
        check("/usr/bin/codesign", "--verify", "--strict", "--deep", str(app))
    with (release / "Contents/Info.plist").open("rb") as f:
        if plistlib.load(f)["CFBundleIdentifier"] != BUNDLE_ID:
            raise ValueError("Input is not the HappyPianistMac product")
    release_resources = release / "Contents/Resources"
    study_resources = study / "Contents/Resources"
    public = read(release_resources / STAGE / "configuration.json")
    local = read(study_resources / STAGE / "configuration.json")
    performer = {k: v for k, v in local["performer"].items() if k not in {"nativeImportContract", "binding"}}
    if (public["scope"] != "distribution" or local["scope"] != "localResearch"
            or any(performer.get(k) != v for k, v in public["performer"].items()
                   if k not in {"nativeImportContract", "binding"})
            or any(public[k] != local[k] for k in ("piano", "presentation"))):
        raise ValueError("The research tracks were not authored on this Release stage")
    stock_catalog = read(release_resources / ARCHIVES / "catalog.json")
    study_catalog = read(study_resources / ARCHIVES / "catalog.json")
    stock_ids = {entry["id"] for entry in stock_catalog["pieces"]}
    extra = []
    for entry in study_catalog["pieces"]:
        path = Path(entry["manifest"])
        if path.is_absolute() or ".." in path.parts or path.name != "manifest.json":
            raise ValueError("Unexpected Study archive path")
        if entry["id"] in stock_ids:
            if (entry not in stock_catalog["pieces"]
                    or read(release_resources / ARCHIVES / path) != read(study_resources / ARCHIVES / path)):
                raise ValueError("Study archive does not match the Release archive: " + entry["id"])
        elif path.parts[0] == "ResearchMusic":
            extra.append(entry)
        else:
            raise ValueError("Non-release archive not scoped to ResearchMusic: " + entry["id"])
    variant_index = study_resources / VARIANTS
    variants = (read(variant_index) if variant_index.is_file()
                else read(study_resources / "MacStudyScores" / "catalog.json")["variants"])
    ids = stock_ids | {entry["id"] for entry in extra}
    if not isinstance(variants, dict) or any(
        child not in ids or not isinstance(parent, str) or parent not in ids or parent in variants
        for child, parent in variants.items()
    ):
        raise ValueError("Invalid playable Study variant grouping")
    check("/usr/bin/ditto", str(release), str(destination))
    out = destination / "Contents/Resources"
    for entry in extra:
        directory = Path(entry["manifest"]).parent
        shutil.copytree(study_resources / ARCHIVES / directory, out / ARCHIVES / directory)
    stock_catalog["pieces"].extend(extra)
    (out / ARCHIVES / "catalog.json").write_text(json.dumps(stock_catalog, ensure_ascii=False) + "\n")
    (out / VARIANTS).write_text(json.dumps(variants, ensure_ascii=False) + "\n")
    shutil.copytree(study_resources / "K.2 Scores", out / "K.2 Scores")
    reference = study_resources / "UnravelReference"
    if reference.is_dir():
        installer = runpy.run_path(str(Path(__file__).with_name("install-recital-stage.py")))
        if read(reference / "motion.json")["identities"]["physicalConfiguration"] == installer["physical_identity"](local):
            shutil.copytree(reference, out / reference.name)
        else:
            print("Skipping Unravel reference: motion was authored on another stage")
    for folder in ("Contracts", "Motion"):
        source = study_resources / STAGE / folder
        if folder == "Contracts" or source.is_dir():
            shutil.copytree(source, out / STAGE / folder)
    for path in (study_resources / STAGE).rglob("*"):
        relative = path.relative_to(study_resources / STAGE)
        if path.is_file() and relative.parts[0] in {"Models", "Calibration", "Piano"}:
            if not filecmp.cmp(path, out / STAGE / relative, shallow=False):
                raise ValueError("Release stage bytes differ: " + str(relative))
    shutil.copyfile(study_resources / STAGE / "configuration.json", out / STAGE / "configuration.json")
    entitlements = check("/usr/bin/codesign", "-d", "--entitlements", ":-", str(release),
                         stdout=subprocess.PIPE).stdout
    with tempfile.NamedTemporaryFile() as file:
        file.write(entitlements)
        file.flush()
        check("/usr/bin/codesign", "--force", "--sign", "-", "--entitlements", file.name, str(destination))
    check("/usr/bin/codesign", "--verify", "--strict", "--deep", str(destination))
    print(f"Mac local Release: {len(stock_catalog['pieces'])} playable archives, "
          f"{len(local.get('researchMotions', []))} research motion tracks")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("release", type=Path)
    parser.add_argument("study", type=Path)
    parser.add_argument("destination", type=Path)
    add_study(**vars(parser.parse_args()))

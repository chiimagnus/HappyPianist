#!/usr/bin/env python3
"""Assemble the App's recital bundle from canonical music and reviewed plans."""
from pathlib import Path
import argparse
import hashlib
import json
import shutil


REGISTRY = Path("Resources/Music/recitals.json")
MUSIC = REGISTRY.parent
GEOMETRY = Path("Resources/Piano/piano-geometry.json")
APP = Path("Resources/App")
BUNDLE = Path("R1Recitals.bundle")
PUBLIC = APP / BUNDLE
RESEARCH = APP / "R1ResearchRecitals.bundle"
SCRIPT = Path("scripts/install-research-recitals.py")


def contained(root, relative):
    path = root / relative
    if Path(relative).is_absolute() or not path.resolve().is_relative_to(root.resolve()):
        raise ValueError("Resource path escapes its root: " + str(relative))
    return path


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def assembly(bundles, registry, configuration):
    """One mapping drives both copying and the Xcode sandbox file lists."""
    files = [(PUBLIC / "ATTRIBUTION.md", BUNDLE / "ATTRIBUTION.md", None)]
    inputs = {SCRIPT, REGISTRY}
    pieces = []
    for distribution, directory in (("release", PUBLIC), ("debug", RESEARCH)):
        if distribution == "debug" and configuration != "Debug":
            continue
        rows = {row["archive"]: row for row in registry["scores"]
                if row["distribution"] == distribution and row.get("archive")}
        root = bundles / directory.name
        inputs.add(directory / "catalog.json")
        entries = read_json(root / "catalog.json")["pieces"]
        if set(rows) != {entry["manifest"] for entry in entries}:
            raise ValueError("Music registry and recital catalog differ")
        for entry in entries:
            relative = Path(entry["manifest"])
            manifest = read_json(contained(root, relative))
            if manifest["version"] != 3 or manifest["id"] != entry["id"]:
                raise ValueError("Catalog/manifest identity mismatch")
            row = rows[entry["manifest"]]
            files.append((directory / relative, BUNDLE / relative, None))
            for key in ("score", "performance", "plan", "keyboard"):
                reference = manifest[key]
                name = reference["file"]
                if Path(name).name != name:
                    raise ValueError("Archive resources must have a local filename")
                source = (MUSIC / row["source"] if key == "score" else GEOMETRY
                          if key == "keyboard" else directory / relative.parent / name)
                files.append((source, BUNDLE / relative.parent / name, reference["sha256"]))
            pieces.append(entry)
    if len({entry["id"] for entry in pieces}) != len(pieces):
        raise ValueError("Duplicate public/research recital identity")
    for row in registry["scores"]:
        if configuration == "Debug" and row["distribution"] == "debug":
            files.append((MUSIC / row["source"], Path("SeedScores") / row["source"], None))
    if len({target for _, target, _ in files}) != len(files):
        raise ValueError("Duplicate recital output path")
    inputs.update(source for source, _, _ in files)
    return files, {"version": 1, "pieces": pieces}, inputs


def write_build_file_lists(bundles, registry, destination):
    destination.mkdir(parents=True, exist_ok=True)
    outputs = {BUNDLE / "catalog.json", Path("SeedScores")}
    for configuration in ("Debug", "Release"):
        files, _, inputs = assembly(bundles, registry, configuration)
        outputs.update(target for _, target, _ in files)
        (destination / f"recital-music-{configuration}.inputs.xcfilelist").write_text(
            "".join("$(SRCROOT)/" + path.as_posix() + "\n" for path in sorted(inputs)))
    outputs.update(parent for path in tuple(outputs) for parent in path.parents if parent != Path("."))
    prefix = "$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/"
    (destination / "recital-music.outputs.xcfilelist").write_text(
        "".join(prefix + path.as_posix() + "\n" for path in sorted(outputs)))


def install(source_root, resources_root, configuration):
    source_root, resources_root = source_root.resolve(), resources_root.resolve()
    if not any(path.suffix == ".app" for path in (resources_root, *resources_root.parents)) or resources_root.is_relative_to(source_root / "Resources"):
        raise ValueError("Destination must be a built .app resource directory")
    registry = read_json(source_root / REGISTRY)
    files, catalog, _ = assembly(source_root / APP, registry, configuration)
    # Check each actual source once, including the one shared keyboard geometry.
    # The native loader checks semantic plan and performance correspondence.
    hashes = {}
    prepared = []
    for source, target, expected in files:
        path = contained(source_root, source)
        if not path.is_file():
            raise FileNotFoundError(path)
        if expected is not None:
            if path not in hashes:
                hashes[path] = hashlib.sha256(path.read_bytes()).hexdigest()
            if hashes[path] != expected:
                raise ValueError("Recital input differs from its reviewed archive: " + str(source))
        prepared.append((path, contained(resources_root, target)))
    private = [contained(resources_root, Path("SeedScores") / row["source"])
               for row in registry["scores"] if row["distribution"] == "debug"]
    output = contained(resources_root, BUNDLE)
    if output.is_symlink():
        raise ValueError("Recital bundle output must not be a symlink")
    # These are disposable build products, not user data. No pending copy tree.
    if output.exists():
        shutil.rmtree(output)
    for path, target in prepared:
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, target)
    (output / "catalog.json").write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n")
    if configuration == "Release":
        for target in private:
            target.unlink(missing_ok=True)
            if target.parent.is_dir() and not any(target.parent.iterdir()):
                target.parent.rmdir()
    print(f"{configuration}: {len(catalog['pieces'])} recital archives; "
          f"{len(private) if configuration == 'Debug' else 0} private library scores")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", required=True, type=Path)
    parser.add_argument("--resources-root", required=True, type=Path)
    parser.add_argument("--configuration", required=True, choices=("Debug", "Release"))
    args = parser.parse_args()
    install(args.source_root, args.resources_root, args.configuration)


if __name__ == "__main__":
    main()

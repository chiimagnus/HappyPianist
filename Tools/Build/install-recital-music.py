#!/usr/bin/env python3
"""Assemble recital resources from each song's actual score and reviewed plan."""
from pathlib import Path
import argparse
import hashlib
import json
import shutil


MUSIC = Path("Resources/Music")
GEOMETRY = Path("Resources/Piano/piano-geometry.json")
BUNDLE = Path("R1Recitals.bundle")
TOOLS = Path("Tools/Build")
SCRIPT = TOOLS / "install-recital-music.py"


def contained(root, relative):
    path = root / relative
    if Path(relative).is_absolute() or not path.resolve().is_relative_to(root.resolve()):
        raise ValueError("Resource path escapes its root: " + str(relative))
    return path


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def save_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def archive_sources(music_root, configuration):
    """Only an explicitly reviewed recital directory authorizes Release."""
    public = sorted(music_root.glob("*/recital/manifest.json"))
    local = sorted(music_root.glob("*/research-recital/manifest.json")) if configuration == "Debug" else []
    # Preserve the reference score's selection priority, then sort by song.
    return sorted(public, key=lambda path: (read_json(path)["archive"] != "SeedScores/R1Reference", path)) + local


def library_scores(music_root):
    for score in sorted(music_root.glob("*/*.musicxml")):
        if score.name.endswith(".original.musicxml") and score.with_name(
                score.name.removesuffix(".original.musicxml") + ".performance.musicxml").is_file():
            continue
        yield score


def assembly(source_root, configuration):
    music_root = source_root / MUSIC
    files = [(MUSIC / "ATTRIBUTION.md", BUNDLE / "ATTRIBUTION.md")]
    inputs = {SCRIPT, MUSIC}
    generated = {}
    pieces = []
    public_scores = set()
    geometry_hash = hashlib.sha256((source_root / GEOMETRY).read_bytes()).hexdigest()
    for manifest_path in archive_sources(music_root, configuration):
        relative = manifest_path.relative_to(source_root)
        spec = read_json(manifest_path)
        public = manifest_path.parent.name == "recital"
        archive = Path(spec["archive"])
        expected_root = "SeedScores" if public else "ResearchMusic"
        if len(archive.parts) < 2 or archive.parts[0] != expected_root or ".." in archive.parts:
            raise ValueError("Recital archive path does not match its publication scope")
        folder = manifest_path.parent.parent
        if Path(spec["score"]).name != spec["score"] or Path(spec["title"]).name != spec["title"]:
            raise ValueError("Recital score and title must be local names")
        score = contained(folder, spec["score"])
        source_files = {"score": score.relative_to(source_root), "keyboard": GEOMETRY,
                        "performance": relative.parent / "performance.json", "plan": relative.parent / "plan.json"}
        contents = {key: (source_root / path).read_bytes() for key, path in source_files.items() if key != "keyboard"}
        digests = {key: hashlib.sha256(data).hexdigest() for key, data in contents.items()}
        digests["keyboard"] = geometry_hash
        performance, plan = json.loads(contents["performance"]), json.loads(contents["plan"])
        facts = performance["source"]
        if configuration != "Debug" and (
                facts["jointPlanning"].get("retaining") is not None
                or plan["physicalKeyPlan"]["planning"]["configuration"].get("retaining") is not None):
            raise ValueError("Focused plan is research-only: " + str(folder))
        if (facts["sha256"] != digests["score"]
                or plan["sourceScoreIdentity"]["scoreRevision"] != digests["score"]
                or facts["nativePlanID"] != plan["id"]["rawValue"]
                or facts["jointPlanning"]["keyboardSHA256"] != geometry_hash
                or plan["physicalKeyPlan"]["planning"]["configuration"]["keyboardSHA256"] != geometry_hash):
            raise ValueError("Recital input differs from its reviewed musical facts: " + str(folder))
        if public:
            public_scores.add(source_files["score"])
        target = BUNDLE / archive
        manifest = {"version": 3, "id": performance["id"], "leadInSeconds": performance["leadInSeconds"]}
        for key, path in source_files.items():
            name = spec["title"] + ".musicxml" if key == "score" and public else path.name
            manifest[key] = {"file": name, "sha256": digests[key]}
            files.append((path, target / name))
        generated[target / "manifest.json"] = manifest
        pieces.append({"id": performance["id"], "title": spec["title"], "composer": performance["composer"],
                       "manifest": (archive / "manifest.json").as_posix()})
        inputs.update((relative, relative.parent, relative.parent.parent))
    if len({entry["id"] for entry in pieces}) != len(pieces):
        raise ValueError("Duplicate recital identity")
    if configuration == "Debug":
        # Debug can discover unplanned scores too, with no registration metadata.
        inputs.update(p.relative_to(source_root) for p in music_root.iterdir() if p.is_dir())
        for score in library_scores(music_root):
            source = score.relative_to(source_root)
            if source not in public_scores:
                files.append((source, Path("SeedScores") / score.relative_to(music_root)))
    generated[BUNDLE / "catalog.json"] = {"version": 1, "pieces": pieces}
    targets = [target for _, target in files] + list(generated)
    if len(set(targets)) != len(targets):
        raise ValueError("Duplicate recital output path")
    inputs.update(source for source, _ in files)
    return files, generated, inputs


def write_build_file_lists(source_root, destination):
    destination.mkdir(parents=True, exist_ok=True)
    outputs = {Path("SeedScores")}
    for configuration in ("Debug", "Release"):
        files, generated, inputs = assembly(source_root, configuration)
        outputs.update(target for _, target in files)
        outputs.update(generated)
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
    files, generated, _ = assembly(source_root, configuration)
    prepared = [(contained(source_root, source), contained(resources_root, target)) for source, target in files]
    for source, _ in prepared:
        if not source.is_file():
            raise FileNotFoundError(source)
    private_root = resources_root / "SeedScores"
    private = {target for _, target in prepared if target.is_relative_to(private_root)}
    obsolete = set(private_root.glob("*/*.musicxml")) - private
    # Check destination ownership before touching the disposable build product.
    output = contained(resources_root, BUNDLE)
    if output.is_symlink():
        raise ValueError("Recital bundle output must not be a symlink")
    for target in obsolete:
        contained(resources_root, target.relative_to(resources_root)).unlink()
        if not any(target.parent.iterdir()):
            target.parent.rmdir()
    if output.exists():
        shutil.rmtree(output)
    for source, target in prepared:
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
    for target, value in generated.items():
        save_json(contained(resources_root, target), value)
    print(f"{configuration}: {len(generated[BUNDLE / 'catalog.json']['pieces'])} recital archives; "
          f"{len(private)} local library scores")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", required=True, type=Path)
    parser.add_argument("--resources-root", type=Path)
    parser.add_argument("--configuration", choices=("Debug", "Release"))
    parser.add_argument("--write-xcode-inputs", action="store_true")
    args = parser.parse_args()
    if args.write_xcode_inputs:
        write_build_file_lists(args.source_root.resolve(), args.source_root / TOOLS)
    else:
        if args.resources_root is None or args.configuration is None:
            parser.error("installation requires --resources-root and --configuration")
        install(args.source_root, args.resources_root, args.configuration)


if __name__ == "__main__":
    main()

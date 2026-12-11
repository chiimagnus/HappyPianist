#!/usr/bin/env python3
"""Install reviewed recital resources; private scores and archives are Debug-only."""
from pathlib import Path
import argparse
import hashlib
import json
import shutil


def contained(root, relative):
    if not isinstance(relative, str) or not relative or "\\" in relative:
        raise ValueError("Invalid resource path")
    path = Path(relative)
    if path.is_absolute() or any(part in ("", ".", "..") for part in relative.split("/")):
        raise ValueError("Resource path must be relative and contained")
    result = root / path
    if not result.resolve().is_relative_to(root.resolve()):
        raise ValueError("Resource path escapes its root")
    return result


def checked_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def catalog(root):
    value = checked_json(root / "catalog.json")
    pieces = value.get("pieces")
    if value.get("version") != 1 or not isinstance(pieces, list):
        raise ValueError("Invalid recital catalog")
    ids = [p["id"] for p in pieces]
    if len(ids) != len(set(ids)) or any(not x for x in ids):
        raise ValueError("Duplicate or empty recital IDs")
    for piece in pieces:
        manifest = checked_json(contained(root, piece["manifest"]))
        if manifest.get("version") != 3 or manifest.get("id") != piece["id"]:
            raise ValueError("Catalog/manifest identity mismatch")
        directory = contained(root, piece["manifest"]).parent
        references = [manifest[key] for key in ("score", "performance", "plan", "keyboard")]
        if engraving := manifest.get("engraving"):
            if engraving.get("scoreSHA256") != manifest["score"]["sha256"]:
                raise ValueError("Engraving score identity mismatch")
            pages = engraving.get("pages")
            if not isinstance(pages, list) or not pages:
                raise ValueError("Engraving requires its complete page references")
            references.extend(pages)
        for reference in references:
            source = contained(root, str((directory / reference["file"]).relative_to(root)))
            if hashlib.sha256(source.read_bytes()).hexdigest() != reference["sha256"]:
                raise ValueError("Corrupt recital resource: " + str(source))
    return value


def install(source_root, resources_root, configuration):
    source_root, resources_root = source_root.resolve(), resources_root.resolve()
    if not any(path.suffix == ".app" for path in (resources_root, *resources_root.parents)):
        raise ValueError("Destination must be a built .app resource directory")
    if resources_root.is_relative_to(source_root / "Resources"):
        raise ValueError("Build installer cannot write repository source resources")
    registry = checked_json(source_root / "Resources/Music/recitals.json")
    if registry.get("version") != 1:
        raise ValueError("Unsupported music registry")
    private = [row for row in registry["scores"] if row["distribution"] == "debug"]
    base_root = source_root / "Resources/App/R1Recitals.bundle"
    installed_root = resources_root / "R1Recitals.bundle"
    base = catalog(base_root)
    if not (installed_root / "catalog.json").is_file():
        raise ValueError("Run after Xcode has copied R1Recitals.bundle")

    # Preflight every input before changing any installed resource.
    prepared = []
    for row in private:
        target = contained(resources_root / "SeedScores", row["source"])
        source = None
        if configuration == "Debug":
            source = contained(source_root / "Resources/Music", row["source"])
            if hashlib.sha256(source.read_bytes()).hexdigest() != row["sourceSHA256"]:
                raise ValueError("Research score changed: " + row["source"])
        prepared.append((source, target))
    research = source_root / "Resources/App/R1ResearchRecitals.bundle"
    additions = catalog(research) if configuration == "Debug" else {"version": 1, "pieces": []}
    combined = {"version": 1, "pieces": base["pieces"] + additions["pieces"]}
    if len({row["id"] for row in combined["pieces"]}) != len(combined["pieces"]):
        raise ValueError("Duplicate public/research recital identity")
    research_source = research / "ResearchMusic"
    for piece in additions["pieces"]:
        if not piece["manifest"].startswith("ResearchMusic/"):
            raise ValueError("Research catalog must stay inside ResearchMusic")
    if configuration == "Debug" and research_source.exists():
        if any(path.is_symlink() for path in research_source.rglob("*")):
            raise ValueError("Research archives must contain regular files, not symlinks")

    # This build phase owns only these exact score files and ResearchMusic.
    for source, target in prepared:
        if configuration == "Debug":
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, target)
        else:
            target.unlink(missing_ok=True)
            if target.parent.exists() and not any(target.parent.iterdir()):
                target.parent.rmdir()
    destination = contained(installed_root, "ResearchMusic")
    staged = contained(installed_root, "ResearchMusic.pending")
    staged_catalog = contained(installed_root, "catalog.json.pending")
    if staged.exists():
        shutil.rmtree(staged)
    try:
        if configuration == "Debug" and research_source.exists():
            shutil.copytree(research_source, staged)
        staged_catalog.write_text(json.dumps(combined, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        if destination.exists():
            shutil.rmtree(destination)
        if staged.exists():
            staged.replace(destination)
        staged_catalog.replace(installed_root / "catalog.json")
    finally:
        if staged.exists():
            shutil.rmtree(staged)
        staged_catalog.unlink(missing_ok=True)
    print(f"{configuration}: {len(combined['pieces'])} recital archives; "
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

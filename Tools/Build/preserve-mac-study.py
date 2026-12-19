#!/usr/bin/env python3
"""Preserve the old installed Mac study library outside the replacement App."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
import tempfile


APP_ID = "com.chiimagnus.HappyPianistMac"
DEFAULT_LIBRARY = (Path.home() / "Library/Containers" / APP_ID
                   / "Data/Library/Application Support/HappyPianist/StudyRecitals")


def inside(root, relative):
    relative = Path(relative)
    if relative.is_absolute() or ".." in relative.parts:
        raise ValueError(f"Invalid resource path: {relative}")
    path = root / relative
    if not path.resolve(strict=True).is_relative_to(root.resolve(strict=True)) or not path.is_file():
        raise ValueError(f"Resource escapes its library: {relative}")
    return path


def read(path):
    return json.loads(path.read_bytes())


def preserve(app, library):
    if library.is_symlink():
        raise ValueError("The local library must not be a symlink")
    if library.exists():
        if not (library / "catalog.json").is_file():
            raise ValueError("An existing directory occupies the local library path")
        return 0

    with (app / "Contents/Info.plist").open("rb") as stream:
        if plistlib.load(stream)["CFBundleIdentifier"] != APP_ID:
            raise ValueError("Source is not the installed HappyPianistMac")
    resources = app / "Contents/Resources"
    archives = resources / "R1Recitals.bundle"
    catalog = read(archives / "catalog.json")
    pieces = catalog["pieces"]
    ids = {piece["id"] for piece in pieces}
    if catalog["version"] != 1 or len(ids) != len(pieces):
        raise ValueError("Invalid source catalog")
    study = [piece for piece in pieces if piece["manifest"].startswith("ResearchMusic/")]
    if not study:
        return 0

    library.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".study-", dir=library.parent) as temporary:
        staged = Path(temporary) / "library"
        for piece in study:
            relative = Path(piece["manifest"])
            source = inside(archives, relative)
            manifest = read(source)
            if relative.name != "manifest.json" or manifest["id"] != piece["id"] or manifest.get("spatial") is not None:
                raise ValueError(f"Not a music-only recital entry: {piece['id']}")
            target = staged / relative.parent
            target.mkdir(parents=True)
            shutil.copyfile(source, target / relative.name)
            for field in ("score", "plan", "performance", "keyboard"):
                reference = manifest[field]
                name = reference["file"]
                if Path(name).name != name or not name:
                    raise ValueError(f"Not a local archive filename: {name}")
                path = inside(source.parent, name)
                with path.open("rb") as stream:
                    digest = hashlib.sha256()
                    for chunk in iter(lambda: stream.read(1_048_576), b""):
                        digest.update(chunk)
                if digest.hexdigest() != reference["sha256"]:
                    raise ValueError(f"Changed music resource: {piece['id']}/{name}")
                shutil.copyfile(path, target / name)

        variants_path = resources / "MacRecitalVariants.json"
        if variants_path.is_file():
            variants = read(variants_path)
            if any(child not in ids or parent not in ids or parent in variants for child, parent in variants.items()):
                raise ValueError("Invalid local variant grouping")
            shutil.copyfile(variants_path, staged / "variants.json")
        references = resources / "K.2 Scores"
        if references.is_dir():
            notes = staged / references.name
            notes.mkdir()
            for path in references.iterdir():
                if path.is_file() and not path.is_symlink() and path.suffix in (".pdf", ".txt"):
                    shutil.copyfile(path, notes / path.name)
        (staged / "catalog.json").write_text(json.dumps({"version": 1, "pieces": study}, ensure_ascii=False) + "\n")
        staged.rename(library)
    return len(study)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--library", type=Path, default=DEFAULT_LIBRARY)
    arguments = parser.parse_args()
    print(f"Preserved {preserve(arguments.app, arguments.library)} study entries (an existing library is never overwritten).")

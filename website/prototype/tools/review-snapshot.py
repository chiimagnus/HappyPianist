"""Build an isolated snapshot for Helium without hot reloads or overwrites."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess

NAMES = ("src", "public", "tools", "index.html", "style.css", "package.json",
         "package-lock.json", "tsconfig.json", "vite.config.ts")
IGNORE = shutil.ignore_patterns(".*", "__pycache__", "node_modules")


def fingerprint(root, selected):
    def files(entry):
        if entry.is_file():
            yield entry
        elif entry.is_dir():
            names = [item.name for item in entry.iterdir()]
            ignored = IGNORE(entry, names)
            for name in sorted(set(names) - ignored):
                yield from files(entry / name)

    return {str(file.relative_to(root)): hashlib.sha256(file.read_bytes()).hexdigest()
            for entry in selected for file in files(root / entry)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Path("/tmp/happypianist-r1-review"),
                        help="New directory; an existing review is never replaced.")
    root = Path(__file__).resolve().parents[1]
    dest = parser.parse_args().output.expanduser().resolve()
    if dest == root or root in dest.parents:
        parser.error("Output must be outside the active prototype.")
    if not (root / "node_modules").is_dir():
        parser.error("Install the prototype dependencies before taking a snapshot.")
    try:
        dest.mkdir()
    except FileExistsError:
        parser.error("Review directory already exists; choose a new --output.")
    before = fingerprint(root, NAMES)
    for name in NAMES:
        entry, target = root / name, dest / name
        if entry.is_dir():
            shutil.copytree(entry, target, ignore=IGNORE)
        elif entry.is_file():
            shutil.copy2(entry, target)
    if fingerprint(root, NAMES) != before or fingerprint(dest, NAMES) != before:
        raise RuntimeError("Source changed during snapshot; retry with a new output path.")
    (dest / "node_modules").symlink_to(root / "node_modules", target_is_directory=True)
    (dest / "review-source.json").write_text(json.dumps(before, indent=2) + "\n")
    print("Frozen", len(before), "files at", dest, flush=True)
    return subprocess.run(["npm", "run", "build"], cwd=dest).returncode


if __name__ == "__main__":
    raise SystemExit(main())

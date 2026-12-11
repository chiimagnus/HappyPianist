#!/usr/bin/env python3
"""Rebuild the reviewed music corpus through the single native performance exporter."""
from pathlib import Path
import argparse
import collections
import hashlib
import json
import shutil
import subprocess
import sys


REPO = Path(__file__).resolve().parents[2]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def save(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def contained(root, relative):
    if not isinstance(relative, str) or not relative or "\\" in relative:
        raise ValueError("Invalid relative path")
    if Path(relative).is_absolute() or any(p in ("", ".", "..") for p in relative.split("/")):
        raise ValueError("Path must stay inside its resource root")
    path = (root / relative).resolve()
    if not path.is_relative_to(root.resolve()):
        raise ValueError("Path escapes resource root")
    return path


def run(binary, arguments, log):
    result = subprocess.run([str(binary), *map(str, arguments)], cwd=REPO,
                            text=True, capture_output=True, timeout=300)
    log.with_suffix(".stdout").write_text(result.stdout)
    log.with_suffix(".stderr").write_text(result.stderr)
    if result.returncode:
        raise RuntimeError(result.stderr.strip())
    return result


def benchmark(piece, plan):
    notes = piece["notes"]
    if len(notes) != len(plan["physicalKeyPlan"]["strokes"]) or len(piece["logicalNotes"]) != len(plan["noteEvents"]):
        raise ValueError("Complete logical/physical note count differs from native plan")
    groups = collections.defaultdict(list)
    for note in notes:
        groups[(note["hand"], note["tick"])].append(note)
    ordered = {hand: sorted((g for (h, _), g in groups.items() if h == hand),
                            key=lambda g: g[0]["time"]) for hand in ("left", "right")}
    windows = []

    def add(kind, selected, **measurements):
        if not selected:
            return
        unique = {n["id"]: n for n in selected}
        selected = sorted(unique.values(), key=lambda n: (n["time"], n["id"]))
        start, end = min(n["attackStart"] for n in selected), max(n["releaseEnd"] for n in selected)
        windows.append({"kind": kind, "startSeconds": start, "endSeconds": end,
                        "physicalEventIDs": [n["id"] for n in selected],
                        "sourceMeasures": [{"number": m["number"], "occurrence": m["occurrence"], "index": m["index"]}
                                           for m in piece["measures"] if m["time"] < end and m["end"] > start],
                        "measurements": measurements})

    add("opening", [n for n in notes if n["time"] < piece["leadInSeconds"] + 4])
    chord = max(groups.values(), key=lambda g: (len(g), max(n["midi"] for n in g)-min(n["midi"] for n in g)))
    if len(chord) >= 3:
        add("simultaneous-chord", chord, hand=chord[0]["hand"], noteCount=len(chord),
            spanSemitones=max(n["midi"] for n in chord)-min(n["midi"] for n in chord))
    octaves = [g for g in groups.values() if any(abs(a["midi"]-b["midi"]) == 12 for a in g for b in g)]
    if octaves:
        add("written-octave", octaves[0], hand=octaves[0][0]["hand"])
    transitions = [(hand, a, b, b[0]["time"]-a[0]["time"])
                   for hand, gs in ordered.items() for a, b in zip(gs, gs[1:])]
    if transitions:
        hand, a, b, delta = min(transitions, key=lambda row: row[3])
        add("shortest-same-hand-onset-interval", a+b, hand=hand, intervalSeconds=delta)
        hand, a, b, delta = max(transitions, key=lambda row: abs(
            sum(n["midi"] for n in row[2])/len(row[2])-sum(n["midi"] for n in row[1])/len(row[1])))
        distance = abs(sum(n["midi"] for n in b)/len(b)-sum(n["midi"] for n in a)/len(a))
        if distance >= 12:
            add("large-register-transition", a+b, hand=hand, meanPitchDistanceSemitones=distance,
                onsetIntervalSeconds=delta)
    held = [(a, b) for hand in ordered for a in notes if a["hand"] == hand
            for b in notes if b["hand"] == hand and a["midi"] != b["midi"]
            and a["time"] < b["time"] < a["release"]]
    if held:
        a, b = max(held, key=lambda pair: pair[0]["release"]-pair[1]["time"])
        add("new-attack-during-held-note", [a,b], hand=a["hand"],
            overlapSeconds=min(a["release"],b["release"])-b["time"])
    reversals = []
    for hand, gs in ordered.items():
        for a, b in zip(gs, gs[1:]):
            if len(a) != 1 or len(b) != 1:
                continue
            x, y = a[0], b[0]
            pitch, finger = y["midi"]-x["midi"], y["finger"]-x["finger"]
            if pitch and finger and pitch*finger*(1 if hand == "right" else -1) < 0:
                reversals.append((x,y))
    if reversals:
        add("finger-order-reversal-candidate", list(reversals[0]),
            limitation="Discrete finger selection only; no verified thumb crossing or motion.")
    return {"version": 1, "logicalNotes": len(piece["logicalNotes"]), "physicalNotes": len(notes),
            "measureOccurrences": len(piece["measures"]), "pedalEvents": len(piece["pedals"]),
            "durationSeconds": piece["duration"], "pitchRange": [min(n["midi"] for n in notes), max(n["midi"] for n in notes)],
            "maximumChordNotesPerHand": max(map(len, groups.values())),
            "shortestSameHandOnsetIntervalSeconds": min((t[3] for t in transitions), default=None),
            "allNotesHavePlannedFingers": all(n.get("finger") in range(1,6) for n in notes),
            "motionProvided": False, "windows": windows}


def write_build_file_lists(bundles, registry, destination):
    """Xcode's script sandbox grants literal paths; derive the complete music closure."""
    inputs = {Path("scripts/install-research-recitals.py"), Path("Resources/Music/recitals.json")}
    public = bundles/"R1Recitals.bundle"
    for entry in json.loads((public/"catalog.json").read_text())["pieces"]:
        manifest = public/entry["manifest"]
        inputs.add(Path("Resources/App/R1Recitals.bundle")/entry["manifest"])
        value = json.loads(manifest.read_text())
        references = [value[key] for key in ("score", "performance", "plan", "keyboard")]
        references.extend(value.get("engraving", {}).get("pages", []))
        for reference in references:
            relative = manifest.parent.relative_to(bundles)/reference["file"]
            inputs.add(Path("Resources/App")/relative)
    inputs.add(Path("Resources/App/R1Recitals.bundle/catalog.json"))
    releases = set(inputs)
    inputs.add(Path("Resources/App/R1ResearchRecitals.bundle/catalog.json"))
    research = bundles/"R1ResearchRecitals.bundle/ResearchMusic"
    research_paths = [Path("ResearchMusic")]
    if research.exists():
        research_paths += [Path("ResearchMusic")/path.relative_to(research) for path in research.rglob("*")]
    inputs.update(Path("Resources/App/R1ResearchRecitals.bundle")/path for path in research_paths)
    outputs = {Path("SeedScores"), Path("R1Recitals.bundle/catalog.json"),
               Path("R1Recitals.bundle/catalog.json.pending")}
    for row in registry["scores"]:
        if row["distribution"] == "debug":
            inputs.add(Path("Resources/Music")/row["source"])
            target = Path("SeedScores")/row["source"]
            outputs.add(target)
            outputs.update(parent for parent in target.parents if parent != Path("."))
    for path in research_paths:
        outputs.add(Path("R1Recitals.bundle")/path)
        outputs.add(Path("R1Recitals.bundle/ResearchMusic.pending")/path.relative_to("ResearchMusic"))
    destination.mkdir(parents=True, exist_ok=True)
    for configuration, paths in (("Debug",inputs),("Release",releases)):
        (destination/f"recital-music-{configuration}.inputs.xcfilelist").write_text(
            "\n".join("$(SRCROOT)/"+path.as_posix() for path in sorted(paths))+"\n")
    (destination/"recital-music.outputs.xcfilelist").write_text(
        "\n".join("$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/"+path.as_posix()
                  for path in sorted(outputs))+"\n")


def export(args):
    output = args.output.resolve()
    if output.exists() or (output.is_relative_to(REPO) and not output.is_relative_to(REPO / ".build")):
        raise ValueError("Use a new output directory outside the repository or within .build")
    registry = json.loads(args.registry.read_text())
    if registry.get("version") != 1:
        raise ValueError("Unsupported corpus registry")
    selected = [row for row in registry["scores"] if row.get("archive")
                and (not args.piece or row["slug"] in args.piece)]
    if not selected or (args.piece and set(args.piece) != {row["slug"] for row in selected}):
        raise ValueError("Every requested piece must have a reviewed archive destination")
    stage_options = []
    stage_selection = None
    stage_hash = None
    if args.stage_configuration:
        stage_path = args.stage_configuration.resolve()
        stage = json.loads(stage_path.read_text())
        stage_hash = digest(stage_path)
        asset_root = (args.stage_asset_root or REPO).resolve()
        geometry = contained(asset_root, stage["piano"]["geometry"]["file"])
        stage_options = ["--stage-configuration", stage_path, "--stage-asset-root", asset_root]
        candidate_options = stage_options
    else:
        geometry = args.keyboard_geometry.resolve()
        candidate_options = ["--keyboard-geometry", geometry]
    keyboard_hash = digest(geometry)
    output.mkdir(parents=True)
    catalogs = {key: {"version": 1, "pieces": []} for key in ("release","debug")}
    reports = []
    for row in selected:
        folder = output / row["slug"]
        folder.mkdir()
        result = {"slug": row["slug"], "source": row["source"], "sourceSHA256": row["sourceSHA256"]}
        try:
            source = contained(REPO / "Resources/Music", row["source"])
            if digest(source) != row["sourceSHA256"]:
                raise ValueError("Source identity changed; review source/provenance before rebuilding")
            performance = folder / "performance.json"
            if reference := row.get("referencePerformance"):
                shutil.copyfile(contained(REPO, reference), performance)
            else:
                run(args.binary, ["--source-candidate", source, performance,
                    "--interpretation-profile", "r1-piano-physical-ownership-v6",
                    *candidate_options], folder / "candidate")
                piece = json.loads(performance.read_text())
                piece["source"].update(url=row["sourceURL"], scoreURL="Resources/Music/"+row["source"],
                    license=row["license"], edition=row["edition"], changes=row["changes"])
                save(performance, piece)
            plan_path = folder / "plan.json"
            exported = run(args.binary, ["--recital-plan", source, performance, geometry, plan_path,
                *stage_options], folder / "plan-export")
            if stage_options:
                prefix = f'Stage configuration: {stage["id"]}; physicalIdentity: '
                receipts = [line[len(prefix):] for line in exported.stdout.splitlines() if line.startswith(prefix)]
                if len(receipts) != 1 or not receipts[0] or digest(stage_path) != stage_hash:
                    raise ValueError("Native stage identity receipt is missing or configuration changed")
                selection = {"id": stage["id"], "configurationSHA256": stage_hash,
                             "physicalIdentity": receipts[0]}
                if stage_selection is not None and stage_selection != selection:
                    raise ValueError("Stage selection changed within the corpus")
                stage_selection = selection
            piece, plan = json.loads(performance.read_text()), json.loads(plan_path.read_text())
            if piece["source"]["jointPlanning"]["keyboardSHA256"] != keyboard_hash:
                raise ValueError("Archive planning geometry differs from selected keyboard")
            if digest(source) != row["sourceSHA256"] or digest(geometry) != keyboard_hash:
                raise ValueError("Source or selected geometry changed during export")
            bundle_name = "R1Recitals.bundle" if row["distribution"] == "release" else "R1ResearchRecitals.bundle"
            archive_path = contained(output / bundle_name, row["archive"])
            archive_path.parent.mkdir(parents=True, exist_ok=True)
            score_name = row.get("scoreFileName", source.name)
            if Path(score_name).name != score_name or not score_name.endswith(".musicxml"):
                raise ValueError("Archive needs a MusicXML library filename")
            files = {"performance": (performance, "performance.json"), "plan": (plan_path,"plan.json"),
                     "score": (source,score_name), "keyboard": (geometry,"piano-geometry.json")}
            manifest = {"version":3, "id":piece["id"], "leadInSeconds":piece["leadInSeconds"]}
            for key, (origin, name) in files.items():
                shutil.copyfile(origin, archive_path.parent/name)
                manifest[key] = {"file":name, "sha256":digest(origin)}
            if pages := row.get("engravingPages"):
                manifest["engraving"]={"scoreSHA256":row["sourceSHA256"],"pages":[]}
                for relative in pages:
                    origin=contained(REPO / "Resources/Music",relative)
                    shutil.copyfile(origin,archive_path.parent/origin.name)
                    manifest["engraving"]["pages"].append({"file":origin.name,"sha256":digest(origin)})
            save(archive_path,manifest)
            metrics=benchmark(piece,plan)
            metrics.update(id=piece["id"],sourceSHA256=digest(source),performanceSHA256=digest(performance),
                           planSHA256=digest(plan_path),keyboardSHA256=keyboard_hash)
            if stage_selection:
                metrics["stageSelection"] = stage_selection
            save(archive_path.parent/"benchmark.json",metrics)
            entry={"id":piece["id"],"title":row["title"],"composer":piece["composer"],"manifest":row["archive"]}
            catalogs[row["distribution"]]["pieces"].append(entry)
            result.update(status="exported",id=piece["id"],durationSeconds=piece["duration"],
                          logicalNotes=metrics["logicalNotes"],physicalNotes=metrics["physicalNotes"],
                          measureOccurrences=metrics["measureOccurrences"],pedalEvents=metrics["pedalEvents"],
                          performanceSHA256=digest(performance),planSHA256=digest(plan_path),archive=str(archive_path.relative_to(output)))
        except (ValueError, RuntimeError, OSError, subprocess.TimeoutExpired) as error:
            result.update(status="failed",reason=str(error))
        reports.append(result)
        save(output/"report.json",{"version":1,"keyboardSHA256":keyboard_hash,
                                  "stageSelection":stage_selection,"pieces":reports})
        print(json.dumps(result,ensure_ascii=False),flush=True)
    for distribution,bundle in (("release","R1Recitals.bundle"),("debug","R1ResearchRecitals.bundle")):
        save(output/bundle/"catalog.json",catalogs[distribution])
    success = all(row["status"]=="exported" for row in reports)
    if success and not args.piece:
        write_build_file_lists(output, registry, output/"BuildFileLists")
    return success


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary",required=True,type=Path)
    parser.add_argument("--output",required=True,type=Path)
    parser.add_argument("--registry",type=Path,default=REPO/"Resources/Music/recitals.json")
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("--keyboard-geometry",type=Path)
    selection.add_argument("--stage-configuration",type=Path)
    parser.add_argument("--stage-asset-root",type=Path)
    parser.add_argument("--piece",action="append")
    args=parser.parse_args()
    if args.keyboard_geometry and args.stage_asset_root:
        parser.error("--stage-asset-root requires a stage configuration")
    if not args.keyboard_geometry and not args.stage_configuration:
        args.stage_configuration = REPO/"Resources/Stage/cc0.json"
    raise SystemExit(0 if export(args) else 1)


if __name__=="__main__":
    main()

#!/usr/bin/env python3
"""Rebuild explicitly selected external studies through the native performance exporter."""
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


def longest_hand_rest(notes):
    # Attack starts can be reordered relative to note-ons. Merge occupied
    # intervals in mechanical order and require an opposite-hand witness.
    result = None
    attacks = sorted(notes, key=lambda n: n["attackStart"])
    for hand in ("left", "right"):
        other = iter(n for n in attacks if n["hand"] != hand)
        witness = next(other, None)
        last = None
        for n in attacks:
            if n["hand"] != hand:
                continue
            if last and n["attackStart"] > last["releaseEnd"]:
                gap = n["attackStart"] - last["releaseEnd"]
                while witness and witness["releaseEnd"] <= last["releaseEnd"]:
                    witness = next(other, None)
                if witness and witness["attackStart"] < n["attackStart"] and (result is None or gap > result[0]):
                    result = gap, last, witness, n
            if last is None or n["releaseEnd"] > last["releaseEnd"]:
                last = n
    return result


def add_mechanical_windows(notes, groups, geometry, add):
    # Sweep actual mechanical intervals. A pedal tail does not occupy a finger;
    # an earlier held note can keep a hand busy across several later attacks.
    keys = {k["midi"]: k for k in geometry["keys"]}
    held = repeat = transfer = None
    last_on_key = {}
    last_by_finger = {}
    active = {"left": [], "right": []}
    for n in sorted(notes, key=lambda n: n["time"]):
        hand, t = n["hand"], n["time"]
        active[hand] = [a for a in active[hand] if a["release"] > t]
        for a in active[hand]:
            if a["time"] < t and a["midi"] != n["midi"]:
                overlap = min(a["release"], n["release"]) - t
                if held is None or overlap > held[0]:
                    held = overlap, a, n
        active[hand].append(n)
        prev = last_on_key.get(n["midi"])
        if prev and prev["hand"] == hand:
            interval = t - prev["time"]
            if repeat is None or interval < repeat[0]:
                repeat = interval, prev, n
        last_on_key[n["midi"]] = n
        finger = (hand, n["finger"])
        prev = last_by_finger.get(finger)
        last_by_finger[finger] = n
        if prev and prev["midi"] != n["midi"]:
            a, b = keys[prev["midi"]], keys[n["midi"]]
            gap = max(0, abs(a["x"] - b["x"]) - (a["width"] + b["width"]) / 2)
            free = n["attackStart"] - prev["releaseEnd"]
            # Window ranking only. Key separation is not fingertip or wrist travel.
            urgency = gap / free if free > 0 else float("inf")
            if transfer is None or urgency > transfer[0]:
                transfer = urgency, prev, n, gap, free
    if transfer:
        _, a, b, gap, free = transfer
        hand = a["hand"]
        add("same-finger-transfer", groups[hand, a["tick"]] + groups[hand, b["tick"]],
            hand=hand, finger=a["finger"], fromID=a["id"], toID=b["id"],
            keyGapMeters=gap, freeSeconds=free)
    if held:
        overlap, a, b = held
        add("new-attack-during-held-note", [a, b], hand=a["hand"], overlapSeconds=overlap)
    if repeat:
        interval, a, b = repeat
        hand = a["hand"]
        add("repeated-key", groups[hand, a["tick"]] + groups[hand, b["tick"]],
            hand=hand, midi=a["midi"], intervalSeconds=interval,
            freeSeconds=b["attackStart"] - a["releaseEnd"])
    rest = longest_hand_rest(notes)
    if rest:
        gap, last, witness, n = rest
        add("one-hand-rest", [last, witness] + groups[n["hand"], n["tick"]], hand=n["hand"],
            freeSeconds=gap, freeStartSeconds=last["releaseEnd"])


def benchmark(piece, plan, geometry):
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
    add_mechanical_windows(notes, groups, geometry, add)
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


def selected_archives(study_root, pieces):
    root = study_root.resolve(strict=True)
    if not root.is_dir():
        raise ValueError("Study root must be a directory")
    selected = [path for path in sorted(root.glob("*/research-recital/manifest.json"))
                if not pieces or path.parent.parent.name in pieces]
    names = {path.parent.parent.name for path in selected}
    if not names or (pieces and set(pieces) != names):
        raise ValueError("Every requested piece must have an external research-recital manifest")
    if any(not path.resolve().is_relative_to(root) for path in selected):
        raise ValueError("Study manifest escapes its study root")
    return selected


def export(args):
    output = args.output.resolve()
    if output.exists() or (output.is_relative_to(REPO) and not output.is_relative_to(REPO / ".build")):
        raise ValueError("Use a new output directory outside the repository or within .build")
    selected = selected_archives(args.study_root, args.piece)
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
    geometry_bytes = geometry.read_bytes()
    keyboard_hash = hashlib.sha256(geometry_bytes).hexdigest()
    output.mkdir(parents=True)
    reports = []
    for manifest in selected:
        song = manifest.parent.parent
        folder = output / song.name
        folder.mkdir()
        result = {"piece": song.name}
        try:
            spec = json.loads(manifest.read_text())
            if not isinstance(spec, dict) or not isinstance(spec.get("score"), str):
                raise ValueError("Study manifest must declare a relative score path")
            source = contained(song, spec["score"])
            result["source"] = str(source.relative_to(REPO) if source.is_relative_to(REPO) else source)
            source_hash = digest(source)
            result["sourceSHA256"] = source_hash
            performance = folder / "performance.json"
            run(args.binary, ["--source-candidate", source, performance,
                "--interpretation-profile", "r1-piano-physical-ownership-v6",
                *candidate_options], folder / "candidate")
            prior_performance = contained(song, "research-recital/performance.json")
            if prior_performance.is_file():
                previous = json.loads(prior_performance.read_bytes())
                prior = previous.get("source") if isinstance(previous, dict) else None
                if isinstance(prior, dict) and prior.get("sha256") == source_hash:
                    candidate = json.loads(performance.read_bytes())
                    candidate["source"].update({key: prior[key] for key in
                        ("url", "scoreURL", "license", "edition", "changes") if key in prior})
                    save(performance, candidate)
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
                    raise ValueError("Stage selection changed during batch export")
                stage_selection = selection
            piece, plan = json.loads(performance.read_text()), json.loads(plan_path.read_text())
            if piece["source"]["jointPlanning"]["keyboardSHA256"] != keyboard_hash:
                raise ValueError("Archive planning geometry differs from selected keyboard")
            if digest(source) != source_hash or digest(geometry) != keyboard_hash:
                raise ValueError("Source or selected geometry changed during export")
            # Keep the rebuilt study self-contained without touching the source.
            archive_path = folder / "research-recital/manifest.json"
            exported_score = contained(folder, spec["score"])
            exported_score.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, exported_score)
            if digest(exported_score) != source_hash:
                raise ValueError("Copied score differs from the native plan's source")
            archive_path.parent.mkdir(exist_ok=True)
            shutil.move(performance, archive_path.parent / "performance.json")
            shutil.move(plan_path, archive_path.parent / "plan.json")
            performance = archive_path.parent / "performance.json"
            plan_path = archive_path.parent / "plan.json"
            save(archive_path, spec)
            metrics = benchmark(piece, plan, json.loads(geometry_bytes))
            metrics.update(id=piece["id"],sourceSHA256=digest(source),performanceSHA256=digest(performance),
                           planSHA256=digest(plan_path),keyboardSHA256=keyboard_hash)
            if stage_selection:
                metrics["stageSelection"] = stage_selection
            save(folder/"benchmark.json",metrics)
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
    return all(row["status"] == "exported" for row in reports)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary",required=True,type=Path)
    parser.add_argument("--output",required=True,type=Path)
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("--keyboard-geometry",type=Path)
    selection.add_argument("--stage-configuration",type=Path)
    parser.add_argument("--stage-asset-root",type=Path)
    parser.add_argument("--piece",action="append")
    parser.add_argument("--study-root", required=True, type=Path,
                        help="Directory containing explicit piece/research-recital/manifest.json inputs.")
    args=parser.parse_args()
    if args.keyboard_geometry and args.stage_asset_root:
        parser.error("--stage-asset-root requires a stage configuration")
    if not args.keyboard_geometry and not args.stage_configuration:
        args.stage_configuration = REPO/"Tools/Build/stage-rain-v4.json"
    raise SystemExit(0 if export(args) else 1)


if __name__=="__main__":
    main()

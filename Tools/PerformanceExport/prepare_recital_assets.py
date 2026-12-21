#!/usr/bin/env python3
"""Prepare a score and one native performance file for each explicitly selected study."""
from pathlib import Path
import argparse
import collections
import hashlib
import json
import shutil
import subprocess
import tempfile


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


def selected_scores(files):
    selected = [path.resolve(strict=True) for path in files]
    if any(not path.is_file() or path.suffix.lower() not in {".musicxml", ".mxl", ".xml"}
           or path.stem in {".", ".."} for path in selected):
        raise ValueError("Choose MusicXML or MXL source files with ordinary filenames")
    names = {path.stem.casefold() for path in selected}
    if len(names) != len(selected):
        raise ValueError("Each input score must have a distinct filename stem")
    return selected


def export(args):
    output = args.output.resolve()
    if output.exists() or (output.is_relative_to(REPO) and not output.is_relative_to(REPO / ".build")):
        raise ValueError("Use a new output directory outside the repository or within .build")
    selected = selected_scores(args.scores)
    stage_path = args.stage_configuration.resolve()
    stage = json.loads(stage_path.read_text())
    stage_hash = digest(stage_path)
    asset_root = (args.stage_asset_root or REPO).resolve()
    geometry = contained(asset_root, stage["piano"]["geometry"]["file"])
    stage_options = ["--stage-configuration", stage_path, "--stage-asset-root", asset_root]
    geometry_bytes = geometry.read_bytes()
    geometry_document = json.loads(geometry_bytes)
    keyboard_hash = hashlib.sha256(geometry_bytes).hexdigest()
    stage_selection = None
    output.mkdir(parents=True)
    reports = []
    for source in selected:
        folder = output / source.stem
        folder.mkdir()
        result = {"piece": source.stem}
        try:
            result["source"] = str(source.relative_to(REPO) if source.is_relative_to(REPO) else source)
            source_hash = digest(source)
            result["sourceSHA256"] = source_hash
            archive = folder / "recital"
            with tempfile.TemporaryDirectory(dir=folder) as temporary:
                projection = Path(temporary) / "study-projection.json"
                performance_path = Path(temporary) / f"{source.stem}.hpperformance"
                exported = run(args.binary, ["--recital-performance", source, performance_path,
                    "--research-projection", projection, *stage_options], folder / "performance-export")
                piece = json.loads(projection.read_bytes())
                performance = performance_path.read_bytes()
            prefix = f'Stage configuration: {stage["id"]}; physicalIdentity: '
            receipts = [line[len(prefix):] for line in exported.stdout.splitlines() if line.startswith(prefix)]
            if len(receipts) != 1 or not receipts[0] or digest(stage_path) != stage_hash:
                raise ValueError("Native stage identity receipt is missing or configuration changed")
            selection = {"id": stage["id"], "configurationSHA256": stage_hash,
                         "physicalIdentity": receipts[0]}
            if stage_selection is not None and stage_selection != selection:
                raise ValueError("Stage selection changed during batch export")
            stage_selection = selection

            plan_bytes = json.loads(performance)["planJSON"].encode("utf-8")
            plan_hash = hashlib.sha256(plan_bytes).hexdigest()
            plan = json.loads(plan_bytes)
            if plan["physicalKeyPlan"]["planning"]["configuration"]["keyboardSHA256"] != keyboard_hash:
                raise ValueError("Performance plan geometry differs from selected stage")
            if (piece["source"]["planSHA256"] != plan_hash
                    or plan["sourceScoreIdentity"]["scoreRevision"] != source_hash
                    or digest(geometry) != keyboard_hash or digest(source) != source_hash):
                raise ValueError("Source or selected geometry changed during export")
            # Publish only the two user files, after verifying the exported projection.
            metrics = benchmark(piece, plan, geometry_document)
            score_name = source.stem + (".mxl" if source.suffix.lower() == ".mxl" else ".musicxml")
            with tempfile.TemporaryDirectory(dir=folder) as temporary:
                pair = Path(temporary) / "recital"
                pair.mkdir()
                shutil.copyfile(source, pair / score_name)
                if digest(pair / score_name) != source_hash:
                    raise ValueError("Copied score differs from the native plan's source")
                (pair / performance_path.name).write_bytes(performance)
                pair.rename(archive)
            saved_performance = archive / performance_path.name
            metrics.update(id=piece["id"], sourceSHA256=source_hash, planSHA256=plan_hash,
                           stageSelection=selection)
            save(folder/"benchmark.json", metrics)
            result.update(status="exported", id=piece["id"], durationSeconds=piece["duration"],
                           logicalNotes=metrics["logicalNotes"], physicalNotes=metrics["physicalNotes"],
                           measureOccurrences=metrics["measureOccurrences"], pedalEvents=metrics["pedalEvents"],
                           planSHA256=plan_hash, performance=str(saved_performance.relative_to(output)))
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
    parser.add_argument("--stage-configuration", type=Path,
                        default=REPO/"Resources/Performer/LinQiu/stage.json")
    parser.add_argument("--stage-asset-root",type=Path)
    parser.add_argument("scores", type=Path, nargs="+", help="MusicXML or MXL scores to prepare")
    args=parser.parse_args()
    raise SystemExit(0 if export(args) else 1)


if __name__=="__main__":
    main()

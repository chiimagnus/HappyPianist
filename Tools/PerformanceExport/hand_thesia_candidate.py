#!/usr/bin/env python3
"""Invoke a local Hand-thesia / 3D Piano Animator research candidate.

The upstream CLI generates landmarks in its own keyboard frame, not a native performer
motion archive. No upstream source is copied into HappyPianist.
"""
import argparse
from collections import defaultdict
import hashlib
import json
import math
import os
from pathlib import Path
import subprocess
import sys

UPSTREAM = "a5b60bcafe174098a24666e7b4c4ba6917fce2ad"
LOCAL_REVISION = "baa658caa1f0197c07d4afde3b66f581c556902d"
ROOT = Path(__file__).resolve().parents[2]
HAND = {"left": "L", "right": "R"}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def validate_source(data, keyboard_sha):
    source = data["source"]
    if (data["performanceSchemaVersion"] != 2
            or source["physicalKeyPlanSchemaVersion"] != 3
            or source["interpretationProfile"] != "r1-piano-physical-ownership-v6"
            or source["jointPlanning"]["keyboardSHA256"] != keyboard_sha):
        raise ValueError("Use the frozen native physical performance and matching keyboard.")
    duration = data["duration"]
    if not data["notes"] or not math.isfinite(duration) or duration <= 0:
        raise ValueError("Empty or invalid native performance.")
    ids, starts, last_off = set(), set(), {}
    for n in sorted(data["notes"], key=lambda n: (n["time"], n["midi"])):
        on, off, pitch = n["time"], n["release"], n["midi"]
        key = (on, pitch)
        if (not n["id"] or n["id"] in ids or key in starts
                or not 21 <= pitch <= 108 or not 0 < n["velocity"] <= 1
                or n["hand"] not in HAND or n["finger"] not in range(1, 6)
                or not 0 <= on < off <= duration
                or on < last_off.get(pitch, 0)):
            raise ValueError(f"Invalid or ambiguous physical note {n['id']}")
        ids.add(n["id"])
        starts.add(key)
        last_off[pitch] = off
    for p in data["pedals"]:
        if not 0 <= p["time"] <= duration or not 0 <= p["value"] <= 1:
            raise ValueError("Invalid native CC64 event.")


def fixed_input(data):
    """Project the frozen native events directly, without a MIDI round trip."""
    return {
        "title": data.get("title", "Native performance"),
        "duration": data["duration"],
        "notes": [
            {"pitch": n["midi"], "start": n["time"], "end": n["release"],
             "velocity": max(1, round(n["velocity"] * 127)),
             "hand": HAND[n["hand"]], "finger": n["finger"]}
            for n in data["notes"]
        ],
        "pedals": [[p["time"], 64, round(p["value"] * 127)] for p in data["pedals"]],
    }


def compare(data, result):
    """Report all differences; never silently change canonical musical facts."""
    by_attack = defaultdict(list)
    for i, n in enumerate(result["notes"]):
        by_attack[(n["pitch"], n["start"])].append((i, n))
    matches, missing, ambiguous, used = [], [], [], set()
    for source in data["notes"]:
        possible = by_attack[(source["midi"], source["time"])]
        if not possible:
            missing.append(source["id"])
            continue
        if len(possible) != 1 or possible[0][0] in used:
            ambiguous.append(source["id"])
            continue
        i, note = possible[0]
        used.add(i)
        matches.append({
            "id": source["id"], "candidateNoteIndex": i,
            "handMatches": note["hand"] == HAND[source["hand"]],
            "fingerMatches": note["finger"] == source["finger"],
            "velocityMatches": note["velocity"] == max(1, round(source["velocity"] * 127)),
            "inputReleaseDeltaSeconds": note["end"] - source["release"],
            "attackDeltaSeconds": note["press"] - source["time"],
            "releaseDeltaSeconds": note["release"] - source["release"],
        })
    extra = sorted(set(range(len(result["notes"]))) - used)
    counts = {
        "sourceNotes": len(data["notes"]), "candidateNotes": len(result["notes"]),
        "matchedNotes": len(matches), "missingNotes": len(missing),
        "ambiguousNotes": len(ambiguous), "extraNotes": len(extra),
        "changedHands": sum(not m["handMatches"] for m in matches),
        "changedFingers": sum(not m["fingerMatches"] for m in matches),
        "changedVelocities": sum(not m["velocityMatches"] for m in matches),
        "changedInputReleases": sum(m["inputReleaseDeltaSeconds"] != 0 for m in matches),
        "changedAttacks": sum(m["attackDeltaSeconds"] != 0 for m in matches),
        "changedReleases": sum(m["releaseDeltaSeconds"] != 0 for m in matches),
    }
    expected = fixed_input(data)["pedals"]
    actual = result["pedals"]
    pedals_match = expected == actual
    return {
        "counts": counts, "pedalEvents": {"source": len(expected),
            "candidate": len(actual), "matches": pedals_match},
        "maxAbsoluteAttackDeltaSeconds": max((abs(m["attackDeltaSeconds"]) for m in matches), default=None),
        "maxAbsoluteReleaseDeltaSeconds": max((abs(m["releaseDeltaSeconds"]) for m in matches), default=None),
        "missingIDs": missing, "ambiguousIDs": ambiguous, "extraCandidateNoteIndices": extra,
        "matches": matches,
        "musicalFactsMatch": pedals_match and not any(counts[k] for k in (
            "missingNotes", "ambiguousNotes", "extraNotes", "changedHands", "changedFingers",
            "changedVelocities", "changedInputReleases", "changedAttacks", "changedReleases")),
    }


def validate_motion(data, result, fps):
    count = result["frames"]
    if (result["performanceMode"] != "fixed" or result["fps"] != fps
            or result["t0"] != 0 or count != round(data["duration"] * fps) + 1):
        raise ValueError("Candidate does not cover the requested native timeline.")
    if set(result["hands"]) != {HAND[n["hand"]] for n in data["notes"]}:
        raise ValueError("Candidate hand coverage differs from the native plan.")
    for h, track in result["hands"].items():
        if len(track["frames"]) != count or len(track["arch"]) != count:
            raise ValueError(f"Incomplete {h} trajectory")
        for field, width in (("frames", 81), ("arch", 3)):
            if not all(len(row) == width and all(math.isfinite(x) for x in row)
                       for row in track[field]):
                raise ValueError(f"Invalid {h} {field} samples")
    if {k["pitch"] for k in result["keyboard"]["keys"]} != set(range(21, 109)):
        raise ValueError("Expected complete upstream piano geometry.")
    for note in result["notes"]:
        if not all(math.isfinite(note[k]) for k in ("start", "end", "press", "release")):
            raise ValueError("Invalid candidate note times.")


def measure_landmark_contacts(data, result):
    """Sampled point-level check in the upstream keyboard; not skin contact."""
    keyboard = result["keyboard"]
    keys = {k["pitch"]: k for k in keyboard["keys"]}
    black_keys = [k for k in keys.values() if k["black"]]
    length = keyboard["white_length"]
    depth = .4 * keyboard["travel"]
    fps = result["fps"]
    records = []
    for n in data["notes"]:
        key = keys[n["midi"]]
        track = result["hands"][HAND[n["hand"]]]["frames"]
        tip = 3 * (3 if n["finger"] == 1 else 5 * n["finger"] - 2)
        # Skip the attack ramp, but retain at least the latter half of short
        # notes when that interval contains a sample. Do not invent a sample.
        start = n["time"] + min(.06, (n["release"] - n["time"]) / 2)
        indices = range(max(0, math.ceil(start * fps)),
                        min(len(track), math.ceil(n["release"] * fps)))
        hits = 0
        top = keyboard["black_rise"] if key["black"] else 0.
        for i in indices:
            x, y, z = track[i][tip:tip + 3]
            on_key = key["x0"] <= x <= key["x1"] and length - key["length"] <= y <= length
            if on_key and not key["black"]:
                on_key = not any(b["x0"] <= x <= b["x1"] and y >= length - b["length"]
                                 for b in black_keys)
            hits += on_key and z <= top - depth
        records.append({"id": n["id"], "samples": len(indices), "hits": hits})
    return {
        "kind": "sampled-upstream-fingertip-key-region-and-40-percent-travel",
        "sampledNotes": sum(r["samples"] > 0 for r in records),
        "unobservedNotes": sum(r["samples"] == 0 for r in records),
        "notesWithAnyHit": sum(r["hits"] > 0 for r in records),
        "notesWithNoHit": sum(r["samples"] > 0 and r["hits"] == 0 for r in records),
        "notesWithAllHits": sum(r["samples"] > 0 and r["samples"] == r["hits"] for r in records),
        "samples": sum(r["samples"] for r in records),
        "hits": sum(r["hits"] for r in records),
        "notes": records,
    }


def recital_identities(document, performance, keyboard_hash):
    # The independent seconds projection must describe the exact embedded plan.
    if document.get("version") != 1 or not isinstance(document.get("planJSON"), str):
        raise ValueError("Expected a native recital performance file")
    plan_text = document["planJSON"]
    plan = json.loads(plan_text)
    score_hash = plan["sourceScoreIdentity"]["scoreRevision"]
    plan_hash = hashlib.sha256(plan_text.encode("utf-8")).hexdigest()
    source = performance["source"]
    if (source.get("sha256") != score_hash or source.get("planSHA256") != plan_hash
            or source["jointPlanning"]["keyboardSHA256"] != keyboard_hash
            or plan["physicalKeyPlan"]["planning"]["configuration"]["keyboardSHA256"] != keyboard_hash):
        raise ValueError("Projection, score, plan or stage is from a different recital")
    return score_hash, plan_hash


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--checkout", required=True, type=Path)
    parser.add_argument("--performance", required=True, type=Path)
    parser.add_argument("--keyboard", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--fps", default=30, type=int, choices=(30, 60))
    args = parser.parse_args()
    checkout, source, keyboard, out = (p.resolve() for p in (
        args.checkout, args.performance, args.keyboard, args.output))
    if out.is_relative_to(ROOT) and not out.is_relative_to(ROOT / ".build"):
        raise ValueError("Use a new private output directory under .build or outside the repo.")
    if out.is_relative_to(checkout) or out.exists():
        raise ValueError("Choose a new output directory outside the upstream checkout.")
    def git(*command):
        return subprocess.check_output(["git", "-C", str(checkout), *command], text=True).strip()
    if git("rev-parse", "HEAD") != LOCAL_REVISION or git("status", "--porcelain", "--untracked-files=no"):
        raise ValueError("Use the pinned local fixed-performance checkout without tracked changes.")
    if (checkout / "pianists").exists():
        raise ValueError("Use an upstream checkout without local pianist overrides.")
    source_hash, keyboard_hash = sha(source), sha(keyboard)
    data = json.loads(source.read_text())
    validate_source(data, keyboard_hash)
    out.mkdir(parents=True)
    fixed, trajectory = out / "input.json", out / "landmarks.json"
    fixed.write_text(json.dumps(fixed_input(data), allow_nan=False, separators=(",", ":")))
    env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy",
               PYTHONDONTWRITEBYTECODE="1")
    subprocess.run([sys.executable, "-B", str(checkout / "export3d.py"), str(fixed),
                    str(trajectory), "--fixed-performance", "--fps", str(args.fps), "--start", "0",
                    "--end", str(data["duration"])], cwd=out, env=env, check=True)
    result = json.loads(trajectory.read_text())
    validate_motion(data, result, args.fps)
    if sha(source) != source_hash or sha(keyboard) != keyboard_hash:
        raise ValueError("Native inputs changed during the experiment.")
    report = {
        "schema": "hand-thesia-fixed-research/v1", "nativeMotionArchive": False,
        "upstreamCommit": UPSTREAM, "localSolverCommit": LOCAL_REVISION,
        "performanceSHA256": source_hash, "nativeKeyboardSHA256": keyboard_hash,
        "inputJSONSHA256": sha(fixed), "landmarksSHA256": sha(trajectory),
        "coordinateFrame": "upstream-keyboard: metres; X right from lowest-key left edge; Y away from player; Z up from white key tops",
        "landmarksPerHand": 27, "fps": args.fps, "frames": result["frames"],
        "nativePerformerRetargeted": False, "nativeContactVerified": False,
        "upstreamKeyboard": {k: result["keyboard"][k] for k in ("width", "white_length", "travel", "black_rise", "white_key")},
        "nativeKeyboardWidth": json.loads(keyboard.read_text())["keyboardWidth"],
        **compare(data, result),
        "landmarkContact": measure_landmark_contacts(data, result),
    }
    with (out / "comparison.json").open("x", encoding="utf-8") as file:
        json.dump(report, file, ensure_ascii=False, allow_nan=False, indent=2)
        file.write("\n")
    print(json.dumps({k: report[k] for k in ("counts", "pedalEvents", "frames", "musicalFactsMatch")}, indent=2))
    print(json.dumps({k: v for k, v in report["landmarkContact"].items() if k != "notes"}, indent=2))
    print(f"Research only: {out}")
    if not report["musicalFactsMatch"]:
        raise SystemExit("Fixed solver changed native musical facts; candidate rejected.")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Invoke a local Hand-thesia / 3D Piano Animator research candidate.

The upstream CLI generates landmarks in its own keyboard frame, not a Rain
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
ROOT = Path(__file__).resolve().parents[2]
PPQ = 5000
TOLERANCE = .0002  # MIDI tick plus upstream four-decimal seconds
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
        key = (round(on * 2 * PPQ), pitch)
        if (not n["id"] or n["id"] in ids or key in starts
                or not 21 <= pitch <= 108 or not 0 < n["velocity"] <= 1
                or n["hand"] not in HAND or n["finger"] not in range(1, 6)
                or not 0 <= on < off <= duration
                or on < last_off.get(pitch, 0)
                or round(on * 2 * PPQ) >= round(off * 2 * PPQ)):
            raise ValueError(f"Invalid or ambiguous physical note {n['id']}")
        ids.add(n["id"])
        starts.add(key)
        last_off[pitch] = off
    for p in data["pedals"]:
        if not 0 <= p["time"] <= duration or not 0 <= p["value"] <= 1:
            raise ValueError("Invalid native CC64 event.")


def write_midi(data, path):
    import mido

    # Constant tempo encodes already interpreted native seconds; it is not a
    # second score interpretation.
    midi = mido.MidiFile(type=0, ticks_per_beat=PPQ)
    track = midi.add_track("Piano")
    track.append(mido.MetaMessage("set_tempo", tempo=500000))
    events = []
    for n in data["notes"]:
        on, off = (round(n[k] * 2 * PPQ) for k in ("time", "release"))
        pitch, velocity = n["midi"], max(1, round(n["velocity"] * 127))
        events.append((off, 0, [mido.Message("note_off", note=pitch, velocity=0)]))
        events.append((on, 2, [
            mido.MetaMessage("text", text=HAND[n["hand"]] + str(n["finger"])),
            mido.Message("note_on", note=pitch, velocity=velocity)]))
    for p in data["pedals"]:
        events.append((round(p["time"] * 2 * PPQ), 1, [
            mido.Message("control_change", control=64, value=round(p["value"] * 127))]))
    previous = 0
    for tick, _, messages in sorted(events, key=lambda x: x[:2]):
        for msg in messages:
            track.append(msg.copy(time=tick - previous))
            previous = tick
    midi.save(path)


def compare(data, result):
    """Report all differences; never silently change canonical musical facts."""
    by_pitch = defaultdict(list)
    for i, n in enumerate(result["notes"]):
        by_pitch[n["pitch"]].append((i, n))
    matches, missing, ambiguous, used = [], [], [], set()
    for source in data["notes"]:
        possible = [(i, n) for i, n in by_pitch[source["midi"]]
                    if abs(n["start"] - source["time"]) <= TOLERANCE]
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
        "changedInputReleases": sum(abs(m["inputReleaseDeltaSeconds"]) > TOLERANCE for m in matches),
        "changedAttacks": sum(abs(m["attackDeltaSeconds"]) > TOLERANCE for m in matches),
        "changedReleases": sum(abs(m["releaseDeltaSeconds"]) > TOLERANCE for m in matches),
    }
    expected = [(p["time"], 64, round(p["value"] * 127)) for p in data["pedals"]]
    actual = result["pedals"]
    pedals_match = len(expected) == len(actual) and all(
        abs(a[0] - b[0]) <= TOLERANCE and tuple(a[1:]) == tuple(b[1:])
        for a, b in zip(expected, actual))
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
    if result["fps"] != fps or result["t0"] != 0 or count != round(data["duration"] * fps) + 1:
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
    if git("rev-parse", "HEAD") != UPSTREAM or git("status", "--porcelain", "--untracked-files=no"):
        raise ValueError("Use the pinned, unmodified upstream checkout.")
    if (checkout / "pianists").exists():
        raise ValueError("Use an upstream checkout without local pianist overrides.")
    source_hash, keyboard_hash = sha(source), sha(keyboard)
    data = json.loads(source.read_text())
    validate_source(data, keyboard_hash)
    out.mkdir(parents=True)
    midi, trajectory = out / "input.mid", out / "landmarks.json"
    write_midi(data, midi)
    env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy",
               PYTHONDONTWRITEBYTECODE="1")
    subprocess.run([sys.executable, "-B", str(checkout / "export3d.py"), str(midi),
                    str(trajectory), "--fps", str(args.fps), "--start", "0",
                    "--end", str(data["duration"])], cwd=out, env=env, check=True)
    result = json.loads(trajectory.read_text())
    validate_motion(data, result, args.fps)
    if sha(source) != source_hash or sha(keyboard) != keyboard_hash:
        raise ValueError("Native inputs changed during the experiment.")
    report = {
        "schema": "hand-thesia-research/v1", "nativeMotionArchive": False,
        "upstreamCommit": UPSTREAM,
        "performanceSHA256": source_hash, "nativeKeyboardSHA256": keyboard_hash,
        "inputMIDISHA256": sha(midi), "landmarksSHA256": sha(trajectory),
        "coordinateFrame": "upstream-keyboard: metres; X right from lowest-key left edge; Y away from player; Z up from white key tops",
        "landmarksPerHand": 27, "fps": args.fps, "frames": result["frames"],
        "nativePerformerRetargeted": False, "nativeContactVerified": False,
        "upstreamKeyboard": {k: result["keyboard"][k] for k in ("width", "white_length", "travel", "black_rise", "white_key")},
        "nativeKeyboardWidth": json.loads(keyboard.read_text())["keyboardWidth"],
        **compare(data, result),
    }
    with (out / "comparison.json").open("x", encoding="utf-8") as file:
        json.dump(report, file, ensure_ascii=False, allow_nan=False, indent=2)
        file.write("\n")
    print(json.dumps({k: report[k] for k in ("counts", "pedalEvents", "frames", "musicalFactsMatch")}, indent=2))
    print(f"Research only: {out}")


if __name__ == "__main__":
    main()

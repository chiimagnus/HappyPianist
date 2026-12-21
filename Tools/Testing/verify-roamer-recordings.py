#!/usr/bin/env python3
"""Verify original Roamer captures and locate one identical reference-score interval.

The MOV/WAV files are untouched. alignment.json gives offsets in each original
movie, derived from actual captured PCM, not an assumed UI/host clock offset.
Requires ffmpeg/ffprobe; no Python package dependencies.
"""
import array
import base64
import hashlib
import json
import math
import plistlib
import subprocess
import sys
import shutil
import time
import re
from pathlib import Path

RATE = 4000


def pcm(path, duration=None):
    args = ["ffmpeg", "-v", "error", "-i", str(path), "-map", "0:a:0",
            "-ac", "1", "-ar", str(RATE)]
    if duration is not None:
        args += ["-t", str(duration)]
    samples = array.array("h", subprocess.check_output(args + ["-f", "s16le", "-"]))
    if sys.byteorder != "little":
        samples.byteswap()
    return samples


def norm(values):
    return math.sqrt(sum(v * v for v in values))


def correlate(a, b, a_norm=None):
    denominator = (norm(a) if a_norm is None else a_norm) * norm(b)
    return sum(x * y for x, y in zip(a, b)) / denominator if denominator else 0


def locate(a, reference, lo, hi):
    # Find plausible offsets from a 10 ms RMS envelope, then compare actual
    # waveform at 4 kHz. Coarse envelope avoids periodic-note ambiguity.
    step = RATE // 100

    def envelope(x):
        return [norm(x[i:i + step]) for i in range(0, len(x) - step + 1, step)]

    ae, re = envelope(a), envelope(reference)
    an = norm(ae)
    starts = range(max(0, int(lo * 100)), min(int(hi * 100), len(re) - len(ae)) + 1)
    candidates = sorted(((correlate(ae, re[k:k+len(ae)], an), k) for k in starts),
                        reverse=True)[:6]
    an = norm(a)
    offsets = {i for _, k in candidates for i in range(max(0, k*step-step),
               min(len(reference)-len(a), k*step+step)+1)}
    score, offset = max((correlate(a, reference[k:k+len(a)], an), k) for k in offsets)
    assert score >= 0.90, f"Reference waveform does not match: {score}"
    return offset / RATE, score


def capture_reference(device, destination):
    """Copy a new, atomically published native render from the dedicated test App."""
    started = time.time_ns()
    deadline = time.monotonic() + 900
    while time.monotonic() < deadline:
        try:
            result = subprocess.run(
                ["xcrun", "simctl", "get_app_container", device,
                 "com.chiimagnus.HappyPianistAVP", "data"],
                capture_output=True, text=True, timeout=15)
        except subprocess.TimeoutExpired:
            continue
        if result.returncode == 0:
            folder = Path(result.stdout.strip()) / "tmp"
            for candidate in folder.glob("recital-render-*.caf"):
                if not re.fullmatch(r"recital-render-[0-9a-fA-F-]{36}\.caf", candidate.name):
                    continue
                try:
                    if candidate.stat().st_mtime_ns < started:
                        continue
                    # The player publishes the final name only after the CAF closes.
                    with candidate.open("rb") as source, destination.open("xb") as output:
                        shutil.copyfileobj(source, output)
                except FileNotFoundError:
                    continue
                print("Captured native reference:", destination, flush=True)
                return
        time.sleep(1)
    raise RuntimeError("No completed native render from this test session")


def digest(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def linked_inputs(score, performance):
    if any(path.is_symlink() or not path.is_file() for path in (score, performance)):
        raise ValueError("Use the linked source files, not symbolic links or folders")
    score, performance = score.resolve(strict=True), performance.resolve(strict=True)
    if score.parent != performance.parent or performance.suffix.lower() != ".hpperformance":
        raise ValueError("The source score and .hpperformance must be linked beside each other")
    score_hash = digest(score)
    # Same outer-size ceiling as the App's library reader.
    ceiling = 96 * 1024 * 1024
    with performance.open("rb") as file:
        raw = file.read(ceiling + 1)
    if len(raw) > ceiling:
        raise ValueError("The performance file exceeds the library limit")
    envelope = json.loads(raw)
    plan_text = envelope["planJSON"]
    if envelope["version"] not in (1, 2) or not isinstance(plan_text, str):
        raise ValueError("Expected a current .hpperformance file with its original planJSON")
    title = envelope["title"].strip()
    if not title:
        raise ValueError("The performance version must have a selectable title")
    plan = json.loads(plan_text)
    if plan["sourceScoreIdentity"]["scoreRevision"] != score_hash:
        raise ValueError("The performance plan is for a different score revision")
    plan_hash = hashlib.sha256(plan_text.encode("utf-8")).hexdigest()
    motion = envelope.get("motion")
    if motion is not None and (motion["identities"]["score"], motion["identities"]["plan"]) != (score_hash, plan_hash):
        raise ValueError("The embedded motion is for a different score or plan")
    return {
        "scoreSHA256": score_hash, "planSHA256": plan_hash,
        "performanceSHA256": hashlib.sha256(raw).hexdigest(),
        "keyboardSHA256": plan["physicalKeyPlan"]["planning"]["configuration"]["keyboardSHA256"],
        "performanceTitle": title,
        "motionTitle": motion["title"] if motion is not None else "",
    }


def verify_selection(inputs, preferences, stage):
    selection = plistlib.loads(plistlib.loads(preferences.read_bytes())["recital.lastLibrarySelection"])
    if (selection["scoreHash"], selection["archiveID"]) != (inputs["scoreSHA256"], inputs["performanceSHA256"]):
        raise ValueError("The App did not prepare the requested score and performance version")
    data = stage.read_bytes()
    geometry = json.loads(data)["piano"]["geometry"]
    keyboard = (stage.parent / geometry["file"]).resolve(strict=True)
    if not keyboard.is_relative_to(stage.parent.resolve()):
        raise ValueError("The keyboard geometry is outside the built stage resource")
    if digest(keyboard) != geometry["sha256"] or geometry["sha256"] != inputs["keyboardSHA256"]:
        raise ValueError("The built stage does not contain the keyboard used by this plan")
    return hashlib.sha256(data).hexdigest(), {
        "scoreSHA256": selection["scoreHash"], "performanceSHA256": selection["archiveID"],
    }


def main():
    if len(sys.argv) == 4 and sys.argv[1] == "capture":
        capture_reference(sys.argv[2], Path(sys.argv[3]))
        return
    if len(sys.argv) == 4 and sys.argv[1] == "linked-inputs":
        print(json.dumps(linked_inputs(*map(Path, sys.argv[2:])), ensure_ascii=False))
        return
    if len(sys.argv) != 7:
        raise SystemExit("Usage: verify-roamer-recordings.py RUN INPUTS APP_PREFERENCES STAGE REFERENCE_CAF SOUNDFONT")
    root, inputs_file, preferences, stage, source, soundfont = map(Path, sys.argv[1:])
    inputs = json.loads(inputs_file.read_bytes())
    stage_hash, selected = verify_selection(inputs, preferences, stage)
    source_hash, soundfont_hash = digest(source), digest(soundfont)
    evidence = []
    for path in (root / "attachments").glob("*.json"):
        record = json.loads(path.read_text())
        if isinstance(record, dict) and "recording" in record and "viewpoint" in record:
            evidence.append(record)
    assert {x["viewpoint"] for x in evidence} == {"fullStage", "hands", "overhead", "pedals"}
    assert len(evidence) == 4
    windows = {(x["referenceWindowStart"], x["referenceWindowEnd"], x["referenceTitle"]) for x in evidence}
    assert len(windows) == 1
    start, end, title = windows.pop()
    reference = pcm(source, end + 12)
    results = []
    for item in evidence:
        receipt = item["recording"]
        folder = root / "artifacts" / receipt["directoryName"]
        manifest_bytes = (folder / "recording.json").read_bytes()
        assert base64.b64decode(receipt["manifestData"]) == manifest_bytes
        manifest = json.loads(manifest_bytes)
        assert manifest["state"] == "completed"
        movie = folder / receipt["movieFile"]
        subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", str(movie),
                        "-fps_mode", "passthrough", "-enc_time_base:v", "demux",
                        "-f", "null", "-"], check=True)
        for stream in ("v:0", "a:0"):
            packets = json.loads(subprocess.check_output([
                "ffprobe", "-v", "error", "-select_streams", stream, "-show_packets",
                "-show_entries", "packet=pts,dts", "-of", "json", str(movie)]))["packets"]
            assert packets
            for field in ("pts", "dts"):
                times = [int(p[field]) for p in packets]
                assert all(b > a for a, b in zip(times, times[1:])), (item["viewpoint"], field)
        # Compare native samples before downmix/resampling. Different container
        # packet boundaries can change a resampler rounding by one LSB.
        def native_pcm(path):
            return subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(path),
                                            "-map", "0:a:0", "-f", "s16le", "-"])

        raw = folder / manifest["rawAudioFile"]
        assert native_pcm(movie) == native_pcm(raw), "MOV and retained native PCM differ"
        captured = pcm(movie)
        duration = receipt["durationSeconds"]
        assert abs(len(captured) / RATE - duration) <= 1 / RATE
        assert norm(captured) > 0, "Silent recording"
        offset, correlation = locate(captured, reference,
                                     max(0, item["clockBeforeStart"] - 1),
                                     item["clockWhenReady"] + 1)
        assert offset <= start and offset + duration >= end, (item["viewpoint"], offset, duration, start, end)
        # Check both ends independently for clock drift rather than relying on
        # one full-window correlation. Reference offsets use the actual PCM.
        first, last = captured[:RATE*2], captured[-RATE*2:]
        reference_index = round(offset*RATE)
        first_correlation = correlate(first, reference[reference_index:reference_index+len(first)])
        last_index = reference_index + len(captured) - len(last)
        last_correlation = correlate(last, reference[last_index:last_index+len(last)])
        assert min(first_correlation, last_correlation) >= 0.85
        result = {"viewpoint": item["viewpoint"], "pose": item["pose"],
                  "directory": receipt["directoryName"], "sourceStartSeconds": offset,
                  "movieWindowSeconds": [start-offset, end-offset],
                  "durationSeconds": duration, "nativePCMExactMatch": True, "waveformCorrelation": correlation,
                  "firstCorrelation": first_correlation, "lastCorrelation": last_correlation,
                  "videoFrames": manifest["statistics"]["videoFrames"],
                  "videoFirstOffsetSeconds": manifest["statistics"]["firstVideoOffsetSeconds"]}
        results.append(result)
        print(json.dumps(result, ensure_ascii=False), flush=True)
    output = {"referenceTitle": title, "sourceSHA256": source_hash,
              "inputs": inputs, "appSelection": selected, "stageConfigurationSHA256": stage_hash, "soundFontSHA256": soundfont_hash,
              "referenceWindowSeconds": [start, end], "alignmentResolutionSeconds": 1/RATE,
              "takes": results}
    (root / "alignment.json").write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()

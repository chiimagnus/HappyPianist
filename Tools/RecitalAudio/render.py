#!/usr/bin/env python3
"""Render one natively validated R1 performance with the pinned complete Salamander source."""
from pathlib import Path
import argparse
import array
import hashlib
import json
import math
import os
import struct
import subprocess
import sys

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
RATE = 48000
SFIZZ_REVISION = "342cd99dd9eec2cab8f750db23f32f77492177df"
SAMPLE_REVISION = "3382bf9496bba2486f5ab0de55a264d1dfc38404"


def digest(path):
    value = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            value.update(chunk)
    return value.hexdigest()


def read_json(path):
    def reject(value):
        raise ValueError("Nonfinite JSON number: " + value)
    return json.loads(path.read_text(), parse_constant=reject)


def verify_samples(root):
    files = {}
    for line in (HERE / "salamander.sha256").read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        expected, separator, name = line.partition("  ")
        path = (root / name).resolve()
        if (not separator or len(expected) != 64 or
                any(value not in "0123456789abcdef" for value in expected) or
                name in files or not path.is_relative_to(root)):
            raise ValueError("Invalid pinned sample manifest")
        if digest(path) != expected:
            raise ValueError("Missing or changed Salamander source: " + name)
        files[name] = expected
    if len(files) != 667:
        raise ValueError("Incomplete pinned Salamander manifest")
    return files


def variable_length(value):
    if not 0 <= value < 0x10000000:
        raise ValueError("MIDI delta exceeds the SMF range")
    result = [value & 127]
    while value >> 7:
        value >>= 7
        result.insert(0, (value & 127) | 128)
    return bytes(result)


def projection(piece):
    """Project already interpreted seconds; never parse notation or plan a second performance."""
    events = [(0, -2, [144, 13, 1]), (960, -2, [128, 13, 0]), (0, -1, [176, 98, 127])]
    quantization = []
    duration = piece["duration"]
    if not isinstance(duration, (int, float)) or not math.isfinite(duration) or duration <= 0:
        raise ValueError("Invalid performance duration")
    for note in piece["notes"]:
        times = [note["time"], note["release"]]
        if not all(isinstance(value, (int, float)) and math.isfinite(value) for value in times):
            raise ValueError("Invalid physical note times")
        on, off = [round(value * RATE) for value in times]
        midi, velocity = note["midi"], note["velocity"]
        if (type(midi) is not int or not 21 <= midi <= 108 or
                not isinstance(velocity, (int, float)) or not math.isfinite(velocity) or
                not 0 < velocity <= 1 or not 0 <= on < off <= math.ceil(duration * RATE)):
            raise ValueError("Physical note cannot be represented by this MIDI projection")
        velocity = round(velocity * 127)
        if velocity == 0:
            raise ValueError("Velocity would become a MIDI note-off")
        events.extend([(on, 2, [144, midi, velocity]), (off, 0, [128, midi, 0])])
        quantization.extend(abs(round(value * RATE) / RATE - value) for value in times)
    for pedal in piece["pedals"]:
        time, value = pedal["time"], pedal["value"]
        if not all(isinstance(item, (int, float)) and math.isfinite(item) for item in (time, value)):
            raise ValueError("Invalid pedal event")
        if not 0 <= time <= duration or not 0 <= value <= 1:
            raise ValueError("Pedal event outside the performance")
        events.append((round(time * RATE), 1, [176, 64, round(value * 127)]))
        quantization.append(abs(round(time * RATE) / RATE - time))
    if not piece["notes"]:
        raise ValueError("A recital needs physical notes")
    events.sort(key=lambda event: (event[0], event[1]))
    # ponytail: 每个MIDI tick为一个48kHz采样；此处120 BPM只编码已完成的速度解释，不改源曲谱速度。
    track = bytearray([0, 255, 81, 3, 7, 161, 32])
    previous = 0
    for sample, _, data in events:
        track += variable_length(sample - previous) + bytes(data)
        previous = sample
    end = round(duration * RATE)
    track += variable_length(end - previous) + bytes([255, 47, 0])
    midi = b"MThd" + struct.pack(">IHHH", 6, 0, 1, 24000) + b"MTrk" + struct.pack(">I", len(track)) + track
    ledger = "".join(f"{sample} {data[0]} {data[1]} {data[2]}\n" for sample, _, data in events)
    return midi, ledger, {
        "physicalNotes": len(piece["notes"]), "pedalEvents": len(piece["pedals"]),
        "events": len(events), "sampleRate": RATE, "maximumTimeQuantizationSeconds": max(quantization),
        "eventOrder": "physical note-off, CC64, note-on; stable within kind",
        "preset": {"retunedKeyswitch": 13, "CC98": 127, "otherControls": "unmodified SFZ defaults"},
    }


def run(command, output, name, timeout):
    with (output / (name + ".stdout")).open("x") as stdout, (output / (name + ".stderr")).open("x") as stderr:
        result = subprocess.run([str(value) for value in command], stdout=stdout, stderr=stderr, timeout=timeout)
    if result.returncode:
        raise RuntimeError(f"{name} exited {result.returncode}; see its retained logs")


def require_current_plan(piece, plan, source_hash, keyboard_hash):
    """Check the archive version/identity after the actual Core reconstruction has succeeded."""
    if not isinstance(piece, dict) or not isinstance(plan, dict):
        raise ValueError("Native archive metadata must be JSON objects")
    source = piece.get("source")
    physical = plan.get("physicalKeyPlan")
    if not isinstance(source, dict) or not isinstance(physical, dict):
        raise ValueError("Native archive is missing source or physical ownership")
    record = physical.get("planning")
    configuration = source.get("jointPlanning")
    if (not isinstance(record, dict) or not isinstance(source.get("handAllocation"), dict) or
            not isinstance(plan.get("sourceScoreIdentity"), dict) or not isinstance(plan.get("id"), dict) or
            not isinstance(source.get("nativePlanID"), str) or not source["nativePlanID"]):
        raise ValueError("Native archive is missing canonical planning identities")
    if (piece.get("performanceSchemaVersion") != 2 or
            source.get("interpretationProfile") != "r1-piano-physical-ownership-v6" or
            source.get("physicalKeyPlanSchemaVersion") != 3 or
            physical.get("schemaVersion") != 3 or
            physical.get("interpretationProfileID") != source.get("interpretationProfile") or
            not isinstance(configuration, dict) or configuration != record.get("configuration") or
            configuration.get("keyboardSHA256") != keyboard_hash or
            configuration.get("leadInSeconds") != piece.get("leadInSeconds") or
            source.get("handAllocation", {}).get("keyboardSHA256") != keyboard_hash or
            source.get("sha256") != source_hash or
            plan.get("sourceScoreIdentity", {}).get("scoreRevision") != source_hash or
            source.get("nativePlanID") != plan.get("id", {}).get("rawValue") or
            any(not isinstance(piece.get(key), str) for key in ("id", "title", "composer")) or
            not piece["id"] or not piece["title"]):
        raise ValueError("Native archive requires the current complete Core planning contract and identical inputs")


def inspect_audio(path, result, minimum_seconds):
    """Inspect the renderer's exact float32 WAV; frame metadata never comes from a guessed duration."""
    if not isinstance(result, dict):
        raise ValueError("Missing complete audio render result")
    frames = result.get("frames")
    if (type(frames) is not int or not 0 < frames <= (0xffffffff - 36) // 8 or
            result.get("complete") is not True or result.get("finalActiveVoices") != 0 or
            frames / RATE < minimum_seconds or path.stat().st_size != 44 + frames * 8):
        raise ValueError("Incomplete audio or inconsistent frame count")
    with path.open("rb") as stream:
        header = stream.read(44)
        expected = (b"RIFF", 36 + frames * 8, b"WAVE", b"fmt ", 16, 3, 2,
                    RATE, RATE * 8, 8, 32, b"data", frames * 8)
        if len(header) != 44 or struct.unpack("<4sI4s4sIHHIIHH4sI", header) != expected:
            raise ValueError("Audio differs from the renderer's declared float32 stereo WAV")
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            samples = array.array("f")
            samples.frombytes(chunk)
            if sys.byteorder != "little":
                samples.byteswap()
            if not all(math.isfinite(value) for value in samples):
                raise ValueError("Nonfinite audio cannot enter a native archive")
    return {"sampleRate": RATE, "channels": 2, "frameCount": frames}


def write_new_json(path, value):
    # Publish only a fully written JSON file and never replace an existing result.
    partial = path.with_name(path.name + ".partial")
    with partial.open("x") as stream:
        json.dump(value, stream, ensure_ascii=False, indent=2, allow_nan=False)
        stream.write("\n")
    os.link(partial, path)
    partial.unlink()


def assemble_native_archive(output, paths, piece, inputs, native_plan_hash, audio_hash, result):
    """Publish the private catalog last; a failed assembly retains evidence without a usable catalog."""
    plan_path = output / "native-plan.json"
    plan = read_json(plan_path)
    require_current_plan(piece, plan, inputs["source"]["sha256"], inputs["keyboard"]["sha256"])
    audio_path = output / "audio.wav"
    audio = inspect_audio(audio_path, result, piece["duration"])
    source_name = "score.mxl" if paths["source"].suffix.lower() == ".mxl" else "score.musicxml"
    files = {
        source_name: (paths["source"], inputs["source"]["sha256"]),
        "performance.json": (paths["performance"], inputs["performance"]["sha256"]),
        "piano-geometry.json": (paths["keyboard"], inputs["keyboard"]["sha256"]),
        "plan.json": (plan_path, native_plan_hash),
        "audio.wav": (audio_path, audio_hash),
    }
    archive = output / "R1Recitals.bundle"
    archive.mkdir(exist_ok=False)
    copied = {}
    for name, (source, expected) in files.items():
        destination = archive / name
        checksum = hashlib.sha256()
        with source.open("rb") as reader, destination.open("xb") as writer:
            for chunk in iter(lambda: reader.read(1024 * 1024), b""):
                writer.write(chunk)
                checksum.update(chunk)
        if checksum.hexdigest() != expected or digest(destination) != expected:
            raise ValueError("Archive input changed while copying: " + name)
        copied[name] = expected
    if any(digest(paths[key]) != item["sha256"] for key, item in inputs.items()):
        raise ValueError("A performance input or executable changed during archive assembly")
    for name, (source, expected) in files.items():
        if digest(source) != expected:
            raise ValueError("Archive source changed before catalog publication: " + name)
    def reference(name):
        return {"file": name, "sha256": copied[name]}
    manifest = {
        "version": 2, "id": piece["id"], "leadInSeconds": piece["leadInSeconds"],
        "performance": reference("performance.json"), "score": reference(source_name),
        "plan": reference("plan.json"), "keyboard": reference("piano-geometry.json"),
        "audio": {**reference("audio.wav"), **audio},
    }
    write_new_json(archive / "manifest.json", manifest)
    write_new_json(archive / "catalog.json", {"version": 1, "pieces": [{
        "id": piece["id"], "title": piece["title"], "composer": piece["composer"], "manifest": "manifest.json",
    }]})
    return {"path": str(archive), "manifestVersion": 2,
            "scope": "Same-source audio, keys and notation archive; no spatial assets or R1 completion claim",
            "files": {**copied, "manifest.json": digest(archive / "manifest.json"),
                      "catalog.json": digest(archive / "catalog.json")}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("source", "performance", "keyboard", "samples", "performance-export", "renderer", "output"):
        parser.add_argument("--" + name, required=True, type=Path)
    arguments = parser.parse_args()
    paths = {key: value.resolve() for key, value in vars(arguments).items()}
    output = paths.pop("output")
    if output.is_relative_to(REPO) and not output.is_relative_to(REPO / ".build"):
        raise ValueError("Use a new private output directory outside the repository or within .build")
    output.mkdir(parents=True, exist_ok=False)
    receipt = {"status": "preparing", "scope": "Offline audio candidate; no motion or musical-quality acceptance"}
    receipt_path = output / "receipt.json"
    try:
        inputs = {key: {"path": str(path), "sha256": digest(path)}
                  for key, path in paths.items() if key != "samples"}
        tool_files = [HERE / name for name in ("render.py", "render.cpp", "CMakeLists.txt", "salamander.sha256")]
        tools = {path.name: digest(path) for path in tool_files}
        receipt.update(inputs=inputs, tools=tools, sampleRevision=SAMPLE_REVISION)
        receipt_path.write_text(json.dumps(receipt, indent=2) + "\n")
        samples = verify_samples(paths["samples"])
        run([paths["renderer"], "--engine-info"], output, "engine-info", 30)
        engine = read_json(output / "engine-info.stdout")
        expected = {"sfizzRevision": SFIZZ_REVISION, "sampleRate": RATE, "blockFrames": 256,
                    "polyphony": 256, "sampleQuality": 2, "floatingPoint": "no-fast-math; fp-contract=off"}
        if engine != expected:
            raise ValueError("Renderer differs from the pinned, strictly compiled engine")
        run([paths["performance_export"], "--recital-plan", paths["source"], paths["performance"],
             paths["keyboard"], output / "native-plan.json"], output, "native-plan", 300)
        piece = read_json(paths["performance"])
        require_current_plan(piece, read_json(output / "native-plan.json"), inputs["source"]["sha256"], inputs["keyboard"]["sha256"])
        midi, ledger, details = projection(piece)
        (output / "performance.mid").write_bytes(midi)
        (output / "events.tsv").write_text(ledger)
        receipt.update(status="rendering", engine=engine, projection=details, sampleFiles=len(samples),
                       nativePlanSHA256=digest(output / "native-plan.json"))
        receipt_path.write_text(json.dumps(receipt, indent=2) + "\n")
        partial = output / "audio.partial.wav"
        run([paths["renderer"], paths["samples"] / "Salamander Grand Piano V3.sfz",
             output / "events.tsv", repr(piece["duration"]), partial, output / "voices.csv"],
            output, "render", 900)
        result = read_json(output / "render.stdout")
        if result.get("complete") is not True or result.get("finalActiveVoices") != 0:
            raise ValueError("Audio did not finish naturally")
        if any(digest(paths[key]) != value["sha256"] for key, value in inputs.items()):
            raise ValueError("A performance input or executable changed during rendering")
        if verify_samples(paths["samples"]) != samples or any(digest(path) != tools[path.name] for path in tool_files):
            raise ValueError("Sample source or render tool changed during rendering")
        if partial.stat().st_size != 44 + result["frames"] * 8:
            raise ValueError("Incomplete float32 stereo WAV")
        audio_hash = digest(partial)
        os.link(partial, output / "audio.wav")
        partial.unlink()
        archive = assemble_native_archive(output, paths, piece, inputs, receipt["nativePlanSHA256"], audio_hash, result)
        receipt.update(status="rendered", result=result, audioSHA256=audio_hash, nativeArchive=archive,
                       midiSHA256=digest(output / "performance.mid"), ledgerSHA256=digest(output / "events.tsv"))
    except Exception as error:
        receipt.update(status="failed", error=str(error))
        raise
    finally:
        receipt_path.write_text(json.dumps(receipt, indent=2) + "\n")
    print(f"Rendered complete audio candidate: {output / 'audio.wav'}")
    print(f"Assembled private native audio/keys/notation archive: {output / 'R1Recitals.bundle'}")
    print("Review raw audio and loudness-matched listening before product acceptance; spatial performance remains separate.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)

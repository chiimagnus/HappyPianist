#!/usr/bin/env python3
"""Render one natively validated R1 performance with the pinned complete Salamander source."""
from pathlib import Path
import argparse
import hashlib
import json
import math
import os
import struct
import subprocess
import sys

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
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
        receipt.update(status="rendered", result=result, audioSHA256=audio_hash,
                       midiSHA256=digest(output / "performance.mid"), ledgerSHA256=digest(output / "events.tsv"))
    except Exception as error:
        receipt.update(status="failed", error=str(error))
        raise
    finally:
        receipt_path.write_text(json.dumps(receipt, indent=2) + "\n")
    print(f"Rendered complete audio candidate: {output / 'audio.wav'}")
    print("Review raw audio and loudness-matched listening before product acceptance.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)

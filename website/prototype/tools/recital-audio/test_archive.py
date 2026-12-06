#!/usr/bin/env python3
"""Test native archive publication using a real Core reconstruction and explicitly synthetic PCM format controls."""
from pathlib import Path
import argparse
import copy
import hashlib
import json
import math
import struct
import subprocess
import sys
import unittest
import render

CONFIG = None


class ArchiveTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = CONFIG.output.resolve()
        cls.root.mkdir(parents=True, exist_ok=False)
        cls.paths = {key: getattr(CONFIG, key).resolve()
                     for key in ("source", "performance", "keyboard", "performance_export")}
        cls.inputs = {key: {"path": str(path), "sha256": render.digest(path)}
                      for key, path in cls.paths.items()}
        command = [str(cls.paths["performance_export"]), "--recital-plan", str(cls.paths["source"]),
                   str(cls.paths["performance"]), str(cls.paths["keyboard"]), str(cls.root / "native-plan.json")]
        checked = subprocess.run(command, capture_output=True, text=True, timeout=300)
        (cls.root / "native.stdout").write_text(checked.stdout)
        (cls.root / "native.stderr").write_text(checked.stderr)
        cls.native_record = {"command": command, "exitCode": checked.returncode}
        if checked.returncode:
            raise RuntimeError("The real Core reconstruction failed: " + checked.stderr)
        cls.piece = render.read_json(cls.paths["performance"])
        cls.plan_bytes = (cls.root / "native-plan.json").read_bytes()
        cls.plan_hash = hashlib.sha256(cls.plan_bytes).hexdigest()
        render.require_current_plan(cls.piece, json.loads(cls.plan_bytes),
                                    cls.inputs["source"]["sha256"], cls.inputs["keyboard"]["sha256"])

    def case(self, name):
        folder = self.root / name
        folder.mkdir()
        (folder / "native-plan.json").write_bytes(self.plan_bytes)
        frames = math.ceil(self.piece["duration"] * render.RATE) + 1
        header = struct.pack("<4sI4s4sIHHIIHH4sI", b"RIFF", 36 + frames * 8, b"WAVE", b"fmt ",
                             16, 3, 2, render.RATE, render.RATE * 8, 8, 32, b"data", frames * 8)
        (folder / "audio.wav").write_bytes(header + bytes(frames * 8))
        return folder, copy.deepcopy(self.piece), dict(self.paths), {
            "frames": frames, "complete": True, "finalActiveVoices": 0,
        }

    def assemble(self, folder, piece, paths, result, audio_hash=None):
        return render.assemble_native_archive(folder, paths, piece, self.inputs, self.plan_hash,
                                             audio_hash or render.digest(folder / "audio.wav"), result)

    def assert_unpublished(self, folder):
        self.assertFalse((folder / "R1Recitals.bundle/catalog.json").exists())
        self.assertFalse((folder / "R1Recitals.bundle/manifest.json").exists())

    def test_same_source_archive_has_keyboard_and_exact_copied_assets(self):
        folder, piece, paths, result = self.case("positive")
        record = self.assemble(folder, piece, paths, result)
        archive = folder / "R1Recitals.bundle"
        manifest = render.read_json(archive / "manifest.json")
        catalog = render.read_json(archive / "catalog.json")
        self.assertEqual(manifest["version"], 2)
        self.assertEqual(manifest["keyboard"]["sha256"], self.inputs["keyboard"]["sha256"])
        self.assertEqual(manifest["audio"]["frameCount"], result["frames"])
        self.assertEqual(manifest["audio"]["sampleRate"], render.RATE)
        self.assertEqual(manifest["audio"]["channels"], 2)
        self.assertEqual(catalog["pieces"][0]["id"], piece["id"])
        self.assertNotIn("spatial", manifest)
        for name, expected in record["files"].items():
            self.assertEqual(render.digest(archive / name), expected)
        for kind in ("score", "performance", "plan", "keyboard", "audio"):
            self.assertEqual(render.digest(archive / manifest[kind]["file"]), manifest[kind]["sha256"])

    def test_existing_archive_is_never_overwritten(self):
        folder, piece, paths, result = self.case("existing")
        record = self.assemble(folder, piece, paths, result)
        with self.assertRaises(FileExistsError):
            self.assemble(folder, piece, paths, result)
        for name, expected in record["files"].items():
            self.assertEqual(render.digest(folder / "R1Recitals.bundle" / name), expected)

    def test_changed_or_missing_source_cannot_publish(self):
        for kind in ("changed", "missing"):
            with self.subTest(kind=kind):
                folder, piece, paths, result = self.case(kind + "-source")
                alternative = folder / "source.musicxml"
                if kind == "changed":
                    alternative.write_bytes(paths["source"].read_bytes() + b"\n")
                paths["source"] = alternative
                with self.assertRaises((OSError, ValueError)):
                    self.assemble(folder, piece, paths, result)
                self.assert_unpublished(folder)

    def test_plan_or_audio_bytes_cannot_change_after_native_validation(self):
        for kind in ("plan", "audio"):
            with self.subTest(kind=kind):
                folder, piece, paths, result = self.case(kind + "-changed")
                audio_hash = render.digest(folder / "audio.wav")
                if kind == "plan":
                    path = folder / "native-plan.json"
                    path.write_bytes(path.read_bytes() + b"\n")
                else:
                    with (folder / "audio.wav").open("r+b") as stream:
                        stream.seek(44)
                        stream.write(struct.pack("<f", 0.125))
                with self.assertRaises(ValueError):
                    self.assemble(folder, piece, paths, result, audio_hash=audio_hash)
                self.assert_unpublished(folder)

    def test_wav_header_frames_and_pcm_are_actually_inspected(self):
        for kind in ("rate", "format", "truncated", "nonfinite", "unreleased"):
            with self.subTest(kind=kind):
                folder, piece, paths, result = self.case("wav-" + kind)
                path = folder / "audio.wav"
                with path.open("r+b") as stream:
                    if kind == "rate":
                        stream.seek(24); stream.write(struct.pack("<I", 44100))
                    elif kind == "format":
                        stream.seek(20); stream.write(struct.pack("<H", 1))
                    elif kind == "truncated":
                        stream.truncate(path.stat().st_size - 8)
                    elif kind == "nonfinite":
                        stream.seek(44); stream.write(struct.pack("<f", float("nan")))
                    else:
                        result["finalActiveVoices"] = 1
                with self.assertRaises(ValueError):
                    self.assemble(folder, piece, paths, result)
                self.assert_unpublished(folder)

    def test_retired_and_mismatched_planning_contracts_cannot_publish(self):
        for kind in ("profile", "schema", "missing-planning", "keyboard", "lead", "plan-id"):
            with self.subTest(kind=kind):
                folder, piece, paths, result = self.case("contract-" + kind)
                source = piece["source"]
                if kind == "profile":
                    source["interpretationProfile"] = "r1-piano-physical-ownership-v5"
                elif kind == "schema":
                    source["physicalKeyPlanSchemaVersion"] = 2
                elif kind == "missing-planning":
                    source.pop("jointPlanning")
                elif kind == "keyboard":
                    source["jointPlanning"]["keyboardSHA256"] = "0" * 64
                elif kind == "lead":
                    piece["leadInSeconds"] += 1
                else:
                    source["nativePlanID"] += "-changed"
                with self.assertRaises(ValueError):
                    self.assemble(folder, piece, paths, result)
                self.assert_unpublished(folder)

    def test_malformed_json_objects_cannot_publish(self):
        plan = json.loads(self.plan_bytes)
        for replacement in (None, [], "invalid"):
            with self.subTest(value=replacement):
                with self.assertRaises(ValueError):
                    render.require_current_plan(replacement, plan, "0" * 64, "0" * 64)
                changed = copy.deepcopy(self.piece)
                changed["source"] = replacement
                with self.assertRaises(ValueError):
                    render.require_current_plan(changed, plan, "0" * 64, "0" * 64)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("source", "performance", "keyboard", "performance-export", "output"):
        parser.add_argument("--" + key, type=Path, required=True)
    CONFIG, remaining = parser.parse_known_args()
    if CONFIG.output.exists():
        parser.error("Use a new private test directory")
    watched = [Path(__file__).resolve(), render.HERE / "render.py"] + [
        getattr(CONFIG, key).resolve() for key in ("source", "performance", "keyboard", "performance_export")]
    before = {str(path): render.digest(path) for path in watched}
    program = unittest.main(argv=[__file__, *remaining], exit=False)
    result = program.result
    unchanged = all(render.digest(Path(path)) == value for path, value in before.items())
    summary = {
        "scope": "Real Core source/plan gate plus synthetic silent PCM format/transaction controls; not audio or motion acceptance",
        "testsRun": result.testsRun, "failures": [(str(test), error) for test, error in result.failures],
        "errors": [(str(test), error) for test, error in result.errors],
        "nativeCheck": getattr(ArchiveTests, "native_record", None), "inputs": before,
        "inputsUnchanged": unchanged, "successful": result.wasSuccessful() and unchanged,
    }
    with (CONFIG.output / "summary.json").open("x") as stream:
        json.dump(summary, stream, indent=2); stream.write("\n")
    sys.exit(0 if summary["successful"] else 1)

#!/usr/bin/env python3
"""Exercise the actual offline renderer; retain failures in a new private output directory."""
from pathlib import Path
import argparse
import array
import json
import math
import struct
import subprocess
import sys
import unittest
import render

CONFIG = None


class RenderingTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = CONFIG.output.resolve()
        cls.root.mkdir(parents=True, exist_ok=False)
        cls.sample = CONFIG.samples.resolve() / "Samples/rel18.flac"
        expected = dict((line.partition("  ")[2], line.partition("  ")[0])
                        for line in (render.HERE / "salamander.sha256").read_text().splitlines()
                        if line and not line.startswith("#"))
        if render.digest(cls.sample) != expected["Samples/rel18.flac"]:
            raise ValueError("Changed release sample")
        cls.sfz = cls.root / "release.sfz"
        cls.sfz.write_text("<global> note_polyphony=1 off_time=0.5\n"
                           "<region> sample=*sine key=38 ampeg_release=0.01\n"
                           f"<region> sample={cls.sample} key=38 trigger=release group=3\n")
        cls.receipts = []

    @classmethod
    def tearDownClass(cls):
        (cls.root / "cases.json").write_text(json.dumps(cls.receipts, indent=2) + "\n")

    def invoke(self, name, ledger, duration="1", sfz=None, wav=None):
        folder = self.root / name
        folder.mkdir()
        source = folder / "events.tsv"
        source.write_text(ledger)
        wav = wav or folder / "audio.wav"
        result = subprocess.run([str(CONFIG.renderer.resolve()), str(sfz or self.sfz), str(source),
                                 duration, str(wav), str(folder / "voices.csv")],
                                capture_output=True, text=True, timeout=90)
        (folder / "stdout.txt").write_text(result.stdout)
        (folder / "stderr.txt").write_text(result.stderr)
        record = {"case": name, "exitCode": result.returncode, "stderr": result.stderr}
        if result.returncode in (0, 2):
            record["result"] = json.loads(result.stdout)
        if wav.exists():
            record["audioSHA256"] = render.digest(wav)
        self.receipts.append(record)
        return result, wav, record

    def test_reject_malformed_or_incomplete_ledgers_before_output(self):
        invalid = {
            "empty": "", "partial-row": "0 144 38 100\n10 128 38\n",
            "trailing-data": "0 144 38 100 garbage\n",
            "negative": "-1 144 38 100\n", "overflow": "9999999999999999999999 144 38 100\n",
            "channel": "0 145 38 100\n", "byte-range": "0 144 38 128\n",
            "orphan-off": "0 128 38 0\n", "double-on": "0 144 38 100\n1 144 38 100\n",
            "held-key": "0 144 38 100\n", "held-pedal": "0 176 64 127\n",
            "unordered": "10 144 38 100\n9 128 38 0\n",
            "zero-velocity": "0 144 38 0\n",
        }
        for name, ledger in invalid.items():
            with self.subTest(name=name):
                result, wav, _ = self.invoke("invalid-" + name, ledger)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(wav.exists())

    def test_reject_invalid_durations_before_output(self):
        for index, duration in enumerate(("0", "-1", "nan", "inf", "1suffix", "1e90", ".0001")):
            with self.subTest(duration=duration):
                result, wav, _ = self.invoke("duration-" + str(index), "0 144 38 100\n480 128 38 0\n", duration)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(wav.exists())

    def test_delayed_release_every_actual_block_phase(self):
        for phase in range(256):
            with self.subTest(phase=phase):
                ledger = ("0 176 64 127\n0 144 38 106\n"
                          f"{256 + phase} 128 38 0\n{512 + phase} 144 38 106\n"
                          f"{768 + phase} 128 38 0\n{1024 + phase} 176 64 0\n")
                result, wav, record = self.invoke("phase-" + str(phase), ledger)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertTrue(record["result"]["complete"])
                self.assertEqual(record["result"]["finalActiveVoices"], 0)
                raw = wav.read_bytes()
                self.assertEqual(raw[:4], b"RIFF")
                self.assertEqual(struct.unpack_from("<I", raw, 40)[0], len(raw) - 44)
                self.assertEqual(len(raw), 44 + record["result"]["frames"] * 8)
                values = array.array("f")
                values.frombytes(raw[44:])
                self.assertTrue(all(math.isfinite(value) for value in values))
                self.assertGreater(max(abs(value) for value in values), 0)
                self.assertLessEqual(max(abs(value) for value in values[-2 * 48000 * 2:]), 1e-7)
                wav.unlink()

    def test_existing_audio_is_never_overwritten(self):
        first, wav, _ = self.invoke("first-output", "0 144 38 100\n4800 128 38 0\n")
        self.assertEqual(first.returncode, 0, first.stderr)
        before = render.digest(wav)
        second, _, _ = self.invoke("existing-output", "0 144 38 100\n4800 128 38 0\n", wav=wav)
        self.assertNotEqual(second.returncode, 0)
        self.assertEqual(render.digest(wav), before)

    def test_capacity_is_explicit_failure(self):
        sfz = self.root / "capacity.sfz"
        sfz.write_text("".join(f"<region> sample={self.sample} key=38 loop_mode=loop_continuous\n"
                               for _ in range(260)))
        result, _, _ = self.invoke("capacity", "0 144 38 100\n4800 128 38 0\n", sfz=sfz)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("capacity reached", result.stderr)

    def test_unreleased_tail_is_failure_after_finite_limit(self):
        sfz = self.root / "long-tail.sfz"
        sfz.write_text(f"<region> sample={self.sample} key=38 loop_mode=loop_continuous ampeg_release=10000\n")
        result, wav, record = self.invoke("long-tail", "0 144 38 100\n4800 128 38 0\n", sfz=sfz)
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertFalse(record["result"]["complete"])
        self.assertGreater(record["result"]["finalActiveVoices"], 0)
        self.assertEqual(record["result"]["duration"], 65)
        wav.unlink()

    def test_midi_projection_preserves_real_seconds_and_event_order(self):
        first, boundary, end = .12345678, .23456789, .34567891
        piece = {"duration": 1, "notes": [
            {"time": first, "release": boundary, "midi": 60, "velocity": 85 / 127},
            {"time": boundary, "release": end, "midi": 60, "velocity": 127 / 127}],
            "pedals": [{"time": boundary, "value": 0}]}
        midi, ledger, details = render.projection(piece)
        self.assertLessEqual(details["maximumTimeQuantizationSeconds"], .5 / 48000 + 1e-14)
        rows = [tuple(map(int, row.split())) for row in ledger.splitlines()]
        at_boundary = [row[1:] for row in rows if row[0] == round(boundary * 48000)]
        self.assertEqual(at_boundary, [(128, 60, 0), (176, 64, 0), (144, 60, 127)])
        self.assertEqual(struct.unpack_from(">IHHH", midi, 4), (6, 0, 1, 24000))
        self.assertEqual(midi[14:18], b"MTrk")
        self.assertEqual(struct.unpack_from(">I", midi, 18)[0], len(midi) - 22)
        data = memoryview(midi)[22:]
        cursor, seconds, tempo = 0, 0.0, 500000
        decoded = []
        def read_delta():
            nonlocal cursor
            value = 0
            for _ in range(4):
                byte = data[cursor]
                cursor += 1
                value = value * 128 + (byte & 127)
                if byte < 128:
                    return value
            raise AssertionError("Invalid SMF delta")
        while cursor < len(data):
            seconds += read_delta() * tempo / (24000 * 1e6)
            status = data[cursor]
            cursor += 1
            if status == 255:
                kind, length = data[cursor:cursor + 2]
                cursor += 2
                payload = data[cursor:cursor + length]
                cursor += length
                if kind == 81:
                    tempo = int.from_bytes(payload, "big")
                elif kind == 47:
                    self.assertEqual(round(seconds * 48000), 48000)
            else:
                a, b = data[cursor:cursor + 2]
                cursor += 2
                decoded.append((round(seconds * 48000), status, a, b))
        self.assertEqual(decoded, rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("renderer", "samples", "output"):
        parser.add_argument("--" + key, type=Path, required=True)
    CONFIG, remaining = parser.parse_known_args()
    if CONFIG.output.exists():
        parser.error("Use a new private test output directory")
    watched = [Path(__file__).resolve(), render.HERE / "render.py", render.HERE / "render.cpp",
               render.HERE / "salamander.sha256", CONFIG.renderer.resolve()]
    before = {str(path): render.digest(path) for path in watched}
    program = unittest.main(argv=[__file__, *remaining], exit=False)
    unchanged = all(render.digest(Path(path)) == value for path, value in before.items())
    result = program.result
    summary = {"testsRun": result.testsRun, "failures": [(str(test), error) for test, error in result.failures],
               "errors": [(str(test), error) for test, error in result.errors],
               "skipped": [(str(test), reason) for test, reason in result.skipped],
               "inputs": before, "inputsUnchanged": unchanged, "successful": result.wasSuccessful() and unchanged}
    with (CONFIG.output / "summary.json").open("x") as stream:
        json.dump(summary, stream, indent=2)
        stream.write("\n")
    sys.exit(0 if summary["successful"] else 1)

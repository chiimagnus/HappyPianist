#!/usr/bin/env python3
"""Stage selection must verify authored asset identities without changing music."""
from pathlib import Path
import copy
import hashlib
import json
import subprocess
import sys
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]
BINARY = Path(sys.argv.pop(1)).resolve() if len(sys.argv) > 1 else None
GEOMETRY = REPO / "Resources/Piano/piano-geometry.json"
STAGE = REPO / "Tools/Build/stage-rain-v4.json"
STAGE_SCORE = """<score-partwise version="4.0">
<work><work-title>Stage contract</work-title></work>
<part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
<part id="P1"><measure number="1">
<attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
<note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
<note><rest/><duration>8</duration><type>half</type></note>
</measure></part></score-partwise>"""


class StageSelectionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="r1-stage-export-")
        self.root = Path(self.temp.name)
        self.configuration = json.loads(STAGE.read_text())
        self.source = self.root / "stage-score.musicxml"
        self.source.write_text(STAGE_SCORE)
        self.source_hash = hashlib.sha256(self.source.read_bytes()).hexdigest()
    def tearDown(self):
        self.assertEqual(hashlib.sha256(self.source.read_bytes()).hexdigest(), self.source_hash)
        self.temp.cleanup()

    def stage(self, value, name="stage.json"):
        path = self.root / name
        path.write_text(json.dumps(value))
        return path

    def run_command(self, arguments):
        return subprocess.run([str(BINARY), *map(str, arguments)], cwd=self.root,
                              capture_output=True, text=True, timeout=300)

    def run_export(self, options, name="performance.json", recital=False):
        output = self.root / name
        if recital:
            arguments = ["--recital-plan", self.source, output]
        else:
            arguments = ["--source-candidate", self.source, output,
                         "--interpretation-profile", "r1-piano-physical-ownership-v6"]
        return output, self.run_command(arguments + options)

    def assert_rejected(self, options, name="rejected.json", **kwargs):
        output, result = self.run_export(options, name=name, **kwargs)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertFalse(output.exists(), result.stderr)
        return result.stderr

    def test_complete_plan_is_identical_with_explicit_rain_stage(self):
        output, result = self.run_export(["--stage-configuration", STAGE, "--stage-asset-root", REPO],
                                         name="plan.json", recital=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        baseline, unstaged = self.run_export([], name="unstaged-plan.json", recital=True)
        self.assertEqual(unstaged.returncode, 0, unstaged.stderr)
        self.assertEqual(output.read_bytes(), baseline.read_bytes())
        self.assertIn(f'Stage configuration: {self.configuration["id"]}; physicalIdentity:', result.stdout)
        self.assertIn("does not verify character reachability or motion", result.stdout)

    def test_external_batch_uses_original_score_and_continues_after_an_invalid_study(self):
        study = self.root / "study"
        folder = study / "valid"
        (folder / "research-recital").mkdir(parents=True)
        source = folder / "score.musicxml"
        source.write_bytes(self.source.read_bytes())
        (folder / "research-recital/manifest.json").write_text('{"title":"Study fixture","score":"score.musicxml"}')
        invalid = study / "invalid/research-recital"
        invalid.mkdir(parents=True)
        (invalid / "manifest.json").write_text('{"score":"../escape.musicxml"}')
        output = self.root / "rebuilt"
        process = subprocess.run([sys.executable, str(Path(__file__).with_name("prepare_recital_assets.py")),
            "--study-root", str(study), "--binary", str(BINARY), "--output", str(output)],
            cwd=self.root, capture_output=True, text=True, timeout=120)
        self.assertNotEqual(process.returncode, 0)
        report = json.loads((output / "report.json").read_text())
        self.assertEqual([(r["piece"], r["status"]) for r in report["pieces"]],
                         [("invalid", "failed"), ("valid", "exported")], process.stderr)
        rebuilt = output / "valid"
        archive = rebuilt / "recital"
        self.assertEqual({file.name for file in archive.iterdir()}, {"score.musicxml", "plan.json", "manifest.json"})
        self.assertEqual((archive / "score.musicxml").read_bytes(), source.read_bytes())
        manifest = json.loads((archive / "manifest.json").read_bytes())
        self.assertEqual(manifest["version"], 4)
        self.assertEqual(set(manifest), {"version", "id", "score", "plan"})
        for item in (manifest["score"], manifest["plan"]):
            self.assertEqual(hashlib.sha256((archive / item["file"]).read_bytes()).hexdigest(), item["sha256"])
        self.assertFalse(list(rebuilt.rglob("*projection.json")))
        self.assertFalse(list(rebuilt.rglob("keyboard.json")))
        self.assertFalse(list(rebuilt.rglob("performance.json")))
        self.assertFalse(json.loads((rebuilt / "benchmark.json").read_text())["motionProvided"])

    def test_external_batch_preserves_source_attribution_but_not_old_performance(self):
        study = self.root / "study"
        folder = study / "piece"
        archive = folder / "research-recital"
        archive.mkdir(parents=True)
        score = folder / "score.musicxml"
        score.write_bytes(self.source.read_bytes())
        # Historical timing data is not read at all, even if unparseable.
        prior = archive / "performance.json"
        prior.write_bytes(b"Superseded private research data")
        for identity, expected in ((self.source_hash, "Author-approved test edition"), ("0" * 64, None)):
            with self.subTest(matching=expected is not None):
                (archive / "manifest.json").write_text(json.dumps({"score": "score.musicxml",
                    "sourceAttribution": {"sha256": identity, "license": "Author-approved test edition"}}))
                frozen = prior.read_bytes()
                output = self.root / ("matching" if expected else "different")
                result = subprocess.run([sys.executable, str(Path(__file__).with_name("prepare_recital_assets.py")),
                    "--study-root", str(study), "--binary", str(BINARY), "--output", str(output)],
                    cwd=self.root, capture_output=True, text=True, timeout=120)
                self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
                rebuilt = json.loads((output / "piece/benchmark.json").read_bytes())
                self.assertEqual(rebuilt.get("sourceAttribution", {}).get("license"), expected)
                self.assertEqual(rebuilt["physicalNotes"], 2)
                self.assertEqual(prior.read_bytes(), frozen)

    def test_presentation_changes_preserve_same_musical_candidate(self):
        original, result = self.run_export(["--stage-configuration", STAGE, "--stage-asset-root", REPO],
                                           name="rain.json")
        self.assertEqual(result.returncode, 0, result.stderr)
        changed = copy.deepcopy(self.configuration)
        changed["id"] = "same-assets-different-display"
        changed["performer"]["title"] = "Alternative display title"
        changed["presentation"] = {"scale": 0.5, "yawRadians": 0.2}
        modified, result = self.run_export(["--stage-configuration", self.stage(changed),
                                            "--stage-asset-root", REPO], name="display.json")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(original.read_bytes(), modified.read_bytes())

    def test_each_physical_resource_hash_is_enforced_before_output(self):
        references = [("performer","model"),("performer","calibration"),("piano","model"),("piano","geometry")]
        for index, (owner, key) in enumerate(references):
            with self.subTest(resource=f"{owner}.{key}"):
                changed = copy.deepcopy(self.configuration)
                changed[owner][key]["sha256"] = "0"*64
                error = self.assert_rejected(["--stage-configuration", self.stage(changed, f"bad-{index}.json"),
                                             "--stage-asset-root", REPO], name=f"out-{index}.json")
                self.assertIn("Stage resource identity differs", error)

    def test_missing_and_unsafe_resource_paths_are_rejected(self):
        for index, path in enumerate(["missing-performer.usdz", "../performer.usdz"]):
            with self.subTest(path=path):
                changed = copy.deepcopy(self.configuration)
                changed["performer"]["model"]["file"] = path
                self.assert_rejected(["--stage-configuration", self.stage(changed, f"path-{index}.json"),
                                      "--stage-asset-root", REPO], name=f"path-out-{index}.json")

    def test_geometry_override_cannot_silently_bypass_stage(self):
        self.assert_rejected(["--stage-configuration", STAGE, "--stage-asset-root", REPO,
                              "--keyboard-geometry", GEOMETRY])
        changed_geometry = self.root / "different-geometry.json"
        changed_geometry.write_bytes(GEOMETRY.read_bytes() + b"\n")
        error = self.assert_rejected(["--stage-configuration", STAGE, "--stage-asset-root", REPO,
                                      "--keyboard-geometry", changed_geometry],
                                     recital=True, name="bad-plan.json")
        self.assertIn("Invalid or duplicate recital planning option", error)

    def test_unpaired_root_and_duplicate_stage_are_rejected(self):
        self.assert_rejected(["--stage-asset-root", REPO], name="orphan.json")
        self.assert_rejected(["--stage-configuration", STAGE, "--stage-configuration", STAGE],
                             name="duplicate.json")
        self.assert_rejected(["--stage-asset-root", REPO], name="orphan-plan.json", recital=True)

    def test_shared_configuration_validation_rejects_invalid_scale(self):
        changed = copy.deepcopy(self.configuration)
        changed["presentation"]["scale"] = 0
        self.assert_rejected(["--stage-configuration", self.stage(changed), "--stage-asset-root", REPO])


if __name__ == "__main__":
    if BINARY is None or not BINARY.is_file():
        raise SystemExit("Usage: test_stage_selection.py /path/to/PerformanceExport")
    unittest.main()

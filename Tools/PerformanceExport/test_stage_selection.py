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
SOURCE = REPO / "Resources/Music/mozart-menuet-k2/mozart-menuet-k2.musicxml"
ARCHIVE = REPO / "Resources/App/R1Recitals.bundle/SeedScores/Study/mozart-menuet-k2"
GEOMETRY = REPO / "Resources/Piano/piano-geometry.json"
STAGE = REPO / "Resources/Stage/cc0.json"


class StageSelectionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="r1-stage-export-")
        self.root = Path(self.temp.name)
        self.configuration = json.loads(STAGE.read_text())
        self.source_hash = hashlib.sha256(SOURCE.read_bytes()).hexdigest()

    def tearDown(self):
        self.assertEqual(hashlib.sha256(SOURCE.read_bytes()).hexdigest(), self.source_hash)
        self.temp.cleanup()

    def stage(self, value, name="stage.json"):
        path = self.root / name
        path.write_text(json.dumps(value))
        return path

    def run_export(self, options, name="performance.json", recital=False, geometry=GEOMETRY):
        output = self.root / name
        if recital:
            arguments = ["--recital-plan", SOURCE, ARCHIVE/"performance.json", geometry, output]
        else:
            arguments = ["--source-candidate", SOURCE, output,
                         "--interpretation-profile", "r1-piano-physical-ownership-v6"]
        result = subprocess.run([str(BINARY), *map(str, arguments + options)], cwd=self.root,
                                capture_output=True, text=True, timeout=300)
        return output, result

    def assert_rejected(self, options, name="rejected.json", **kwargs):
        output, result = self.run_export(options, name=name, **kwargs)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertFalse(output.exists(), result.stderr)
        return result.stderr

    def test_complete_plan_is_identical_with_explicit_cc0_stage(self):
        output, result = self.run_export(["--stage-configuration", STAGE, "--stage-asset-root", REPO],
                                         name="plan.json", recital=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output.read_bytes(), (ARCHIVE/"plan.json").read_bytes())
        self.assertIn(f'Stage configuration: {self.configuration["id"]}; physicalIdentity:', result.stdout)
        self.assertIn("does not verify character reachability or motion", result.stdout)

    def test_presentation_changes_preserve_same_musical_candidate(self):
        original, result = self.run_export(["--stage-configuration", STAGE, "--stage-asset-root", REPO],
                                           name="cc0.json")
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
        references = [("performer","model"),("performer","rig"),("performer","calibration"),
                      ("performer","nativeImportContract"),("piano","model"),("piano","geometry")]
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
        error = self.assert_rejected(["--stage-configuration", STAGE, "--stage-asset-root", REPO],
                                    recital=True, geometry=changed_geometry, name="bad-plan.json")
        self.assertIn("Recital keyboard differs", error)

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

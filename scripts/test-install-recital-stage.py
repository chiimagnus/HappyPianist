#!/usr/bin/env python3
"""Exercise stage packaging against the actual reviewed assets and rejected profiles."""
import copy
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("stage_installer", ROOT / "scripts/install-recital-stage.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class StageInstallationTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="recital-stage-test-")
        self.root = Path(self.temporary.name)
        self.output = self.root / "HappyPianist.app"
        self.value = json.loads((ROOT / "Resources/Stage/cc0.json").read_text())

    def tearDown(self):
        self.temporary.cleanup()

    def write_profile(self, value):
        target = self.root / "configuration.json"
        target.write_text(json.dumps(value))
        return target

    def installed_configuration(self):
        return json.loads((self.output / "R1Stage.bundle/configuration.json").read_text())

    def test_default_configuration_contains_only_verified_references(self):
        installer.install(ROOT, self.output, "Debug")
        value = self.installed_configuration()
        self.assertEqual(value["id"], "cc0-reference")
        references = [value["performer"][key] for key in ("model", "rig", "calibration", "nativeImportContract")]
        references += [value["piano"][key] for key in ("model", "geometry")]
        root = self.output / "R1Stage.bundle"
        self.assertEqual({p.relative_to(root).as_posix() for p in root.rglob("*") if p.is_file()},
                         {r["file"] for r in references} | {"configuration.json"})
        for reference in references:
            self.assertEqual(installer.digest(root / reference["file"]), reference["sha256"])
        self.assertEqual(installer.physical_identity(value), installer.physical_identity(self.value))
        prefix = "$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/"
        declared = {line.removeprefix(prefix) for line in (ROOT / "scripts/recital-stage.outputs.xcfilelist").read_text().splitlines()
                    if line and not line.startswith("#")}
        actual = {path.relative_to(self.output).as_posix() for path in self.output.rglob("*")}
        self.assertTrue(actual <= declared, actual - declared)

    def test_actual_korsica_then_release_replaces_every_research_file(self):
        installer.install(ROOT, self.output, "Debug", ROOT / "Resources/Stage/korsica-v3.json")
        research = self.installed_configuration()
        self.assertEqual(research["performer"]["binding"], "staticPreview")
        self.assertIsNone(research["performer"]["nativeImportContract"])
        self.assertEqual(research["performer"]["jointCount"], 387)
        research_hash = research["performer"]["model"]["sha256"]
        installer.install(ROOT, self.output, "Release")
        self.assertEqual(self.installed_configuration()["id"], "cc0-reference")
        self.assertFalse(any(installer.digest(p) == research_hash for p in (self.output / "R1Stage.bundle").rglob("*.usdz")))
        self.assertEqual(installer.digest(self.output / "R1Stage.bundle/Calibration/calibration.json"),
                         self.value["performer"]["calibration"]["sha256"])

    def test_release_rejects_other_profile_even_if_it_claims_distribution(self):
        profile = self.write_profile(self.value)
        with self.assertRaisesRegex(ValueError, "reviewed default"):
            installer.install(ROOT, self.output, "Release", profile)
        self.assertFalse(self.output.exists())
        with self.assertRaisesRegex(ValueError, "reviewed default"):
            installer.install(ROOT, self.output, "Release", ROOT / "Resources/Stage/korsica-v3.json")
        self.assertFalse(self.output.exists())

    def test_invalid_source_and_transform_do_not_replace_prior_product(self):
        installer.install(ROOT, self.output, "Debug")
        marker = (self.output / "R1Stage.bundle/configuration.json").read_bytes()
        for reason in ("missing", "hash", "path", "scale", "yaw", "contract", "source", "title", "booleanScale"):
            value = copy.deepcopy(self.value)
            if reason == "missing": value["performer"]["model"]["file"] = "missing.usdz"
            elif reason == "hash": value["performer"]["model"]["sha256"] = "0" * 64
            elif reason == "path": value["performer"]["model"]["file"] = "../outside.usdz"
            elif reason == "scale": value["presentation"]["scale"] = 0
            elif reason == "yaw": value["presentation"]["yawRadians"] = 4
            elif reason == "contract": value["performer"]["nativeImportContract"] = None
            elif reason == "source": value["performer"]["sourceSHA256"] = "invalid"
            elif reason == "title": value["performer"]["title"] = ""
            else: value["presentation"]["scale"] = True
            with self.subTest(reason=reason), self.assertRaises((ValueError, FileNotFoundError)):
                installer.install(ROOT, self.output, "Debug", self.write_profile(value))
            self.assertEqual((self.output / "R1Stage.bundle/configuration.json").read_bytes(), marker)

    def test_symlink_escape_is_rejected_before_copy(self):
        assets = self.root / "assets"
        assets.mkdir()
        outside = self.root / "outside.usdz"
        outside.write_bytes(b"actual external file")
        (assets / "escape").symlink_to(self.root, target_is_directory=True)
        reference = {"file": "escape/outside.usdz", "sha256": installer.digest(outside)}
        with self.assertRaisesRegex(ValueError, "escapes"):
            installer.source_file(reference, assets, 1024)

    def test_presentation_does_not_change_physical_identity(self):
        before = installer.physical_identity(self.value)
        self.value["presentation"] = {"scale": 0.5, "yawRadians": 0.7}
        self.assertEqual(installer.physical_identity(self.value), before)
        self.value["performer"]["calibration"]["sha256"] = "0" * 64
        self.assertNotEqual(installer.physical_identity(self.value), before)


if __name__ == "__main__":
    unittest.main()

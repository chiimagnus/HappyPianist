#!/usr/bin/env python3
"""Exercise stage packaging against the actual reviewed assets and rejected profiles."""
import copy
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("stage_installer", ROOT / "Tools/Build/install-recital-stage.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class StageInstallationTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="recital-stage-test-")
        self.root = Path(self.temporary.name)
        self.output = self.root / "HappyPianist.app"
        self.value = json.loads((ROOT / "Tools/Build/stage-rain-v4.json").read_text())

    def tearDown(self):
        self.temporary.cleanup()

    def write_profile(self, value):
        target = self.root / "configuration.json"
        target.write_text(json.dumps(value))
        return target

    def installed_configuration(self):
        return json.loads((self.output / "R1Stage.bundle/configuration.json").read_text())

    def test_default_contains_only_the_reviewed_rain_assets(self):
        installer.install(ROOT, self.output)
        value = self.installed_configuration()
        self.assertEqual(value["id"], "rain-v4")
        self.assertEqual(value["scope"], "distribution")
        self.assertEqual(value["performer"]["model"]["sha256"],
                         "7d585fb2b1232050ea1d23593479a6ecd55887abf64ead850acc2c7b6e276e31")
        self.assertEqual(value["performer"]["binding"], "verifiedNativeBinding")
        self.assertEqual(value["performer"]["jointCount"], 393)
        self.assertIsNotNone(value["performer"]["rig"])
        self.assertIsNotNone(value["performer"]["nativeImportContract"])
        self.assertEqual(value["performer"]["seating"], {"depthOffsetMM": -170, "seatHeightMM": 440})
        references = [value["performer"][key] for key in ("model", "rig", "calibration", "nativeImportContract")]
        references += [value["piano"][key] for key in ("model", "geometry")]
        root = self.output / "R1Stage.bundle"
        self.assertEqual({p.relative_to(root).as_posix() for p in root.rglob("*") if p.is_file()},
                         {r["file"] for r in references} | {"configuration.json"})
        for reference in references:
            self.assertEqual(installer.digest(root / reference["file"]), reference["sha256"])
        fit = json.loads((root / value["performer"]["calibration"]["file"]).read_text())
        rig = json.loads((root / value["performer"]["rig"]["file"]).read_text())
        self.assertEqual(fit["modelSHA256"], value["performer"]["model"]["sha256"])
        self.assertEqual(rig["modelSHA256"], fit["modelSHA256"])
        self.assertEqual(fit["staticFit"]["seating"], value["performer"]["seating"])
        self.assertEqual(fit["staticFit"]["gaze"]["mode"], "forwardNeutral")
        self.assertEqual(fit["skinFinish"]["profile"], "reference-soft")
        contract = json.loads((root / value["performer"]["nativeImportContract"]["file"]).read_text())
        self.assertEqual(contract["performerSHA256"], fit["modelSHA256"])
        self.assertEqual(contract["rigSourceSha256"], value["performer"]["rig"]["sha256"])
        research = installer.read_configuration(ROOT / "Tools/Build/stage-rain-research.json")
        self.assertEqual(research["scope"], "localResearch")
        self.assertEqual(research["performer"], self.value["performer"])
        self.assertEqual(research["piano"], self.value["piano"])
        self.assertEqual(research["presentation"], self.value["presentation"])
        self.assertEqual(installer.physical_identity(value), installer.physical_identity(self.value))
        prefix = "$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/"
        declared = {line.removeprefix(prefix) for line in (ROOT / "Tools/Build/recital-stage.outputs.xcfilelist").read_text().splitlines()
                    if line and not line.startswith("#")}
        actual = {path.relative_to(self.output).as_posix() for path in self.output.rglob("*")}
        self.assertTrue(actual <= declared, actual - declared)

    def test_local_rain_research_then_default_replaces_prior_bundle(self):
        value = copy.deepcopy(self.value)
        value["id"] = "rain-study"
        value["scope"] = "localResearch"
        value["presentation"]["scale"] = 0.5
        installer.install(ROOT, self.output, self.write_profile(value))
        research = self.installed_configuration()
        self.assertEqual(research["scope"], "localResearch")
        self.assertEqual(research["id"], "rain-study")
        self.assertEqual(research["presentation"]["scale"], 0.5)
        bundle = self.output / "R1Stage.bundle"
        stale = bundle / "Motion" / "retired-study.json"
        stale.parent.mkdir(exist_ok=True)
        stale.write_text("retired research result")
        installer.install(ROOT, self.output)
        final = self.installed_configuration()
        self.assertEqual(final["id"], "rain-v4")
        self.assertEqual(final["scope"], "distribution")
        self.assertEqual(final["presentation"], self.value["presentation"])
        self.assertFalse(stale.parent.exists())
        self.assertEqual(installer.digest(bundle / "Models/Performer/performer.usdz"),
                         self.value["performer"]["model"]["sha256"])
        self.assertEqual(installer.digest(bundle / "Calibration/calibration.json"),
                         self.value["performer"]["calibration"]["sha256"])

    def test_default_can_package_approved_visual_assets_with_research_scope(self):
        profile = self.root / "Tools/Build/stage-rain-v4.json"
        profile.parent.mkdir(parents=True)
        self.value["scope"] = "localResearch"
        profile.write_text(json.dumps(self.value))
        installer.install(self.root, self.output, asset_root=ROOT)
        installed = self.installed_configuration()
        self.assertEqual(installed["scope"], "localResearch")
        self.assertIsNone(installed.get("researchMotions"))

        self.value["researchMotions"] = [{"id": "not-for-bundle"}]
        profile.write_text(json.dumps(self.value))
        with self.assertRaisesRegex(ValueError, "physical assets only"):
            installer.install(self.root, self.output, asset_root=ROOT)
        self.assertEqual(self.installed_configuration(), installed)

    def test_invalid_source_and_transform_do_not_replace_prior_product(self):
        installer.install(ROOT, self.output)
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
                installer.install(ROOT, self.output, self.write_profile(value))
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

    def test_build_never_scans_or_packs_motion_files(self):
        profile = self.root / "Tools/Build/stage-rain-v4.json"
        profile.parent.mkdir(parents=True)
        profile.write_text(json.dumps(self.value))
        source = self.root / "Resources/Music/test/motions/candidate/motion.json"
        source.parent.mkdir(parents=True)
        source.write_text("This deliberately malformed external action must not be read")
        installer.install(self.root, self.output, asset_root=ROOT)
        self.assertNotIn("researchMotions", self.installed_configuration())
        self.assertFalse((self.output / "R1Stage.bundle/Motion").exists())
        self.assertFalse((self.output / "R1Stage.bundle/Touches").exists())

    def test_presentation_does_not_change_physical_identity(self):
        before = installer.physical_identity(self.value)
        self.value["presentation"] = {"scale": 0.5, "yawRadians": 0.7}
        self.assertEqual(installer.physical_identity(self.value), before)
        for key in ("rig", "calibration", "nativeImportContract"):
            changed = copy.deepcopy(self.value)
            changed["performer"][key] = {"file": "identity.json", "sha256": "0" * 64}
            with self.subTest(key=key):
                self.assertNotEqual(installer.physical_identity(changed), before)

    def test_performer_seating_is_preserved_and_changes_physical_identity(self):
        self.value["performer"].pop("seating", None)
        original = installer.physical_identity(self.value)
        self.value["performer"]["seating"] = {"depthOffsetMM": -80, "seatHeightMM": 500}
        installer.install(ROOT, self.output, self.write_profile(self.value))
        bundled = self.installed_configuration()
        self.assertEqual(bundled["performer"]["seating"], self.value["performer"]["seating"])
        self.assertEqual(installer.physical_identity(bundled), original + ":bench-v1:-80:500")
        self.assertEqual(bundled["piano"]["geometry"]["sha256"], self.value["piano"]["geometry"]["sha256"])

    def test_invalid_seating_does_not_replace_installed_stage(self):
        installer.install(ROOT, self.output)
        original = self.installed_configuration()
        for depth, height in ((-251, 480), (251, 480), (0, 349), (0, 601), (False, 480),
                              ("-80", 480), (0, 480.5), (0, float("inf"))):
            with self.subTest(depth=depth, height=height), self.assertRaisesRegex(ValueError, "piano bench"):
                self.value["performer"]["seating"] = {"depthOffsetMM": depth, "seatHeightMM": height}
                installer.install(ROOT, self.output, self.write_profile(self.value))
            self.assertEqual(self.installed_configuration(), original)


if __name__ == "__main__":
    unittest.main()

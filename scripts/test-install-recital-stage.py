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

    def test_release_configuration_contains_only_verified_references(self):
        installer.install(ROOT, self.output, "Release")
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

    def test_registry_selects_only_matching_music_and_physical_identity(self):
        music = self.root / "Music"
        score_hash = "a" * 64
        scores = [{"slug": slug, "source": slug + "/score.musicxml", "sourceSHA256": score_hash if slug == "song-a" else "d" * 64}
                  for slug in ("song-a", "song-b")]
        music.mkdir()
        (music / "recitals.json").write_text(json.dumps({"scores": scores}))
        for score in scores:
            for identifier in ("alpha", "beta", "other-stage"):
                folder = music / score["slug"] / "motions" / identifier
                folder.mkdir(parents=True)
                motion = folder / "motion.json"
                motion.write_text(identifier)
                value = {"id": identifier, "title": identifier, "identities": {
                    "score": score["sourceSHA256"], "plan": "b" * 64, "performance": "c" * 64,
                    "physicalConfiguration": ("other" if identifier == "other-stage"
                                              else installer.physical_identity(self.value))},
                    "motion": {"file": "motion.json", "sha256": installer.digest(motion)}}
                (folder / "manifest.json").write_text(json.dumps(value))
        self.assertEqual([value["id"] for _, value in installer.discover_research_motions(music, self.value)],
                         ["song-a--alpha", "song-a--beta", "song-b--alpha", "song-b--beta"])
        folder = music / "song-a/motions/alpha"
        (folder / "motion.json").write_text("corrupt")
        with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
            installer.discover_research_motions(music, self.value)
        (folder / "motion.json").write_text("alpha")
        manifest = folder / "manifest.json"
        value = json.loads(manifest.read_text())
        value["identities"]["score"] = scores[1]["sourceSHA256"]
        manifest.write_text(json.dumps(value))
        with self.assertRaisesRegex(ValueError, "mismatched music directory"):
            installer.discover_research_motions(music, self.value)
        value["identities"]["score"] = score_hash
        value["motion"]["file"] = "../beta/motion.json"
        manifest.write_text(json.dumps(value))
        with self.assertRaisesRegex(ValueError, "must contain motion.json"):
            installer.discover_research_motions(music, self.value)

    def test_registration_generates_private_xcode_lists(self):
        spec = importlib.util.spec_from_file_location("motion_register", ROOT / "Tools/PerformanceExport/register_research_motion.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        module.ROOT = self.root
        folder = self.root / "Resources/Music/song/motions/test-version"
        folder.mkdir(parents=True)
        (self.root / "scripts").mkdir()
        (self.root / "Resources/Music/recitals.json").write_text(json.dumps({"scores": [
            {"slug": "song", "source": "song/score.musicxml", "sourceSHA256": "a" * 64}]}))
        motion = folder / "motion.json"
        document = {"version": 1, "kind": "research-local-trs/v1", "title": "Test fixture",
                    "identities": {"score": "a" * 64, "plan": "b" * 64, "performance": "c" * 64,
                                   "physicalConfiguration": installer.physical_identity(self.value)}}
        motion.write_text(json.dumps(document))
        manifest = module.register(motion)
        self.assertEqual(json.loads(manifest.read_text())["motion"]["sha256"], installer.digest(motion))
        self.assertIn("/song/motions/test-version/motion.json", (self.root / "scripts/recital-motions.local.inputs.xcfilelist").read_text())
        self.assertIn("/Motion/song--test-version.json", (self.root / "scripts/recital-motions.local.outputs.xcfilelist").read_text())
        self.assertIn("local.inputs.xcfilelist", (self.root / "scripts/recital-motions.local.xcconfig").read_text())
        document["identities"]["score"] = "d" * 64
        motion.write_text(json.dumps(document))
        with self.assertRaisesRegex(ValueError, "another score"):
            module.register(motion)
        manifest.unlink()
        module.refresh_filelists()
        self.assertNotIn("test-version", (self.root / "scripts/recital-motions.local.inputs.xcfilelist").read_text())

    def test_release_does_not_install_registered_motion_catalog(self):
        installer.install(ROOT, self.output, "Debug")
        installer.install(ROOT, self.output, "Release")
        self.assertNotIn("researchMotions", self.installed_configuration())
        self.assertFalse((self.output / "R1Stage.bundle/Motion").exists())

    def test_presentation_does_not_change_physical_identity(self):
        before = installer.physical_identity(self.value)
        self.value["presentation"] = {"scale": 0.5, "yawRadians": 0.7}
        self.assertEqual(installer.physical_identity(self.value), before)
        self.value["performer"]["calibration"]["sha256"] = "0" * 64
        self.assertNotEqual(installer.physical_identity(self.value), before)


if __name__ == "__main__":
    unittest.main()

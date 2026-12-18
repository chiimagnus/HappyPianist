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

    def test_release_contains_only_the_reviewed_rain_static_assets(self):
        installer.install(ROOT, self.output, "Release")
        value = self.installed_configuration()
        self.assertEqual(value["id"], "rain-v4")
        self.assertEqual(value["performer"]["binding"], "staticPreview")
        self.assertEqual(value["performer"]["jointCount"], 393)
        self.assertIsNotNone(value["performer"]["rig"])
        self.assertIsNone(value["performer"]["nativeImportContract"])
        self.assertEqual(value["performer"]["seating"], {"depthOffsetMM": -170, "seatHeightMM": 440})
        references = [value["performer"][key] for key in ("model", "rig", "calibration")]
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
        research = installer.read_configuration(ROOT / "Tools/Build/stage-rain-research.json", True)
        self.assertEqual({key: research["performer"][key]["sha256"] for key in ("model", "rig", "calibration")},
                         {key: value["performer"][key]["sha256"] for key in ("model", "rig", "calibration")})
        self.assertEqual(research["performer"]["seating"], value["performer"]["seating"])
        self.assertEqual(research["piano"], self.value["piano"])
        self.assertEqual(installer.physical_identity(value), installer.physical_identity(self.value))
        prefix = "$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/"
        declared = {line.removeprefix(prefix) for line in (ROOT / "Tools/Build/recital-stage.outputs.xcfilelist").read_text().splitlines()
                    if line and not line.startswith("#")}
        actual = {path.relative_to(self.output).as_posix() for path in self.output.rglob("*")}
        self.assertTrue(actual <= declared, actual - declared)

    def test_local_rain_research_then_release_replaces_prior_bundle(self):
        value = copy.deepcopy(self.value)
        value["id"] = "rain-study"
        value["scope"] = "localResearch"
        value["presentation"]["scale"] = 0.5
        installer.install(ROOT, self.output, "Debug", self.write_profile(value))
        research = self.installed_configuration()
        self.assertEqual(research["scope"], "localResearch")
        self.assertEqual(research["id"], "rain-study")
        self.assertEqual(research["presentation"]["scale"], 0.5)
        bundle = self.output / "R1Stage.bundle"
        stale = bundle / "Motion" / "retired-study.json"
        stale.parent.mkdir(exist_ok=True)
        stale.write_text("retired research result")
        installer.install(ROOT, self.output, "Release")
        final = self.installed_configuration()
        self.assertEqual(final["id"], "rain-v4")
        self.assertEqual(final["scope"], "distribution")
        self.assertEqual(final["presentation"], self.value["presentation"])
        self.assertFalse(stale.parent.exists())
        self.assertEqual(installer.digest(bundle / "Models/Performer/performer.usdz"),
                         self.value["performer"]["model"]["sha256"])
        self.assertEqual(installer.digest(bundle / "Calibration/calibration.json"),
                         self.value["performer"]["calibration"]["sha256"])

    def test_release_rejects_other_profile_even_if_it_claims_distribution(self):
        for scope in ("distribution", "localResearch"):
            value = copy.deepcopy(self.value)
            value["scope"] = scope
            with self.subTest(scope=scope), self.assertRaisesRegex(ValueError, "reviewed default"):
                installer.install(ROOT, self.output, "Release", self.write_profile(value))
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
            elif reason == "contract": value["performer"]["binding"] = "verifiedNativeBinding"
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

    def test_registry_reads_motion_directly_and_matches_music_and_stage(self):
        prior_interpolation = "anatomical-parent-offset/slerp-local-rotation/linear-morph"
        music = self.root / "Music"
        scores = [{"slug": slug, "source": slug + "/score.musicxml"} for slug in ("song-a", "song-b")]
        music.mkdir()
        for score in scores:
            source = music / score["source"]
            source.parent.mkdir()
            source.write_text(score["slug"])
            for identifier in ("alpha", "beta", "other-stage"):
                folder = source.parent / "motions" / identifier
                folder.mkdir(parents=True)
                motion = {"version": 1, "kind": "research-local-trs/v1",
                          "interpolation": prior_interpolation if identifier == "other-stage" else installer.MOTION_INTERPOLATION,
                          "title": identifier, "identities": {
                    "score": installer.digest(source), "plan": "b" * 64, "performance": "c" * 64,
                    "physicalConfiguration": ("other" if identifier == "other-stage"
                                              else installer.physical_identity(self.value))}}
                (folder / "motion.json").write_text(json.dumps(motion))
        # The actual Rain profile is static and must reject a matching motion.
        with self.assertRaisesRegex(ValueError, "verified native binding"):
            installer.discover_research_motions(music, self.value)
        # Pure registry fixture: not an imported asset or distributable profile.
        fixture = copy.deepcopy(self.value)
        fixture["performer"]["binding"] = "verifiedNativeBinding"
        candidates = installer.discover_research_motions(music, fixture)
        self.assertEqual([value["id"] for _, value in candidates],
                         ["song-a--alpha", "song-a--beta", "song-b--alpha", "song-b--beta"])
        for path, value in candidates:
            self.assertEqual(value["motion"]["sha256"], installer.digest(path))
            self.assertFalse((path.parent / "manifest.json").exists())
        prior = music / "song-a/motions/other-stage/motion.json"
        with self.assertRaisesRegex(ValueError, "interpolation"):
            installer.motion_metadata(prior, [music / "song-a/score.musicxml"])
        path = music / "song-a/motions/alpha/motion.json"
        value = json.loads(path.read_text())
        path.write_text("corrupt")
        with self.assertRaises(ValueError):
            installer.discover_research_motions(music, fixture)
        value["identities"]["score"] = installer.digest(music / "song-b/score.musicxml")
        path.write_text(json.dumps(value))
        with self.assertRaisesRegex(ValueError, "another score"):
            installer.discover_research_motions(music, fixture)
        value["identities"]["score"] = installer.digest(music / "song-a/score.musicxml")
        value["title"] = "updated candidate"
        path.write_text(json.dumps(value))
        self.assertEqual(installer.discover_research_motions(music, fixture)[0][1]["title"], "updated candidate")
        for interpolation in (None, prior_interpolation, "linear-position-and-morph/slerp-local-rotation", "unknown"):
            with self.subTest(interpolation=interpolation):
                value["interpolation"] = interpolation
                path.write_text(json.dumps(value))
                with self.assertRaisesRegex(ValueError, "interpolation"):
                    installer.discover_research_motions(music, fixture)

    def test_registration_generates_private_xcode_lists_without_sidecar(self):
        spec = importlib.util.spec_from_file_location("motion_register", ROOT / "Tools/PerformanceExport/register_research_motion.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        module.ROOT = self.root
        folder = self.root / "Resources/Music/song/motions/test-version"
        folder.mkdir(parents=True)
        (self.root / "Tools/Build").mkdir(parents=True)
        source = self.root / "Resources/Music/song/score.musicxml"
        source.write_text("actual source score")
        motion = folder / "motion.json"
        document = {"version": 1, "kind": "research-local-trs/v1", "interpolation": installer.MOTION_INTERPOLATION,
                    "title": "Test fixture",
                    "identities": {"score": installer.digest(source), "plan": "b" * 64, "performance": "c" * 64,
                                   "physicalConfiguration": installer.physical_identity(self.value)}}
        motion.write_text(json.dumps(document))
        self.assertEqual(module.register(motion), motion.resolve())
        self.assertFalse((folder / "manifest.json").exists())
        inputs = (self.root / "Tools/Build/recital-motions.local.inputs.xcfilelist").read_text()
        self.assertIn("/song/motions/test-version/motion.json", inputs)
        self.assertIn("/song/score.musicxml", inputs)
        self.assertNotIn("manifest.json", inputs)
        self.assertIn("/Motion/song--test-version.json", (self.root / "Tools/Build/recital-motions.local.outputs.xcfilelist").read_text())
        self.assertIn("local.inputs.xcfilelist", (self.root / "Tools/Build/recital-motions.local.xcconfig").read_text())
        document["identities"]["score"] = "d" * 64
        motion.write_text(json.dumps(document))
        with self.assertRaisesRegex(ValueError, "another score"):
            module.register(motion)
        motion.unlink()
        module.refresh_filelists()
        self.assertNotIn("test-version", (self.root / "Tools/Build/recital-motions.local.inputs.xcfilelist").read_text())

    def test_flat_recital_motion_registration(self):
        music = self.root / "Resources/Music"
        song = music / "song"
        folder = song / "recital"
        folder.mkdir(parents=True)
        score = song / "score.musicxml"
        score.write_text("score")
        motion = folder / "hand-thesia-motion.json"
        document = {"version": 1, "kind": "research-local-trs/v1",
                    "interpolation": installer.MOTION_INTERPOLATION,
                    "title": "Hand-thesia", "identities": {
                        "score": installer.digest(score), "plan": "b"*64,
                        "performance": "c"*64,
                        "physicalConfiguration": installer.physical_identity(self.value)}}
        motion.write_text(json.dumps(document))
        fixture = copy.deepcopy(self.value)
        fixture["performer"]["binding"] = "verifiedNativeBinding"
        rows = installer.discover_research_motions(music, fixture)
        self.assertEqual([(p, m["id"]) for p, m in rows], [(motion, "song--hand-thesia")])
        self.assertNotIn("touches", rows[0][1])
        touches = folder / "hand-thesia-touches.json"
        track = {"version": 1, "motionSHA256": installer.digest(motion), "identities": document["identities"]}
        touches.write_text(json.dumps(track))
        self.assertEqual(installer.discover_research_motions(music, fixture)[0][1]["touches"]["sha256"],
                         installer.digest(touches))
        for stale in (dict(track, motionSHA256="a" * 64), dict(track, identities={}), dict(track, version=2)):
            touches.write_text(json.dumps(stale))
            self.assertNotIn("touches", installer.discover_research_motions(music, fixture)[0][1])
        touches.unlink()
        touches.symlink_to(score)
        with self.assertRaisesRegex(ValueError, "touch track location"):
            installer.discover_research_motions(music, fixture)
        touches.unlink()
        duplicate = song / "motions/hand-thesia/motion.json"
        duplicate.parent.mkdir(parents=True)
        duplicate.write_text(json.dumps(document))
        with self.assertRaisesRegex(ValueError, "duplicate motion version"):
            installer.discover_research_motions(music, fixture)

    def test_release_does_not_install_registered_motion_catalog(self):
        installer.install(ROOT, self.output, "Debug")
        installer.install(ROOT, self.output, "Release")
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
        installer.install(ROOT, self.output, "Debug", self.write_profile(self.value))
        bundled = self.installed_configuration()
        self.assertEqual(bundled["performer"]["seating"], self.value["performer"]["seating"])
        self.assertEqual(installer.physical_identity(bundled), original + ":bench-v1:-80:500")
        self.assertEqual(bundled["piano"]["geometry"]["sha256"], self.value["piano"]["geometry"]["sha256"])

    def test_invalid_seating_does_not_replace_installed_stage(self):
        installer.install(ROOT, self.output, "Debug")
        original = self.installed_configuration()
        for depth, height in ((-251, 480), (251, 480), (0, 349), (0, 601), (False, 480),
                              ("-80", 480), (0, 480.5), (0, float("inf"))):
            with self.subTest(depth=depth, height=height), self.assertRaisesRegex(ValueError, "piano bench"):
                self.value["performer"]["seating"] = {"depthOffsetMM": depth, "seatHeightMM": height}
                installer.install(ROOT, self.output, "Debug", self.write_profile(self.value))
            self.assertEqual(self.installed_configuration(), original)


if __name__ == "__main__":
    unittest.main()

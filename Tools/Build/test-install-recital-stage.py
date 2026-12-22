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
        self.value = json.loads((ROOT / "Resources/Performer/LinQiu/stage.json").read_text())

    def tearDown(self):
        self.temporary.cleanup()

    def write_profile(self, value):
        target = self.root / "configuration.json"
        target.write_text(json.dumps(value))
        return target

    def installed_configuration(self):
        return json.loads((self.output / "R1Stage.bundle/configuration.json").read_text())

    def model_fixtures(self):
        primary = copy.deepcopy(self.value)
        for reference, relative, _ in installer.stage_references(primary):
            file = self.root / relative
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(relative)
            reference.update(file=relative, sha256=installer.digest(file))
        selection = self.write_profile(primary)
        alternate = copy.deepcopy(primary)
        alternate["id"] = "hands-stage"
        alternate["performer"].update(id="hands", title="双手", binding="staticPreview", jointCount=0)
        for key in ("rig", "calibration", "nativeImportContract", "seating"):
            alternate["performer"].pop(key)
        model = self.root / "hands.usdz"
        model.write_bytes(b"distinct model bytes")
        alternate["performer"]["model"] = {"file": model.name, "sha256": installer.digest(model)}
        alternate_profile = self.root / "hands stage.json"
        alternate_profile.write_text(json.dumps(alternate))
        listing = self.root / "models.json"
        listing.write_text(json.dumps({"version": 1, "configurations": [alternate_profile.name]}))
        return selection, alternate, alternate_profile, listing

    def test_configured_model_is_independently_readable_and_can_be_removed(self):
        selection, alternate, _, listing = self.model_fixtures()
        installer.install(ROOT, self.output, selection, asset_root=self.root, model_list=listing)
        primary = self.installed_configuration()
        model_root = self.output / "R1Stage.bundle" / "Alternates" / "hands"
        bundled = json.loads((model_root / "configuration.json").read_text())
        self.assertEqual(bundled["performer"]["title"], "双手")
        self.assertEqual(bundled["piano"], primary["piano"])
        self.assertEqual(installer.physical_identity(bundled), installer.physical_identity(alternate))
        for reference, _, limit in installer.stage_references(bundled):
            self.assertTrue(installer.source_file(reference, model_root.resolve(), limit).is_file())
        self.assertEqual((model_root / bundled["performer"]["model"]["file"]).read_bytes(), b"distinct model bytes")
        self.assertFalse((model_root / "Calibration").exists())

        listing.write_text(json.dumps({"version": 1, "configurations": []}))
        installer.install(ROOT, self.output, selection, asset_root=self.root, model_list=listing)
        self.assertFalse(model_root.parent.exists())
        self.assertEqual(self.installed_configuration(), primary)

    def test_model_list_declares_the_exact_input_closure_for_xcode(self):
        _, alternate, profile, listing = self.model_fixtures()
        input_list = installer.write_model_input_file_list(listing, self.root)
        self.assertEqual(input_list.name, listing.name + ".inputs.xcfilelist")
        paths = [profile.name] + [reference["file"] for reference, _, _ in installer.stage_references(alternate)]
        self.assertEqual(input_list.read_text().splitlines()[1:], ["$(R1_STAGE_ASSET_ROOT)/" + path for path in paths])

    def test_skeleton_variant_reuses_verified_assets_and_declares_its_base_as_input(self):
        selection, _, hands, listing = self.model_fixtures()
        base = json.loads(selection.read_text())
        descriptor = self.root / "skeleton.json"
        joints = ["root/shoulder", "elbow", "hand"]
        descriptor.write_text(json.dumps({
            "version": 1, "id": "skeleton", "title": "骨架", "baseConfiguration": selection.name,
            "skeletonJoints": joints
        }))
        listing.write_text(json.dumps({"version": 1, "configurations": [descriptor.name, hands.name]}))
        inputs = installer.write_model_input_file_list(listing, self.root).read_text().splitlines()[1:]
        dependencies = [descriptor.name, selection.name] + [
            reference["file"] for reference, _, _ in installer.stage_references(base)
        ]
        self.assertEqual(inputs[:len(dependencies)], ["$(R1_STAGE_ASSET_ROOT)/" + path for path in dependencies])
        installer.install(ROOT, self.output, selection, asset_root=self.root, model_list=listing)
        stage = self.output / "R1Stage.bundle"
        primary = self.installed_configuration()
        alternate = stage / "Alternates/skeleton"
        installed = json.loads((alternate / "configuration.json").read_text())
        self.assertEqual(installed["id"], "skeleton")
        self.assertEqual(installed["performer"]["id"], "skeleton")
        self.assertEqual(installed["performer"]["title"], "骨架")
        self.assertEqual(installed["presentation"], {**primary["presentation"], "skeletonJoints": joints})
        self.assertNotIn("skeletonJoints", primary["presentation"])
        self.assertEqual(installer.physical_identity(installed), installer.physical_identity(primary))
        self.assertEqual(installer.physical_identity(installed), installer.physical_identity(base))
        for reference, _, limit in installer.stage_references(installed):
            self.assertTrue(installer.source_file(reference, alternate.resolve(), limit).is_file())
        self.assertTrue((stage / "Alternates/hands/configuration.json").exists())
        self.assertEqual(json.loads(selection.read_text()), base)

    def test_invalid_skeleton_variants_leave_the_installed_model_unchanged(self):
        selection, _, hands, listing = self.model_fixtures()
        installer.install(ROOT, self.output, selection, asset_root=self.root, model_list=listing)
        bundled = self.output / "R1Stage.bundle" / "Alternates/hands/configuration.json"
        original = bundled.read_bytes()
        descriptor = self.root / "skeleton.json"
        valid = {
            "version": 1, "id": "skeleton", "title": "骨架", "baseConfiguration": selection.name,
            "skeletonJoints": ["shoulder", "elbow"]
        }
        listing.write_text(json.dumps({"version": 1, "configurations": [descriptor.name]}))
        for changes, expected in [
            ({"title": " "}, "invalid skeleton model variant"),
            ({"baseConfiguration": ""}, "invalid resource path"),
            ({"baseConfiguration": "../outside.json"}, "invalid resource path"),
            ({"baseConfiguration": descriptor.name}, "must be a stage configuration"),
            ({"baseConfiguration": hands.name}, "verified native binding"),
            ({"id": "../skeleton"}, "invalid Mac model ID"),
            ({"id": "linqiu"}, "duplicate Mac model ID"),
            ({"piano": {}}, "invalid skeleton model variant"),
        ] + [({"skeletonJoints": joints}, "invalid skeleton joint selection") for joints in (
            None, {}, [], ["shoulder"], ["shoulder", "shoulder"], ["shoulder", " elbow"], ["shoulder", 4],
            ["shoulder", "x" * 513], [f"joint-{index}" for index in range(513)]
        )]:
            with self.subTest(changes=changes), self.assertRaisesRegex(ValueError, expected):
                descriptor.write_text(json.dumps(valid | changes))
                installer.install(ROOT, self.output, selection, asset_root=self.root, model_list=listing)
            self.assertEqual(bundled.read_bytes(), original)

    def test_authored_linqiu_skeleton_draws_exactly_the_calibrated_digits(self):
        descriptor = "Tools/Build/linqiu-skeleton.json"
        _, value = installer.read_listed_model(descriptor, ROOT)
        performer = value["performer"]
        selected = set(value["presentation"]["skeletonJoints"])
        contract = json.loads((ROOT / performer["nativeImportContract"]["file"]).read_text())
        paths = contract["models"][0]["jointPaths"]
        self.assertEqual(len(paths), performer["jointCount"])
        self.assertEqual(len(selected), 63)
        for selector in selected:
            self.assertEqual(sum(path.rsplit("/", 1)[-1] == selector for path in paths), 1)
        rig = json.loads((ROOT / performer["rig"]["file"]).read_text())
        for side in ("left", "right"):
            arm = rig[side]["arm"]
            wrist_prefix = arm[-1] + "/"
            digits = {path for chain in rig[side]["digits"] for path in chain}
            rendered = {path for path in paths if path.startswith(wrist_prefix)
                        and path.rsplit("/", 1)[-1] in selected}
            self.assertEqual(rendered, digits)
            self.assertEqual(len(digits), 19)
            self.assertTrue({path.rsplit("/", 1)[-1] for path in arm} <= selected)
        listing = self.root / "models.json"
        listing.write_text(json.dumps({"version": 1, "configurations": [descriptor]}))
        installer.install(ROOT, self.output, model_list=listing)
        stage = self.output / "R1Stage.bundle"
        variant = stage / "Alternates/linqiu-skeleton"
        bundled = json.loads((variant / "configuration.json").read_text())
        primary = self.installed_configuration()
        self.assertEqual(bundled["performer"]["model"], primary["performer"]["model"])
        self.assertEqual(bundled["performer"]["nativeImportContract"], primary["performer"]["nativeImportContract"])
        self.assertEqual(installer.physical_identity(bundled), installer.physical_identity(primary))
        for reference, _, limit in installer.stage_references(bundled):
            self.assertTrue(installer.source_file(reference, variant.resolve(), limit).is_file())

    def test_invalid_model_list_preserves_the_installed_stage(self):
        selection, _, profile, listing = self.model_fixtures()
        installer.install(ROOT, self.output, selection, asset_root=self.root, model_list=listing)
        stage = self.output / "R1Stage.bundle"
        installed = (stage / "Alternates/hands/configuration.json").read_bytes()
        for configurations, expected in (([profile.name, profile.name], "duplicate"),
                                         ([selection.name], "duplicate"), (["../outside.json"], "invalid resource")):
            with self.subTest(configurations=configurations):
                listing.write_text(json.dumps({"version": 1, "configurations": configurations}))
                with self.assertRaisesRegex(ValueError, expected):
                    installer.install(ROOT, self.output, selection, asset_root=self.root, model_list=listing)
                self.assertEqual((stage / "Alternates/hands/configuration.json").read_bytes(), installed)

    def test_cross_piano_and_unsafe_model_id_do_not_replace_an_installed_stage(self):
        selection, alternate, profile, listing = self.model_fixtures()
        installer.install(ROOT, self.output, selection, asset_root=self.root, model_list=listing)
        original = self.installed_configuration()
        for invalid, expected in (("piano", "must use the same piano"), ("id", "invalid Mac model ID"),
                                  ("digest", "SHA-256 mismatch")):
            invalid_profile = copy.deepcopy(alternate)
            if invalid == "piano":
                invalid_profile["piano"]["geometry"]["sha256"] = "0" * 64
            elif invalid == "id":
                invalid_profile["performer"]["id"] = "../hands"
            else:
                invalid_profile["performer"]["model"]["sha256"] = "0" * 64
            with self.subTest(invalid=invalid):
                profile.write_text(json.dumps(invalid_profile))
                with self.assertRaisesRegex(ValueError, expected):
                    installer.install(ROOT, self.output, selection, asset_root=self.root, model_list=listing)
                self.assertEqual(self.installed_configuration(), original)

    def test_profile_with_only_foot_calibration_does_not_require_a_hand_rig(self):
        self.value["performer"].pop("rig")
        installer.install(ROOT, self.output, self.write_profile(self.value))
        bundled = self.installed_configuration()
        self.assertNotIn("rig", bundled["performer"])
        self.assertEqual(bundled["performer"]["binding"], "verifiedNativeBinding")
        self.value["performer"].pop("calibration")
        with self.assertRaisesRegex(ValueError, "needs rig or calibration"):
            installer.install(ROOT, self.output, self.write_profile(self.value))
        self.assertEqual(self.installed_configuration(), bundled)

    def test_default_stage_contains_only_the_configured_assets(self):
        installer.install(ROOT, self.output)
        value = self.installed_configuration()
        self.assertEqual(value["id"], "linqiu")
        self.assertEqual(value["scope"], "localResearch")
        self.assertEqual(value["performer"]["binding"], "verifiedNativeBinding")
        self.assertEqual(value["performer"]["jointCount"], 342)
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
        contract = json.loads((root / value["performer"]["nativeImportContract"]["file"]).read_text())
        self.assertEqual(contract["performerSHA256"], fit["modelSHA256"])
        self.assertEqual(contract["rigSourceSha256"], value["performer"]["rig"]["sha256"])
        self.assertEqual(value["presentation"], self.value["presentation"])
        self.assertEqual(installer.physical_identity(value), installer.physical_identity(self.value))
        prefix = "$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/"
        declared = {line.removeprefix(prefix) for line in (ROOT / "Tools/Build/recital-stage.outputs.xcfilelist").read_text().splitlines()
                    if line and not line.startswith("#")}
        actual = {path.relative_to(self.output).as_posix() for path in self.output.rglob("*")}
        self.assertTrue(actual <= declared, actual - declared)

    def test_reinstall_replaces_prior_bundle_and_preserves_the_authored_identity(self):
        value = copy.deepcopy(self.value)
        value["id"] = "alternate-study"
        value["scope"] = "localResearch"
        value["presentation"]["scale"] = 0.5
        installer.install(ROOT, self.output, self.write_profile(value))
        research = self.installed_configuration()
        self.assertEqual(research["scope"], "localResearch")
        self.assertEqual(research["id"], "alternate-study")
        self.assertEqual(research["presentation"]["scale"], 0.5)
        bundle = self.output / "R1Stage.bundle"
        stale = bundle / "Motion" / "retired-study.json"
        stale.parent.mkdir(exist_ok=True)
        stale.write_text("retired research result")
        installer.install(ROOT, self.output)
        final = self.installed_configuration()
        self.assertEqual(final["id"], "linqiu")
        self.assertEqual(final["scope"], "localResearch")
        self.assertEqual(final["presentation"], self.value["presentation"])
        self.assertFalse(stale.parent.exists())
        self.assertEqual(installer.digest(bundle / "Models/Performer/performer.usdz"),
                         self.value["performer"]["model"]["sha256"])
        self.assertEqual(installer.digest(bundle / "Calibration/calibration.json"),
                         self.value["performer"]["calibration"]["sha256"])

    def test_default_can_package_approved_visual_assets_with_research_scope(self):
        profile = self.root / "Resources/Performer/LinQiu/stage.json"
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
        profile = self.root / "Resources/Performer/LinQiu/stage.json"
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

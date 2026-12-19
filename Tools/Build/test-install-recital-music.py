#!/usr/bin/env python3
"""The single build must never install local study repertoire."""
from pathlib import Path
import hashlib
import importlib.util
import json
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("install_recitals", Path(__file__).with_name("install-recital-music.py"))
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value), encoding="utf-8")


def make_archive(score, geometry, identifier, relative, public):
    folder = score.parent / ("recital" if public else "research-recital")
    folder.mkdir()
    score_hash = hashlib.sha256(score.read_bytes()).hexdigest()
    keyboard_hash = hashlib.sha256(geometry.read_bytes()).hexdigest()
    write_json(folder / "performance.json", {
        "id": identifier, "composer": "", "leadInSeconds": 1,
        "source": {"sha256": score_hash, "nativePlanID": identifier,
                   "jointPlanning": {"keyboardSHA256": keyboard_hash}}})
    write_json(folder / "plan.json", {
        "id": {"rawValue": identifier}, "sourceScoreIdentity": {"scoreRevision": score_hash},
        "physicalKeyPlan": {"planning": {"configuration": {"keyboardSHA256": keyboard_hash}}}})
    write_json(folder / "manifest.json", {"title": identifier, "score": score.name, "archive": relative})
    return folder


class RecitalInstallTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="hp-recital-install-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.source = self.root / "source"
        self.resources = self.root / "Products/HappyPianist.app"
        self.resources.mkdir(parents=True)
        self.music = self.source / "Resources/Music"
        self.private = self.music / "Private Source/Private Source.musicxml"
        self.private.parent.mkdir(parents=True)
        self.private.write_bytes(b"unchanged private score")
        public = self.music / "Public/public.musicxml"
        public.parent.mkdir()
        public.write_bytes(b"public score")
        geometry = self.source / "Resources/Piano/piano-geometry.json"
        geometry.parent.mkdir()
        geometry.write_bytes(b"actual shared geometry")
        self.base = make_archive(public, geometry, "public", "SeedScores/R1Reference", True)
        self.research = make_archive(self.private, geometry, "private", "ResearchMusic/private", False)
        (self.music / "ATTRIBUTION.md").write_text("Fixture source credit")
        self.catalog = self.resources / "R1Recitals.bundle/catalog.json"
        self.seed = self.resources / "SeedScores/Private Source/Private Source.musicxml"

    def install(self):
        installer.install(self.source, self.resources)

    def test_bundle_rebuild_keeps_only_approved_music(self):
        sentinel = self.resources / "SeedScores/independent.txt"
        sentinel.parent.mkdir()
        sentinel.write_bytes(b"not owned")
        self.seed.parent.mkdir()
        self.seed.write_bytes(self.private.read_bytes())
        stale = self.resources / "R1Recitals.bundle/ResearchMusic/stale.json"
        stale.parent.mkdir(parents=True)
        stale.write_bytes(b"obsolete")
        original = self.private.read_bytes()
        self.install()
        self.assertEqual([row["id"] for row in json.loads(self.catalog.read_text())["pieces"]], ["public"])
        self.assertFalse(self.seed.exists())
        self.assertFalse(stale.exists())
        self.assertEqual(sentinel.read_bytes(), b"not owned")
        self.assertEqual(self.private.read_bytes(), original)

    def test_public_archive_contains_only_reviewed_music(self):
        self.install()
        folder = self.catalog.parent / "SeedScores/R1Reference"
        manifest = json.loads((folder / "manifest.json").read_text())
        self.assertEqual({path.name for path in folder.iterdir()},
                         {"public.musicxml", "performance.json", "plan.json", "piano-geometry.json", "manifest.json"})
        for field in ("score", "performance", "plan", "keyboard"):
            reference = manifest[field]
            self.assertEqual(hashlib.sha256((folder / reference["file"]).read_bytes()).hexdigest(), reference["sha256"])

    def test_public_mismatch_is_rejected_before_replacing_existing_bundle(self):
        self.install()
        before = self.catalog.read_bytes()
        plan = self.base / "plan.json"
        value = json.loads(plan.read_text())
        value["id"]["rawValue"] = "different plan"
        write_json(plan, value)
        with self.assertRaisesRegex(ValueError, "differs"):
            self.install()
        self.assertEqual(self.catalog.read_bytes(), before)

    def test_retained_plan_is_never_a_bundled_track(self):
        for filename in ("plan", "performance"):
            with self.subTest(filename=filename):
                path = self.base / (filename + ".json")
                original = path.read_bytes()
                value = json.loads(original)
                metadata = (value["source"]["jointPlanning"] if filename == "performance"
                            else value["physicalKeyPlan"]["planning"]["configuration"])
                metadata["retaining"] = {"index": 0}
                write_json(path, value)
                try:
                    with self.assertRaisesRegex(ValueError, "research-only"):
                        self.install()
                finally:
                    path.write_bytes(original)

    def test_study_is_explicitly_discoverable_only_for_offline_tools(self):
        self.assertEqual(len(installer.archive_sources(self.music)), 1)
        self.assertEqual(len(installer.archive_sources(self.music, include_study=True)), 2)
        self.private.unlink()
        self.private.symlink_to(self.root / "absent-private.musicxml")
        self.install()
        self.assertFalse(self.seed.exists())

    def test_public_traversal_and_build_destination_boundary(self):
        profile = self.base / "manifest.json"
        value = json.loads(profile.read_text())
        value["archive"] = "../outside"
        write_json(profile, value)
        with self.assertRaises(ValueError):
            self.install()
        with self.assertRaisesRegex(ValueError, "built .app"):
            installer.install(self.source, self.source / "Resources")

    def test_tracked_lists_match_the_single_build_corpus(self):
        repo = Path(__file__).resolve().parents[2]
        generated = self.root / "filelists"
        installer.write_build_file_lists(repo, generated)
        for path in generated.iterdir():
            self.assertEqual(path.read_bytes(), (repo / "Tools/Build" / path.name).read_bytes(), path.name)
        self.assertNotIn("/research-recital/", (generated / "recital-music.inputs.xcfilelist").read_text())


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""The build must never retain private repertoire in Release resources."""
from pathlib import Path
import hashlib
import importlib.util
import json
import shutil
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


class ResearchRecitalInstallTests(unittest.TestCase):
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

    def install(self, configuration):
        installer.install(self.source, self.resources, configuration)

    def test_debug_release_debug_preserves_public_and_unowned_resources(self):
        sentinel = self.resources / "SeedScores/independent.txt"
        sentinel.parent.mkdir(exist_ok=True)
        sentinel.write_bytes(b"not owned")
        original = self.private.read_bytes()
        self.install("Debug")
        self.assertEqual([x["id"] for x in json.loads(self.catalog.read_text())["pieces"]], ["public", "private"])
        self.assertEqual(self.seed.read_bytes(), original)
        self.install("Release")
        self.assertFalse(self.seed.exists())
        self.assertFalse((self.resources / "R1Recitals.bundle/ResearchMusic").exists())
        self.assertEqual([x["id"] for x in json.loads(self.catalog.read_text())["pieces"]], ["public"])
        self.assertEqual(sentinel.read_bytes(), b"not owned")
        self.install("Debug")
        self.assertEqual(self.seed.read_bytes(), original)
        self.assertEqual(self.private.read_bytes(), original)

    def test_corrupt_archive_fails_before_any_install(self):
        plan = self.research / "plan.json"
        value = json.loads(plan.read_text())
        value["id"]["rawValue"] = "changed"
        write_json(plan, value)
        self.install("Release")
        before = self.catalog.read_bytes()
        with self.assertRaisesRegex(ValueError, "differs"):
            self.install("Debug")
        self.assertFalse(self.seed.exists())
        self.assertEqual(self.catalog.read_bytes(), before)

    def test_retained_research_binding_never_enters_release(self):
        self.install("Release")
        before = self.catalog.read_bytes()
        for name in ("performance", "plan"):
            with self.subTest(name=name):
                path = self.base / (name + ".json")
                original = path.read_bytes()
                value = json.loads(original)
                config = (value["source"]["jointPlanning"] if name == "performance"
                          else value["physicalKeyPlan"]["planning"]["configuration"])
                config["retaining"] = {"index": 0, "explorationOccurrenceIDs": [], "canonicalPlanSHA256": "a" * 64}
                write_json(path, value)
                try:
                    with self.assertRaisesRegex(ValueError, "research-only"):
                        self.install("Release")
                    self.assertEqual(self.catalog.read_bytes(), before)
                finally:
                    path.write_bytes(original)

    def test_public_archive_materializes_only_canonical_music_and_geometry(self):
        installed = self.resources / "R1Recitals.bundle"
        original = self.base
        self.assertEqual({p.name for p in original.iterdir()},
                         {"performance.json", "plan.json", "manifest.json"})
        for configuration in ("Debug", "Release", "Debug"):
            with self.subTest(configuration=configuration):
                self.install(configuration)
                folder = installed / "SeedScores/R1Reference"
                manifest = json.loads((folder / "manifest.json").read_text())
                self.assertEqual({p.name for p in folder.iterdir()},
                                 {"public.musicxml", "performance.json", "plan.json", "piano-geometry.json", "manifest.json"})
                for name in ("score", "performance", "plan", "keyboard"):
                    ref = manifest[name]
                    self.assertEqual(hashlib.sha256((folder / ref["file"]).read_bytes()).hexdigest(), ref["sha256"])

    def test_changed_score_with_stale_archive_is_rejected(self):
        self.private.write_bytes(b"new edition without rebuilt performance")
        with self.assertRaisesRegex(ValueError, "differs"):
            self.install("Debug")
        self.assertFalse(self.seed.exists())

    def test_unplanned_private_score_can_be_edited_without_checksum_sidecar(self):
        shutil.rmtree(self.research)
        self.private.write_bytes(b"edited private score")
        self.install("Debug")
        self.assertEqual(self.seed.read_bytes(), b"edited private score")

    def test_release_does_not_require_or_read_private_inputs(self):
        self.install("Debug")
        self.private.unlink()
        # Even path resolution would escape the declared source root; Release must not inspect it.
        self.private.symlink_to(self.root / "absent-private.musicxml")
        shutil.rmtree(self.research)
        self.install("Release")
        self.assertFalse(self.seed.exists())
        self.assertEqual([x["id"] for x in json.loads(self.catalog.read_text())["pieces"]], ["public"])

    def test_resource_traversal_and_destination_symlinks_are_rejected(self):
        manifest = self.research / "manifest.json"
        value = json.loads(manifest.read_text())
        value["archive"] = "../outside"
        write_json(manifest, value)
        with self.assertRaises(ValueError):
            self.install("Debug")
        outside = self.root / "outside"
        outside.mkdir()
        shutil.rmtree(self.resources / "SeedScores", ignore_errors=True)
        (self.resources / "SeedScores").symlink_to(outside, target_is_directory=True)
        with self.assertRaises(ValueError):
            self.install("Debug")
        self.assertFalse(any(outside.iterdir()))

    def test_duplicate_id_cannot_override_public_archive(self):
        performance = self.research / "performance.json"
        value = json.loads(performance.read_text())
        value["id"] = "public"
        write_json(performance, value)
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            self.install("Debug")
        self.assertFalse(self.seed.exists())

    def test_tracked_build_file_lists_cover_the_actual_music_corpus(self):
        repo = Path(__file__).resolve().parents[2]
        generated = self.root / "filelists"
        installer.write_build_file_lists(repo, generated)
        for path in generated.iterdir():
            self.assertEqual(path.read_bytes(), (repo / "Tools/Build" / path.name).read_bytes(), path.name)
        release = (generated / "recital-music-Release.inputs.xcfilelist").read_text()
        self.assertNotIn("/research-recital/", release)
        for score in installer.library_scores(repo / "Resources/Music"):
            if not (score.parent / "recital/manifest.json").exists():
                self.assertNotIn(score.relative_to(repo).as_posix(), release)

    def test_new_source_is_discovered_without_registry_registration(self):
        extra = self.music / "New song/new.musicxml"
        extra.parent.mkdir()
        extra.write_bytes(b"new score")
        original = extra.with_name("edition.original.musicxml")
        edited = extra.with_name("edition.performance.musicxml")
        original.write_bytes(b"original")
        edited.write_bytes(b"edited")
        self.install("Debug")
        self.assertEqual((self.resources / "SeedScores/New song/new.musicxml").read_bytes(), extra.read_bytes())
        self.assertFalse((self.resources / "SeedScores/New song/edition.original.musicxml").exists())
        self.assertEqual((self.resources / "SeedScores/New song/edition.performance.musicxml").read_bytes(), b"edited")
        self.install("Release")
        self.assertFalse((self.resources / "SeedScores/New song/new.musicxml").exists())

    def test_only_built_app_resources_are_valid_destinations(self):
        with self.assertRaisesRegex(ValueError, "built .app"):
            installer.install(self.source, self.source / "Resources", "Release")


if __name__ == "__main__":
    unittest.main()

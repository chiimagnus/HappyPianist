#!/usr/bin/env python3
"""The build must never retain private repertoire in Release resources."""
from pathlib import Path
import hashlib
import importlib.util
import json
import shutil
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("install_recitals", Path(__file__).with_name("install-research-recitals.py"))
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value), encoding="utf-8")


def make_archive(root, identifier, relative, score, geometry):
    folder = root / relative
    folder.mkdir(parents=True)
    manifest = {"version": 3, "id": identifier}
    for name, path in (("score", score), ("keyboard", geometry)):
        manifest[name] = {"file": path.name, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
    for name in ("performance", "plan"):
        path = folder / (name + ".json")
        path.write_bytes((identifier + "-" + name).encode())
        manifest[name] = {"file": path.name, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
    write_json(folder / "manifest.json", manifest)
    entry = {"id": identifier, "title": identifier, "composer": "", "manifest": relative + "/manifest.json"}
    write_json(root / "catalog.json", {"version": 1, "pieces": [entry]})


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
        write_json(self.music / "recitals.json", {"version": 1, "scores": [
            {"slug": "public", "source": str(public.relative_to(self.music)), "distribution": "release",
             "archive": "SeedScores/R1Reference/manifest.json"},
            {"slug": "private", "source": str(self.private.relative_to(self.music)), "distribution": "debug",
             "archive": "ResearchMusic/private/manifest.json"}
        ]})
        self.base = self.source / "Resources/App/R1Recitals.bundle"
        self.research = self.source / "Resources/App/R1ResearchRecitals.bundle"
        make_archive(self.base, "public", "SeedScores/R1Reference", public, geometry)
        make_archive(self.research, "private", "ResearchMusic/private", self.private, geometry)
        (self.base / "ATTRIBUTION.md").write_text("Fixture source credit")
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
        self.assertEqual(json.loads(self.catalog.read_text()), json.loads((self.base / "catalog.json").read_text()))
        self.assertEqual(sentinel.read_bytes(), b"not owned")
        self.install("Debug")
        self.assertEqual(self.seed.read_bytes(), original)
        self.assertEqual(self.private.read_bytes(), original)

    def test_corrupt_archive_fails_before_any_install(self):
        (self.research / "ResearchMusic/private/plan.json").write_bytes(b"changed")
        self.install("Release")
        before = self.catalog.read_bytes()
        with self.assertRaisesRegex(ValueError, "differs"):
            self.install("Debug")
        self.assertFalse(self.seed.exists())
        self.assertEqual(self.catalog.read_bytes(), before)

    def test_public_archive_materializes_only_canonical_music_and_geometry(self):
        installed = self.resources / "R1Recitals.bundle"
        original = self.base / "SeedScores/R1Reference"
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
        registry = self.music / "recitals.json"
        value = json.loads(registry.read_text())
        value["scores"][1]["archive"] = None
        write_json(registry, value)
        write_json(self.research / "catalog.json", {"version": 1, "pieces": []})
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
        value = json.loads((self.research / "catalog.json").read_text())
        value["pieces"][0]["manifest"] = "../outside.json"
        write_json(self.research / "catalog.json", value)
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
        manifest = self.research / "ResearchMusic/private/manifest.json"
        value = json.loads(manifest.read_text())
        value["id"] = "public"
        write_json(manifest, value)
        value = json.loads((self.research / "catalog.json").read_text())
        value["pieces"][0]["id"] = "public"
        write_json(self.research / "catalog.json", value)
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            self.install("Debug")
        self.assertFalse(self.seed.exists())

    def test_tracked_build_file_lists_cover_the_actual_music_corpus(self):
        repo = Path(__file__).resolve().parents[1]
        registry = json.loads((repo / "Resources/Music/recitals.json").read_text())
        generated = self.root / "filelists"
        installer.write_build_file_lists(repo / "Resources/App", registry, generated)
        for path in generated.iterdir():
            self.assertEqual(path.read_bytes(), (repo / "scripts" / path.name).read_bytes(), path.name)
        release = (generated / "recital-music-Release.inputs.xcfilelist").read_text()
        self.assertNotIn("R1ResearchRecitals.bundle", release)
        for row in registry["scores"]:
            if row["distribution"] == "debug":
                self.assertNotIn(row["source"], release)

    def test_only_built_app_resources_are_valid_destinations(self):
        with self.assertRaisesRegex(ValueError, "built .app"):
            installer.install(self.source, self.source / "Resources", "Release")


if __name__ == "__main__":
    unittest.main()

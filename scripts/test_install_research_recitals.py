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


def make_archive(root, identifier, relative, engraving=False):
    folder = root / relative
    folder.mkdir(parents=True)
    manifest = {"version": 3, "id": identifier}
    for name in ("score", "performance", "plan", "keyboard"):
        path = folder / (name + ".json")
        path.write_bytes((identifier + "-" + name).encode())
        manifest[name] = {"file": path.name, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
    if engraving:
        pages = []
        for number in (1, 2):
            page = folder / f"page-{number}.png"
            page.write_bytes(f"{identifier}-page-{number}".encode())
            pages.append({"file": page.name, "sha256": hashlib.sha256(page.read_bytes()).hexdigest()})
        manifest["engraving"] = {"scoreSHA256": manifest["score"]["sha256"], "pages": pages}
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
        write_json(self.music / "recitals.json", {"version": 1, "scores": [
            {"slug": "private", "source": "Private Source/Private Source.musicxml",
             "sourceSHA256": hashlib.sha256(self.private.read_bytes()).hexdigest(), "distribution": "debug"}
        ]})
        self.base = self.source / "Resources/App/R1Recitals.bundle"
        self.research = self.source / "Resources/App/R1ResearchRecitals.bundle"
        make_archive(self.base, "public", "SeedScores/R1Reference", engraving=True)
        make_archive(self.research, "private", "ResearchMusic/private")
        shutil.copytree(self.base, self.resources / "R1Recitals.bundle")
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
        before = self.catalog.read_bytes()
        with self.assertRaisesRegex(ValueError, "Corrupt"):
            self.install("Debug")
        self.assertFalse(self.seed.exists())
        self.assertEqual(self.catalog.read_bytes(), before)

    def test_missing_source_engraving_cannot_hide_behind_complete_installed_pages(self):
        relative = "SeedScores/R1Reference/page-1.png"
        original = (self.base / relative).read_bytes()
        installed = self.resources / "R1Recitals.bundle" / relative
        self.assertEqual(installed.read_bytes(), original)
        (self.base / relative).unlink()
        before = self.catalog.read_bytes()
        for configuration in ("Debug", "Release"):
            with self.subTest(configuration=configuration):
                with self.assertRaises(FileNotFoundError):
                    self.install(configuration)
                self.assertEqual(installed.read_bytes(), original)
                self.assertEqual(self.catalog.read_bytes(), before)
                self.assertFalse(self.seed.exists())

    def test_engraving_score_and_page_identities_are_preflighted(self):
        path = self.base / "SeedScores/R1Reference/manifest.json"
        original = path.read_bytes()
        value = json.loads(original)
        value["engraving"]["scoreSHA256"] = "0" * 64
        write_json(path, value)
        with self.assertRaisesRegex(ValueError, "Engraving score identity"):
            self.install("Debug")
        path.write_bytes(original)
        (path.parent / "page-2.png").write_bytes(b"unreviewed page bytes")
        with self.assertRaisesRegex(ValueError, "Corrupt recital resource"):
            self.install("Debug")
        self.assertFalse(self.seed.exists())

    def test_clean_copy_and_recopy_preserve_engraving_across_configurations(self):
        installed = self.resources / "R1Recitals.bundle"
        for configuration in ("Debug", "Release", "Debug"):
            with self.subTest(configuration=configuration):
                # Reproduce CpResource replacing the bundle, with no cached pages left.
                shutil.rmtree(installed)
                shutil.copytree(self.base, installed)
                self.install(configuration)
                for number in (1, 2):
                    relative = f"SeedScores/R1Reference/page-{number}.png"
                    self.assertEqual((installed / relative).read_bytes(), (self.base / relative).read_bytes())
                installer.catalog(installed)

    def test_changed_private_score_cannot_silently_enter_build(self):
        self.private.write_bytes(b"new edition without registry identity")
        with self.assertRaisesRegex(ValueError, "changed"):
            self.install("Debug")
        self.assertFalse(self.seed.exists())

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
        spec = importlib.util.spec_from_file_location("prepare_recitals",
            repo / "Tools/PerformanceExport/prepare_recital_assets.py")
        exporter = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(exporter)
        registry = json.loads((repo / "Resources/Music/recitals.json").read_text())
        # Validate all declared public pages even when a previous build still has them.
        installer.catalog(repo / "Resources/App/R1Recitals.bundle")
        generated = self.root / "filelists"
        exporter.write_build_file_lists(repo / "Resources/App", registry, generated)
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

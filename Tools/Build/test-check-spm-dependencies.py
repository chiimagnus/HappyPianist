#!/usr/bin/env python3
"""Isolated, executable regression fixtures for the dependency gate."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[2]
CHECK = REPO / "Tools/Build/check-spm-dependencies.py"


def target(name, deps=(), test=False):
    return (name, list(deps), test)


def product(name, package=None):
    return f'.product(name: "{name}", package: "{package or name}")'


class Fixture:
    def __init__(self, base):
        self.root = base / "HappyPianist"
        self.packages = self.root / "Packages"
        self.manifests = {}
        self.app_project = self.root / "HappyPianist.xcodeproj/project.pbxproj"
        self.roamer_project = self.root / "HappyPianistRoamerTests.xcodeproj/project.pbxproj"
        for name in ["MusicCore", "MIDIFile", "MIDIIO", "RealityKitContent"]:
            self.package(name, [], [target(name)])
        self.package("MusicXML", [], [target("MusicXML", [product("ZIPFoundation")])],
                     zip_dependency=True)
        self.package("PianoNotation", ["../MusicCore"], [target("PianoNotation", [product("MusicCore")])])
        self.package("PianoPerformance", ["../MusicCore"], [
            target("ScorePerformance", [product("MusicCore")]),
            target("ScorePerformanceTests", ['"ScorePerformance"', product("MusicCore")], True),
            target("CPianoContactQP"),
            target("PianoPerformance", ['"ScorePerformance"', '"CPianoContactQP"', product("MusicCore")]),
            target("PianoPerformanceTests", ['"PianoPerformance"', '"ScorePerformance"', product("MusicCore")], True),
        ])
        self.package(
            "HappyPianistCore", ["../MusicCore", "../MusicXML", "../PianoNotation"],
            [
                target("Practice", [product("MusicCore"), product("MusicXML")]),
                target("Library", [product("MusicXML")]),
                target("RecitalAssets"),
                target("RecitalAssetsTests", ['"RecitalAssets"'], True),
                target("HappyPianistTestFixtures"),
                target("NotationIntegrationTests", [product("PianoNotation"), '"HappyPianistTestFixtures"'], True),
            ],
        )
        self.package("PerformanceExport", [
            "../../Packages/HappyPianistCore", "../../Packages/MusicCore",
        ], [target("PerformanceExport", [product("Practice", "HappyPianistCore"), product("MusicCore")])],
            path=self.root / "Tools/PerformanceExport", executable=True)
        self.package("Roamer", [], [target("RoamerAutomation")], path=base / "Roamer")
        self.project(self.app_project, roamer=False)
        self.project(self.roamer_project, roamer=True)
        self.write(self.packages / "MusicXML/Sources/MusicXML/Test.swift", "import ZIPFoundation\n")
        self.write(self.packages / "HappyPianistCore/Tests/NotationIntegrationTests/Test.swift",
                   "@testable import PianoNotation\nimport HappyPianistTestFixtures\n")
        self.write(self.root / "HappyPianistAVP/Test.swift", "import Practice\nimport PianoNotation\n")
        self.write(self.root / "HappyPianistAVPTests/Test.swift", "@testable import HappyPianistAVP\nimport Practice\n")
        self.write(self.root / "HappyPianistAVPUITests/Test.swift", "#if ROAMER_AUTOMATION\nimport RoamerAutomation\n#endif\n")

    def write(self, path, content):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")

    def package(self, name, dependencies, targets, *, path=None, zip_dependency=False, executable=False):
        path = path or self.packages / name
        deps = [f'.package(path: "{dep}")' for dep in dependencies]
        if zip_dependency:
            deps.append('.package(url: "https://github.com/weichsel/ZIPFoundation", from: "0.9.0")')
        definitions = []
        products = []
        for module, edges, test in targets:
            kind = "testTarget" if test else "executableTarget" if executable else "target"
            definitions.append(f'.{kind}(name: "{module}", dependencies: [{", ".join(edges)}])')
            if not test:
                product_kind = "executable" if executable else "library"
                products.append(f'.{product_kind}(name: "{module}", targets: ["{module}"])')
            self.write(path / ("Tests" if test else "Sources") / module / "Test.swift", "import Foundation\n")
        content = (
            '// swift-tools-version: 6.2\nimport PackageDescription\n'
            f'let package = Package(name: "{name}", products: [{", ".join(products)}], '
            f'dependencies: [{", ".join(deps)}], targets: [{", ".join(definitions)}])\n'
        )
        manifest = path / "Package.swift"
        self.write(manifest, content)
        self.manifests[name] = manifest

    def replace(self, name, old, new):
        path = self.manifests[name]
        text = path.read_text()
        if old not in text:
            raise AssertionError(f"fixture anchor not found: {name} {old}")
        path.write_text(text.replace(old, new, 1))

    def add_package_edge(self, name, dependency):
        self.replace(name, "dependencies: [", f'dependencies: [.package(path: "{dependency}"), ')

    def project(self, path, roamer):
        # Minimal Xcode object graph using the same object types as the two real projects.
        objects = {
            "project": {"isa": "PBXProject", "mainGroup": "main", "targets": [],
                        "packageReferences": [], "buildConfigurationList": "configs"},
            "main": {"isa": "PBXGroup", "children": []},
            "configs": {"isa": "XCConfigurationList", "buildConfigurations": ["debug"]},
            "debug": {"isa": "XCBuildConfiguration", "buildSettings": {}},
        }

        def add_target(name, kind, sources, packages, host=None):
            tid = name
            config = f"{name}-config"
            settings = f"{name}-debug"
            group = f"{name}-group"
            frameworks = f"{name}-frameworks"
            objects[tid] = {
                "isa": "PBXNativeTarget", "name": name, "productType": kind,
                "buildConfigurationList": config, "fileSystemSynchronizedGroups": [group],
                "buildPhases": [frameworks], "dependencies": [], "packageProductDependencies": [],
            }
            obj = objects[tid]
            objects[config] = {"isa": "XCConfigurationList", "buildConfigurations": [settings]}
            objects[settings] = {"isa": "XCBuildConfiguration", "buildSettings":
                                 {"SWIFT_ACTIVE_COMPILATION_CONDITIONS": "ROAMER_AUTOMATION"} if roamer else {}}
            objects[group] = {"isa": "PBXFileSystemSynchronizedRootGroup", "path": sources, "sourceTree": "<group>"}
            objects["main"]["children"].append(group)
            objects[frameworks] = {"isa": "PBXFrameworksBuildPhase", "files": []}
            objects["project"]["targets"].append(tid)
            (self.root / sources).mkdir(parents=True, exist_ok=True)
            for package, name in packages:
                ref = f"{package}-package"
                if ref not in objects:
                    objects[ref] = {
                        "isa": "XCLocalSwiftPackageReference",
                        "relativePath": "../Roamer" if package == "Roamer" else f"Packages/{package}",
                    }
                    objects["project"]["packageReferences"].append(ref)
                product_ref = f"{tid}-{name}-product"
                objects[product_ref] = {
                    "isa": "XCSwiftPackageProductDependency", "package": ref, "productName": name,
                }
                obj["packageProductDependencies"].append(product_ref)
                file_ref = f"{tid}-{name}-link"
                objects[file_ref] = {"isa": "PBXBuildFile", "productRef": product_ref}
                objects[frameworks]["files"].append(file_ref)
            if host:
                dep = f"{tid}-host"
                if roamer:
                    objects["app-ref"] = {"isa": "PBXFileReference", "path": "HappyPianist.xcodeproj"}
                    objects["main"]["children"].append("app-ref")
                    objects["proxy"] = {"isa": "PBXContainerItemProxy", "containerPortal": "app-ref",
                                        "remoteGlobalIDString": host}
                    objects[dep] = {"isa": "PBXTargetDependency", "targetProxy": "proxy"}
                else:
                    objects[dep] = {"isa": "PBXTargetDependency", "target": host}
                obj["dependencies"].append(dep)

        if roamer:
            add_target("HappyPianistRoamerTests", "com.apple.product-type.bundle.ui-testing",
                       "HappyPianistAVPUITests", [("Roamer", "RoamerAutomation")], "HappyPianistAVP")
        else:
            add_target("HappyPianistAVP", "com.apple.product-type.application", "HappyPianistAVP",
                       [("HappyPianistCore", "Practice"), ("PianoNotation", "PianoNotation"), ("MIDIFile", "MIDIFile")])
            add_target("HappyPianistMac", "com.apple.product-type.application", "HappyPianistMac",
                       [("HappyPianistCore", "Practice"), ("MIDIFile", "MIDIFile")])
            objects["shared"] = {"isa": "PBXFileSystemSynchronizedRootGroup", "path": "Shared"}
            objects["main"]["children"].append("shared")
            for host in ("HappyPianistAVP", "HappyPianistMac"):
                objects[host]["fileSystemSynchronizedGroups"].append("shared")
            self.write(self.root / "Shared/Recital/Test.swift", "import Practice\nimport MIDIFile\n")
            add_target("HappyPianistAVPTests", "com.apple.product-type.bundle.unit-test",
                       "HappyPianistAVPTests", [("HappyPianistCore", "HappyPianistTestFixtures")], "HappyPianistAVP")
            add_target("HappyPianistAVPUITests", "com.apple.product-type.bundle.ui-testing",
                       "HappyPianistAVPUITests", [], "HappyPianistAVP")
        self.write(path, json.dumps({"rootObject": "project", "objects": objects}))

    def change_project(self, callback, roamer=False):
        path = self.roamer_project if roamer else self.app_project
        obj = json.loads(path.read_text())
        callback(obj["objects"])
        self.write(path, json.dumps(obj))

    def run(self):
        return subprocess.run([sys.executable, str(CHECK), "--root", str(self.root)],
                              capture_output=True, text=True, timeout=120)


class DependencyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="hp-dependencies-")
        self.addCleanup(self.temp.cleanup)
        self.f = Fixture(Path(self.temp.name))

    def accept(self):
        result = self.f.run()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def reject(self, message):
        result = self.f.run()
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(message, result.stderr, result.stdout + result.stderr)

    def test_shared_dependencies_test_only_and_conditional_import(self):
        self.f.write(self.f.packages / "MusicXML/Sources/MusicXML/Test.swift", '''
#if canImport(ZIPFoundation)
import ZIPFoundation
#endif
/* import Practice
 /* import PianoNotation */
*/
let example = #"""
import Practice
"""#
''')
        self.accept()

    def test_shared_source_required_by_both_apps(self):
        self.f.change_project(lambda o: o["HappyPianistMac"]["fileSystemSynchronizedGroups"].remove("shared"))
        self.reject("HappyPianistMac: missing shared source")

    def test_mac_cannot_borrow_avp_swift_files(self):
        def borrow(objects):
            objects["HappyPianistAVP-group"]["exceptions"] = ["include"]
            objects["include"] = {"isa": "PBXFileSystemSynchronizedBuildFileExceptionSet",
                                  "target": "HappyPianistMac", "membershipExceptions": ["Test.swift"]}
        self.f.write(self.f.root / "HappyPianistAVP/Test.swift", "import Practice\n")
        self.f.change_project(borrow)
        self.reject("HappyPianistMac: unexpected source HappyPianistAVP/Test.swift")

    def test_shared_import_checked_against_each_host(self):
        self.f.write(self.f.root / "Shared/Recital/Test.swift", "import PianoNotation\n")
        self.reject("HappyPianistMac Shared/Recital/Test.swift:1: undeclared import PianoNotation")

    def test_compliant_new_target(self):
        self.f.package("MusicCore", [], [target("MusicCore", ['"ScoreFacts"']), target("ScoreFacts")])
        self.accept()

    def test_package_self_cycle(self):
        self.f.add_package_edge("MusicCore", "../MusicCore")
        self.reject("package cycle: musiccore -> musiccore")

    def test_bidirectional_cycle(self):
        self.f.add_package_edge("MusicCore", "../MusicXML")
        self.f.add_package_edge("MusicXML", "../MusicCore")
        self.reject("musiccore -> musicxml -> musiccore")

    def test_multilevel_cycle(self):
        self.f.add_package_edge("MusicCore", "../PianoNotation")
        self.f.add_package_edge("MusicXML", "../MusicCore")
        self.f.add_package_edge("PianoNotation", "../MusicXML")
        # MusicCore/PianoNotation also form a cycle; remove the direct return edge.
        self.f.replace("PianoNotation", ', .package(path: "../MusicCore")', "")
        self.f.replace("PianoNotation", product("MusicCore"), product("MusicXML"))
        self.reject("musiccore -> pianonotation -> musicxml -> musiccore")

    def test_acyclic_forbidden_package_edge(self):
        self.f.add_package_edge("MIDIFile", "../MIDIIO")
        self.reject("package boundary: midifile -> midiio")

    def test_retired_midi_device_dependency(self):
        self.f.add_package_edge("HappyPianistCore", "../MIDIIO")
        self.reject("package boundary: happypianistcore -> midiio")

    def test_retired_core_midi_file_dependency(self):
        self.f.add_package_edge("HappyPianistCore", "../MIDIFile")
        self.reject("package boundary: happypianistcore -> midifile")

    def test_target_cycle(self):
        self.f.package("MusicCore", [], [target("MusicCore", ['"Aux"']), target("Aux", ['"MusicCore"'])])
        self.reject("target cycle:")

    def test_transitive_notation_edge(self):
        self.f.package("HappyPianistCore", ["../PianoNotation"], [
            target("Practice", ['"Helper"']), target("Helper", [product("PianoNotation")]),
            target("Library"), target("HappyPianistTestFixtures"),
        ])
        self.reject("notation dependency is test-only:")

    def test_transitive_fixture_leak(self):
        self.f.package("HappyPianistCore", [], [
            target("Practice", ['"Helper"']), target("Helper", ['"HappyPianistTestFixtures"']),
            target("Library"), target("HappyPianistTestFixtures"),
        ])
        self.reject("production reaches test-only target:")

    def test_undeclared_transitive_import(self):
        self.f.write(self.f.root / "HappyPianistAVP/Test.swift", "import MusicXML\n")
        self.reject("undeclared import MusicXML")

    def test_reexport(self):
        self.f.write(self.f.packages / "MusicXML/Sources/MusicXML/Test.swift", "@_exported\nimport ZIPFoundation\n")
        self.reject("re-exported dependency ZIPFoundation")

    def test_score_performance_rejects_format_package_dependency(self):
        self.f.add_package_edge("PianoPerformance", "../MusicXML")
        self.reject("package boundary: pianoperformance -> musicxml")

    def test_score_performance_rejects_engine_and_qp_target_closures(self):
        for entry in ("ScorePerformance", "ScorePerformanceTests"):
            with self.subTest(entry=entry):
                self.f.package("PianoPerformance", ["../MusicCore"], [
                    target("ScorePerformance", [product("MusicCore")] + (['"PianoPerformance"'] if entry == "ScorePerformance" else [])),
                    target("PianoPerformance", ['"CPianoContactQP"']),
                    target("CPianoContactQP"),
                    target("ScorePerformanceTests", ['"ScorePerformance"'] + (['"CPianoContactQP"'] if entry == "ScorePerformanceTests" else []), True),
                ])
                self.reject("score performance boundary: pianoperformance/" + entry)

    def test_score_performance_rejects_format_and_platform_imports(self):
        variants = [
            "import MusicXML\n",
            "public import MusicXML\n",
            "import MusicXML\npublic typealias Source = MusicXMLScore\n",
            "#if canImport(MusicXML)\nimport MusicXML\n#endif\n",
            "import MIDIFile\n",
            "import Practice\n",
            "import RealityKit\n",
            "import CryptoKit\n",
        ]
        for source in variants:
            with self.subTest(source=source):
                self.f.write(self.f.packages / "PianoPerformance/Sources/ScorePerformance/Test.swift", source)
                self.reject("score performance import boundary")

    def test_score_performance_rejects_reexport(self):
        self.f.write(self.f.packages / "PianoPerformance/Sources/ScorePerformance/Test.swift",
                     "@_exported import MusicCore\n")
        self.reject("re-exported dependency MusicCore")

    def test_piano_performance_rejects_application_and_format_imports(self):
        for module, location in (("PianoPerformance", "Sources"), ("PianoPerformanceTests", "Tests")):
            for name in ("MusicXML", "Practice", "RealityKit", "HappyPianistTestFixtures"):
                with self.subTest(module=module, name=name):
                    path = self.f.packages / f"PianoPerformance/{location}/{module}/Test.swift"
                    self.f.write(path, f"import {name}\n")
                    self.reject("piano performance import boundary")
                    self.f.write(path, "import Foundation\n")

    def test_piano_performance_rejects_unrelated_target_closure(self):
        self.f.package("PianoPerformance", ["../MusicCore"], [
            target("ScorePerformance", [product("MusicCore")]),
            target("CPianoContactQP"), target("Other"),
            target("PianoPerformance", ['"ScorePerformance"', '"CPianoContactQP"', '"Other"']),
            target("PianoPerformanceTests", ['"PianoPerformance"'], True),
        ])
        self.reject("piano performance boundary:")

    def test_recital_assets_rejects_unrelated_target_dependency(self):
        self.f.replace("HappyPianistCore", '.target(name: "RecitalAssets", dependencies: [])',
                       '.target(name: "RecitalAssets", dependencies: ["Practice"])')
        self.reject("recital assets boundary:")

    def test_recital_assets_rejects_rendering_import(self):
        self.f.write(self.f.packages / "HappyPianistCore/Sources/RecitalAssets/Test.swift", "import RealityKit\n")
        self.reject("recital assets import boundary RealityKit")

    def test_recital_assets_tests_reject_unrelated_dependency(self):
        self.f.replace("HappyPianistCore", '.testTarget(name: "RecitalAssetsTests", dependencies: ["RecitalAssets"])',
                       '.testTarget(name: "RecitalAssetsTests", dependencies: ["RecitalAssets", "Practice"])')
        self.reject("recital assets boundary:")

    def test_musicxml_core_dependency_is_forbidden(self):
        self.f.add_package_edge("MusicXML", "../MusicCore")
        self.reject("package boundary: musicxml -> musiccore")

    def test_musicxml_core_test_dependency_is_forbidden(self):
        self.f.package("MusicXML", ["../MusicCore"], [
            target("MusicXML", [product("ZIPFoundation")]),
            target("MusicXMLTests", [product("MusicCore"), '"MusicXML"'], True),
        ], zip_dependency=True)
        self.reject("package boundary: musicxml -> musiccore")

    def test_musicxml_core_imports_and_public_surface_are_forbidden(self):
        variants = [
            "import MusicCore\n",
            "public import MusicCore\n",
            "import struct MusicCore.ScoreWrittenPitch\n",
            "@_exported import MusicCore\n",
            "import MusicCore\npublic typealias Pitch = ScoreWrittenPitch\n",
            "#if canImport(MusicCore)\nimport MusicCore\n#endif\n",
        ]
        for source in variants:
            with self.subTest(source=source):
                self.f.write(self.f.packages / "MusicXML/Sources/MusicXML/Test.swift", source)
                self.reject("undeclared import MusicCore")

    def add_core_zip_declaration(self):
        self.f.replace("HappyPianistCore", "dependencies: [",
                       'dependencies: [.package(url: "https://github.com/weichsel/ZIPFoundation", from: "0.9.0"), ')

    def test_library_rejects_preparation_dependency(self):
        self.f.replace("HappyPianistCore", '.target(name: "Library", dependencies: [',
                       '.target(name: "Library", dependencies: ["Practice", ')
        self.reject("library boundary: happypianistcore/Library -> happypianistcore/Practice")

    def test_library_rejects_platform_import(self):
        self.f.write(self.f.packages / "HappyPianistCore/Sources/Library/Test.swift",
                     "#if canImport(AVFoundation)\nimport AVFoundation\n#endif\n")
        self.reject("library import boundary AVFoundation")

    def test_musicxml_container_fixtures_can_use_test_only_zip(self):
        self.add_core_zip_declaration()
        self.f.replace("HappyPianistCore", "], targets: [",
                       '], targets: [.testTarget(name: "PracticeTests", dependencies: ["Practice", '
                       + product("ZIPFoundation") + ']), ')
        self.f.write(self.f.packages / "HappyPianistCore/Tests/PracticeTests/Test.swift",
                     "import Practice\nimport ZIPFoundation\n")
        self.accept()

    def test_archive_dependency_does_not_spread_to_other_tests(self):
        self.add_core_zip_declaration()
        self.f.replace("HappyPianistCore", "], targets: [",
                       '], targets: [.testTarget(name: "LibraryTests", dependencies: ["Library", '
                       + product("ZIPFoundation") + ']), ')
        self.f.write(self.f.packages / "HappyPianistCore/Tests/LibraryTests/Test.swift",
                     "import Library\nimport ZIPFoundation\n")
        self.reject("archive dependency is test-only: happypianistcore/LibraryTests -> zipfoundation/ZIPFoundation")

    def test_product_cannot_add_direct_archive_dependency_beside_musicxml(self):
        self.add_core_zip_declaration()
        self.f.replace("HappyPianistCore", '.target(name: "Practice", dependencies: [',
                       '.target(name: "Practice", dependencies: [' + product("ZIPFoundation") + ', ')
        self.reject("archive dependency is test-only: happypianistcore/Practice -> zipfoundation/ZIPFoundation")

    def test_product_cannot_hide_archive_dependency_in_local_helper(self):
        self.add_core_zip_declaration()
        self.f.replace("HappyPianistCore", "], targets: [",
                       '], targets: [.target(name: "ArchiveHelper", dependencies: ['
                       + product("ZIPFoundation") + ']), ')
        self.f.write(self.f.packages / "HappyPianistCore/Sources/ArchiveHelper/Test.swift",
                     "import ZIPFoundation\n")
        self.f.replace("HappyPianistCore", '.target(name: "Practice", dependencies: [',
                       '.target(name: "Practice", dependencies: ["ArchiveHelper", ')
        self.reject("archive dependency is test-only: happypianistcore/ArchiveHelper -> zipfoundation/ZIPFoundation")

    def test_conditional_forbidden_import(self):
        self.f.write(self.f.packages / "MusicCore/Sources/MusicCore/Test.swift",
                     "#if canImport(Practice)\nimport Practice\n#endif\n")
        self.reject("undeclared import Practice")

    def test_platform_coupling(self):
        self.f.write(self.f.packages / "MIDIFile/Sources/MIDIFile/Test.swift", "import CoreMIDI\n")
        self.reject("forbidden platform import CoreMIDI")

    def test_roamer_production_import(self):
        self.f.write(self.f.root / "HappyPianistAVP/Test.swift",
                     "#if ROAMER_AUTOMATION\nimport RoamerAutomation\n#endif\n")
        self.reject("undeclared import RoamerAutomation")

    def test_wrong_product(self):
        self.f.replace("MusicXML", product("ZIPFoundation"), product("Missing", "ZIPFoundation"))
        self.reject("unresolved or ambiguous product")

    def test_unused_roamer_reference_in_app_project(self):
        def add_reference(objects):
            objects["roamer-package"] = {"isa": "XCLocalSwiftPackageReference", "relativePath": "../Roamer"}
            objects["project"]["packageReferences"].append("roamer-package")
        self.f.change_project(add_reference)
        self.reject("forbidden project package roamer")

    def test_enabled_roamer_import_in_main_ui_project(self):
        self.f.change_project(lambda o: o["HappyPianistAVPUITests-debug"]["buildSettings"].update(
            SWIFT_ACTIVE_COMPILATION_CONDITIONS="ROAMER_AUTOMATION"))
        self.reject("undeclared import RoamerAutomation")

    def test_native_output_requires_each_hosts_explicit_midi_product(self):
        for host in ("HappyPianistAVP", "HappyPianistMac"):
            with self.subTest(host=host):
                original = self.f.app_project.read_text()
                def remove_output_product(objects):
                    reference = f"{host}-MIDIFile-product"
                    objects[host]["packageProductDependencies"].remove(reference)
                    objects[f"{host}-frameworks"]["files"].remove(f"{host}-MIDIFile-link")
                self.f.change_project(remove_output_product)
                self.reject("undeclared import MIDIFile")
                self.f.app_project.write_text(original)

    def test_wrong_xcode_product(self):
        self.f.change_project(lambda o: o["HappyPianistAVP-Practice-product"].update(productName="Missing"))
        self.reject("unknown package product: happypianistcore/Missing")

    def test_unlinked_xcode_product(self):
        self.f.change_project(lambda o: o["HappyPianistAVP-frameworks"]["files"].pop())
        self.reject("framework/product references differ")

    def test_wrong_package_path(self):
        self.f.replace("PianoNotation", '../MusicCore', '../../NotPresent/MusicCore')
        self.reject("missing manifest at")

    def test_equivalent_path(self):
        self.f.replace("PianoNotation", '../MusicCore', '../MusicCore/../MusicCore')
        self.accept()

    def test_duplicate_identity(self):
        original = self.f.manifests["MusicCore"]
        other = self.f.root / "Other/MusicCore/Package.swift"
        self.f.write(other, original.read_text())
        self.f.replace("PianoNotation", '../MusicCore', '../../Other/MusicCore')
        self.reject("duplicate package identity musiccore")

    def test_manifest_parse_error(self):
        self.f.manifests["MusicXML"].write_text("not a Swift manifest")
        self.reject("MusicXML")

    def test_missing_repository_manifest(self):
        self.f.manifests["MIDIIO"].unlink()
        self.reject("missing manifest at")

    def test_actual_make_entrypoints_stop_before_xcode(self):
        self.f.add_package_edge("MIDIFile", "../MIDIIO")
        shutil.copy(REPO / "Makefile", self.f.root / "Makefile")
        (self.f.root / "Tools/Build").mkdir(parents=True)
        shutil.copy(CHECK, self.f.root / "Tools/Build" / CHECK.name)
        marker = self.f.root / "unexpected-xcode-call"
        bin_dir = self.f.root / "bin"
        for name in ["xcodebuild", "xcrun", "xcode-select"]:
            exe = bin_dir / name
            self.f.write(exe, '#!/bin/sh\nprintf called > "$HP_XCODE_MARKER"\nexit 97\n')
            exe.chmod(0o755)
        env = dict(os.environ, PATH=str(bin_dir) + ":" + os.environ["PATH"], HP_XCODE_MARKER=str(marker))
        for goal in ["check:dependencies", "test:simulator", "test:device"]:
            with self.subTest(goal=goal):
                result = subprocess.run(
                    ["make", goal, "SIMULATOR_ID=fixture", "DEVICE_ID=fixture", "XCODE_DEVELOPER_DIR=fixture"],
                    cwd=self.f.root, env=env, capture_output=True, text=True, timeout=120,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("package boundary: midifile -> midiio", result.stderr)
                self.assertFalse(marker.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)

#!/usr/bin/env python3
"""Check the repository's package, target and import boundaries without building."""
import argparse
from dataclasses import dataclass, field
import json
from pathlib import Path
import re
import subprocess
import sys


# Current ownership contract. Package declarations include test-only edges;
# target reachability below prevents these edges from entering production.
PACKAGE_EDGES = {
    "musiccore": set(),
    "musicxml": {"zipfoundation"},
    "midifile": set(),
    "musictranscription": {"midifile", "musiccore"},
    "midiio": set(),
    "pianonotation": {"musiccore"},
    "pianoperformance": {"musiccore"},
    "happypianistcore": {
        "musiccore", "musicxml", "pianonotation", "pianoperformance", "zipfoundation"
    },
    "realitykitcontent": set(),
    "performanceexport": {"happypianistcore", "musiccore", "musicxml", "pianoperformance"},
}
INDEPENDENT = {"musiccore", "musicxml", "midifile", "midiio", "pianonotation", "pianoperformance",
               "musictranscription"}
SCORE_FACT_TARGETS = {"ScorePerformance", "ScorePerformanceTests"}
ENGINE_TARGETS = {"PianoPerformance", "PianoPerformanceTests"}
ASSET_TARGETS = {"RecitalAssets", "RecitalAssetsTests"}
UI_MODULES = {"SwiftUI", "UIKit", "AppKit", "RealityKit", "RealityKitContent", "ARKit", "AVKit"}
PLATFORM_MODULES = UI_MODULES | {"CoreMIDI", "AudioToolbox", "AVFoundation"}


class Violation(Exception):
    pass


def require(condition, message):
    if not condition:
        raise Violation(message)


def structured(command, owner):
    result = subprocess.run(command, capture_output=True, text=True, timeout=60)
    require(result.returncode == 0, f"{owner}: {result.stderr.strip() or result.stdout.strip()}")
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as error:
        raise Violation(f"{owner}: invalid structured output: {error}") from error


def check_cycles(graph, label):
    finished = set()
    active = []

    def visit(node):
        if node in active:
            raise Violation(f"{label} cycle: " + " -> ".join(active[active.index(node):] + [node]))
        if node in finished:
            return
        active.append(node)
        for edge in sorted(graph[node]):
            visit(edge)
        active.pop()
        finished.add(node)

    for node in sorted(graph):
        visit(node)


@dataclass
class Target:
    package: str
    module: str
    test_only: bool
    kind: str
    sources: set = field(default_factory=set)
    edges: set = field(default_factory=set)
    roamer_enabled: bool = False


def swift_sources(base, includes=None, excludes=()):
    require(base.is_dir(), f"missing target source directory: {base}")
    excluded = [(base / name).resolve() for name in excludes]
    result = set()
    for entry in (includes if includes is not None else ["."]):
        source = (base / entry).resolve()
        require(source.exists(), f"missing target source: {source}")
        candidates = source.rglob("*.swift") if source.is_dir() else [source]
        for path in candidates:
            if path.suffix == ".swift" and not any(
                path == skip or skip in path.parents for skip in excluded
            ):
                result.add(path.resolve())
    return result


def masked_swift(source):
    """Remove comments and quoted literals while preserving line positions."""
    token = re.compile(r'//|/\*|#*"""|#*"')
    result = []
    cursor = 0
    while match := token.search(source, cursor):
        start, end = match.span()
        result.append(source[cursor:start])
        value = match.group()
        if value == "//":
            end = source.find("\n", end)
            if end == -1:
                end = len(source)
        elif value == "/*":
            depth = 1
            while depth and end < len(source):
                next_comment = re.search(r'/\*|\*/', source[end:])
                if not next_comment:
                    end = len(source)
                    break
                depth += 1 if next_comment.group() == "/*" else -1
                end += next_comment.end()
        else:
            hashes = value.count("#")
            close = value.lstrip("#") + "#" * hashes
            escape = "\\" + "#" * hashes
            while end < len(source):
                if source.startswith(escape, end):
                    end += len(escape) + 1
                elif source.startswith(close, end):
                    end += len(close)
                    break
                else:
                    end += 1
        result.append(re.sub(r'[^\n]', ' ', source[start:end]))
        cursor = end
    result.append(source[cursor:])
    return "".join(result)


IMPORT = re.compile(
    r'(?m)(?:^|(?<=;))[ \t]*(?P<attrs>(?:@\w+(?:\([^\n]*?\))?\s+)*)'
    r'(?:(?:public|package|internal|fileprivate|private)\s+)?'
    r'import\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?'
    r'(?P<name>[A-Za-z_]\w*)'
)
CONDITION = re.compile(r'(?m)^[ \t]*#(if|elseif|else|endif)\b([^\n]*)')


def imports(path):
    source = masked_swift(path.read_text(encoding="utf-8"))
    conditions = []
    items = sorted(
        [(m.start(), "condition", m) for m in CONDITION.finditer(source)]
        + [(m.start(), "import", m) for m in IMPORT.finditer(source)]
    )
    for position, kind, match in items:
        if kind == "condition":
            branch, expression = match.groups()
            if branch == "if":
                conditions.append(expression.strip() == "ROAMER_AUTOMATION")
            elif branch == "endif":
                if conditions:
                    conditions.pop()
            elif conditions:
                conditions[-1] = False
        else:
            yield (
                source.count("\n", 0, position) + 1,
                match["name"], "@_exported" in match["attrs"], any(conditions)
            )


class Graph:
    def __init__(self, root):
        self.root = root.resolve()
        self.packages = {}
        self.package_edges = {}
        self.products = {}
        self.targets = {}
        self.paths = {}

    def package(self, identity, path):
        identity = identity.casefold()
        path = path.resolve()
        require((path / "Package.swift").is_file(), f"{identity}: missing manifest at {path}")
        require(path.name.casefold() == identity, f"{identity}: dependency path identity mismatch: {path}")
        if identity in self.paths:
            require(self.paths[identity] == path,
                    f"duplicate package identity {identity}: {self.paths[identity]} and {path}")
            return identity
        self.paths[identity] = path
        manifest = structured(["swift", "package", "--package-path", str(path), "dump-package"], path)
        self.packages[identity] = manifest
        self.package_edges[identity] = set()
        for dep in manifest["dependencies"]:
            require(len(dep) == 1, f"{identity}: ambiguous package dependency {dep}")
            kind, entries = next(iter(dep.items()))
            require(len(entries) == 1, f"{identity}: ambiguous package dependency {dep}")
            item = entries[0]
            name = item["identity"].casefold()
            if kind == "fileSystem":
                self.package(name, Path(item["path"]))
            elif kind == "sourceControl":
                self.remote(name, item["location"])
            else:
                raise Violation(f"{identity}: unreviewed dependency kind {kind}")
            require(name not in self.package_edges[identity],
                    f"{identity}: duplicate dependency {name}")
            self.package_edges[identity].add(name)
        return identity

    def remote(self, name, location):
        urls = location.get("remote", [])
        require(name == "zipfoundation" and len(urls) == 1
                and urls[0]["urlString"].removesuffix(".git").lower()
                == "https://github.com/weichsel/zipfoundation",
                f"unreviewed remote dependency: {name} {location}")
        require(name not in self.paths, f"duplicate local/remote identity {name}")
        self.package_edges[name] = set()
        self.targets["zipfoundation/ZIPFoundation"] = Target(name, "ZIPFoundation", False, "external")
        self.products[(name, "ZIPFoundation")] = {"zipfoundation/ZIPFoundation"}

    def product(self, package, product):
        key = (package.casefold(), product)
        require(key in self.products, f"unknown package product: {key[0]}/{product}")
        return self.products[key]

    def collect_targets(self):
        for package, manifest in self.packages.items():
            for item in manifest["targets"]:
                module = item["name"]
                key = f"{package}/{module}"
                require(module not in {"Practice", "PracticeTests"}, f"retired Practice target: {key}")
                require(key not in self.targets, f"duplicate target {key}")
                test = item["type"] == "test" or module in {"HappyPianistTestFixtures", "NotationRasterTestSupport", "RoamerAutomation"}
                sources = set()
                # Roamer is a sibling repository; check its product graph, not its unrelated CLI source.
                if package != "roamer":
                    base = self.paths[package] / (
                        item.get("path") or f"{'Tests' if item['type'] == 'test' else 'Sources'}/{module}"
                    )
                    sources = swift_sources(base, item.get("sources"), item.get("exclude", []))
                self.targets[key] = Target(package, module, test, item["type"], sources)
            for item in manifest["products"]:
                key = (package, item["name"])
                require(item["name"] != "Practice", f"retired Practice product: {package}/{item['name']}")
                members = {f"{package}/{module}" for module in item["targets"]}
                require(key not in self.products and members, f"invalid or duplicate product {key}")
                for member in members:
                    require(member in self.targets, f"{key}: unknown product member {member}")
                    require(self.targets[member].kind != "test", f"{key}: exports test target {member}")
                self.products[key] = members
        for package, manifest in self.packages.items():
            for item in manifest["targets"]:
                owner = f"{package}/{item['name']}"
                for dependency in item["dependencies"]:
                    kind, args = next(iter(dependency.items()))
                    name = args[0]
                    if kind == "product":
                        declared = args[1]
                        require(len(args) < 3 or not args[2], f"{owner}: unreviewed module aliases")
                        candidates = [p for p in self.package_edges[package]
                                      if (p, name) in self.products
                                      and (declared is None or p == declared.casefold())]
                    elif kind in {"target", "byName"}:
                        local = f"{package}/{name}"
                        if local in self.targets:
                            self.targets[owner].edges.add(local)
                            continue
                        require(kind == "byName", f"{owner}: unknown target {name}")
                        candidates = [p for p in self.package_edges[package] if (p, name) in self.products]
                    else:
                        raise Violation(f"{owner}: unknown target dependency {dependency}")
                    require(len(candidates) == 1, f"{owner}: unresolved or ambiguous product {dependency}")
                    self.targets[owner].edges.update(self.product(candidates[0], name))

    def check(self):
        check_cycles(self.package_edges, "package")
        for package, edges in self.package_edges.items():
            if package == "roamer" or package == "zipfoundation":
                continue
            require(package in PACKAGE_EDGES, f"unreviewed package: {package}")
            for edge in sorted(edges - PACKAGE_EDGES[package]):
                raise Violation(f"package boundary: {package} -> {edge}")
        graph = {key: target.edges for key, target in self.targets.items()}
        check_cycles(graph, "target")
        for start, target in self.targets.items():
            if target.package == "happypianistcore":
                for edge in sorted(target.edges):
                    if self.targets[edge].package == "zipfoundation":
                        require(target.test_only and target.module in {"ScorePreparationTests", "NotationIntegrationTests"},
                                f"archive dependency is test-only: {start} -> {edge}")
            score_facts = target.package == "pianoperformance" and target.module in SCORE_FACT_TARGETS
            engine = target.package == "pianoperformance" and target.module in ENGINE_TARGETS
            assets = target.package == "happypianistcore" and target.module in ASSET_TARGETS
            library = target.package == "happypianistcore" and target.module == "Library"
            preparation = target.package == "happypianistcore" and target.module == "ScorePreparation"
            if (target.test_only and not (score_facts or engine or assets)) or target.package == "roamer":
                continue
            seen = set()

            def follow(key, trail):
                for edge in sorted(graph[key]):
                    if edge in seen:
                        continue
                    seen.add(edge)
                    other = self.targets[edge]
                    path = " -> ".join(trail + [edge])
                    require(not other.test_only, f"production reaches test-only target: {path}")
                    if score_facts:
                        require(edge == "pianoperformance/ScorePerformance" or other.package == "musiccore",
                                f"score performance boundary: {path}")
                    if engine:
                        require(edge in {"pianoperformance/ScorePerformance", "pianoperformance/PianoPerformance",
                                         "pianoperformance/CPianoContactQP"} or other.package == "musiccore",
                                f"piano performance boundary: {path}")
                    if assets:
                        require(edge == "happypianistcore/RecitalAssets", f"recital assets boundary: {path}")
                    if library:
                        require(other.package in {"musicxml", "zipfoundation"}, f"library boundary: {path}")
                    if preparation:
                        require(edge == "pianoperformance/ScorePerformance"
                                or other.package in {"musiccore", "musicxml", "zipfoundation"},
                                f"score preparation boundary: {path}")
                    if target.package in INDEPENDENT:
                        require(other.package == target.package or other.package in PACKAGE_EDGES[target.package],
                                f"transitive boundary: {path}")
                    if target.package == "happypianistcore":
                        require(other.package != "pianonotation", f"notation dependency is test-only: {path}")
                    follow(edge, trail + [edge])

            follow(start, [start])

        # App hosts compile the same native sources and never borrow each other's files.
        shared = swift_sources(self.root / "Shared")
        require(shared, "Shared contains no Swift sources")
        for app in ("HappyPianistAVP", "HappyPianistMac"):
            host_root = self.root / app
            for path in sorted(host_root.rglob("*")):
                require(not (path.is_dir() and path.name.casefold() in
                             {"models", "services", "viewmodels", "views"}),
                        f"{app}: retired source grouping {path.relative_to(host_root)}")
            sources = self.targets[f"app-project/{app}"].sources
            for missing in sorted(shared - sources):
                raise Violation(f"{app}: missing shared source {missing.relative_to(self.root)}")
            for path in sorted(sources - shared):
                require(self.root / app in path.parents, f"{app}: unexpected source {path.relative_to(self.root)}")

        modules = {target.module for target in self.targets.values()}
        roamer_sources = set().union(*(target.sources for target in self.targets.values()
                                      if target.package == "roamer-project" and target.roamer_enabled))
        for key, target in self.targets.items():
            direct = {self.targets[edge].module for edge in target.edges}
            if target.kind == "unit-test":
                for edge in target.edges:
                    host = self.targets[edge]
                    if host.kind == "application":
                        direct.update(self.targets[dep].module for dep in host.edges)
            for path in sorted(target.sources):
                for line, name, exported, guarded in imports(path):
                    where = f"{key} {path.relative_to(self.root)}:{line}"
                    require(name != "Practice", f"{where}: retired Practice import")
                    if target.package == "musictranscription":
                        allowed = {"Swift", "Foundation", "MusicCore", "MIDIFile"}
                        if target.test_only:
                            allowed |= {"MusicTranscription", "Testing"}
                        require(name in allowed, f"{where}: transcription import boundary {name}")
                    if target.package == "pianoperformance" and target.module in SCORE_FACT_TARGETS:
                        allowed = {"Swift", "Foundation", "MusicCore"}
                        if target.test_only:
                            allowed |= {"ScorePerformance", "Testing"}
                        require(name in allowed, f"{where}: score performance import boundary {name}")
                    if target.package == "pianoperformance" and target.module in ENGINE_TARGETS:
                        allowed = {"Swift", "Foundation", "CryptoKit", "MusicCore", "ScorePerformance",
                                   "Accelerate", "simd", "CPianoContactQP"}
                        if target.test_only:
                            allowed |= {"PianoPerformance", "Testing"}
                        require(name in allowed, f"{where}: piano performance import boundary {name}")
                    if target.package == "happypianistcore" and target.module == "ScorePreparation":
                        # Native memory admission uses os_proc_available_memory alongside Foundation ProcessInfo.
                        require(name in {"Swift", "Foundation", "CryptoKit", "os", "MusicCore", "MusicXML", "ScorePerformance"},
                                f"{where}: score preparation import boundary {name}")
                    if target.package == "happypianistcore" and target.module == "Library":
                        require(name in {"Swift", "Foundation", "CryptoKit", "MusicXML"},
                                f"{where}: library import boundary {name}")
                    if target.package == "happypianistcore" and target.module in ASSET_TARGETS:
                        allowed = {"Swift", "Foundation"}
                        if target.test_only:
                            allowed |= {"RecitalAssets", "Testing"}
                        require(name in allowed, f"{where}: recital assets import boundary {name}")
                    if name in PLATFORM_MODULES and target.package in INDEPENDENT and not target.test_only:
                        allowed = {
                            "pianonotation": {"SwiftUI"},
                            "midiio": {"CoreMIDI"},
                            "midifile": {"AudioToolbox"},
                        }.get(target.package, set())
                        require(name in allowed, f"{where}: forbidden platform import {name}")
                    if name not in modules:
                        continue  # SDK imports and Swift language checking remain the compiler's responsibility.
                    if (name == "RoamerAutomation" and target.kind == "ui-test"
                            and target.package == "app-project" and guarded
                            and not target.roamer_enabled and path in roamer_sources):
                        continue  # Same source is compiled with the explicit flag in the Roamer test project.
                    require(name in direct, f"{where}: undeclared import {name}")
                    require(not exported, f"{where}: re-exported dependency {name}")


class Project:
    def __init__(self, graph, name, identity):
        self.graph = graph
        self.identity = identity
        self.allowed_packages = ({"roamer"} if identity == "roamer-project" else
                                 set(PACKAGE_EDGES) - {"performanceexport"})
        self.path = graph.root / name
        data = structured(["plutil", "-convert", "json", "-o", "-", str(self.path / "project.pbxproj")], self.path)
        self.objects = data["objects"]
        self.root = self.objects[data["rootObject"]]
        self.files = {}
        self.refs = {}
        self.implicit = set()
        self.target_ids = {}
        self.collect_files(self.root["mainGroup"], graph.root)
        for reference in self.root.get("packageReferences", []):
            obj = self.objects[reference]
            require(obj["isa"] == "XCLocalSwiftPackageReference",
                    f"{self.path.name}: unreviewed package reference {obj}")
            path = (graph.root / obj["relativePath"]).resolve()
            package = graph.package(path.name.casefold(), path)
            require(package in self.allowed_packages,
                    f"{self.path.name}: forbidden project package {package}")
            self.refs[reference] = package
        for path in self.files.values():
            if (path / "Package.swift").is_file():
                package = graph.package(path.name.casefold(), path)
                require(package in self.allowed_packages,
                        f"{self.path.name}: forbidden implicit project package {package}")
                self.implicit.add(package)

    def collect_files(self, ref, base):
        obj = self.objects[ref]
        tree = obj.get("sourceTree", "<group>")
        if tree not in {"<group>", "SOURCE_ROOT", "<absolute>"}:
            return
        if tree == "SOURCE_ROOT":
            base = self.graph.root
        path = (base / obj.get("path", "")).resolve()
        self.files[ref] = path
        for child in obj.get("children", []):
            self.collect_files(child, path)

    def create_targets(self):
        graph = self.graph
        for tid in self.root["targets"]:
            obj = self.objects[tid]
            name = obj["name"]
            kinds = {
                "com.apple.product-type.application": "application",
                "com.apple.product-type.bundle.unit-test": "unit-test",
                "com.apple.product-type.bundle.ui-testing": "ui-test",
            }
            kind = kinds.get(obj["productType"])
            require(kind is not None, f"{self.path.name}/{name}: unreviewed target type")
            require(self.identity != "roamer-project" or kind == "ui-test", f"{name}: Roamer must be test-only")
            key = f"{self.identity}/{name}"
            require(key not in graph.targets, f"duplicate target {key}")
            self.target_ids[tid] = key
            sources = set()
            owned = set(obj.get("fileSystemSynchronizedGroups", []))
            for ref, directory in self.files.items():
                group = self.objects[ref]
                if group["isa"] != "PBXFileSystemSynchronizedRootGroup":
                    continue
                # Xcode toggles membership: exclude from an owned folder,
                # include from a different target's folder.
                exceptions = []
                for exception in group.get("exceptions", []):
                    membership = self.objects[exception]
                    if membership.get("target") == tid:
                        exceptions.extend(membership.get("membershipExceptions", []))
                if ref in owned:
                    sources.update(swift_sources(directory, excludes=exceptions))
                elif exceptions:
                    sources.update(swift_sources(directory, includes=exceptions))
            linked = set()
            for phase in obj["buildPhases"]:
                phase_obj = self.objects[phase]
                for f in phase_obj.get("files", []):
                    build = self.objects[f]
                    if phase_obj["isa"] == "PBXSourcesBuildPhase":
                        path = self.files[build["fileRef"]]
                        require(path.is_file(), f"{key}: missing source {path}")
                        if path.suffix == ".swift":
                            sources.add(path)
                    if phase_obj["isa"] == "PBXFrameworksBuildPhase" and "productRef" in build:
                        linked.add(build["productRef"])
            declared = set(obj.get("packageProductDependencies", []))
            require(linked == declared, f"{key}: framework/product references differ: {linked ^ declared}")
            target = Target(self.identity, name, kind != "application", kind, sources)
            for reference in declared:
                product = self.objects[reference]
                product_name = product["productName"]
                if "package" in product:
                    require(product["package"] in self.refs, f"{key}: unknown package reference {product}")
                    package = self.refs[product["package"]]
                else:
                    matches = [p for p in self.implicit if (p, product_name) in graph.products]
                    require(len(matches) == 1, f"{key}: unresolved implicit product {product_name}")
                    package = matches[0]
                require(package in self.allowed_packages, f"{key}: forbidden project product {package}/{product_name}")
                if package == "roamer":
                    require(product_name == "RoamerAutomation", f"{key}: unexpected Roamer product")
                target.edges.update(graph.product(package, product_name))
            for owner in (self.root, obj):
                config = self.objects[owner["buildConfigurationList"]]
                for cid in config["buildConfigurations"]:
                    flags = self.objects[cid].get("buildSettings", {}).get("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "")
                    target.roamer_enabled |= "ROAMER_AUTOMATION" in (
                        flags.split() if isinstance(flags, str) else flags
                    )
            graph.targets[key] = target

    def link_targets(self, projects):
        for tid, key in self.target_ids.items():
            for dep in self.objects[tid].get("dependencies", []):
                obj = self.objects[dep]
                project = self
                if "target" in obj:
                    other = obj["target"]
                else:
                    proxy = self.objects[obj["targetProxy"]]
                    path = self.files[proxy["containerPortal"]]
                    require(path in projects, f"{key}: unknown target project {path}")
                    project = projects[path]
                    other = proxy["remoteGlobalIDString"]
                require(other in project.target_ids, f"{key}: unresolved target {other}")
                self.graph.targets[key].edges.add(project.target_ids[other])


def check(root):
    graph = Graph(root)
    for identity in sorted(PACKAGE_EDGES):
        if identity == "performanceexport":
            path = graph.root / "Tools/PerformanceExport"
        else:
            matches = [p for p in (graph.root / "Packages").iterdir() if p.name.casefold() == identity]
            require(len(matches) == 1, f"missing or duplicate repository package: {identity}")
            path = matches[0]
        graph.package(identity, path)
    for path in sorted((graph.root / "Packages").iterdir()):
        if (path / "Package.swift").is_file():
            graph.package(path.name.casefold(), path)
    projects = [
        Project(graph, "HappyPianist.xcodeproj", "app-project"),
        Project(graph, "HappyPianistRoamerTests.xcodeproj", "roamer-project"),
    ]
    graph.collect_targets()
    for project in projects:
        project.create_targets()
    for project in projects:
        project.link_targets({p.path.resolve(): p for p in projects})
    graph.check()
    print(f"SPM dependency check passed: {len(graph.package_edges)} packages, {len(graph.targets)} targets")
    return graph


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    args = parser.parse_args()
    try:
        check(args.root)
    except (Violation, OSError, KeyError, ValueError, subprocess.SubprocessError) as error:
        print(f"SPM dependency check failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Run independent notation groups or the complete shared package on one build."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import hashlib
import json
import os
import re
import signal
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]
PACKAGE = ROOT / "Packages/HappyPianistCore"


def evidence_variable(name):
    return bool(re.fullmatch(r"HAPPYPIANIST_[A-Z0-9_]+_EVIDENCE", name)) or name in {
        "NOTATION_REFERENCE_OUTPUT_DIRECTORY", "P1_SCOPE_OUTPUT"
    }


def digest(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def save(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")


def discover_tests(text):
    tests = {}
    for line in text.splitlines():
        match = re.fullmatch(r"([A-Za-z_]\w*)\.((?:[A-Za-z_]\w*/)*)([A-Za-z_]\w*)\([^()]*\)", line)
        if match:
            module, suite, name = match.groups()
            if name in tests:
                raise ValueError(f"ambiguous test function: {name}")
            tests[name] = (module, suite, line)
    return tests


def partition(tests, workers):
    # Keep suites (including serialized and strict golden suites) together.
    # Non-notation targets run as a separate control; their tests are cheap.
    units = defaultdict(list)
    control = []
    for name, (module, suite, _) in tests.items():
        if module == "NotationIntegrationTests":
            units[suite or name].append(name)
        else:
            control.append(name)
    groups = [[] for _ in range(workers)]
    for _, unit in sorted(units.items(), key=lambda item: (-len(item[1]), item[0])):
        min(groups, key=len).extend(sorted(unit))
    if any(not group for group in groups):
        raise ValueError("not enough independent notation groups")
    return groups + ([sorted(control)] if control else [])


def actual_results(path, expected):
    """Verify native Swift Testing events, not lossy concurrent console output."""
    declared = {}
    suites = set()
    events = []
    with path.open() as stream:
        for line in stream:
            record = json.loads(line)
            payload = record["payload"]
            if record["kind"] == "test":
                identity = payload["id"]
                if payload["kind"] == "function":
                    if identity in declared:
                        raise ValueError(f"duplicate declaration: {identity}")
                    declared[identity] = payload["isParameterized"]
                elif payload["kind"] == "suite":
                    suites.add(identity)
            elif record["kind"] == "event":
                events.append(payload)
    identities = {identity: identity.rsplit("/", 1)[0] for identity in declared}
    if Counter(identities.values()) != Counter(expected):
        raise ValueError("event declarations differ from discovered selection")
    started, ended, cases, case_ends, skipped = (Counter() for _ in range(5))
    finished = {}
    summaries = []
    runs = Counter()
    issues = Counter()
    for event in events:
        kind = event["kind"]
        if kind == "runStarted":
            runs["started"] += 1
        elif kind == "runEnded":
            runs["ended"] += 1
            message = event["messages"][0]
            match = re.fullmatch(r"Test run with (\d+) tests? in \d+ suites? (passed|failed) after ([\d.]+) seconds(?:.*)", message["text"])
            if not match:
                raise ValueError(f"invalid run summary: {message}")
            summaries.append(match.groups())
        elif kind in {"testStarted", "testEnded", "testCaseStarted", "testCaseEnded", "testSkipped", "issueRecorded"}:
            identity = event.get("testID")
            if identity in suites:
                continue
            if identity not in identities:
                raise ValueError(f"unexpected event identity: {identity}")
            name = identities[identity]
            if kind == "testStarted":
                started[name] += 1
            elif kind == "testCaseStarted":
                cases[name] += 1
            elif kind == "testCaseEnded":
                case_ends[name] += 1
            elif kind == "testSkipped":
                skipped[name] += 1
            elif kind == "issueRecorded":
                if event["issue"]["isFailure"]:
                    issues[name] += 1
            elif kind == "testEnded":
                ended[name] += 1
                if not event["messages"] and not declared[identity]:
                    finished[name] = {"instances": 1, "outcome": "failed" if issues[name] else "passed"}
                    continue
                message = event["messages"][0]
                match = re.search(r"(?: with (\d+) test cases?)? (passed|failed) after ", message["text"])
                if not match or message["symbol"] not in {"pass", "fail"}:
                    raise ValueError(f"invalid test completion: {message}")
                finished[name] = {"instances": int(match[1] or 1), "outcome": match[2]}
    exact = (started == ended == Counter(expected) and not skipped
             and runs["started"] == runs["ended"] > 0
             and sum(int(row[0]) for row in summaries) == len(expected)
             and cases == case_ends
             and all(cases[name] == (finished[name]["instances"] if parameterized else 0)
                     for identity, parameterized in declared.items()
                     if (name := identities[identity]) in finished))
    return {"exact_selection": exact, "started": dict(started), "ended": dict(ended),
            "parameter_instances": dict(cases), "parameter_ends": dict(case_ends),
            "skipped": dict(skipped), "finished": finished, "summary": summaries,
            "failure_issues": dict(issues), "runs": dict(runs)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scratch-path", type=Path, required=True, help="caller-owned isolated build directory")
    parser.add_argument("--cache-path", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True, help="new receipt and evidence directory")
    parser.add_argument("--configuration", choices=("debug", "release"), default="debug")
    parser.add_argument("--jobs", type=int, default=4, help="build jobs (one incremental build)")
    selection = parser.add_mutually_exclusive_group(required=True)
    selection.add_argument("--group", nargs="+", action="append", metavar="TEST",
                           help="exact, unique test function names; repeat for independent groups")
    selection.add_argument("--all", action="store_true",
                           help="partition every discovered shared package test; keep named suites together")
    parser.add_argument("--workers", type=int, choices=range(2, 5), default=4,
                        help="notation process count for --all (2–4)")
    parser.add_argument("--evidence", action="append", default=[], metavar="ENV",
                        help="enable this evidence environment variable within each shard")
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("use at least one build job")
    if args.group:
        names = [name for group in args.group for name in group]
        if not 2 <= len(args.group) <= 4:
            parser.error("use 2–4 independent groups")
        if len(names) != len(set(names)) or any(not re.fullmatch(r"[A-Za-z_]\w*", n) for n in names):
            parser.error("test names must be unique exact function names (no regular expressions)")
    if any(not evidence_variable(n) for n in args.evidence):
        parser.error("unsupported evidence environment variable")
    inherited = sorted(k for k in os.environ if evidence_variable(k) or k == "NOTATION_TEST_TEMP_DIRECTORY")
    if inherited:
        parser.error("shared test output paths are not allowed; unset these and use --evidence for explicit evidence: " + ", ".join(inherited))
    output = args.output.resolve()
    if output.exists():
        parser.error("--output must not exist")
    output.mkdir(parents=True)
    scratch = args.scratch_path.resolve()
    common = ["--package-path", str(PACKAGE), "--scratch-path", str(scratch),
              "--cache-path", str(args.cache_path.resolve()), "--configuration", args.configuration,
              "--disable-automatic-resolution", "--jobs", str(args.jobs)]
    list_command = ["xcrun", "swift", "test", *common, "--enable-testable-imports", "list"]
    build_log = output / "build.log"
    discovered_log = output / "discovered.log"
    receipt_path = output / "receipt.json"
    with build_log.open("wb") as diagnostics, discovered_log.open("wb") as specifiers:
        code = subprocess.run(list_command, cwd=ROOT, stdout=specifiers, stderr=diagnostics).returncode
    discovery = {"list_command": list_command, "list_exit": code, "configuration": args.configuration,
                 "build_log_sha256": digest(build_log), "discovered_log_sha256": digest(discovered_log)}
    save(receipt_path, {**discovery, "passed": False})
    if code:
        print(f"Build or test discovery failed ({code}); see {build_log} and {discovered_log}")
        return code
    try:
        available = discover_tests(discovered_log.read_text(errors="replace"))
        if not available:
            raise ValueError("test discovery failed")
        groups = partition(available, args.workers) if args.all else args.group
        names = [name for group in groups for name in group]
        unavailable = [name for name in names if name not in available
                       or (not args.all and available[name][0] != "NotationIntegrationTests")]
        if unavailable or (args.all and Counter(names) != Counter(available.keys())):
            raise ValueError("incomplete or ambiguous test selection: " + ", ".join(unavailable))
    except ValueError as error:
        print(error)
        return 1

    # The current Xcode SwiftPM backend emits a test executable per target.
    binaries = {}
    for module in sorted({available[name][0] for name in names}):
        paths = list(scratch.glob(f"out/Products/*/{module}.xctest/Contents/MacOS/{module}"))
        executable = next((p for p in paths if p.parents[3].name.lower() == args.configuration), None)
        if executable is None:
            print(f"Cannot identify the built {module} binary")
            return 1
        binaries[str(executable)] = digest(executable)
    save(output / "selection.json", {"all": args.all, "discovered": len(available),
         "groups": [[available[name][2] for name in group] for group in groups]})
    processes = []
    results = []
    start = time.monotonic()
    try:
        for index, group in enumerate(groups, 1):
            directory = output / f"shard-{index:02d}"
            directory.mkdir()
            temp = directory / "tmp"
            temp.mkdir()
            env = dict(os.environ, TMPDIR=str(temp) + "/", NOTATION_TEST_TEMP_DIRECTORY=str(temp))
            for key in args.evidence:
                destination = directory / "evidence" / key
                destination.mkdir(parents=True, exist_ok=True)
                env[key] = str(destination)
            # SwiftPM filters omit discovery argument labels. Anchor the unique
            # function component and verify every actual result against discovery.
            selector = r"(^|[./])(" + "|".join(re.escape(name) for name in group) + r")\("
            command = ["xcrun", "swift", "test", "--skip-build", *common, "--filter", selector,
                       "--event-stream-output-path", str(directory / "events.jsonl")]
            with (directory / "test.log").open("wb") as log:
                process = subprocess.Popen(command, cwd=ROOT, env=env, stdout=log,
                                           stderr=subprocess.STDOUT, start_new_session=True)
            processes.append((process, directory, group, command))
        for process, directory, group, command in processes:
            code = process.wait()
            event_path = directory / "events.jsonl"
            try:
                result = actual_results(event_path, [available[name][2] for name in group])
            except (OSError, ValueError, KeyError, TypeError, IndexError) as error:
                result = {"exact_selection": False, "finished": {}, "verification_error": str(error)}
            finished = result["finished"]
            passed = (result["exact_selection"] and code == 0
                      and all(item["outcome"] == "passed" for item in finished.values())
                      and all(row[1] == "passed" for row in result["summary"]))
            receipt = {"command": command, "selected": group, "exit": code, "passed": passed,
                       **result, "log_sha256": digest(directory / "test.log"),
                       "event_sha256": digest(event_path) if event_path.exists() else None}
            save(directory / "receipt.json", receipt)
            results.append(receipt)
            print(directory.name, "PASS" if passed else "FAIL", len(finished), "definitions",
                  sum(v["instances"] for v in finished.values()), "instances", flush=True)
    finally:
        for process, _, _, _ in processes:
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGTERM)
                process.wait()
    stable = all(digest(Path(path)) == expected for path, expected in binaries.items())
    exact = stable and len(results) == len(groups) and all(r["exact_selection"] for r in results)
    passed = exact and all(r["passed"] for r in results)
    save(receipt_path, {**discovery, "binaries": binaries, "binary_stable": stable,
         "exact_selection": exact, "seconds": time.monotonic() - start, "passed": passed, "shards": results})
    print("Results:", receipt_path)
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())

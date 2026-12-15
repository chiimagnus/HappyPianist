#!/usr/bin/env python3
"""Run explicitly independent notation test groups on one built SwiftPM binary."""
import argparse
from collections import Counter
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


def actual_results(log):
    text = log.read_text(errors="replace")
    started = Counter(re.findall(r"Test (\w+)\([^\n]*?\) started\.", text))
    cases = Counter(re.findall(r"Test case passing .*? to (\w+)\([^\n]*?\) started\.", text))
    finished = {}
    for name, count, outcome in re.findall(
        r"Test (\w+)\([^\n]*?\)(?: with (\d+) test cases?)? (passed|failed) after ", text
    ):
        if name in finished:
            raise ValueError(f"duplicate completed test: {name}")
        finished[name] = {"instances": int(count or 1), "outcome": outcome}
    summaries = re.findall(
        r"Test run with (\d+) tests? in \d+ suites? (passed|failed) after ([\d.]+) seconds", text)
    return started, cases, finished, summaries


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scratch-path", type=Path, required=True, help="caller-owned isolated build directory")
    parser.add_argument("--cache-path", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True, help="new receipt and evidence directory")
    parser.add_argument("--configuration", choices=("debug", "release"), default="debug")
    parser.add_argument("--jobs", type=int, default=4, help="build jobs (one incremental build)")
    parser.add_argument("--group", nargs="+", action="append", required=True, metavar="TEST",
                        help="exact, unique test function names; repeat for independent groups")
    parser.add_argument("--evidence", action="append", default=[], metavar="ENV",
                        help="enable this evidence environment variable within each shard")
    args = parser.parse_args()
    names = [name for group in args.group for name in group]
    if not 2 <= len(args.group) <= 4 or args.jobs < 1:
        parser.error("use 2–4 independent groups and at least one build job")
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
    build = ["xcrun", "swift", "build", "--build-tests", *common]
    with (output / "build.log").open("wb") as log:
        code = subprocess.run(build, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT).returncode
    if code:
        print(f"Build failed ({code}); see {output / 'build.log'}")
        return code
    list_command = ["xcrun", "swift", "test", "--skip-build", *common, "list"]
    discovered = subprocess.run(list_command, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    (output / "discovered.log").write_bytes(discovered.stdout)
    available = {}
    for line in discovered.stdout.decode(errors="replace").splitlines():
        match = re.fullmatch(r"([A-Za-z_]\w*)\..*?([A-Za-z_]\w*)\([^()]*\)", line)
        if match:
            available.setdefault(match[2], []).append(match[1])
    unavailable = [name for name in names if available.get(name) != ["NotationIntegrationTests"]
                   or any(other != name and other.endswith(name) for other in available)]
    if discovered.returncode or unavailable:
        print("Test discovery failed or ambiguous names: " + ", ".join(unavailable))
        return 1

    # The current Xcode SwiftPM backend produces a single test executable.
    executables = list(scratch.glob("out/Products/*/NotationIntegrationTests.xctest/Contents/MacOS/NotationIntegrationTests"))
    executable = next((p for p in executables if p.parents[3].name.lower() == args.configuration), None)
    if executable is None:
        print("Cannot identify the built NotationIntegrationTests binary")
        return 1
    binary_hash = digest(executable)
    processes = []
    results = []
    start = time.monotonic()
    try:
        for index, group in enumerate(args.group, 1):
            directory = output / f"shard-{index:02d}"
            directory.mkdir()
            temp = directory / "tmp"
            temp.mkdir()
            env = dict(os.environ, TMPDIR=str(temp) + "/", NOTATION_TEST_TEMP_DIRECTORY=str(temp))
            for key in args.evidence:
                destination = directory / "evidence" / key
                destination.mkdir(parents=True, exist_ok=True)
                env[key] = str(destination)
            selector = "(" + "|".join(re.escape(name) + r"\(" for name in group) + ")"
            command = ["xcrun", "swift", "test", "--skip-build", *common, "--filter", selector]
            with (directory / "test.log").open("wb") as log:
                process = subprocess.Popen(command, cwd=ROOT, env=env, stdout=log,
                                           stderr=subprocess.STDOUT, start_new_session=True)
            processes.append((process, directory, group, command))
        for process, directory, group, command in processes:
            code = process.wait()
            started, cases, finished, summaries = actual_results(directory / "test.log")
            exact = (started == Counter(group) and set(finished) == set(group) and
                     all(cases.get(name, 0) == finished[name]["instances"] or
                         (cases.get(name, 0) == 0 and finished[name]["instances"] == 1) for name in finished)
                     and len(summaries) == 1 and int(summaries[0][0]) == len(group))
            passed = exact and code == 0 and all(item["outcome"] == "passed" for item in finished.values()) and summaries[0][1] == "passed"
            receipt = {"command": command, "selected": group, "exit": code, "exact_selection": exact,
                       "passed": passed, "started": dict(started), "parameter_instances": dict(cases),
                       "finished": finished, "summary": summaries, "log_sha256": digest(directory / "test.log")}
            save(directory / "receipt.json", receipt)
            results.append(receipt)
            print(directory.name, "PASS" if passed else "FAIL", len(finished), "definitions",
                  sum(v["instances"] for v in finished.values()), "instances", flush=True)
    finally:
        for process, _, _, _ in processes:
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGTERM)
                process.wait()
    stable = digest(executable) == binary_hash
    passed = stable and len(results) == len(args.group) and all(r["passed"] for r in results)
    save(output / "receipt.json", {"build_command": build, "list_command": list_command,
         "configuration": args.configuration, "binary": str(executable), "binary_sha256": binary_hash,
         "binary_stable": stable, "seconds": time.monotonic() - start, "passed": passed, "shards": results})
    print("Results:", output / "receipt.json")
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())

#!/bin/bash
# Run the optional Roamer/XCUITest workflow on one dedicated, already booted
# visionOS 27.2 Simulator. No production App dependency or per-action CLI calls.
set -euo pipefail

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
    echo "Usage: bash Tools/Testing/test-roamer.sh <dedicated-test-device-UDID> [viewpoints|recording|spatial|notation]" >&2
    exit 2
fi
device="$1"
mode="${2:-viewpoints}"
case "$mode" in
    viewpoints) methods=(testRecitalViewpoints) ;;
    recording) methods=(testRecitalRecording) ;;
    spatial) methods=(testRecitalSpatial) ;;
    notation) methods=(testScoreFollowsPlaybackAndCanBeClosedDuringPlayback) ;;
    *) echo "Unknown test mode: $mode" >&2; exit 2 ;;
esac
export TEST_RUNNER_HAPPYPIANIST_UI_RECITAL_TITLE="${HAPPYPIANIST_UI_RECITAL_TITLE:?Provide the test-local imported score title}"
export TEST_RUNNER_HAPPYPIANIST_UI_RECITAL_RENDERED_SECONDS="${HAPPYPIANIST_UI_RECITAL_RENDERED_SECONDS:?Provide the expected whole-second duration}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
if [ "$mode" = recording ]; then
    reference_score="${HAPPYPIANIST_UI_RECITAL_SCORE:?Provide the linked MusicXML or MXL file}"
    reference_performance="${HAPPYPIANIST_UI_RECITAL_PERFORMANCE:?Provide the exact linked .hpperformance file}"
    identity="$(python3 "$root/Tools/Testing/verify-roamer-recordings.py" linked-inputs "$reference_score" "$reference_performance")"
    read_identity() { printf '%s' "$identity" | python3 -c 'import json, sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1"; }
    export TEST_RUNNER_HAPPYPIANIST_UI_RECITAL_VERSION="$(read_identity performanceTitle)"
    export TEST_RUNNER_HAPPYPIANIST_UI_RECITAL_MOTION_TITLE="$(read_identity motionTitle)"
fi
roamer="$(cd "$root/../Roamer" && pwd)"
cd "$root"

# Never select, boot, reboot, or shut down the user's ordinary Simulator.
xcrun simctl list devices booted -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
matches = [
    d for runtime, entries in devices.items()
    if runtime == "com.apple.CoreSimulator.SimRuntime.xrOS-27-2"
    for d in entries
    if d["udid"].lower() == sys.argv[1].lower()
    and d["state"] == "Booted"
    and d["isAvailable"]
    and d["deviceTypeIdentifier"].startswith("com.apple.CoreSimulator.SimDeviceType.Apple-Vision-Pro")
]
if len(matches) != 1:
    sys.exit("Select an explicitly dedicated, booted visionOS 27.2 Apple Vision Pro Simulator.")
' "$device"

mkdir -p .build/TestResults
out="$(mktemp -d "$root/.build/TestResults/roamer.XXXXXXXX")"
derived="${ROAMER_TEST_DERIVED_DATA:-$out/derived}"
printf 'Evidence: %s\n' "$out"
reference_pid=""
# Observe build inputs/products even after a failed run; never replace run.exit.
finish_workflow() {
    local workflow_status=$?
    trap - EXIT
    set +e
    if [ -n "$reference_pid" ]; then
        kill "$reference_pid" 2>/dev/null || true
        wait "$reference_pid" 2>/dev/null || true
    fi
    python3 - "$root" "$derived" "$out" "$workflow_status" "${binary:-}" > "$out/build-provenance.log" 2>&1 <<'PY'
import datetime, hashlib, json, shlex, sys
from pathlib import Path

root, derived, out = map(Path, sys.argv[1:4])
workflow_exit = int(sys.argv[4])
errors = []
def identity(path):
    value = {"path": str(path), "exists": path.is_file()}
    if not value["exists"]:
        errors.append(f"Missing file: {path}")
        return value
    try:
        digest, size = hashlib.sha256(), 0
        with path.open("rb") as stream:
            while chunk := stream.read(1024 * 1024):
                digest.update(chunk)
                size += len(chunk)
        value.update(bytes=size, sha256=digest.hexdigest(),
                     modifiedNS=path.stat().st_mtime_ns)
    except OSError as error:
        value["error"] = str(error)
        errors.append(f"{path}: {error}")
    return value

report = {
    "observedStartedUTC": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    "scope": "Post-workflow filesystem observation, not continuous source freezing; reused DerivedData may contain earlier artifacts.",
    "workflowExitCode": workflow_exit,
    "testExitCode": int((out / "run.exit").read_text()) if (out / "run.exit").is_file() else None,
    "repository": str(root), "derivedData": str(derived),
    "roamerBinary": identity(Path(sys.argv[5])) if sys.argv[5] else None,
    "swiftFileLists": {}, "products": {}
}
for target in ("HappyPianistAVP", "HappyPianistRoamerTests", "RoamerAutomation"):
    entries = []
    for file_list in sorted((derived / "Build/Intermediates.noindex").rglob(target + ".SwiftFileList")):
        item = {"fileList": identity(file_list), "sources": []}
        try:
            for source in shlex.split(file_list.read_text()):
                path = Path(source)
                if not path.is_absolute():
                    errors.append(f"Unknown compilation base for relative source: {source}")
                    item["sources"].append({"path": source, "error": "Relative source path"})
                else:
                    item["sources"].append(identity(path))
        except (OSError, ValueError) as error:
            item["error"] = str(error)
            errors.append(f"{file_list}: {error}")
        entries.append(item)
    report["swiftFileLists"][target] = entries
products = derived / "Build/Products"
for name in ("HappyPianistAVP.app", "HappyPianistRoamerTests-Runner.app"):
    app = products / "Debug-xrsimulator" / name
    report["products"][name] = {
        "path": str(app), "exists": app.is_dir(),
        "members": [identity(p) for p in sorted(app.rglob("*")) if p.is_file()]
    }
report["xctestruns"] = [identity(p) for p in sorted(products.glob("*.xctestrun"))]
if workflow_exit == 0:
    for target in ("HappyPianistAVP", "HappyPianistRoamerTests"):
        if not report["swiftFileLists"][target]:
            errors.append(f"No observed SwiftFileList for {target}")
    for name, product in report["products"].items():
        if not product["exists"]:
            errors.append(f"No observed product: {name}")
report["errors"] = errors
report["observedFinishedUTC"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
(out / "build-provenance.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
sys.exit(bool(errors))
PY
    local provenance_status=$?
    printf '%s\n' "$provenance_status" > "$out/build-provenance.exit"
    [ "$workflow_status" = 0 ] || exit "$workflow_status"
    exit "$provenance_status"
}
trap finish_workflow EXIT
git rev-parse HEAD > "$out/happypianist-revision.txt"
git diff --binary HEAD -- Shared HappyPianistAVP HappyPianistAVPUITests HappyPianist.xcodeproj HappyPianistRoamerTests.xcodeproj Packages Tools > "$out/happypianist-working.diff"
project="$root/HappyPianistRoamerTests.xcodeproj"
host_source="$roamer"
# A fixed Git revision can be verified before any release is published.
# Resolve the real test project's SwiftPM source-control dependency in an
# isolated project copy; the ordinary App project and its lock are untouched.
if [ -n "${ROAMER_TEST_REVISION:-}" ]; then
    revision="$(git -C "$roamer" rev-parse --verify "${ROAMER_TEST_REVISION}^{commit}")"
    printf '%s\n' "$revision" > "$out/roamer-revision.txt"
    host_source="$out/roamer-source"
    mkdir "$host_source"
    git -C "$roamer" archive "$revision" | tar -xf - -C "$host_source"
    project="$out/HappyPianistRoamerTests.xcodeproj"
    cp -R "$root/HappyPianistRoamerTests.xcodeproj" "$project"
    python3 - "$project" "$root" "$roamer" "$revision" <<'PY'
import json, sys
from pathlib import Path
project, root, roamer = map(Path, sys.argv[1:4])
revision = sys.argv[4]
pbx = project / "project.pbxproj"
text = pbx.read_text()
old = "isa = XCLocalSwiftPackageReference; relativePath = ../Roamer;"
assert text.count(old) == 1
text = text.replace(old, "isa = XCRemoteSwiftPackageReference; repositoryURL = "
                    + json.dumps(roamer.as_uri()) + "; requirement = { kind = revision; revision = "
                    + json.dumps(revision) + "; };")
for path in ("HappyPianist.xcodeproj", "HappyPianistAVPUITests/RecitalUITests.swift"):
    old = "path = " + path + ";"
    assert text.count(old) == 1
    text = text.replace(old, "path = " + json.dumps(str(root / path)) + ";")
pbx.write_text(text)
lock = project / "project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
lock.unlink()
lock.write_bytes((root / "HappyPianist.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved").read_bytes())
PY
    xcodebuild -project "$project" -scheme HappyPianistRoamerTests \
        -derivedDataPath "$derived" -resolvePackageDependencies -skipPackageUpdates > "$out/package-resolution.log" 2>&1
    python3 - "$project/project.xcworkspace/xcshareddata/swiftpm/Package.resolved" "$revision" <<'PY'
import json, sys
from pathlib import Path
pins = json.loads(Path(sys.argv[1]).read_text())["pins"]
assert any(p["identity"] == "roamer" and p["state"]["revision"] == sys.argv[2] for p in pins)
PY
else
    git -C "$roamer" rev-parse HEAD > "$out/roamer-revision.txt"
    git -C "$roamer" status --porcelain -- Package.swift Sources > "$out/roamer-working-status.txt"
    git -C "$roamer" diff --binary HEAD -- Package.swift Sources > "$out/roamer-working.diff"
fi

# Build the exact source used by the test target, not an older installed CLI.
swift build --package-path "$host_source" --product roamer --scratch-path "$out/host" > "$out/host-build.log" 2>&1
binary="$(swift build --package-path "$host_source" --scratch-path "$out/host" --show-bin-path)/roamer"
# Roamer owns the Xcode child, socket, sessions, and evidence directories.
run="$out/run"
selectors=()
for method in "${methods[@]}"; do
    selectors+=("-only-testing:HappyPianistRoamerTests/RecitalUITests/$method")
done
if [ "$mode" = recording ]; then
    printf '%s\n' "$identity" > "$out/linked-inputs.json"
    python3 Tools/Testing/verify-roamer-recordings.py capture "$device" "$out/reference.caf" > "$out/reference.log" 2>&1 &
    reference_pid=$!
fi
set +e
"$binary" --device "$device" test com.chiimagnus.HappyPianistAVP --output "$run" -- \
    -project "$project" -scheme HappyPianistRoamerTests -configuration Debug \
    -destination-timeout 60 -derivedDataPath "$derived" \
    -onlyUsePackageVersionsFromResolvedFile -skipPackageUpdates -jobs 2 \
    -default-test-execution-time-allowance 300 -maximum-test-execution-time-allowance 300 \
    CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES \
    "${selectors[@]}" > "$out/run.log" 2>&1
run_status=$?
printf '%s\n' "$run_status" > "$out/run.exit"
tail -30 "$out/run.log"
[ "$run_status" = 0 ] || exit "$run_status"
xcrun xcresulttool export attachments --path "$run/test.xcresult" --output-path "$run/attachments"
export_status=$?
printf '%s\n' "$export_status" > "$out/attachment-export.exit"
[ "$export_status" = 0 ] || exit "$export_status"
if [ "$mode" = recording ]; then
    if [ ! -f "$out/reference.caf" ]; then
        echo "No completed reference CAF from the recording session" >&2
        exit 1
    fi
    wait "$reference_pid"
    reference_pid=""
    app="$derived/Build/Products/Debug-xrsimulator/HappyPianistAVP.app"
    if container="$(xcrun simctl get_app_container "$device" com.chiimagnus.HappyPianistAVP data)" &&
       python3 Tools/Testing/verify-roamer-recordings.py "$run" "$out/linked-inputs.json" \
           "$container/Library/Preferences/com.chiimagnus.HappyPianistAVP.plist" \
           "$app/R1Stage.bundle/configuration.json" "$out/reference.caf" "$app/Audio/YDP-GrandPiano.sf2"; then
        verification_status=0
    else
        verification_status=$?
    fi
    printf '%s\n' "$verification_status" > "$out/media-verification.exit"
    exit "$verification_status"
fi

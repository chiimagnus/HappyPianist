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
    notation) methods=(testScoreFollowsPlaybackAndCanBeClosedDuringPlayback testLibraryOffersRecitalWithoutPracticeEntryPoints) ;;
    *) echo "Unknown test mode: $mode" >&2; exit 2 ;;
esac
root="$(cd "$(dirname "$0")/../.." && pwd)"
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
git rev-parse HEAD > "$out/happypianist-revision.txt"
git diff --binary HEAD -- HappyPianistAVP HappyPianistAVPUITests HappyPianist.xcodeproj HappyPianistRoamerTests.xcodeproj Packages Tools Resources/Music/satie-gymnopedie-1/recital > "$out/happypianist-working.diff"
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
reference_pid=""
if [ "$mode" = recording ]; then
    python3 Tools/Testing/verify-roamer-recordings.py capture "$device" "$out/reference.caf" > "$out/reference.log" 2>&1 &
    reference_pid=$!
    trap 'if [ -n "$reference_pid" ]; then kill "$reference_pid" 2>/dev/null || true; wait "$reference_pid" 2>/dev/null || true; fi' EXIT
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
    python3 Tools/Testing/verify-roamer-recordings.py "$run" \
        "$app/R1Recitals.bundle/SeedScores/R1Reference" "$out/reference.caf" "$app/Audio/YDP-GrandPiano.sf2"
    verification_status=$?
    printf '%s\n' "$verification_status" > "$out/media-verification.exit"
    exit "$verification_status"
fi

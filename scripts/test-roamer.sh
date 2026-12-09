#!/bin/bash
# Run the optional Roamer/XCUITest workflow on one dedicated, already booted
# visionOS 27.2 Simulator. No production App dependency or per-action CLI calls.
set -euo pipefail

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
    echo "Usage: bash scripts/test-roamer.sh <dedicated-test-device-UDID> [viewpoints|recording]" >&2
    exit 2
fi
device="$1"
mode="${2:-viewpoints}"
case "$mode" in
    viewpoints) method=testRecitalViewpoints; report=RecitalViewpoints ;;
    recording) method=testRecitalRecording; report=RecitalRecording ;;
    *) echo "Unknown test mode: $mode" >&2; exit 2 ;;
esac
root="$(cd "$(dirname "$0")/.." && pwd)"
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
git diff --binary HEAD -- HappyPianistAVP HappyPianistAVPUITests HappyPianist.xcodeproj Packages > "$out/happypianist-working.diff"
git -C "$roamer" rev-parse HEAD > "$out/roamer-revision.txt"
git -C "$roamer" status --porcelain -- Package.swift Sources > "$out/roamer-working-status.txt"
git -C "$roamer" diff --binary HEAD -- Package.swift Sources > "$out/roamer-working.diff"

# Same local package revision for both sides. Do not invoke an older installed CLI.
swift build --package-path "$roamer" --product roamer --scratch-path "$out/host" > "$out/host-build.log" 2>&1
binary="$(swift build --package-path "$roamer" --scratch-path "$out/host" --show-bin-path)/roamer"
common=(
    -project HappyPianistRoamerTests.xcodeproj -scheme HappyPianistRoamerTests
    -configuration Debug -destination "platform=visionOS Simulator,id=$device"
    -destination-timeout 60 -derivedDataPath "$derived" -parallel-testing-enabled NO
    -onlyUsePackageVersionsFromResolvedFile -skipPackageUpdates
    CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES
)
if ! xcodebuild "${common[@]}" -jobs 2 build-for-testing > "$out/guest-build.log" 2>&1; then
    tail -40 "$out/guest-build.log" >&2
    exit 1
fi

session="$(mktemp -d /tmp/hp-roamer.XXXXXXXX)"
host_pid=""
cleanup() {
    if [ -n "$host_pid" ] && kill -0 "$host_pid" 2>/dev/null; then
        kill -TERM "$host_pid" 2>/dev/null || true
        wait "$host_pid" || true
    fi
    rmdir "$session" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
umask 077
host_arguments=(--device "$device" test-session com.chiimagnus.HappyPianistAVP "$session/control.sock")
if [ "$mode" = recording ]; then
    host_arguments+=("$out/recordings")
fi
"$binary" "${host_arguments[@]}" > "$out/host-run.log" 2>&1 &
host_pid=$!
for ((i=0; i<200; i++)); do
    [ -S "$session/control.sock" ] && break
    kill -0 "$host_pid" 2>/dev/null || { cat "$out/host-run.log" >&2; exit 1; }
    sleep .1
done
test -S "$session/control.sock"

set +e
TEST_RUNNER_ROAMER_SESSION_SOCKET="$session/control.sock" xcodebuild "${common[@]}" \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 300 \
    -maximum-test-execution-time-allowance 300 \
    "-only-testing:HappyPianistRoamerTests/RecitalUITests/$method" \
    -resultBundlePath "$out/$report.xcresult" test-without-building > "$out/guest-run.log" 2>&1
guest_status=$?
printf '%s\n' "$guest_status" > "$out/guest-run.exit"
if [ "$guest_status" != 0 ] && kill -0 "$host_pid" 2>/dev/null; then
    kill -TERM "$host_pid" 2>/dev/null || true
fi
wait "$host_pid"
host_status=$?
printf '%s\n' "$host_status" > "$out/host-run.exit"
host_pid=""
xcrun xcresulttool export attachments --path "$out/$report.xcresult" --output-path "$out/attachments"
export_status=$?
printf '%s\n' "$export_status" > "$out/attachment-export.exit"
cat "$out/host-run.log"
tail -30 "$out/guest-run.log"
[ "$guest_status" = 0 ] && [ "$host_status" = 0 ] && [ "$export_status" = 0 ]

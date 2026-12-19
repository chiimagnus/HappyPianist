#!/bin/bash
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd -P)
installed=/Applications/HappyPianistMac.app
bundle_id=com.chiimagnus.HappyPianistMac
candidate=${1:?Usage: replace-mac-app.sh /path/to/built/HappyPianistMac.app}

verify_app() {
    local bundle=$1
    test ! -L "$bundle" &&
        test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$bundle/Contents/Info.plist")" = "$bundle_id" &&
        /usr/bin/codesign --verify --strict --deep "$bundle"
}

verify_app "$candidate"
resources="$candidate/Contents/Resources"
test -f "$resources/R1Recitals.bundle/catalog.json"
test -f "$resources/R1Stage.bundle/configuration.json"
test ! -e "$resources/R1Recitals.bundle/ResearchMusic"
test ! -e "$resources/R1Stage.bundle/Motion"

if test -e "$installed" || test -L "$installed"; then
    verify_app "$installed"
    /usr/bin/python3 "$script_dir/preserve-mac-study.py" "$installed"
fi

staging=$(mktemp -d /Applications/.HappyPianistMac-update.XXXXXX)
/usr/bin/ditto "$candidate" "$staging/new.app"
verify_app "$staging/new.app"

installed_process='^/Applications/HappyPianistMac\.app/Contents/MacOS/HappyPianistMac( |$)'
if /usr/bin/pgrep -f "$installed_process" >/dev/null; then
    /usr/bin/osascript -e "tell application id \"$bundle_id\" to quit"
    for attempt in {1..30}; do
        if ! /usr/bin/pgrep -f "$installed_process" >/dev/null; then break; fi
        sleep 0.2
    done
    if /usr/bin/pgrep -f "$installed_process" >/dev/null; then
        echo "The old app has not quit; it was not replaced." >&2
        exit 1
    fi
fi

previous="$staging/previous.app.backup"
if test -d "$installed"; then
    mv "$installed" "$previous"
fi
if ! mv "$staging/new.app" "$installed"; then
    if test -d "$previous" && ! test -e "$installed"; then
        mv "$previous" "$installed"
    fi
    exit 1
fi
if ! verify_app "$installed"; then
    mv "$installed" "$staging/rejected.app"
    if test -d "$previous"; then mv "$previous" "$installed"; fi
    exit 1
fi
if test -d "$previous"; then
    printf 'Previous app backup: %s\n' "$previous"
else
    rmdir "$staging"
fi
open "$installed"

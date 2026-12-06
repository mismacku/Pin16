#!/bin/bash
# Boots an Apple Watch Simulator, installs the watch app and saves one screenshot per
# state, using the app's -state launch argument, which shows a fixed screen with no phone.
#
# Usage: ci/watch-screenshots.sh <simulator udid> <path to Pin16Watch.app> <output directory>
set -euo pipefail

udid="$1"
app="$2"
out="$3"
bundle="com.mismacku.pin16.watchkitapp"

mkdir -p "$out"

# A cancelled run should stop now, not when the wait in hand is over (see
# ci/screenshots.sh).
napping=""
stop() {
    trap - INT TERM
    if [ -n "$napping" ]; then
        kill "$napping" 2>/dev/null || true
    fi
    echo "Stopped before the screenshots were finished." >&2
    exit 130
}
trap stop INT TERM

# pause <seconds>
pause() {
    sleep "$1" &
    napping=$!
    wait "$napping" || true
    napping=""
}

xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b
# Not every Simulator takes a status bar override; the shots are fine without it.
xcrun simctl status_bar "$udid" override --time "9:41" 2>/dev/null || true
xcrun simctl install "$udid" "$app"

# shot <file name> <seconds to wait> [launch arguments...]
shot() {
    local name="$1"
    local wait="$2"
    shift 2
    xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
    xcrun simctl launch "$udid" "$bundle" "$@"
    pause "$wait"
    xcrun simctl io "$udid" screenshot "$out/$name.png"
}

# The first launch on a fresh Simulator is slow.
shot WatchIdle 20 -state idle
shot WatchRecording 8 -state recording
shot WatchUnreachable 8 -state unreachable
shot WatchNotConnected 8 -state notconnected

ls -l "$out"/Watch*.png

# The Simulator is not needed again, and a running one keeps the machine busy while the
# screenshots are uploaded.
xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true

#!/bin/bash
# Boots a Simulator, installs the app and saves one screenshot per screen, using the
# app's -demo, -tab and -landscape launch arguments (see App/LaunchOptions.swift). The
# demo adapter replays one captured pass, so no radio and no truck are involved.
#
# Usage: ci/screenshots.sh <simulator udid> <path to TacomaOBD.app> <output directory>
set -euo pipefail

udid="$1"
app="$2"
out="$3"
bundle="com.mismacku.TacomaOBD"

mkdir -p "$out"

xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b
xcrun simctl status_bar "$udid" override \
    --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
xcrun simctl install "$udid" "$app"

# shot <file name> <seconds to wait> [launch arguments...]
shot() {
    local name="$1"
    local wait="$2"
    shift 2
    xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
    xcrun simctl launch "$udid" "$bundle" "$@"
    sleep "$wait"
    xcrun simctl io "$udid" screenshot "$out/$name.png"
}

# The first launch on a fresh Simulator is slow.
xcrun simctl ui "$udid" appearance light
shot NotConnected 20
shot Data 10 -demo -tab data
shot Codes 10 -demo -tab codes
shot Log 10 -demo -tab log

# The Dash is the screen used while driving, so show it as it looks at night too.
shot DashLight 10 -demo
xcrun simctl ui "$udid" appearance dark
shot Dash 10 -demo
shot DashLandscape 12 -demo -landscape

# simctl saves the screen the way the phone holds it, so a sideways interface comes out
# lying on its side. Stand it up.
width=$(sips -g pixelWidth "$out/DashLandscape.png" | awk '/pixelWidth/ {print $2}')
height=$(sips -g pixelHeight "$out/DashLandscape.png" | awk '/pixelHeight/ {print $2}')
if [ "$height" -gt "$width" ]; then
    sips -r 270 "$out/DashLandscape.png" >/dev/null
fi

xcrun simctl ui "$udid" appearance light
ls -l "$out"

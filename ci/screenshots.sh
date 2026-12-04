#!/bin/bash
# Boots a Simulator, installs the app and saves one screenshot per screen, using the
# app's -demo and -tab launch arguments (see App/LaunchOptions.swift). The demo adapter
# replays one captured pass, so no radio and no truck are involved.
#
# Usage: ci/screenshots.sh <simulator udid> <path to TacomaOBD.app> <output directory>
set -euo pipefail

udid="$1"
app="$2"
out="$3"
bundle="com.example.TacomaOBD"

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
shot NotConnected 20
shot Live 10 -demo
shot Codes 10 -demo -tab codes
shot Log 10 -demo -tab log

ls -l "$out"

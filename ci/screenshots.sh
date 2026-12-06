#!/bin/bash
# Boots a Simulator, installs the app and saves one screenshot per screen, using the
# app's launch arguments (see App/LaunchOptions.swift). The demo adapter replays one
# captured pass, so no radio and no truck are involved.
#
# Usage: ci/screenshots.sh <simulator udid> <path to Pin16.app> <output directory>
set -euo pipefail

udid="$1"
app="$2"
out="$3"
bundle="com.mismacku.pin16"

mkdir -p "$out"

xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b
xcrun simctl status_bar "$udid" override \
    --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
xcrun simctl install "$udid" "$app"

# The map and the motion screens ask for these the first time; answer before they do,
# so no system question covers a screenshot. The place is the Simulator's usual one.
xcrun simctl privacy "$udid" grant location "$bundle" || true
xcrun simctl privacy "$udid" grant motion "$bundle" || true
xcrun simctl location "$udid" set 37.3349,-122.0090 || true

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
# Long enough for the line beside each value to have some length.
shot Data 25 -demo -tab data
shot Codes 10 -demo -tab codes
shot Log 10 -demo -tab log

# The Dash is the screen used while driving, so show it as it looks at night too.
shot DashLight 10 -demo
shot DashPullLight 10 -demo -sampledrive
xcrun simctl ui "$udid" appearance dark
shot Dash 10 -demo
shot DataDark 25 -demo -tab data
shot DashLandscape 12 -demo -landscape

# A hard pull, to show the colours a quiet demo pass leaves dark: the tach's upper zones,
# boost, the lock-up lamp and hot fluids.
shot DashPull 10 -demo -sampledrive
shot DashPullLandscape 12 -demo -sampledrive -landscape

# Recording: the Dash and the Log tab while one is under way, then the Log tab's list
# with that recording in it (cut short when the app was closed for the next shot).
shot DashRecording 10 -demo -record -mark
shot DashRecordingLandscape 12 -demo -record -mark -landscape
shot LogRecording 10 -demo -tab log -record -mark
shot LogRecordings 10 -demo -tab log
shot LogNewRecording 10 -demo -tab log -recordsheet

# An alarm: the banner is up for a few seconds after the hard pull's values arrive.
shot DashAlarm 4 -demo -sampledrive

# The demo adapter playing a drive that moves, so the Dash and a recording show it.
shot DashDrive 22 -demo -demodrive
shot LogRecordingDrive 14 -demo -demodrive -tab log -record

# Pulls, the fuel trim map and the fill-up log, each from made-up data.
shot Pulls 12 -demo -tab drive -screen pulls -samplepulls
shot PullReport 12 -demo -tab drive -screen pulls -samplepulls -pull report
shot PullCompare 12 -demo -tab drive -screen pulls -samplepulls -pull compare
shot TrimMap 12 -demo -tab drive -screen trims -sampletrims
shot FillUps 10 -demo -tab drive -screen fillups -samplefillups
shot FillUpNew 10 -demo -tab drive -screen fillups -samplefillups -fillup

# A value's graph, opened from the Data tab once some history has built up.
shot DataChart 20 -demo -tab data -chart rpm

# The Drive tab and each of its screens.
shot Drive 10 -demo -tab drive
shot DriveTrip 12 -demo -tab drive -screen trip
shot DriveTimers 10 -demo -tab drive -screen timers
shot DrivePower 12 -demo -tab drive -screen power
shot DriveGForce 10 -demo -tab drive -screen gforce
shot DriveInclinometer 10 -demo -tab drive -screen inclinometer
shot DriveMap 15 -demo -tab drive -screen map
shot DriveSettings 10 -demo -tab drive -screen settings
shot SettingsPedal 12 -demo -tab drive -screen settings -settings pedal
shot SettingsExport 12 -demo -tab drive -screen settings -settings export -sampleexport

# Diagnostics from the Codes tab, and the question Clear codes asks. Nothing is cleared.
shot CodesReadiness 10 -demo -tab codes -diagnostics readiness
shot CodesFreezeFrame 12 -demo -tab codes -diagnostics freezeframe
shot CodesMonitors 14 -demo -tab codes -diagnostics monitors
shot CodesClear 10 -demo -tab codes -clearsheet

# Playback: the demo is recorded for a few seconds, then played back. The Dash with the
# playback bar, and the recording's own screen.
shot DashReplay 14 -demo -playback
shot LogPlayback 16 -demo -playback -mark -tab log
shot LogSummary 18 -demo -playback -tab log -samplesummary

# The owner's own pages, filled in with a sample layout: as shown, while being arranged,
# sideways, and the card that adds one.
shot Page 10 -demo -samplepages -page 1
shot PageEdit 10 -demo -samplepages -page 1 -edit
shot PageLandscape 12 -demo -samplepages -page 2 -landscape
shot PageNew 10 -demo -samplepages -page 3

# simctl saves the screen the way the phone holds it, so a sideways interface comes out
# lying on its side. Stand it up.
for name in DashLandscape DashPullLandscape DashRecordingLandscape PageLandscape; do
    width=$(sips -g pixelWidth "$out/$name.png" | awk '/pixelWidth/ {print $2}')
    height=$(sips -g pixelHeight "$out/$name.png" | awk '/pixelHeight/ {print $2}')
    if [ "$height" -gt "$width" ]; then
        sips -r 270 "$out/$name.png" >/dev/null
    fi
done

xcrun simctl ui "$udid" appearance light
ls -l "$out"

#!/bin/bash
# Boots a Simulator, installs the app and saves one screenshot per screen, using the
# app's launch arguments (see App/LaunchOptions.swift). The demo adapter replays one
# captured pass, so no radio and no truck are involved.
#
# Usage: ci/screenshots.sh <simulator udid> <path to Pin16.app> <output directory> [group...]
#
# The screens are in groups (basics, recording, drive, codes, pages) so the workflow can
# take them on several Simulators at once. Each group stands on its own: it sets the
# appearance it wants and makes whatever it shows. With no group named, all are taken.
set -euo pipefail

udid="$1"
app="$2"
out="$3"
shift 3
if [ "$#" -eq 0 ]; then
    set -- basics recording drive codes pages
fi
bundle="com.mismacku.pin16"

mkdir -p "$out"

# A cancelled run should stop now, not when the wait in hand is over. Bash acts on a
# signal only between commands, so a wait runs in the background, where `wait` can be
# broken off, and is ended here.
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
xcrun simctl status_bar "$udid" override \
    --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
xcrun simctl install "$udid" "$app"

# The map and the motion screens ask for these the first time; answer before they do,
# so no system question covers a screenshot. The place is the Simulator's usual one.
xcrun simctl privacy "$udid" grant location "$bundle" || true
xcrun simctl privacy "$udid" grant motion "$bundle" || true
xcrun simctl location "$udid" set 37.3349,-122.0090 || true

# Where the app, launched with -beacon, leaves an empty file once its screen has
# something to show (see App/LaunchBeacon.swift). Empty if the Simulator will not say
# where the app keeps its files; `quick` then waits its full time, as `shot` does.
beacon=""
find_beacon() {
    local data
    data=$(xcrun simctl get_app_container "$udid" "$bundle" data 2>/dev/null) || data=""
    if [ -n "$data" ]; then
        beacon="$data/tmp/pin16-ready"
    fi
}

# launch [launch arguments...]
launch() {
    xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
    xcrun simctl launch "$udid" "$bundle" "$@"
}

# ready <most seconds>: waits until the app launched with -beacon says it is ready.
# Fails, having waited that long, if it never does.
ready() {
    local halves=$(( $1 * 2 ))
    while [ "$halves" -gt 0 ]; do
        if [ -n "$beacon" ] && [ -e "$beacon" ]; then
            return 0
        fi
        pause 0.5
        halves=$(( halves - 1 ))
    done
    return 1
}

# shot <file name> <seconds to wait> [launch arguments...]
# For a screen that needs its time: a graph that has to fill in, a recording that has to
# run, a banner that has to have gone.
shot() {
    local name="$1"
    local wait="$2"
    shift 2
    launch "$@"
    pause "$wait"
    xcrun simctl io "$udid" screenshot "$out/$name.png"
}

# quick <file name> <most seconds> <seconds to settle> [launch arguments...]
# For a screen that is finished as soon as it is drawn: saved once the app says it is
# ready and has had a moment to settle, or after <most seconds> if it never says, which
# is how long such a screen used to be given.
quick() {
    local name="$1"
    local most="$2"
    local settle="$3"
    shift 3
    if [ -z "$beacon" ]; then
        find_beacon
    fi
    if [ -n "$beacon" ]; then
        rm -f "$beacon"
    fi
    launch -beacon "$@"
    if ready "$most"; then
        pause "$settle"
    else
        echo "::notice::$name: the app did not say it was ready, so it was saved after ${most} seconds."
    fi
    xcrun simctl io "$udid" screenshot "$out/$name.png"
}

# look <light|dark>
look() {
    xcrun simctl ui "$udid" appearance "$1"
}

# The first launch on a fresh Simulator is slow, and every group may be the first one
# here. It is spent on a launch nobody keeps, so no screen is short of its time.
find_beacon
if [ -n "$beacon" ]; then
    rm -f "$beacon"
fi
launch -beacon
ready 40 || true

group_basics() {
    look light
    quick NotConnected 20 2
    # Long enough for the line beside each value to have some length.
    shot Data 25 -demo -tab data
    shot Codes 10 -demo -tab codes
    quick Recordings 10 3 -demo -tab recordings
    quick Settings 10 3 -demo -tab settings

    # The Dash is the screen used while driving, so show it as it looks at night too.
    quick DashLight 10 3 -demo
    shot DashPullLight 10 -demo -sampledrive
    look dark
    quick Dash 10 3 -demo
    shot DataDark 25 -demo -tab data
    quick DashLandscape 12 4 -demo -landscape

    # A hard pull, to show the colours a quiet demo pass leaves dark: the tach's upper
    # zones, boost, the lock-up lamp and hot fluids. Given its full time, so the alarm's
    # banner has gone.
    shot DashPull 10 -demo -sampledrive
    shot DashPullLandscape 12 -demo -sampledrive -landscape

    # An alarm: the banner is up for a few seconds after the hard pull's values arrive.
    shot DashAlarm 4 -demo -sampledrive
}

group_recording() {
    look dark
    # Recording: the Dash and the Recordings tab while one is under way, then the list
    # with that recording in it (cut short when the app was closed for the next shot).
    shot DashRecording 10 -demo -record -mark
    shot DashRecordingLandscape 12 -demo -record -mark -landscape
    shot RecordingsRecording 10 -demo -tab recordings -record -mark
    quick RecordingsList 10 3 -demo -tab recordings
    quick RecordingsNew 10 3 -demo -tab recordings -recordsheet

    # The demo adapter playing a drive that moves, so the Dash and a recording show it.
    shot DashDrive 22 -demo -demodrive
    shot RecordingsRecordingDrive 14 -demo -demodrive -tab recordings -record

    # Playback: the demo is recorded for a few seconds, then played back. The Dash with
    # the playback bar, the recording's own page and its charts and details.
    shot DashReplay 14 -demo -playback
    shot RecordingPage 16 -demo -playback -mark -tab recordings
    shot RecordingSummary 18 -demo -playback -tab recordings -samplesummary
    shot RecordingDetails 18 -demo -playback -mark -tab recordings -details
}

group_drive() {
    look dark
    # Pulls, the fuel trim map and the fill-up log, each from made-up data.
    shot Pulls 12 -demo -tab recordings -screen pulls -samplepulls
    shot PullReport 12 -demo -tab recordings -screen pulls -samplepulls -pull report
    shot PullCompare 12 -demo -tab recordings -screen pulls -samplepulls -pull compare
    shot TrimMap 12 -demo -tab recordings -screen trims -sampletrims
    quick FillUps 10 3 -demo -tab recordings -screen fillups -samplefillups
    quick FillUpNew 10 3 -demo -tab recordings -samplefillups -fillup

    # A value's graph, opened from the Data tab once some history has built up.
    shot DataChart 20 -demo -tab data -chart rpm

    # The Dash's instrument pages, from the sample pages: Engine and Transmission are
    # pages 1 and 2, then Trip, Timers, Power, G-force, Inclinometer and Map.
    shot DashTrip 12 -demo -samplepages -page 3
    quick DashTimers 10 3 -demo -samplepages -page 4
    shot DashPower 12 -demo -samplepages -page 5
    quick DashGForce 10 3 -demo -samplepages -page 6
    quick DashInclinometer 10 3 -demo -samplepages -page 7
    shot DashMap 15 -demo -samplepages -page 8
    shot DashTripLandscape 12 -demo -samplepages -page 3 -landscape
    quick DashEditPages 10 3 -demo -samplepages -pages

    # Settings and its pages.
    quick SettingsAdapter 10 3 -demo -tab settings -screen adapter
    quick SettingsTruck 10 3 -demo -tab settings -screen truck
    quick SettingsLimits 10 3 -demo -tab settings -screen limits
    quick SettingsCopies 10 3 -demo -tab settings -screen copies -sampleexport
    quick SettingsAbout 10 3 -demo -tab settings -screen about
}

group_codes() {
    look dark
    # Diagnostics from the Codes tab, and the question Clear codes asks. Nothing is cleared.
    shot CodesReadiness 10 -demo -tab codes -diagnostics readiness
    shot CodesFreezeFrame 12 -demo -tab codes -diagnostics freezeframe
    shot CodesMonitors 14 -demo -tab codes -diagnostics monitors
    shot CodesClear 10 -demo -tab codes -clearsheet
}

group_pages() {
    look dark
    # The owner's own pages, filled in with a sample layout: as shown, while being
    # arranged, sideways, and the card past the last page that adds one. Given their full
    # time, for the graphs on them to have some length.
    shot Page 10 -demo -samplepages -page 1
    shot PageEdit 10 -demo -samplepages -page 1 -edit
    shot PageLandscape 12 -demo -samplepages -page 2 -landscape
    shot PageNew 10 -demo -samplepages -page 9
}

for group in "$@"; do
    case "$group" in
        basics|recording|drive|codes|pages)
            echo "Screens: $group"
            "group_$group"
            ;;
        *)
            echo "No group of screens is called '$group'. They are: basics recording drive codes pages." >&2
            exit 2
            ;;
    esac
done

# simctl saves the screen the way the phone holds it, so a sideways interface comes out
# lying on its side. Stand it up.
for name in DashLandscape DashPullLandscape DashRecordingLandscape PageLandscape DashTripLandscape; do
    if [ ! -f "$out/$name.png" ]; then
        continue
    fi
    width=$(sips -g pixelWidth "$out/$name.png" | awk '/pixelWidth/ {print $2}')
    height=$(sips -g pixelHeight "$out/$name.png" | awk '/pixelHeight/ {print $2}')
    if [ "$height" -gt "$width" ]; then
        sips -r 270 "$out/$name.png" >/dev/null
    fi
done

ls "$out"

# The Simulator is not needed again, and a running one keeps the machine busy while the
# screenshots are uploaded.
xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true

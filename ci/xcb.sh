#!/bin/bash
# Runs xcodebuild, keeps the full log, and repeats the compiler's errors and warnings as
# GitHub annotations and in the job summary, so a failed build can be read without
# opening the raw log.
#
# Usage: ci/xcb.sh <log name> <xcodebuild arguments...>
set -uo pipefail

name="$1"
shift

mkdir -p build/logs
log="build/logs/$name.log"
root="${GITHUB_WORKSPACE:-$PWD}"

xcodebuild "$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}

issues=$(grep -E ': (error|warning): ' "$log" | sort -u || true)

if [ -n "$issues" ]; then
    # file:line:column: error: message  ->  ::error file=...,line=...,col=...::message
    printf '%s\n' "$issues" \
        | sed -nE "s#^$root/([^:]+):([0-9]+):([0-9]+): (error|warning): (.*)\$#::\4 file=\1,line=\2,col=\3::\5#p" \
        | head -n 40
fi

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
        if [ "$status" -eq 0 ]; then
            echo "### $name: build succeeded"
        else
            echo "### $name: build failed (xcodebuild exit $status)"
        fi
        if [ -n "$issues" ]; then
            echo
            echo '```'
            printf '%s\n' "$issues" | sed "s#$root/##g" | head -n 200
            echo '```'
        fi
        if [ "$status" -ne 0 ]; then
            echo
            echo "Last lines of the log:"
            echo
            echo '```'
            tail -n 40 "$log" | sed "s#$root/##g"
            echo '```'
        fi
    } >> "$GITHUB_STEP_SUMMARY"
fi

exit "$status"

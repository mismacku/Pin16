#!/bin/bash
# Fetches artifacts of the run under way into a folder, trying three times: reaching
# GitHub from a runner fails now and then, and one such failure should not fail the run.
#
# Usage: ci/fetch-artifacts.sh <folder> <which artifacts, as `gh run download` takes them>
#   ci/fetch-artifacts.sh build/apps --name simulator-apps
#   ci/fetch-artifacts.sh parts --pattern 'screenshots-part-*'
#
# The folder is emptied before each try, so a download cut short leaves nothing behind.
# Needs GH_TOKEN and the variables GitHub Actions sets.
set -uo pipefail

folder="${1:?give the folder to fetch into}"
shift

command -v gh >/dev/null || brew install gh

tries=3
for try in $(seq 1 "$tries"); do
    rm -rf "$folder"
    if gh run download "$GITHUB_RUN_ID" --repo "$GITHUB_REPOSITORY" --dir "$folder" "$@"; then
        exit 0
    fi
    if [ "$try" -lt "$tries" ]; then
        echo "::notice::Fetching artifacts failed (try $try of $tries); trying again in 30 seconds."
        sleep "${FETCH_PAUSE:-30}"
    fi
done
echo "The artifacts could not be fetched in $tries tries: $*" >&2
exit 1

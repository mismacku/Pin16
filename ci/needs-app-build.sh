#!/bin/bash
# Says whether this push needs the app built and its screenshots taken: prints "app=true"
# or "app=false" for the workflow, and the reason on stderr and in the job summary.
#
# The app is skipped only when nothing that goes into it has changed since the last
# commit it was built and photographed at. That is not always the commit before this
# push: a newer push cancels the run before it, so a push of documentation can arrive on
# top of app changes that were never built. So this asks GitHub for the newest earlier
# run whose screenshots were finished, and looks at everything changed since then.
#
# When in any doubt (not a push, no such run, history rewritten, GitHub not answering),
# the app is built.
#
# Needs: a full checkout, GH_TOKEN, and the variables GitHub Actions sets.
set -euo pipefail

# The jobs whose success means "the app was built and its screenshots taken": the last
# job of the workflow as it is now, and the single job it was before the split.
finished_jobs='["Gather the screenshots", "App build and screenshots"]'
# How many earlier runs are looked at before giving up and building.
most_runs=20

decide() {
    echo "app=$1"
    echo "$2" >&2
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        echo "$2" >> "$GITHUB_STEP_SUMMARY"
    fi
    exit 0
}

if [ "${GITHUB_EVENT_NAME:-}" != "push" ]; then
    decide true "The app is built: this run was not started by a push."
fi

repo="$GITHUB_REPOSITORY"
runs=$(gh api "repos/$repo/actions/workflows/build.yml/runs?branch=$GITHUB_REF_NAME&per_page=$most_runs" \
    --jq '.workflow_runs[] | "\(.id) \(.head_sha)"') \
    || decide true "The app is built: GitHub would not list the earlier runs."

base=""
while read -r id sha; do
    if [ -z "$id" ] || [ "$id" = "$GITHUB_RUN_ID" ]; then
        continue
    fi
    finished=$(gh api "repos/$repo/actions/runs/$id/jobs?per_page=100" \
        --jq "[.jobs[] | select(.conclusion == \"success\") | .name] | map(select(. as \$name | $finished_jobs | index(\$name))) | length") \
        || finished=0
    if [ "$finished" -gt 0 ]; then
        base="$sha"
        break
    fi
done <<< "$runs"

if [ -z "$base" ]; then
    decide true "The app is built: none of the last $most_runs runs finished its screenshots."
fi
if ! git cat-file -e "$base^{commit}" 2>/dev/null; then
    decide true "The app is built: the last commit it was built at (${base:0:7}) is not in this checkout."
fi
if ! git merge-base --is-ancestor "$base" "$GITHUB_SHA"; then
    decide true "The app is built: the last commit it was built at (${base:0:7}) is not behind this one."
fi

changed=$(git diff --name-only "$base" "$GITHUB_SHA") \
    || decide true "The app is built: git could not say what has changed since ${base:0:7}."

# What cannot change the app or how it looks: writing, the report tool and its
# workflow, the TestFlight workflow, and the library's tests, which have a job of their
# own. Anything else builds the app.
while read -r file; do
    if [ -z "$file" ]; then
        continue
    fi
    case "$file" in
        *.md | Tools/* | OBDCore/Tests/* | .gitignore) ;;
        .github/workflows/report-tool.yml | .github/workflows/testflight.yml) ;;
        *)
            decide true "The app is built: $file has changed since ${base:0:7}, the last commit it was built at."
            ;;
    esac
done <<< "$changed"

decide false "The app is not built: nothing that goes into it has changed since ${base:0:7}, the last commit it was built at."

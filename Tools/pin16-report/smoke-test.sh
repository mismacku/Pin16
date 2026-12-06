#!/usr/bin/env bash
# Runs every command of an unpacked pin16-report on a made-up recording, from an empty
# working directory far from the tool, and fails if any command fails or a file it
# should write is missing. CI runs it on the packaged tool before publishing it; it can
# be run the same way on any unpacked copy:
#
#     Tools/pin16-report/smoke-test.sh <folder holding pin16-report and its resources>
set -euo pipefail

tool_dir=$(cd "${1:?give the folder the tool was unpacked in}" && pwd)
tool="$tool_dir/pin16-report"
[ -x "$tool" ] || { echo "no executable at $tool" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/cwd"
# Commands run from here, so nothing may depend on the working directory.
cd "$work/cwd"

fail() {
    echo "smoke test failed: $*" >&2
    exit 1
}

need_file() {
    [ -s "$1" ] || fail "expected file $1 is missing or empty"
}

"$tool" --version
"$tool" --help > /dev/null

csv=$("$tool" demo "$work/drives")
need_file "$csv"
need_file "$csv.meta.json"
day_dir=$(dirname "$csv")
name=$(basename "$csv" .csv)

"$tool" summary "$csv" --save > "$work/summary.json"
need_file "$work/summary.json"
need_file "$day_dir/$name.summary.json"
cmp -s "$work/summary.json" "$day_dir/$name.summary.json" || fail "summary printed and saved differ"

# Before a page exists the recording needs one; after, it does not.
"$tool" scan "$work/drives" --needs-report --json > "$work/before.json"
grep -q "\"name\" : \"$name\"" "$work/before.json" || fail "scan --needs-report did not list $name"

echo "A made-up drive for the smoke test." > "$work/notes.txt"
page=$("$tool" page "$csv" --notes "$work/notes.txt" --earlier "$day_dir/$name.summary.json")
[ "$page" = "$day_dir/$name.report.html" ] || fail "page wrote $page"
need_file "$page"
"$tool" page "$csv" --out "$work/other.html" > /dev/null
need_file "$work/other.html"

"$tool" scan "$work/drives" --json > "$work/scan.json"
grep -q '"hasReport" : true' "$work/scan.json" || fail "scan did not see the report page"
grep -q '"hasCurrentSummary" : true' "$work/scan.json" || fail "scan did not see the summary"
"$tool" scan "$work/drives" --needs-report --json > "$work/after.json"
! grep -q "\"name\" : \"$name\"" "$work/after.json" || fail "scan --needs-report still lists $name"
"$tool" scan "$work/drives" > /dev/null

"$tool" changes "$csv" --json > "$work/changes.json"
grep -q '"block" : "2101"' "$work/changes.json" || fail "changes did not cover the engine block"
"$tool" changes "$csv" --block 2125 > /dev/null

# A mistake on the command line must fail, with exit code 2.
set +e
"$tool" summary 2> /dev/null
status=$?
set -e
[ "$status" -eq 2 ] || fail "a missing argument exited with $status, not 2"

echo "smoke test passed"

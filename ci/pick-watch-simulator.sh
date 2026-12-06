#!/bin/bash
# Prints the UDID of an Apple Watch Simulator on the newest installed watchOS runtime,
# creating one if that runtime has none.
#
# Prints nothing, and exits 0, when no watchOS Simulator runtime is installed: the
# runner's image decides that, not this repository, so the watch screenshots are
# skipped with a notice instead of failing the job. Any other failure exits non-zero.
set -euo pipefail

json=$(xcrun simctl list --json)

# One line: "udid <udid>", "create <device type id> <runtime id>" or "none".
choice=$(printf '%s' "$json" | python3 -c '
import json
import re
import sys

data = json.load(sys.stdin)


def version(runtime):
    return tuple(int(part) for part in runtime["version"].split("."))


runtimes = [r for r in data["runtimes"]
            if r.get("platform") == "watchOS" or r["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.watchOS")]
runtimes = [r for r in runtimes if r.get("isAvailable", True)]
if not runtimes:
    print("none")
    sys.exit(0)
runtime = max(runtimes, key=version)
print("Runtime: %s" % runtime["name"], file=sys.stderr)


def rank(name):
    # Prefer an ordinary Series watch, the newest and the larger size, over Ultra and SE:
    # its screen is the one most people have.
    series = re.search(r"Series (\d+)", name)
    size = re.search(r"(\d+)mm", name)
    return (bool(series), int(series.group(1)) if series else 0, int(size.group(1)) if size else 0)


devices = [d for d in data["devices"].get(runtime["identifier"], [])
           if d.get("isAvailable", True) and d["name"].startswith("Apple Watch")]
if devices:
    device = max(devices, key=lambda d: rank(d["name"]))
    print("Simulator: %s" % device["name"], file=sys.stderr)
    print("udid %s" % device["udid"])
    sys.exit(0)

# The runtime is there but no Simulator was made for it: make one from a device type
# the runtime supports.
types = runtime.get("supportedDeviceTypes") or [
    t for t in data["devicetypes"] if t.get("productFamily") == "Apple Watch"]
types = [t for t in types if t["name"].startswith("Apple Watch")]
if not types:
    sys.exit("The %s runtime lists no Apple Watch device types." % runtime["name"])
kind = max(types, key=lambda t: rank(t["name"]))
print("Creating a Simulator: %s" % kind["name"], file=sys.stderr)
print("create %s %s" % (kind["identifier"], runtime["identifier"]))
')

case "$choice" in
    none)
        echo "No watchOS Simulator runtime is installed on this runner." >&2
        ;;
    udid\ *)
        echo "${choice#udid }"
        ;;
    create\ *)
        read -r _ kind runtime <<<"$choice"
        xcrun simctl create "Pin16 Watch" "$kind" "$runtime"
        ;;
    *)
        echo "Unexpected choice: $choice" >&2
        exit 1
        ;;
esac

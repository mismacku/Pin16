#!/bin/bash
# Prints the UDID of an available iPhone Simulator on the newest installed iOS runtime.
set -euo pipefail

xcrun simctl list devices available --json | python3 -c '
import json
import re
import sys

devices = json.load(sys.stdin)["devices"]


def version(runtime):
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    return (int(match.group(1)), int(match.group(2))) if match else None


def is_plain(name):
    # Prefer the ordinary model over the Pro, Max, Plus, Air and e sizes.
    return not re.search(r"Pro|Max|Plus|Air|\de$|SE", name)


for runtime in sorted((r for r in devices if version(r)), key=version, reverse=True):
    phones = [d for d in devices[runtime] if d["name"].startswith("iPhone")]
    phones.sort(key=lambda d: (not is_plain(d["name"]), d["name"]))
    if phones:
        print("Simulator: %s on %s" % (phones[0]["name"], runtime), file=sys.stderr)
        print(phones[0]["udid"])
        sys.exit(0)

sys.exit("No iPhone Simulator is available on this machine.")
'

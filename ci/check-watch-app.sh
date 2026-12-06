#!/bin/bash
# Checks that a built Pin16.app carries the watch app, and that the two agree on what
# App Store Connect compares at upload: the watch app's bundle id starts with the phone
# app's, it names the phone app as its companion, and the version and build number are
# the same. A mistake here otherwise shows up only as a rejected TestFlight upload.
#
# Usage: ci/check-watch-app.sh <path to Pin16.app>
set -euo pipefail

phone="$1"
watch="$phone/Watch/Pin16Watch.app"

if [ ! -d "$watch" ]; then
    echo "::error::$watch is missing: the watch app was not embedded in the phone app."
    echo "Contents of $phone/Watch:"
    ls -la "$phone/Watch" 2>&1 || true
    exit 1
fi

# key <app> <Info.plist key>: prints the value, or nothing if the key is not there.
key() {
    plutil -extract "$2" raw -o - "$1/Info.plist" 2>/dev/null || true
}

phone_id=$(key "$phone" CFBundleIdentifier)
watch_id=$(key "$watch" CFBundleIdentifier)
companion=$(key "$watch" WKCompanionAppBundleIdentifier)
single_target=$(key "$watch" WKApplication)

printf '%-28s %-36s %s\n' "" "phone" "watch"
for name in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion CFBundleExecutable; do
    printf '%-28s %-36s %s\n' "$name" "$(key "$phone" "$name")" "$(key "$watch" "$name")"
done
echo "WKApplication: ${single_target:-missing}"
echo "WKCompanionAppBundleIdentifier: ${companion:-missing}"

failed=0
fail() {
    echo "::error::$1"
    failed=1
}

case "$watch_id" in
    "$phone_id".*) ;;
    *) fail "The watch app's bundle id ($watch_id) does not start with the phone app's ($phone_id) and a dot." ;;
esac
[ "$companion" = "$phone_id" ] ||
    fail "WKCompanionAppBundleIdentifier is '$companion', not the phone app's bundle id ($phone_id)."
[ "$single_target" = "true" ] ||
    fail "WKApplication is not true in the watch app's Info.plist."
for name in CFBundleShortVersionString CFBundleVersion; do
    [ "$(key "$phone" "$name")" = "$(key "$watch" "$name")" ] ||
        fail "$name differs between the phone app and the watch app."
done
[ -n "$(key "$watch" CFBundleExecutable)" ] && [ -f "$watch/$(key "$watch" CFBundleExecutable)" ] ||
    fail "The watch app has no executable: does Watch/ hold its Swift sources?"

exit "$failed"

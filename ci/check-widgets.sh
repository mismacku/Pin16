#!/bin/bash
# Checks that a built Pin16.app carries the widget extension (the Live Activity on the
# Lock Screen and in the Dynamic Island), that it is a WidgetKit extension, and that it
# agrees with the phone app on what App Store Connect compares at upload: its bundle id
# starts with the app's, and the version and build number are the same. A mistake here
# otherwise shows up only as a rejected TestFlight upload, or as no Live Activity.
#
# Usage: ci/check-widgets.sh <path to Pin16.app>
set -euo pipefail

phone="$1"
widgets="$phone/PlugIns/Pin16Widgets.appex"

if [ ! -d "$widgets" ]; then
    echo "::error::$widgets is missing: the widget extension was not embedded in the phone app."
    echo "Contents of $phone/PlugIns:"
    ls -la "$phone/PlugIns" 2>&1 || true
    exit 1
fi

# key <bundle> <Info.plist key path>: prints the value, or nothing if the key is not there.
key() {
    plutil -extract "$2" raw -o - "$1/Info.plist" 2>/dev/null || true
}

phone_id=$(key "$phone" CFBundleIdentifier)
widgets_id=$(key "$widgets" CFBundleIdentifier)
point=$(key "$widgets" NSExtension.NSExtensionPointIdentifier)
live=$(key "$phone" NSSupportsLiveActivities)

printf '%-28s %-36s %s\n' "" "phone" "widgets"
for name in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion CFBundleExecutable; do
    printf '%-28s %-36s %s\n' "$name" "$(key "$phone" "$name")" "$(key "$widgets" "$name")"
done
echo "NSExtensionPointIdentifier: ${point:-missing}"
echo "NSSupportsLiveActivities (phone): ${live:-missing}"

failed=0
fail() {
    echo "::error::$1"
    failed=1
}

case "$widgets_id" in
    "$phone_id".*) ;;
    *) fail "The widget extension's bundle id ($widgets_id) does not start with the phone app's ($phone_id) and a dot." ;;
esac
[ "$point" = "com.apple.widgetkit-extension" ] ||
    fail "NSExtensionPointIdentifier is '$point', not com.apple.widgetkit-extension."
[ "$live" = "true" ] ||
    fail "NSSupportsLiveActivities is not true in the phone app's Info.plist."
for name in CFBundleShortVersionString CFBundleVersion; do
    [ "$(key "$phone" "$name")" = "$(key "$widgets" "$name")" ] ||
        fail "$name differs between the phone app and the widget extension."
done
[ -n "$(key "$widgets" CFBundleExecutable)" ] && [ -f "$widgets/$(key "$widgets" CFBundleExecutable)" ] ||
    fail "The widget extension has no executable: does Widgets/ hold its Swift sources?"

exit "$failed"

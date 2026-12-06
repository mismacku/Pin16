#!/bin/bash
# Checks that a built Pin16.app shows its recordings in the Files app. The Documents
# folder appears there (On My iPhone, Pin16) only when the app's Info.plist has both
# UIFileSharingEnabled and LSSupportsOpeningDocumentsInPlace set to true. One of them was
# once lost on the way to the built app, and nothing said so: the app still told its
# owner to look in Files, and the folder was not there.
#
# Usage: ci/check-files.sh <path to Pin16.app>
set -euo pipefail

phone="$1"
failed=0
for name in UIFileSharingEnabled LSSupportsOpeningDocumentsInPlace; do
    value=$(plutil -extract "$name" raw -o - "$phone/Info.plist" 2>/dev/null || true)
    echo "$name: ${value:-missing}"
    if [ "$value" != "true" ]; then
        echo "::error::$name is not true in $phone/Info.plist, so recordings would not show in the Files app."
        failed=1
    fi
done
exit "$failed"

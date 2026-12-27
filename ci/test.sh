#!/bin/bash
# Builds the app and runs its tests in an iPhone simulator, the newest one on this Mac. Needs no signing and no secrets.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

# The first iPhone under the last "-- iOS 27.2 --".
phone="$(xcrun simctl list devices available | awk '/^-- /{ios = /^-- iOS/} ios && /^ +iPhone/{print; ios = 0}' | sed -n 's/.*(\([0-9A-F-]\{36\}\)).*/\1/p' | tail -1)"
if [ -z "$phone" ]; then
  stop "This Mac has no iPhone simulator" "Get one from Apple, about 9 GB: \`xcodebuild -downloadPlatform iOS\`"
fi
xcodebuild test -project App.xcodeproj -scheme App -destination "id=$phone" -derivedDataPath "$KEEP/derived-data" CODE_SIGNING_ALLOWED=NO

#!/bin/bash
# Builds the app for iPhones, signs it and writes build/App.ipa. Run ci/sign-in.sh first.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"
: "${SIGN_IDENTITY:?Run ci/sign-in.sh first}" "${SIGN_TEAM:?}" "${SIGN_PROFILE:?}" "${SIGN_BUNDLE_ID:?}" "${SIGN_METHOD:?}"

work="$(mktemp -d "$TEMP/ios-build-$RUN.XXXXXX")"
trap 'rm -rf "${work:?}"' EXIT
mkdir -p build

xcodebuild archive -project App.xcodeproj -scheme App -destination 'generic/platform=iOS' \
  -archivePath "$work/App.xcarchive" -derivedDataPath "$work/derived-data" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGN_IDENTITY" DEVELOPMENT_TEAM="$SIGN_TEAM" \
  CI_PROFILE="$SIGN_PROFILE" CI_BUILD_NUMBER="${GITHUB_RUN_NUMBER:-1}.${GITHUB_RUN_ATTEMPT:-1}"

options="$work/export.plist"
plutil -create xml1 "$options"
plutil -insert method -string "$SIGN_METHOD" "$options"
plutil -insert teamID -string "$SIGN_TEAM" "$options"
plutil -insert signingStyle -string manual "$options"
plutil -insert signingCertificate -string "$SIGN_IDENTITY" "$options"
plutil -insert provisioningProfiles -dictionary "$options"
# A dot means one level deeper to plutil, so the dots in the app's name are escaped.
plutil -insert "provisioningProfiles.${SIGN_BUNDLE_ID//./\\.}" -string "$SIGN_PROFILE" "$options"
xcodebuild -exportArchive -archivePath "$work/App.xcarchive" -exportPath "$work/out" -exportOptionsPlist "$options"

mv -f "$work"/out/*.ipa build/App.ipa
# Apple needs these to turn a crash into readable lines.
ditto -c -k --keepParent "$work/App.xcarchive/dSYMs" build/dSYMs.zip
ls -lh build

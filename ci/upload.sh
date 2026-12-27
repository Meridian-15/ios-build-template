#!/bin/bash
# Sends build/App.ipa to TestFlight, with a key from App Store Connect.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"
umask 077

: "${APP_STORE_KEY:?Run ci/secrets.sh upload to see what is missing}" "${APP_STORE_KEY_ID:?}" "${APP_STORE_ISSUER_ID:?}"
if [ "${SIGN_METHOD:-app-store-connect}" != app-store-connect ]; then
  stop "This profile isn't for the App Store" "It's for $SIGN_METHOD. TestFlight only takes an app that was signed with a profile of the type \"App Store Connect\"."
fi

folder="$(mktemp -d "$TEMP/key.XXXXXX")"
trap 'rm -rf "${folder:?}"' EXIT
printf '%s\n' "$APP_STORE_KEY" > "$folder/AuthKey_$APP_STORE_KEY_ID.p8"
API_PRIVATE_KEYS_DIR="$folder" xcrun altool --upload-package build/App.ipa --api-key "$APP_STORE_KEY_ID" --api-issuer "$APP_STORE_ISSUER_ID"

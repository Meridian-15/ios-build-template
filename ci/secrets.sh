#!/bin/bash
# Are all the secrets there? Runs on Linux in a few seconds, so nobody waits for a Mac to hear that one is missing.
#   ci/secrets.sh           what signing needs
#   ci/secrets.sh upload    what TestFlight needs, too
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

missing='' how=''
need() {
  if [ -n "${!1:-}" ]; then return; fi
  missing="$missing${missing:+, }$1"
  how="$how
- **$1**: $2"
}
need CERTIFICATE_P12 "your \"Apple Distribution\" certificate together with its private key, as base64: \`base64 -i certificate.p12 | gh secret set CERTIFICATE_P12\`"
need CERTIFICATE_PASSWORD "the password you gave the .p12: \`gh secret set CERTIFICATE_PASSWORD\`"
need PROVISIONING_PROFILE "the App Store profile for this app, as base64: \`base64 -i profile.mobileprovision | gh secret set PROVISIONING_PROFILE\`"
if [ "${1:-}" = upload ]; then
  need APP_STORE_KEY "a key from App Store Connect with the role \"App Manager\": \`gh secret set APP_STORE_KEY < AuthKey_XXXXXXXXXX.p8\`"
  need APP_STORE_KEY_ID "the ten characters in that file's name: \`gh secret set APP_STORE_KEY_ID\`"
  need APP_STORE_ISSUER_ID "the ID above the list of keys: \`gh secret set APP_STORE_ISSUER_ID\`"
fi
if [ -n "$missing" ]; then
  stop "Can't sign yet, because these secrets are missing: $missing" "Your code isn't the problem. This repository doesn't have these secrets yet, or this run isn't allowed to see them (a pull request from a fork never is).
$how

Run those commands in the repository, or add them on GitHub under Settings, Secrets and variables, Actions. The README says where each one comes from."
fi
echo "All the secrets are there."

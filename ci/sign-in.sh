#!/bin/bash
# Gets everything ready for signing: checks the secrets, makes a keychain just for this run, installs the profile.
# ci/clean.sh takes all of it away again.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"
umask 077

# 1. Is everything there?
"$(dirname "$0")/secrets.sh"

# 2. The profile first: it says which app, which team and which certificate it's for.
profile="$TEMP/ios-build-$RUN.mobileprovision" plist="$TEMP/ios-build-$RUN.plist"
printf '%s' "$PROVISIONING_PROFILE" | base64 -D > "$profile" 2>/dev/null || true
# openssl reads it without a keychain. Apple's own way needs one, and an account nobody ever signed in to has none.
if ! /usr/bin/openssl smime -inform der -verify -noverify -in "$profile" -out "$plist" 2>/dev/null || ! plutil -lint "$plist" >/dev/null; then
  stop "PROVISIONING_PROFILE isn't a profile" "It has to be the file from Apple, as base64: \`base64 -i profile.mobileprovision | gh secret set PROVISIONING_PROFILE\`"
fi
# plutil prints its complaint where the value would be, so only what it found counts.
read_profile() { local value; if value="$(plutil -extract "$1" raw "$plist" 2>/dev/null)"; then printf '%s' "$value"; fi; }
uuid="$(read_profile UUID)" name="$(read_profile Name)" team="$(read_profile TeamIdentifier.0)" ends="$(read_profile ExpirationDate)"
app="$(read_profile Entitlements.application-identifier)" app="${app#*.}"
if [ "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \> "$ends" ]; then
  stop "The profile has expired" "\"$name\" ended on ${ends%T*}. Open it at https://developer.apple.com/account/resources/profiles, save it again, download it and replace the secret PROVISIONING_PROFILE."
fi
if [ "$(read_profile IsXcodeManaged)" = true ]; then
  stop "Xcode manages this profile" "Xcode made \"$name\" for itself and refuses it when somebody else signs. Make one of your own at https://developer.apple.com/account/resources/profiles, type \"App Store Connect\", and replace the secret PROVISIONING_PROFILE."
fi
ours="${CI_BUNDLE_ID:-$(sed -n 's/^PRODUCT_BUNDLE_IDENTIFIER *= *//p' App.xcconfig)}"
# A development profile can end in a star. Then it fits every app that begins like that.
# shellcheck disable=SC2254
case "$ours" in
  $app) ;;
  *) stop "The profile is for another app" "It's for $app, and this app is $ours. Change PRODUCT_BUNDLE_IDENTIFIER in App.xcconfig, or make a profile for $ours at https://developer.apple.com/account/resources/profiles." ;;
esac
if [ "$(read_profile ProvisionsAllDevices)" = true ]; then method=enterprise
elif [ "$(read_profile Entitlements.get-task-allow)" = true ]; then method=debugging
elif [ -n "$(read_profile ProvisionedDevices)" ]; then method=release-testing
else method='app-store-connect'; fi

# 3. A keychain of its own. Your login keychain isn't touched, and its password isn't needed.
password="$(/usr/bin/openssl rand -hex 24)"
if [ -e "$KEYCHAIN" ]; then security delete-keychain "$KEYCHAIN"; fi
security create-keychain -p "$password" "$KEYCHAIN"
# A new keychain locks itself again after five minutes, and Xcode signs at the very end. So a build of six minutes
# fails with errSecInternalComponent. This gives it six hours.
security set-keychain-settings -u -t 21600 "$KEYCHAIN"
security unlock-keychain -p "$password" "$KEYCHAIN"
# macOS looks for the key in the listed keychains. Add ours and keep the others.
lock_list
others=()
while IFS= read -r line; do
  if [ -n "$line" ] && [ "$line" != "$KEYCHAIN" ]; then others+=("$line"); fi
done < <(listed_keychains)
security list-keychains -d user -s "$KEYCHAIN" ${others[@]+"${others[@]}"}
unlock_list

certificate="$TEMP/ios-build-$RUN.p12"
printf '%s' "$CERTIFICATE_P12" | base64 -D > "$certificate" 2>/dev/null || true
if ! said="$(security import "$certificate" -k "$KEYCHAIN" -f pkcs12 -P "$CERTIFICATE_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security 2>&1)"; then
  stop "macOS can't open the certificate" "It says: $said

One of these three:

- CERTIFICATE_PASSWORD isn't the password of that .p12.
- CERTIFICATE_P12 isn't the whole file as base64.
- OpenSSL 3 or newer made the file, and this macOS can't read its new format. macOS 14 calls that a wrong password. Make the file again with \`openssl pkcs12 -export -legacy\`, and every Mac can open it."
fi
# Without this, macOS asks in a window whether codesign may use the key, and nobody is there to click.
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$KEYCHAIN" >/dev/null 2>&1 || true

# 4. Do the two belong together? If not, Xcode says so ten minutes later and in other words.
identities="$(security find-identity -p codesigning "$KEYCHAIN" | sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) .*/\1/p' | sort -u)"
if [ -z "$identities" ]; then
  stop "The private key is missing" "The .p12 only holds the certificate. In Keychain Access, open the arrow next to the certificate, select it together with the key below it, and export both."
fi
identity='' number=0
while allowed="$(plutil -extract "DeveloperCertificates.$number" raw "$plist" 2>/dev/null)"; do
  hash="$(printf '%s' "$allowed" | base64 -D | shasum | cut -d' ' -f1 | tr a-f A-F)"
  case "$identities" in *"$hash"*) identity="$hash"; break ;; esac
  number=$((number + 1))
done
if [ -z "$identity" ]; then
  stop "The certificate and the profile don't belong together" "The profile \"$name\" was made for another certificate. Open it at https://developer.apple.com/account/resources/profiles, tick the certificate you use here, save it, download it and replace the secret PROVISIONING_PROFILE."
fi

# 5. Xcode only finds a profile in its own folder. If it was there before, it stays there afterwards.
mkdir -p "$PROFILES" "$KEEP"
if [ ! -e "$PROFILES/$uuid.mobileprovision" ]; then
  echo "$uuid" > "$KEEP/profile-$RUN"
  cp "$profile" "$PROFILES/$uuid.mobileprovision"
fi

tell SIGN_IDENTITY "$identity"
tell SIGN_TEAM "$team"
tell SIGN_PROFILE "$uuid"
tell SIGN_BUNDLE_ID "$ours"
tell SIGN_METHOD "$method"
echo "Ready to sign $ours with \"$name\", good until ${ends%T*}, for $method."

#!/bin/bash
# Tries sign-in.sh, clean.sh and xcode.sh on this Mac, with certificates and profiles made up for it. Needs no Xcode,
# no Apple account and no secrets. Takes a few seconds.
#   ci/selftest.sh --locked   also shows what happens when a keychain's time runs out. Over ssh only: on a Mac you sit at,
#                             macOS opens a password window for the keychain that has locked itself.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
box="$(mktemp -d "${TMPDIR:-/tmp}/selftest.XXXXXX")"
trap 'rm -rf "${box:?}"' EXIT
before="$(security list-keychains -d user)"
openssl=/usr/bin/openssl # the one Apple ships. Its .p12 files open on every Mac

certificate() { # name: makes $box/name.pem, .key, .der and .p12 with the password "right"
  printf '[req]\ndistinguished_name=d\nx509_extensions=x\nprompt=no\n[d]\nCN=Apple Distribution: %s (TEAM123456)\n[x]\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\nbasicConstraints=CA:false\n' "$1" > "$box/$1.cnf"
  "$openssl" req -x509 -newkey rsa:2048 -nodes -days 30 -config "$box/$1.cnf" -keyout "$box/$1.key" -out "$box/$1.pem" 2>/dev/null
  "$openssl" x509 -in "$box/$1.pem" -outform der -out "$box/$1.der"
  "$openssl" pkcs12 -export -inkey "$box/$1.key" -in "$box/$1.pem" -out "$box/$1.p12" -passout pass:right
}
profile() { # name, app, end, certificate, whether Xcode manages it
  cat > "$box/$1.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>Name</key><string>Profile $1</string><key>UUID</key><string>$(uuidgen)</string><key>ExpirationDate</key><date>$3</date>
<key>IsXcodeManaged</key><${5:-false}/>
<key>TeamIdentifier</key><array><string>TEAM123456</string></array><key>DeveloperCertificates</key><array><data>$(base64 -i "$box/$4.der")</data></array>
<key>Entitlements</key><dict><key>application-identifier</key><string>TEAM123456.$2</string><key>get-task-allow</key><false/></dict></dict></plist>
PLIST
  "$openssl" smime -sign -nodetach -binary -outform der -signer "$box/$4.pem" -inkey "$box/$4.key" -in "$box/$1.plist" -out "$box/$1.mobileprovision" 2>/dev/null
}
certificate ours & certificate other & wait
profile good com.example.hello 2099-01-01T00:00:00Z ours
profile old com.example.hello 2020-01-01T00:00:00Z ours
profile elsewhere com.example.other 2099-01-01T00:00:00Z ours
profile managed com.example.hello 2099-01-01T00:00:00Z ours true
profile stranger com.example.hello 2099-01-01T00:00:00Z other
"$openssl" pkcs12 -export -nokeys -in "$box/ours.pem" -out "$box/nokey.p12" -passout pass:right

code() { if [ -n "$1" ]; then base64 -i "$box/$1"; fi; }
run() { # case, script and its words. The case has folders of its own
  local at="$box/$1"; shift
  mkdir -p "$at/temp" "$at/keep" "$at/profiles"
  GITHUB_RUN_ID="self${at##*/}" GITHUB_RUN_ATTEMPT=1 RUNNER_TEMP="$at/temp" CI_KEEP="$at/keep" CI_PROFILES="$at/profiles" \
    CI_BUNDLE_ID=com.example.hello GITHUB_ENV="$at/env" GITHUB_STEP_SUMMARY="$at/summary" "$@" > "$at/log" 2>&1
}
ok() { echo "ok      $1"; }
no() { printf 'NOT OK  %s\n%s\n' "$1" "$(sed 's/^/        /' "${2:-/dev/null}")"; touch "$box/failed"; }
refuses() { # what, case, p12, password, profile, the words it has to say
  if CERTIFICATE_P12="$(code "$3")" CERTIFICATE_PASSWORD="$4" PROVISIONING_PROFILE="$(code "$5")" run "$2" ci/sign-in.sh; then no "$1: it went on" "$box/$2/log"
  elif grep -q "$6" "$box/$2/log" && grep -q "$6" "$box/$2/summary"; then ok "$1"; else no "$1: it said something else" "$box/$2/log"; fi
  run "$2" ci/clean.sh after || no "$1: cleaning up failed" "$box/$2/log"
}
signs() { cp /bin/echo "$1/tool" && codesign --force --sign "$2" --keychain "$3" "$1/tool" 2>&1; }

works() {
  local at="$box/works" chain identity said one
  CERTIFICATE_P12="$(code ours.p12)" CERTIFICATE_PASSWORD=right PROVISIONING_PROFILE="$(code good.mobileprovision)" run works ci/sign-in.sh || { no "everything there: it signs" "$at/log"; return; }
  chain="$at/temp/ios-build-selfworks-1.keychain-db" identity="$(sed -n 's/^SIGN_IDENTITY=//p' "$at/env")"
  if said="$(signs "$at" "$identity" "$chain")" && codesign --verify "$at/tool"; then ok "everything there: it signs"; else no "everything there: it signs. $said" "$at/log"; fi
  said="$(security show-keychain-info "$chain" 2>&1)"
  if [[ "$said" == *timeout=21600s* ]]; then ok "the keychain stays open for six hours"; else no "the keychain stays open for six hours"; fi
  if [ "$(find "$at/profiles" -name '*.mobileprovision' | wc -l | tr -d ' ')" = 1 ] && grep -q '^SIGN_METHOD=app-store-connect$' "$at/env"; then ok "the profile lies where Xcode looks"; else no "the profile lies where Xcode looks" "$at/env"; fi
  if [ -n "$locked" ]; then
    # As macOS makes it, but with 5 seconds in place of its 300. It has a certificate that lies nowhere else, and it's on
    # the list, because codesign only looks there.
    local fresh="$at/fresh.keychain-db" theirs
    security create-keychain -p x "$fresh" && security unlock-keychain -p x "$fresh"
    security import "$box/other.p12" -k "$fresh" -P right -T /usr/bin/codesign >/dev/null && security set-key-partition-list -S apple-tool:,apple: -s -k x "$fresh" >/dev/null 2>&1
    local all=("$fresh")
    while IFS= read -r one; do if [ -n "$one" ]; then all+=("$one"); fi; done < <(security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//')
    security list-keychains -d user -s "${all[@]}"
    theirs="$(security find-identity -p codesigning "$fresh" | sed -n 's/^ *1) \([0-9A-F]*\) .*/\1/p' | head -1)"
    if [[ "$(security show-keychain-info "$fresh" 2>&1)" == *timeout=300s* ]]; then ok "a new keychain locks itself after 300 seconds"; else no "a new keychain locks itself after 300 seconds"; fi
    security set-keychain-settings -u -t 5 "$fresh"
    if said="$(signs "$at" "$theirs" "$fresh")"; then ok "before its time runs out, it signs"; else no "before its time runs out, it signs: $said"; fi
    sleep 12
    if said="$(signs "$at" "$theirs" "$fresh")"; then no "after that, it doesn't"; else ok "after that, it doesn't: ${said##*: }"; fi
    if said="$(signs "$at" "$identity" "$chain")"; then ok "ours still does"; else no "ours still does: $said"; fi
    security delete-keychain "$fresh"
  fi
  run works ci/clean.sh after || no "cleaning up" "$at/log"
  if [ -z "$(find "$at/temp" "$at/profiles" "$at/keep" -type f)" ]; then ok "nothing is left"; else no "nothing is left: $(find "$at/temp" "$at/profiles" "$at/keep" -type f)"; fi
}
stays() { # a profile somebody had there before
  local at="$box/stays" uuid; uuid="$(plutil -extract UUID raw "$box/good.plist")"
  mkdir -p "$at/profiles" && cp "$box/good.mobileprovision" "$at/profiles/$uuid.mobileprovision"
  CERTIFICATE_P12="$(code ours.p12)" CERTIFICATE_PASSWORD=right PROVISIONING_PROFILE="$(code good.mobileprovision)" run stays ci/sign-in.sh && run stays ci/clean.sh after
  if [ -e "$at/profiles/$uuid.mobileprovision" ]; then ok "a profile that was there before stays"; else no "a profile that was there before stays" "$at/log"; fi
}
old() { # what a killed run leaves behind
  local at="$box/old"; mkdir -p "$at/keep/derived-data" "$at/profiles"
  echo ABC-1 > "$at/keep/profile-9-1"; touch "$at/profiles/ABC-1.mobileprovision" "$at/profiles/MINE.mobileprovision" "$at/keep/since"
  touch -t 202601010000 "$at/keep/profile-9-1" "$at/keep/since"
  run old ci/clean.sh before
  if [ ! -e "$at/keep/derived-data" ] && [ ! -e "$at/profiles/ABC-1.mobileprovision" ] && [ -e "$at/profiles/MINE.mobileprovision" ]; then ok "old leftovers go, yours stay"; else no "old leftovers go, yours stay" "$at/log"; fi
}
xcodes() {
  local at="$box/xcodes" one name; mkdir -p "$at/apps"
  for one in 26.6 27.1 27.2 27.10 "27.11 Release_Candidate"; do
    name="$at/apps/Xcode_${one// /_}.app"; mkdir -p "$name/Contents/Developer"
    plutil -create xml1 "$name/Contents/version.plist" && plutil -insert CFBundleShortVersionString -string "${one%% *}" "$name/Contents/version.plist"
  done
  ln -s "$at/apps/Xcode_27.11_Release_Candidate.app" "$at/apps/Xcode_27.11.app"
  if CI_APPLICATIONS="$at/apps" run xcodes ci/xcode.sh 27 && grep -q 'Xcode_27.10.app/Contents/Developer' "$at/env"; then ok "it takes the newest finished Xcode 27"; else no "it takes the newest finished Xcode 27" "$at/log"; fi
  if CI_APPLICATIONS="$at/apps" run xcodes ci/xcode.sh 28; then no "no Xcode 28: it says so"; elif grep -q "There's no Xcode 28 on this Mac" "$at/log"; then ok "no Xcode 28: it says so"; else no "no Xcode 28: it says so" "$at/log"; fi
}

upload() { # everything for signing, nothing for TestFlight
  if CERTIFICATE_P12=a CERTIFICATE_PASSWORD=b PROVISIONING_PROFILE=c run upload ci/secrets.sh upload; then no 'nothing for TestFlight: it names all three' "$box/upload/log"
  elif grep -q 'missing: APP_STORE_KEY, APP_STORE_KEY_ID, APP_STORE_ISSUER_ID$' "$box/upload/log" && run upload env CERTIFICATE_P12=a CERTIFICATE_PASSWORD=b PROVISIONING_PROFILE=c ci/secrets.sh; then ok 'nothing for TestFlight: it names all three'
  else no 'nothing for TestFlight: it names all three' "$box/upload/log"; fi
}
phones() { # which simulator the tests get, with a stand-in for Apple's tools
  local at="$box/phones"; mkdir -p "$at/bin"
  cat > "$at/bin/xcrun" <<'FAKE'
#!/bin/bash
echo '== Devices ==
-- iOS 26.5 --
    iPhone 17 (00000000-0000-0000-0000-000000000265) (Shutdown)
-- iOS 27.2 --
    iPhone 18 Pro (00000000-0000-0000-0000-000000000272) (Shutdown)
    iPhone Duo (00000000-0000-0000-0000-0000000000D0) (Shutdown)
    iPad mini (A20 Pro) (00000000-0000-0000-0000-0000000001AD) (Shutdown)
-- watchOS 26.5 --
    Apple Watch SE 3 (40mm) (00000000-0000-0000-0000-00000000A7C4) (Shutdown)'
FAKE
  printf '#!/bin/bash\necho "$@"\n' > "$at/bin/xcodebuild"; chmod +x "$at"/bin/*
  if PATH="$at/bin:$PATH" run phones ci/test.sh && grep -q 'id=00000000-0000-0000-0000-000000000272 ' "$at/log"; then ok "the tests get an iPhone with the newest iOS"; else no "the tests get an iPhone with the newest iOS" "$at/log"; fi
}

locked=''; if [ "${1:-}" = --locked ]; then locked=yes; fi
refuses 'no secrets: it names all three' none '' '' '' 'CERTIFICATE_P12, CERTIFICATE_PASSWORD, PROVISIONING_PROFILE' &
refuses 'one secret missing: it names that one' one ours.p12 '' good.mobileprovision 'missing: CERTIFICATE_PASSWORD$' &
refuses 'a wrong password' wrong ours.p12 wrong good.mobileprovision "can't open the certificate" &
refuses 'a certificate without its key' nokey nokey.p12 right good.mobileprovision 'private key is missing' &
refuses 'an expired profile' expired ours.p12 right old.mobileprovision 'profile has expired' &
refuses 'a profile for another app' elsewhere ours.p12 right elsewhere.mobileprovision "It's for com.example.other" &
refuses 'a profile that Xcode manages' managed ours.p12 right managed.mobileprovision 'Xcode manages this profile' &
refuses 'a profile for another certificate' stranger ours.p12 right stranger.mobileprovision "don't belong together" &
refuses 'something that is no profile' junk ours.p12 right ours.der "isn't a profile" &
upload & works & stays & old & xcodes & phones &
wait
if [ "$(security list-keychains -d user)" = "$before" ]; then ok "macOS's list of keychains is as it was"; else no "macOS's list of keychains is as it was. It was: $before"; fi
if [ -e "$box/failed" ]; then exit 1; fi

# shellcheck shell=bash disable=SC2034
# Read by the other scripts here. Works with the bash that every Mac has (3.2).

# Everything a build leaves on your own Mac lies in one folder, next to the checkout and outside of it.
KEEP="${CI_KEEP:-${RUNNER_WORKSPACE:-$PWD/build}/ios-build}"
# Emptied by the runner itself after every job.
TEMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
TEMP="${TEMP%/}"
# One name for each run, so two runners on one Mac stay out of each other's way.
RUN="${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}"
KEYCHAIN="$TEMP/ios-build-$RUN.keychain-db"
# Where Xcode 16 and later look for profiles.
PROFILES="${CI_PROFILES:-$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles}"

# Says what's wrong and what to do about it: in the log, at the top of the run, and in its summary.
stop() {
  local title="$1" text="$2"
  echo "::error title=$title::${text%%$'\n'*}"
  printf '\n%s\n\n%s\n' "$title" "$text" >&2
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then printf '### %s\n\n%s\n' "$title" "$text" >> "$GITHUB_STEP_SUMMARY"; fi
  exit 1
}

# Hands a value to the steps that follow.
tell() { if [ -n "${GITHUB_ENV:-}" ]; then echo "$1=$2" >> "$GITHUB_ENV"; else echo "$1=$2"; fi; }

# The keychains your account looks through, one per line. macOS prints them quoted and indented.
listed_keychains() { security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//'; }

# Two runners on one Mac may change that list in the same second. So one after the other.
LIST_LOCK="${TMPDIR:-/tmp}/ios-build-list.lock"
lock_list() { local tries=0; until mkdir "$LIST_LOCK" 2>/dev/null || [ "$tries" -ge 100 ]; do tries=$((tries + 1)); sleep 0.1; done; }
unlock_list() { rmdir "$LIST_LOCK" 2>/dev/null || true; }

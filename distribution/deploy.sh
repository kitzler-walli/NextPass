#!/bin/bash
# Publishes the iOS Ad Hoc install (ipa, manifest.plist, index.html, icons) to NEXTPASS_OTA_DEST,
# served at NEXTPASS_OTA_BASE_URL (both from the environment or distribution/config.local.sh).
#
#   distribution/deploy.sh        builds it (distribution/build-ota.sh into build/ota) and shows what an upload
#                                 would change: a dry run, nothing on the server changes.
#   distribution/deploy.sh --go   uploads exactly that build without building again. It refuses when the build
#                                 isn't the one the dry run made within the last hour, or isn't the build
#                                 project.yml names now.
#
# CURRENT_PROJECT_VERSION in project.yml must be higher than the build online; the dry run refuses otherwise.
# rsync keeps no owner, group, permissions or directory times, so a deploy user that doesn't own the
# server's files can still update them.
set -euo pipefail
cd "$(dirname "$0")/.."

SRC="$PWD/build/ota/"
STAMP="$PWD/build/ota.stamp"
STAMP_MAX_AGE=3600
# Settings: environment, else distribution/config.local.sh (untracked; see config.example.sh).
CONFIG="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/config.local.sh"
if [[ -f "$CONFIG" ]]; then
  _env_dest="${NEXTPASS_OTA_DEST:-}"; _env_url="${NEXTPASS_OTA_BASE_URL:-}"; _env_team="${NEXTPASS_TEAM_ID:-}"
  # shellcheck source=/dev/null
  source "$CONFIG"
  NEXTPASS_OTA_DEST="${_env_dest:-$NEXTPASS_OTA_DEST}"; NEXTPASS_OTA_BASE_URL="${_env_url:-$NEXTPASS_OTA_BASE_URL}"; NEXTPASS_TEAM_ID="${_env_team:-$NEXTPASS_TEAM_ID}"
fi
: "${NEXTPASS_OTA_DEST:?set NEXTPASS_OTA_DEST (see distribution/config.example.sh)}"
: "${NEXTPASS_OTA_BASE_URL:?set NEXTPASS_OTA_BASE_URL (see distribution/config.example.sh)}"
DEST="$NEXTPASS_OTA_DEST"

field() { sed -n "s/^ *$1: *\"\{0,1\}\([0-9][0-9.]*\)\"\{0,1\} *$/\1/p" project.yml | head -1; }
version() { field MARKETING_VERSION; }
build() { field CURRENT_PROJECT_VERSION; }
# The build online, from the install page ("Version 1.16.0 (53)"); empty when there's none yet.
online_build() { { curl -fsS "$NEXTPASS_OTA_BASE_URL/index.html" 2>/dev/null || true; } | sed -n 's/.*Version [0-9][0-9.]* (\([0-9]*\)).*/\1/p' | head -1; }
checksum() { shasum -a 256 "$1" | cut -d' ' -f1; }

if [[ ! "$DEST" =~ ^[A-Za-z0-9._-]+:/var/www/[A-Za-z0-9.-]+/[A-Za-z0-9._-]+/$ ]] || [[ "$DEST" == *"/../"* ]] || [[ "$DEST" == *"/./"* ]]; then
  echo "error: NEXTPASS_OTA_DEST must be host:/var/www/<site>/<folder>/, never a site root or anything else: $DEST" >&2
  exit 1
fi

case "${1:-}" in
  --go) MODE=go ;;
  "") MODE=dry ;;
  *) echo "usage: distribution/deploy.sh [--go]" >&2; exit 2 ;;
esac

if [[ "$MODE" == dry ]]; then
  ONLINE=$(online_build)
  if [[ -n "$ONLINE" ]] && (( $(build) <= ONLINE )); then
    echo "error: build $(build) is not higher than the build online ($ONLINE). Raise CURRENT_PROJECT_VERSION in project.yml." >&2
    exit 1
  fi
  rm -rf "$SRC" "$STAMP"
  scripts/with-repo-lock.sh xcode -- distribution/build-ota.sh "$SRC"
fi

if [[ ! -d "$SRC" ]] || [[ -z "$(ls -A "$SRC")" ]]; then
  echo "error: $SRC is missing or empty. Run distribution/deploy.sh (without --go) first." >&2
  exit 1
fi
for file in NextPass.ipa manifest.plist index.html; do
  [[ -s "$SRC$file" ]] || { echo "error: $SRC$file is missing; the build didn't finish." >&2; exit 1; }
done

if [[ "$MODE" == go ]]; then
  [[ -s "$STAMP" ]] || { echo "error: no dry run on record. Run distribution/deploy.sh first, then --go." >&2; exit 1; }
  read -r STAMP_VERSION STAMP_BUILD STAMP_SUM STAMP_TIME < "$STAMP"
  AGE=$(( $(date +%s) - STAMP_TIME ))
  if (( AGE > STAMP_MAX_AGE )); then
    echo "error: the dry run is $(( AGE / 60 )) minutes old. Run distribution/deploy.sh again." >&2; exit 1
  fi
  if [[ "$STAMP_VERSION $STAMP_BUILD" != "$(version) $(build)" ]]; then
    echo "error: project.yml now says $(version) ($(build)), the dry run built $STAMP_VERSION ($STAMP_BUILD). Run distribution/deploy.sh again." >&2; exit 1
  fi
  if [[ "$STAMP_SUM" != "$(checksum "${SRC}NextPass.ipa")" ]]; then
    echo "error: NextPass.ipa is not the file the dry run built. Run distribution/deploy.sh again." >&2; exit 1
  fi
fi

OPTIONS=(-rltvz --omit-dir-times --no-perms --delete --exclude=.git --exclude=.DS_Store)
if [[ "$MODE" == dry ]]; then
  echo "--- dry run: nothing changes on the server. distribution/deploy.sh --go uploads this build."
  rsync "${OPTIONS[@]}" --dry-run "$SRC" "$DEST"
  echo "$(version) $(build) $(checksum "${SRC}NextPass.ipa") $(date +%s)" > "$STAMP"
  echo "--- version $(version) ($(build)). distribution/deploy.sh --go uploads exactly this within the next hour."
else
  rsync "${OPTIONS[@]}" "$SRC" "$DEST"
  rm -f "$STAMP"
  echo "--- deployed version $STAMP_VERSION ($STAMP_BUILD) to $NEXTPASS_OTA_BASE_URL/"
fi

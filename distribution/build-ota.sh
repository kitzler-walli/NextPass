#!/bin/bash
# Builds a Release Testing (Ad Hoc) .ipa of the iOS app with its AutoFill extension and Watch app and
# prepares the over-the-air install folder (ipa, manifest.plist, index.html, icons) for upload to the web server.
#
# Usage: distribution/build-ota.sh [output dir]   (default: ~/Downloads/nextpass-ota)
# Only devices registered in the developer account can install the build.
set -euo pipefail

# Settings: environment, else distribution/config.local.sh (untracked; see config.example.sh).
CONFIG="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/config.local.sh"
if [[ -f "$CONFIG" ]]; then
  _env_dest="${NEXTPASS_OTA_DEST:-}"; _env_url="${NEXTPASS_OTA_BASE_URL:-}"; _env_team="${NEXTPASS_TEAM_ID:-}"
  # shellcheck source=/dev/null
  source "$CONFIG"
  NEXTPASS_OTA_DEST="${_env_dest:-$NEXTPASS_OTA_DEST}"; NEXTPASS_OTA_BASE_URL="${_env_url:-$NEXTPASS_OTA_BASE_URL}"; NEXTPASS_TEAM_ID="${_env_team:-$NEXTPASS_TEAM_ID}"
fi
: "${NEXTPASS_OTA_BASE_URL:?set NEXTPASS_OTA_BASE_URL (see distribution/config.example.sh)}"
: "${NEXTPASS_TEAM_ID:?set NEXTPASS_TEAM_ID (see distribution/config.example.sh)}"
BASE_URL="$NEXTPASS_OTA_BASE_URL"
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/.."
OUT="${1:-$HOME/Downloads/nextpass-ota}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

(cd "$ROOT" && xcodegen generate --quiet)

SETTINGS=$(xcodebuild -project "$ROOT/KeeForge.xcodeproj" -scheme KeeForge -configuration Release -showBuildSettings 2>/dev/null)
VERSION=$(awk -F' = ' '/^ *MARKETING_VERSION = /{print $2; exit}' <<<"$SETTINGS")
BUILD=$(awk -F' = ' '/^ *CURRENT_PROJECT_VERSION = /{print $2; exit}' <<<"$SETTINGS")
echo "Building NextPass $VERSION ($BUILD)"

xcodebuild archive -project "$ROOT/KeeForge.xcodeproj" -scheme KeeForge -configuration Release \
  -destination "generic/platform=iOS" -archivePath "$WORK/NextPass.xcarchive" \
  -allowProvisioningUpdates -quiet

sed "s#__TEAM_ID__#$NEXTPASS_TEAM_ID#" "$HERE/ExportOptions-AdHoc.plist" > "$WORK/ExportOptions.plist"
xcodebuild -exportArchive -archivePath "$WORK/NextPass.xcarchive" -exportPath "$WORK/export" \
  -exportOptionsPlist "$WORK/ExportOptions.plist" -allowProvisioningUpdates -quiet

IPA=$(ls "$WORK"/export/*.ipa | head -1)
CONTENTS=$(unzip -l "$IPA")
[[ "$CONTENTS" == *"PlugIns/KeeForgeAutoFill.appex/Info.plist"* ]] || { echo "error: AutoFill extension missing from ipa" >&2; exit 1; }
[[ "$CONTENTS" =~ Watch/[^/]+\.app/Info\.plist ]] || { echo "error: watch app missing from ipa" >&2; exit 1; }

mkdir -p "$OUT"
cp "$IPA" "$OUT/NextPass.ipa"
for file in manifest.plist index.html; do
  sed -e "s#__BASE_URL__#$BASE_URL#g" -e "s#__VERSION__#$VERSION#g" -e "s#__BUILD__#$BUILD#g" "$HERE/ota/$file.template" > "$OUT/$file"
done
ICON="$ROOT/KeeForge/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
sips -z 512 512 "$ICON" --out "$OUT/icon-512.png" >/dev/null
sips -z 120 120 "$ICON" --out "$OUT/icon-120.png" >/dev/null

echo "Ready to upload to $BASE_URL:"
ls -lh "$OUT"

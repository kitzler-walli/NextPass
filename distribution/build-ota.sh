#!/bin/bash
# Builds a Release Testing (Ad Hoc) .ipa of the iOS app with its AutoFill extension and Watch app and
# prepares the over-the-air install folder (ipa, manifest.plist, index.html, icons) for upload to the web server.
#
# Usage: distribution/build-ota.sh [output dir]   (default: ~/Downloads/nextpass-ota)
# Only devices registered in the developer account can install the build.
set -euo pipefail

BASE_URL="https://cdn.kw.at/nextpass"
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

xcodebuild -exportArchive -archivePath "$WORK/NextPass.xcarchive" -exportPath "$WORK/export" \
  -exportOptionsPlist "$HERE/ExportOptions-AdHoc.plist" -allowProvisioningUpdates -quiet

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

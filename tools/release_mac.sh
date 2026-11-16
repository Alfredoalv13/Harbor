#!/bin/bash
# Archives the Mac app with Developer ID (iCloud production), notarizes, staples, zips and installs it.
# Needs the notarytool profile "harbor-notary" (see tools/notarize.sh) and Xcode signed in to the team.
set -euo pipefail
: "${HARBOR_TEAM_ID:?Set HARBOR_TEAM_ID to your Apple developer team id}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/release"; rm -rf "$OUT"; mkdir -p "$OUT"
(cd "$ROOT/mac/HarborApp" && xcodegen generate >/dev/null)
cat > "$OUT/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>${HARBOR_TEAM_ID}</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST
xcodebuild -project "$ROOT/mac/HarborApp/HarborMac.xcodeproj" -scheme HarborMac -configuration Release \
  -archivePath "$OUT/Harbor.xcarchive" -allowProvisioningUpdates archive | tail -1
xcodebuild -exportArchive -archivePath "$OUT/Harbor.xcarchive" -exportOptionsPlist "$OUT/export.plist" -exportPath "$OUT/export" -allowProvisioningUpdates | tail -1
APP="$OUT/export/Harbor.app"
ditto -c -k --keepParent "$APP" "$OUT/notarize.zip"
xcrun notarytool submit "$OUT/notarize.zip" --keychain-profile harbor-notary --wait
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose=2 "$APP"
ditto -c -k --keepParent "$APP" "$ROOT/build/Harbor-mac.zip"
mkdir -p "$HOME/Applications"; rm -rf "$HOME/Applications/Harbor.app"; cp -R "$APP" "$HOME/Applications/"
echo "Done: $HOME/Applications/Harbor.app and build/Harbor-mac.zip"

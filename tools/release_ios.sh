#!/bin/bash
# Ships the iPhone app to TestFlight: bumps the build number, archives, uploads to App Store Connect, commits the bump.
# Needs Xcode signed in to your Apple team (same as the Mac release). Run after your changes are committed:  tools/release_ios.sh
set -euo pipefail
: "${HARBOR_TEAM_ID:?Set HARBOR_TEAM_ID to your Apple developer team id}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOS="$ROOT/ios/HarborMobile"
OUT="$ROOT/build/ios"; rm -rf "$OUT"; mkdir -p "$OUT"

cd "$ROOT"
if [ -n "$(git status --porcelain -- . ':!ios/HarborMobile/project.yml')" ]; then
  echo "There are uncommitted changes. Commit them first so the build matches what is in git."; git status --short; exit 1
fi

CUR=$(grep -E 'CURRENT_PROJECT_VERSION:' "$IOS/project.yml" | sed -E 's/.*"([0-9]+)".*/\1/')
NEXT=$((CUR + 1))
sed -i '' -E "s/(CURRENT_PROJECT_VERSION: )\"[0-9]+\"/\1\"$NEXT\"/" "$IOS/project.yml"
echo "Build $CUR -> $NEXT"

(cd "$IOS" && xcodegen generate >/dev/null)
cat > "$OUT/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>${HARBOR_TEAM_ID}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
</dict></plist>
PLIST
xcodebuild -project "$IOS/HarborMobile.xcodeproj" -scheme HarborMobile -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$OUT/HarborMobile.xcarchive" -allowProvisioningUpdates archive | tail -3
xcodebuild -exportArchive -archivePath "$OUT/HarborMobile.xcarchive" -exportOptionsPlist "$OUT/export.plist" -exportPath "$OUT/export" -allowProvisioningUpdates | tail -5

git add ios/HarborMobile/project.yml ios/HarborMobile/HarborMobile.xcodeproj 2>/dev/null || true
git commit -m "iPhone: TestFlight build $NEXT" >/dev/null
echo "Uploaded build $NEXT. It shows in TestFlight after Apple finishes processing (about 5-15 minutes)."

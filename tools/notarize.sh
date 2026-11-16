#!/bin/bash
# Builds, signs (Developer ID + hardened runtime), notarizes, staples and installs Harbor.
# Needs env vars: HARBOR_TEAM_ID (Apple team), HARBOR_SIGNING_IDENTITY (e.g. "Developer ID Application: Your Name (TEAMID)"),
# HARBOR_APPLE_ID, and a notarytool keychain profile:  xcrun notarytool store-credentials "harbor-notary" --apple-id $HARBOR_APPLE_ID --team-id $HARBOR_TEAM_ID
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Harbor.app"
ZIP="$ROOT/build/Harbor.zip"
IDENTITY="${HARBOR_SIGNING_IDENTITY:?Set HARBOR_SIGNING_IDENTITY}"
PROFILE="harbor-notary"

"$ROOT/tools/make_app.sh"
codesign --force --deep --options runtime --timestamp --entitlements "$ROOT/tools/Entitlements.plist" -s "$IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose=2 "$APP"

mkdir -p "$HOME/Applications"; rm -rf "$HOME/Applications/Harbor.app"; cp -R "$APP" "$HOME/Applications/"
echo "Notarized and installed: $HOME/Applications/Harbor.app"

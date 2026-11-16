#!/bin/bash
# Builds "Harbor.app" (release Swift shell + landscape/dist + B2 icon) into build/.
# Usage: tools/make_app.sh [--install]   (--install copies it to ~/Applications)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Harbor.app"

(cd "$ROOT/landscape" && npx vite build >/dev/null)
(cd "$ROOT/mac/Harbor" && swift build -c release >/dev/null)
BIN="$(cd "$ROOT/mac/Harbor" && swift build -c release --show-bin-path)/Harbor"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Harbor"
cp -R "$ROOT/landscape/dist" "$APP/Contents/Resources/dist"
mkdir -p "$APP/Contents/Resources/scanner"
cp "$ROOT/tools/scan_projects.py" "$ROOT/tools/parse_sessions.py" "$APP/Contents/Resources/scanner/"
cp "$ROOT/assets/icon/Harbor.icns" "$APP/Contents/Resources/Harbor.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Harbor</string>
  <key>CFBundleDisplayName</key><string>Harbor</string>
  <key>CFBundleIdentifier</key><string>dev.example.harbor</string>
  <key>CFBundleExecutable</key><string>Harbor</string>
  <key>CFBundleIconFile</key><string>Harbor</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSAppleEventsUsageDescription</key><string>Harbor opens your Claude Code conversations.</string>
</dict></plist>
PLIST
codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
echo "Built: $APP"
if [ "${1:-}" = "--install" ]; then
  # This build is ad-hoc signed: no iCloud, so phone sync stops. Don't replace a signed install with it by accident.
  if codesign -d --entitlements - "$HOME/Applications/Harbor.app" 2>&1 | grep -q icloud-services && [ "${2:-}" != "--force" ]; then
    echo "Refusing: the installed app has iCloud sync and this build does not. Use tools/release_mac.sh, or add --force."; exit 1
  fi
  mkdir -p "$HOME/Applications"; rm -rf "$HOME/Applications/Harbor.app"; cp -R "$APP" "$HOME/Applications/"
  echo "Installed: $HOME/Applications/Harbor.app"
fi

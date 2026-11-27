#!/bin/bash
# Builds "Harbor.app" (release Swift shell + landscape/dist + B2 icon) into build/.
# Usage: tools/make_app.sh [--install]   (--install copies it to ~/Applications)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Harbor.app"

# Keep the build folder's path out of the binary (fatalError messages and debug info would otherwise carry it).
# HARBOR_UNIVERSAL=1 builds for both Apple Silicon and Intel.
FLAGS=(-c release -Xswiftc -file-prefix-map -Xswiftc "$ROOT=/harbor" -Xswiftc -debug-prefix-map -Xswiftc "$ROOT=/harbor")
[ "${HARBOR_UNIVERSAL:-}" = "1" ] && FLAGS+=(--arch arm64 --arch x86_64)
(cd "$ROOT/landscape" && { [ -d node_modules ] || npm ci --silent; } && npx vite build >/dev/null)
(cd "$ROOT/mac/Harbor" && swift build "${FLAGS[@]}" >/dev/null)
BIN="$(cd "$ROOT/mac/Harbor" && swift build "${FLAGS[@]}" --show-bin-path)/Harbor"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Harbor"
strip -x "$APP/Contents/MacOS/Harbor" 2>/dev/null || true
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
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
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
  mkdir -p "$HOME/Applications"; rm -rf "$HOME/Applications/Harbor.app"; cp -R "$APP" "$HOME/Applications/"
  echo "Installed: $HOME/Applications/Harbor.app"
fi

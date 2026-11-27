#!/bin/bash
# Builds a universal (Apple Silicon + Intel) Harbor.app and zips it for a GitHub release.
# Usage: tools/package_release.sh 0.1.0      -> dist-release/Harbor-0.1.0-macos.zip and a .sha256 file
# The app is ad-hoc signed. To ship a notarized build, sign with your own Developer ID first (see docs/SETUP.md).
set -euo pipefail
VERSION="${1:?usage: tools/package_release.sh <version>, for example 0.1.0}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/dist-release"
HARBOR_UNIVERSAL=1 "$ROOT/tools/make_app.sh"
rm -rf "$OUT"; mkdir -p "$OUT"
ZIP="$OUT/Harbor-$VERSION-macos.zip"
ditto -c -k --keepParent "$ROOT/build/Harbor.app" "$ZIP"
(cd "$OUT" && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
echo "Packaged: $ZIP"; cat "$ZIP.sha256"

#!/usr/bin/env bash
# Gökyüzü — fresh release build → dist/Gokyuzu-<version>.zip (to share / attach to a GitHub release).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/Gokyuzu.app"
# Always a fresh release build: an old or DEV build left in build/ must never be shipped.
DEV= "$ROOT/scripts/build.sh"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
mkdir -p "$ROOT/dist"
ZIP="$ROOT/dist/Gokyuzu-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$APP" "$ZIP"
echo "✓ Paket: $ZIP"

#!/usr/bin/env bash
# Realsky — fresh release build → dist/Realsky-<version>.zip (to share / attach to a GitHub release).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/Realsky.app"
# Always a fresh release build: an old or DEV build left in build/ must never be shipped.
DEV= "$ROOT/scripts/build.sh"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
mkdir -p "$ROOT/dist"
ZIP="$ROOT/dist/Realsky-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$APP" "$ZIP"
echo "✓ Paket: $ZIP"

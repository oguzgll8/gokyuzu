#!/usr/bin/env bash
# Realsky — release build → build/Realsky.app (ad-hoc signed). DEV=1 adds the test hooks (#if DEV).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# On some Command Line Tools installs the default SDK is newer than the compiler; pin a matching one if present.
PINNED_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX15.5.sdk"
if [[ -z "${SDKROOT:-}" && -d "$PINNED_SDK" ]]; then export SDKROOT="$PINNED_SDK"; fi

VERSION="1.4"
BUILD_NUMBER="8"
APP="$ROOT/build/Realsky.app"

# Compile with swiftc directly (SwiftPM in some Command Line Tools installs is broken),
# once per architecture, then merge into one universal binary (Apple Silicon + Intel).
mkdir -p "$ROOT/build"
SOURCES=()
while IFS= read -r f; do SOURCES+=("$f"); done < <(find "$ROOT/Sources/Realsky" -name '*.swift' | sort)
FLAGS=(-O)
if [[ "${DEV:-}" == "1" ]]; then FLAGS+=(-D DEV); fi
for arch in arm64 x86_64; do
    echo "▸ swiftc ($arch)"
    swiftc "${FLAGS[@]}" -swift-version 5 -module-name Realsky -target "$arch-apple-macos14.0" \
        "${SOURCES[@]}" -o "$ROOT/build/Realsky-$arch"
done
BIN="$ROOT/build/Realsky"
lipo -create "$ROOT/build/Realsky-arm64" "$ROOT/build/Realsky-x86_64" -output "$BIN"
rm -f "$ROOT/build/Realsky-arm64" "$ROOT/build/Realsky-x86_64"

echo "▸ Paket: $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Realsky"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.gokyuzu.app</string> <!-- the app's old name; changing it would lose settings and permissions -->
    <key>CFBundleName</key>
    <string>Realsky</string>
    <key>CFBundleDisplayName</key>
    <string>Realsky</string>
    <key>CFBundleExecutable</key>
    <string>Realsky</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>tr</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.lifestyle</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSLocationWhenInUseUsageDescription</key>
    <string>Realsky, güneşin ve ayın yerini hesaplamak için konumunu kullanır. Konum bu Mac'te saklanır; şehir adını bulmak için Apple'a, canlı hava açıksa yaklaşık konum Open-Meteo'ya gider. / Realsky uses your location to place the sun and the moon. It is stored on this Mac; Apple gets it to find the city name and, if live weather is on, Open-Meteo gets an approximate one.</string>
    <key>NSLocationUsageDescription</key>
    <string>Realsky, güneşin ve ayın yerini hesaplamak için konumunu kullanır. Konum bu Mac'te saklanır; şehir adını bulmak için Apple'a, canlı hava açıksa yaklaşık konum Open-Meteo'ya gider. / Realsky uses your location to place the sun and the moon. It is stored on this Mac; Apple gets it to find the city name and, if live weather is on, Open-Meteo gets an approximate one.</string>
    <key>NSHumanReadableCopyright</key>
    <string>Realsky</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "▸ Simge"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
"$BIN" --render-icon "$TMP/icon-1024.png" >/dev/null
ICONSET="$TMP/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    double=$((size * 2))
    sips -z "$size" "$size" "$TMP/icon-1024.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z "$double" "$double" "$TMP/icon-1024.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/LICENSE" "$ROOT/THIRD-PARTY.txt" "$APP/Contents/Resources/"

# Hardened runtime: no other program can load code into the app or attach to it and use its permissions.
# The entitlement is what automatic location needs under it.
ENT="$(mktemp)"
trap 'rm -rf "$TMP" "$ENT"' EXIT
cat > "$ENT" <<ENTITLEMENTS
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.personal-information.location</key><true/></dict></plist>
ENTITLEMENTS
echo "▸ İmza (ad-hoc, hardened runtime)"
codesign --force --options runtime --entitlements "$ENT" -s - "$APP"
codesign --verify --deep --strict "$APP"

echo "✓ Hazır: $APP"

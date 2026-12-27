#!/usr/bin/env bash
# Gökyüzü — fast type-check of all sources (no binary), with and without the DEV test hooks.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PINNED_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX15.5.sdk"
if [[ -z "${SDKROOT:-}" && -d "$PINNED_SDK" ]]; then export SDKROOT="$PINNED_SDK"; fi
SOURCES=()
while IFS= read -r f; do SOURCES+=("$f"); done < <(find "$ROOT/Sources/Gokyuzu" -name '*.swift' | sort)
check() { swiftc -typecheck "$@" -swift-version 5 -module-name Gokyuzu -target arm64-apple-macos14.0 "${SOURCES[@]}"; }
check & release=$!
check -D DEV & dev=$!
status=0
wait "$release" || status=1
wait "$dev" || status=1
[[ $status -eq 0 ]] || exit 1
echo "✓ typecheck ok"

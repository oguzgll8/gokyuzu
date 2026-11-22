#!/usr/bin/env bash
# Gökyüzü — build/Gokyuzu.app → ~/Applications and launch.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/build/Gokyuzu.app"
DEST_DIR="$HOME/Applications"
DEST="$DEST_DIR/Gokyuzu.app"

if [[ ! -d "$SRC" || "${1:-}" == "--build" ]]; then
    "$ROOT/scripts/build.sh"
fi

# Quit a running copy so the new one can start (it restores the user's wallpaper on quit).
if pgrep -x Gokyuzu >/dev/null 2>&1; then
    osascript -e 'tell application id "com.gokyuzu.app" to quit' >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Gokyuzu >/dev/null 2>&1 || break; sleep 0.5; done
fi

mkdir -p "$DEST_DIR"
rm -rf "$DEST"
cp -R "$SRC" "$DEST"
echo "✓ Kuruldu: $DEST"
open "$DEST"

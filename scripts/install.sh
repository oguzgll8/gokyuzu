#!/usr/bin/env bash
# Realsky — build/Realsky.app → ~/Applications and launch.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/build/Realsky.app"
DEST_DIR="$HOME/Applications"
DEST="$DEST_DIR/Realsky.app"

# Always a fresh release build: an old or DEV build left in build/ must never be installed.
DEV= "$ROOT/scripts/build.sh"

# Quit a running copy so the new one can start (it restores the user's wallpaper on quit).
if pgrep -x 'Realsky|Gokyuzu' >/dev/null 2>&1; then
    osascript -e 'tell application id "com.gokyuzu.app" to quit' >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x 'Realsky|Gokyuzu' >/dev/null 2>&1 || break; sleep 0.5; done
    if pgrep -x 'Realsky|Gokyuzu' >/dev/null 2>&1; then echo "✗ Realsky kapanmadı; elle kapatıp yeniden dene." >&2; exit 1; fi
fi

mkdir -p "$DEST_DIR"
# The old copy goes only once the new one is complete.
rm -rf "$DEST.new"
ditto "$SRC" "$DEST.new"
rm -rf "$DEST"
mv "$DEST.new" "$DEST"
echo "✓ Kuruldu: $DEST"
open "$DEST"

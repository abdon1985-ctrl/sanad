#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEST="$ROOT/mobile/android/app/src/main/python"

rm -rf "$DEST"
mkdir -p "$DEST/sanad/providers" "$DEST/wakeel"

cp "$ROOT"/sanad/*.py "$DEST/sanad/"
rm -f "$DEST/sanad/api.py"
cp "$ROOT"/sanad/providers/*.py "$DEST/sanad/providers/"
cp "$ROOT"/wakeel/*.py "$DEST/wakeel/"
cp "$ROOT/mobile/backend/sanad_mobile_engine.py" "$DEST/"

echo "Synced real sanad/, wakeel/, and sanad_mobile_engine.py into $DEST"
find "$DEST" -type f | sort

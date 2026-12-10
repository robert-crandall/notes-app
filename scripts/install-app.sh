#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/build/Notes.app"
DEST_APP="${INSTALL_DEST:-/Applications/Notes.app}"
DEST_DIR="$(dirname "$DEST_APP")"
STAGING_APP="$DEST_DIR/.Notes.app.staging.$$"
BUNDLE_ID="app.notes.markdown"

RELAUNCH=0
for arg in "$@"; do
  case "$arg" in
    --relaunch) RELAUNCH=1 ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 2
      ;;
  esac
done

cleanup() {
  rm -rf "$STAGING_APP"
}
trap cleanup EXIT

bash "$ROOT_DIR/scripts/build-app.sh"

WAS_RUNNING=0
if pgrep -f "$DEST_APP/Contents/MacOS/NotesApp" >/dev/null 2>&1; then
  WAS_RUNNING=1
  echo "==> Quitting running Notes.app..."
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    if ! pgrep -f "$DEST_APP/Contents/MacOS/NotesApp" >/dev/null 2>&1; then
      break
    fi
    sleep 0.5
  done
  if pgrep -f "$DEST_APP/Contents/MacOS/NotesApp" >/dev/null 2>&1; then
    pkill -TERM -f "$DEST_APP/Contents/MacOS/NotesApp" >/dev/null 2>&1 || true
    sleep 0.5
  fi
fi

echo "==> Installing to $DEST_APP..."
cp -R "$APP_BUNDLE" "$STAGING_APP"
rm -rf "$DEST_APP"
mv "$STAGING_APP" "$DEST_APP"

if [ "$WAS_RUNNING" -eq 1 ] || [ "$RELAUNCH" -eq 1 ]; then
  echo "==> Launching $DEST_APP..."
  open "$DEST_APP"
fi

echo "==> Installed $DEST_APP"

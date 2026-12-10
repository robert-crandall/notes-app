#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/build/Notes.app"
DEST_APP="${INSTALL_DEST:-/Applications/Notes.app}"
case "$DEST_APP" in
  /*.app)
    if [ "$DEST_APP" = "/.app" ]; then
      echo "INSTALL_DEST must be a valid absolute .app bundle path, got: $DEST_APP" >&2
      exit 2
    fi
    ;;
  *)
    echo "INSTALL_DEST must be an absolute path ending in .app (e.g. /Applications/Notes.app), got: $DEST_APP" >&2
    exit 2
    ;;
esac
DEST_DIR="$(dirname "$DEST_APP")"
STAGING_APP="$DEST_DIR/.Notes.app.staging.$$"
BUNDLE_ID="app.notes.markdown"
if [ -f "$DEST_APP/Contents/Info.plist" ]; then
  DETECTED_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$DEST_APP/Contents/Info.plist" 2>/dev/null || true)"
  if [ -n "$DETECTED_ID" ]; then
    BUNDLE_ID="$DETECTED_ID"
  fi
fi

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

echo "==> Staging new bundle next to $DEST_APP..."
mkdir -p "$DEST_DIR"
cp -R "$APP_BUNDLE" "$STAGING_APP"

PROCESS_PATTERN="$(printf '%s' "$DEST_APP/Contents/MacOS/NotesApp" | sed 's/[][\.^$*+?{}()|]/\\&/g')"

WAS_RUNNING=0
if pgrep -f "$PROCESS_PATTERN" >/dev/null 2>&1; then
  WAS_RUNNING=1
  echo "==> Quitting running Notes.app..."
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    if ! pgrep -f "$PROCESS_PATTERN" >/dev/null 2>&1; then
      break
    fi
    sleep 0.5
  done
  if pgrep -f "$PROCESS_PATTERN" >/dev/null 2>&1; then
    pkill -TERM -f "$PROCESS_PATTERN" >/dev/null 2>&1 || true
    sleep 1
    if pgrep -f "$PROCESS_PATTERN" >/dev/null 2>&1; then
      echo "Notes.app is still running; quit it manually and re-run the install." >&2
      exit 1
    fi
  fi
fi

echo "==> Installing to $DEST_APP..."
rm -rf "$DEST_APP"
mv "$STAGING_APP" "$DEST_APP"

if [ "$WAS_RUNNING" -eq 1 ] || [ "$RELAUNCH" -eq 1 ]; then
  echo "==> Launching $DEST_APP..."
  open "$DEST_APP"
fi

echo "==> Installed $DEST_APP"

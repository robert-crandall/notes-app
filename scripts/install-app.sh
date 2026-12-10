#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUNDLE_ID="app.slate.markdown"
LEGACY_BUNDLE_ID="app.notes.markdown"
APP_BUNDLE="$ROOT_DIR/build/Slate.app"
DEST_APP="${INSTALL_DEST:-/Applications/Slate.app}"
case "$DEST_APP" in
  /*.app)
    if [ "$DEST_APP" = "/.app" ]; then
      echo "INSTALL_DEST must be a valid absolute .app bundle path, got: $DEST_APP" >&2
      exit 2
    fi
    ;;
  *)
    echo "INSTALL_DEST must be an absolute path ending in .app (e.g. /Applications/Slate.app), got: $DEST_APP" >&2
    exit 2
    ;;
esac

read_bundle_id() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true
}

is_known_bundle_id() {
  [ "$1" = "$BUNDLE_ID" ] || [ "$1" = "$LEGACY_BUNDLE_ID" ]
}

if [ -e "$DEST_APP" ]; then
  EXISTING_BUNDLE_ID="$(read_bundle_id "$DEST_APP")"
  if ! is_known_bundle_id "$EXISTING_BUNDLE_ID"; then
    echo "Refusing to replace $DEST_APP: expected CFBundleIdentifier $BUNDLE_ID (or $LEGACY_BUNDLE_ID), got ${EXISTING_BUNDLE_ID:-unknown}." >&2
    exit 2
  fi
fi

DEST_DIR="$(dirname "$DEST_APP")"
STAGING_APP="$DEST_DIR/.Slate.app.staging.$$"
LEGACY_APP=""
if [ -d "$DEST_DIR/Notes.app" ] && ! [ "$DEST_DIR/Notes.app" -ef "$DEST_APP" ]; then
  if is_known_bundle_id "$(read_bundle_id "$DEST_DIR/Notes.app")"; then
    LEGACY_APP="$DEST_DIR/Notes.app"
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

quit_app_bundle() {
  local app_path="$1"
  local pattern="^$(printf '%s' "$app_path/Contents/MacOS/NotesApp" | sed 's/[][\.^$*+?{}()|]/\\&/g')( |\$)"
  if pgrep -f "$pattern" >/dev/null 2>&1; then
    WAS_RUNNING=1
    echo "==> Quitting running $app_path..."
    osascript -e 'on run argv' -e 'ignoring application responses' -e 'tell application (POSIX file (item 1 of argv) as text) to quit' -e 'end ignoring' -e 'end run' "$app_path" >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      if ! pgrep -f "$pattern" >/dev/null 2>&1; then
        break
      fi
      sleep 0.5
    done
    if pgrep -f "$pattern" >/dev/null 2>&1; then
      echo "$app_path is still running; quit it manually and re-run the install." >&2
      exit 1
    fi
  fi
}

bash "$ROOT_DIR/scripts/build-app.sh"

echo "==> Staging new bundle next to $DEST_APP..."
mkdir -p "$DEST_DIR"
cp -R "$APP_BUNDLE" "$STAGING_APP"

WAS_RUNNING=0
quit_app_bundle "$DEST_APP"
if [ -n "$LEGACY_APP" ]; then
  quit_app_bundle "$LEGACY_APP"
fi

echo "==> Installing to $DEST_APP..."
rm -rf "$DEST_APP"
mv "$STAGING_APP" "$DEST_APP"

if [ -n "$LEGACY_APP" ]; then
  echo "==> Removing legacy $LEGACY_APP..."
  rm -rf "$LEGACY_APP"
fi

if [ "$WAS_RUNNING" -eq 1 ] || [ "$RELAUNCH" -eq 1 ]; then
  echo "==> Launching $DEST_APP..."
  open "$DEST_APP"
fi

echo "==> Installed $DEST_APP"

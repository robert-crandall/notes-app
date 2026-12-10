#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Slate"
APP_BUNDLE="$ROOT_DIR/build/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Building editor bundle..."
(cd "$ROOT_DIR/editor" && bun run typecheck && bun run build)

echo "==> Building release Swift binary..."
(cd "$ROOT_DIR" && swift build -c release)
BIN_PATH="$(cd "$ROOT_DIR" && swift build -c release --show-bin-path)/NotesApp"

echo "==> Generating AppIcon.icns..."
TMP_ICON_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_ICON_DIR"' EXIT
ICONSET_DIR="$TMP_ICON_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

swift "$ROOT_DIR/scripts/generate-icon.swift" "$TMP_ICON_DIR/icon-1024.png"
for px in 16 32 128 256 512; do
  sips -z "$px" "$px" "$TMP_ICON_DIR/icon-1024.png" --out "$ICONSET_DIR/icon_${px}x${px}.png" >/dev/null
  double=$((px * 2))
  sips -z "$double" "$double" "$TMP_ICON_DIR/icon-1024.png" --out "$ICONSET_DIR/icon_${px}x${px}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET_DIR" -o "$TMP_ICON_DIR/AppIcon.icns"

echo "==> Assembling ${APP_BUNDLE}..."
LEGACY_BUILD_APP="$ROOT_DIR/build/Notes.app"
if [ "$LEGACY_BUILD_APP" != "$APP_BUNDLE" ] && [ -d "$LEGACY_BUILD_APP" ]; then
  LEGACY_BUILD_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$LEGACY_BUILD_APP/Contents/Info.plist" 2>/dev/null || true)"
  if [ "$LEGACY_BUILD_ID" = "app.notes.markdown" ]; then
    rm -rf "$LEGACY_BUILD_APP"
  fi
fi
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/NotesApp"
cp -R "$ROOT_DIR/Sources/NotesApp/Resources/EditorBundle" "$RESOURCES_DIR/EditorBundle"
cp "$TMP_ICON_DIR/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"

# Also copy SwiftPM's resource bundle if present so Bundle.module resolves in any context
SPM_BUNDLE="$(dirname "$BIN_PATH")/NotesApp_NotesApp.bundle"
if [ -d "$SPM_BUNDLE" ]; then
  cp -R "$SPM_BUNDLE" "$RESOURCES_DIR/"
fi

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>${APP_NAME}</string>
  <key>CFBundleExecutable</key>
  <string>NotesApp</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>app.slate.markdown</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>md</string>
        <string>markdown</string>
      </array>
      <key>CFBundleTypeName</key>
      <string>Markdown Document</string>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
    </dict>
  </array>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
echo "==> Done: $APP_BUNDLE"

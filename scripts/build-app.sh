#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="RestedReloaded"
DISPLAY_NAME="Rested Reloaded"
DIST="$ROOT/dist"
APP="$DIST/$DISPLAY_NAME.app"

rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "Building Swift package (universal)..."
if ! swift build -c release --arch arm64 --arch x86_64; then
  echo "Universal build failed, falling back to host architecture"
  swift build -c release
fi

BIN_DIR="$(swift build -c release --show-bin-path 2>/dev/null || true)"
if [ -z "${BIN_DIR:-}" ] || [ ! -x "$BIN_DIR/$APP_NAME" ]; then
  # multi-arch builds land under .build/apple/Products/Release
  BIN_DIR="$ROOT/.build/apple/Products/Release"
fi
if [ ! -x "$BIN_DIR/$APP_NAME" ]; then
  echo "Could not find built executable in $BIN_DIR" >&2
  exit 1
fi
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

ICON_SOURCE="$ROOT/Resources/AppIcon.icns"
if [ ! -f "$ICON_SOURCE" ] && [ -d "$ROOT/Resources/AppIcon.iconset" ] && command -v iconutil >/dev/null 2>&1; then
  iconutil -c icns "$ROOT/Resources/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
elif [ -f "$ICON_SOURCE" ]; then
  cp "$ICON_SOURCE" "$APP/Contents/Resources/AppIcon.icns"
fi
if [ -f "$APP/Contents/Resources/AppIcon.icns" ]; then
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" 2>/dev/null || true
fi

echo "Signing (ad-hoc)..."
codesign --force --deep --sign - "$APP" >/dev/null

echo "Packaging..."
ditto -c -k --keepParent "$APP" "$DIST/RestedReloaded.zip"
if command -v hdiutil >/dev/null 2>&1; then
  hdiutil create -volname "$DISPLAY_NAME" -srcfolder "$APP" -ov -format UDZO "$DIST/RestedReloaded.dmg" >/dev/null
fi

echo "Built:"
ls -lh "$DIST"

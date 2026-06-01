#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="RightClickVocabTeacher"
BUILD_CONFIGURATION="${BUILD_CONFIGURATION:-release}"

cd "$ROOT_DIR"

swift build -c "$BUILD_CONFIGURATION"
BIN_DIR="$(swift build -c "$BUILD_CONFIGURATION" --show-bin-path)"
APP_PATH="$ROOT_DIR/.build/${APP_NAME}.app"
CONTENTS_DIR="$APP_PATH/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_PATH"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_DIR/$APP_NAME" "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
find "$BIN_DIR" -maxdepth 1 -name "*.bundle" -exec cp -R {} "$RESOURCES_DIR/" \;
chmod +x "$MACOS_DIR/$APP_NAME"

plutil -lint "$CONTENTS_DIR/Info.plist"
codesign --force --sign - "$APP_PATH" >/dev/null

echo "$APP_PATH"

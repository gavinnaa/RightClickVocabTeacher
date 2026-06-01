#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="RightClickVocabTeacher"
DISPLAY_APP_NAME="词闪"
INSTALL_DIR="$HOME/Applications"
SOURCE_APP="$ROOT_DIR/.build/${APP_NAME}.app"
TARGET_APP="$INSTALL_DIR/${DISPLAY_APP_NAME}.app"
LEGACY_TARGET_APP="$INSTALL_DIR/${APP_NAME}.app"
PBS="/System/Library/CoreServices/pbs"

"$ROOT_DIR/Scripts/build-app.sh" >/dev/null

if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
  pkill -x "$APP_NAME" >/dev/null 2>&1 || true
  sleep 0.5
fi

mkdir -p "$INSTALL_DIR"
rm -rf "$LEGACY_TARGET_APP"
mkdir -p "$TARGET_APP"
rm -rf "$TARGET_APP/Contents"
cp -R "$SOURCE_APP/Contents" "$TARGET_APP/Contents"

if [[ -x "$PBS" ]]; then
  "$PBS" -flush >/dev/null 2>&1 || true
  "$PBS" -read_bundle "$TARGET_APP" >/dev/null 2>&1 || true
  "$PBS" -update >/dev/null 2>&1 || true
fi

open "$TARGET_APP" || true

cat <<EOF
Installed: $TARGET_APP

使用方式：
1. 在支持 macOS Services 的应用里选中英文单词，例如 apple。
2. 右键打开“服务”或“快速操作”，选择“查释义并朗读”。
3. 也可以选中任意应用里的英文后按 ⌥L 全局查词；首次使用需要在辅助功能权限里允许“词闪”。
4. 双击 词闪.app 会打开主窗口，可以直接输入英文查词；也可在菜单栏 词 > 设置 或前台菜单 词闪 > 设置... 里自定义全局查词快捷键和朗读行为。
5. 如果已经允许辅助功能但快捷键仍无效，请打开 词 > 设置，点击“重置权限”后重新允许“词闪”。
EOF

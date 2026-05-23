#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="RightClickVocabTeacher"
INSTALL_DIR="$HOME/Applications"
SOURCE_APP="$ROOT_DIR/.build/${APP_NAME}.app"
TARGET_APP="$INSTALL_DIR/${APP_NAME}.app"
PBS="/System/Library/CoreServices/pbs"

"$ROOT_DIR/Scripts/build-app.sh" >/dev/null

mkdir -p "$INSTALL_DIR"
rm -rf "$TARGET_APP"
cp -R "$SOURCE_APP" "$TARGET_APP"

if [[ -x "$PBS" ]]; then
  "$PBS" -flush >/dev/null 2>&1 || true
  "$PBS" -read_bundle "$TARGET_APP" >/dev/null 2>&1 || true
  "$PBS" -update >/dev/null 2>&1 || true
fi

open -gj "$TARGET_APP" || true

cat <<EOF
Installed: $TARGET_APP

使用方式：
1. 在支持 macOS Services 的应用里选中英文单词，例如 apple。
2. 右键打开“服务”或“快速操作”，选择“查释义并朗读”。
3. 如果没有出现，请打开 系统设置 > 键盘 > 键盘快捷键 > 服务，启用 RightClickVocabTeacher 的服务。
EOF

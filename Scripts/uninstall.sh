#!/usr/bin/env bash
set -euo pipefail

APP_PATH="$HOME/Applications/词闪.app"
LEGACY_APP_PATH="$HOME/Applications/RightClickVocabTeacher.app"
PBS="/System/Library/CoreServices/pbs"

rm -rf "$APP_PATH"
rm -rf "$LEGACY_APP_PATH"

if [[ -x "$PBS" ]]; then
  "$PBS" -flush >/dev/null 2>&1 || true
  "$PBS" -update >/dev/null 2>&1 || true
fi

echo "Removed: $APP_PATH"

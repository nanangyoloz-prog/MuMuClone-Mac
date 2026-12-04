#!/usr/bin/env bash
set -euo pipefail

ROOT="/Users/needcuan/Desktop/MuMuClone-Mac"
APP_SRC="$ROOT/app/MuMuClone.app"
DIST_DIR="$ROOT/dist"
DMG_NAME="MuMuClone-Mac-v1.0.0.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
VOL_NAME="MuMuClone-Mac"

if [[ ! -d "$APP_SRC" ]]; then
  if [[ -d "/Applications/MuMuClone.app" ]]; then
    APP_SRC="/Applications/MuMuClone.app"
  else
    echo "Building MuMuClone.app first..."
    bash "$ROOT/scripts/build_app.sh"
  fi
fi

mkdir -p "$DIST_DIR"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT

cp -R "$APP_SRC" "$STAGING/MuMuClone.app"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG_PATH"
hdiutil create \
  -volname "$VOL_NAME" \
  -srcfolder "$STAGING" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

echo "Built DMG: $DMG_PATH"
ls -lh "$DMG_PATH"

#!/usr/bin/env bash
set -euo pipefail

ROOT="/Users/needcuan/Desktop/MuMuClone-Mac"
APP_BUNDLE="$ROOT/app/MuMuClone.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"
SDK_PATH="$(xcrun --show-sdk-path)"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

swiftc \
  -O \
  -parse-as-library \
  -target arm64-apple-macosx14.0 \
  -sdk "$SDK_PATH" \
  -framework SwiftUI \
  -framework AppKit \
  -framework ApplicationServices \
  -framework UniformTypeIdentifiers \
  "$ROOT/app/Sources/Models.swift" \
  "$ROOT/app/Sources/EngineClient.swift" \
  "$ROOT/app/Sources/ShortcutRemapper.swift" \
  "$ROOT/app/Sources/ContentView.swift" \
  "$ROOT/app/Sources/MuMuCloneApp.swift" \
  -o "$MACOS_DIR/MuMuClone"

cat > "$CONTENTS/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>MuMuClone</string>
  <key>CFBundleIdentifier</key>
  <string>local.mumuclone.mac</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>MuMuClone</string>
  <key>CFBundleDisplayName</key>
  <string>MuMuClone</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
EOF

if [[ -f "$ROOT/scripts/make_icon.swift" ]]; then
  ICONSET_DIR="$(mktemp -d)/AppIcon.iconset"
  mkdir -p "$ICONSET_DIR"
  BASE_PNG="$ICONSET_DIR/base_1024.png"
  swift "$ROOT/scripts/make_icon.swift" "$BASE_PNG"
  sips -z 16 16     "$BASE_PNG" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
  sips -z 32 32     "$BASE_PNG" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
  sips -z 32 32     "$BASE_PNG" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
  sips -z 64 64     "$BASE_PNG" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
  sips -z 128 128   "$BASE_PNG" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
  sips -z 256 256   "$BASE_PNG" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
  sips -z 256 256   "$BASE_PNG" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
  sips -z 512 512   "$BASE_PNG" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
  sips -z 512 512   "$BASE_PNG" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
  cp "$BASE_PNG" "$ICONSET_DIR/icon_512x512@2x.png"
  rm -f "$BASE_PNG"
  iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
  rm -rf "$(dirname "$ICONSET_DIR")"
fi

codesign --force --deep --sign - "$APP_BUNDLE"
echo "Built: $APP_BUNDLE"

if [[ -f "$ROOT/tools/mumu_kbd_fix.mm" ]]; then
  clang++ -O2 -arch arm64 -dynamiclib -fobjc-arc \
    -framework AppKit -framework Foundation \
    -o "$ROOT/tools/libmumu_kbd_fix.dylib" \
    "$ROOT/tools/mumu_kbd_fix.mm"
  codesign --force --sign - "$ROOT/tools/libmumu_kbd_fix.dylib"
  echo "Built: $ROOT/tools/libmumu_kbd_fix.dylib"
fi

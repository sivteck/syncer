#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BLOOD_BIN="${BLOOD_BIN:-$HOME/.blood/bin/blood}"
APP_NAME="Syncer"
BUNDLE_ID="dev.syncer.app"
BUILD_DIR="$ROOT_DIR/build"
BIN_PATH="$BUILD_DIR/$APP_NAME"
APP_DIR="$ROOT_DIR/$APP_NAME.app"

mkdir -p "$BUILD_DIR"

if [[ "${1:-}" != "--package-only" ]]; then
  echo "==> Building $APP_NAME with Blood..."
  (cd "$ROOT_DIR" && "$BLOOD_BIN" build syncer.main -o "$BIN_PATH")
fi

if [[ ! -x "$BIN_PATH" ]]; then
  echo "error: binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Packaging $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/$APP_NAME"
chmod +x "$APP_DIR/Contents/MacOS/$APP_NAME"

ICON_PATH="$ROOT_DIR/assets/AppIcon.icns"
if [[ ! -f "$ICON_PATH" && -f "$ROOT_DIR/scripts/gen-icon.swift" ]]; then
  echo "==> Generating $ICON_PATH..."
  mkdir -p "$ROOT_DIR/assets"
  swift "$ROOT_DIR/scripts/gen-icon.swift" "$ROOT_DIR/assets/AppIcon.iconset"
  iconutil -c icns "$ROOT_DIR/assets/AppIcon.iconset" -o "$ICON_PATH"
  rm -rf "$ROOT_DIR/assets/AppIcon.iconset"
fi
if [[ -f "$ICON_PATH" ]]; then
  cp "$ICON_PATH" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>${APP_NAME}</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key>
  <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>15.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
EOF

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true
fi

echo "==> Built $APP_DIR"
echo "    Launch with: open \"$APP_DIR\""

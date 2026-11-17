#!/bin/bash
# Build ClaudeProfiles.app and install it into ~/Applications (no admin rights needed).
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="ClaudeProfiles"
DEST_DIR="$HOME/Applications"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"

echo "→ Build (release)…"
swift build -c release 2>&1 | grep -v -E "PlatformPath|XCTest|xcrun: error" || true
BIN="$(swift build -c release --show-bin-path 2>/dev/null)/$APP_NAME"
[ -x "$BIN" ] || { echo "Build lỗi, không thấy $BIN"; exit 1; }

echo "→ Icon…"
ICONSET="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
[ -f Resources/icon-1024.png ] || swift scripts/make-icon.swift Resources/icon-1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2)); sips -z $d $d Resources/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done

echo "→ Đóng gói $APP…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Claude Profiles</string>
  <key>CFBundleDisplayName</key><string>Claude Profiles</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>local.claude-profiles</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Claude Profiles gửi liên kết claude:// và lệnh đưa cửa sổ lên tới đúng bản Claude của từng profile.</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP" >/dev/null

echo "→ Cài vào $DEST_DIR…"
mkdir -p "$DEST_DIR"
if pgrep -f "$DEST_DIR/$APP_NAME.app/Contents/MacOS/$APP_NAME" >/dev/null; then
  echo "  Claude Profiles đang mở, đóng nó trước."
  osascript -e 'quit app id "local.claude-profiles"' >/dev/null 2>&1 || true
  sleep 1
fi
rm -rf "$DEST_DIR/$APP_NAME.app"
cp -R "$APP" "$DEST_DIR/"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST_DIR/$APP_NAME.app" || true
echo "Xong: $DEST_DIR/$APP_NAME.app"
echo "Kiểm tra không cần giao diện: \"$DEST_DIR/$APP_NAME.app/Contents/MacOS/$APP_NAME\" --check"

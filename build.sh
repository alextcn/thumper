#!/bin/bash
# Builds build/<APP_NAME>.app. Needs only the Xcode Command Line Tools.
#   ./build.sh          build
#   ./build.sh run      build, then open the app
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Thumper"              # rename the app here
BUNDLE_ID="local.thumper"
VERSION="1.0"

APP="build/$APP_NAME.app"
ICON="build/AppIcon.icns"
mkdir -p build

if [ ! -f "$ICON" ] || [ scripts/make-icon.swift -nt "$ICON" ]; then
  work="$(mktemp -d)"
  swift scripts/make-icon.swift "$work/icon.png"
  mkdir "$work/AppIcon.iconset"
  for s in 16 32 128 256 512; do
    sips -z "$s" "$s" "$work/icon.png" --out "$work/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z "$((s * 2))" "$((s * 2))" "$work/icon.png" --out "$work/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$work/AppIcon.iconset" -o "$ICON"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
  app/main.swift -o "$APP/Contents/MacOS/$APP_NAME"

cp -R ui "$APP/Contents/Resources/ui"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null 2>&1
echo "Built $APP"

if [ "${1:-}" = "run" ]; then open "$APP"; fi

#!/usr/bin/env bash
# Builds DuetPanel.app (release, arm64) into ./build and ad-hoc signs it.
#   ./build.sh            build only
#   ./build.sh --install  build, then copy to /Applications (quits a running copy first)
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="DuetPanel"
# Changing the bundle ID moves the WebKit data store, so you'd have to log in again.
BUNDLE_ID="${BUNDLE_ID:-local.duetpanel.DuetPanel}"
VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"

echo "==> swift build (release, arm64)"
swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

APP="build/${APP_NAME}.app"
echo "==> assembling ${APP}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"

# SwiftPM resource bundles (KeyboardShortcuts localizations) go in Contents/Resources.
shopt -s nullglob
for bundle in "$BIN_DIR"/*.bundle; do
  cp -R "$bundle" "$APP/Contents/Resources/"
done
shopt -u nullglob

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>     <string>en</string>
  <key>CFBundleExecutable</key>            <string>${APP_NAME}</string>
  <key>CFBundleIdentifier</key>            <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key> <string>6.0</string>
  <key>CFBundleName</key>                  <string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key>           <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>           <string>APPL</string>
  <key>CFBundleShortVersionString</key>    <string>${VERSION}</string>
  <key>CFBundleVersion</key>               <string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key>        <string>14.0</string>
  <key>LSUIElement</key>                   <true/>
  <key>LSApplicationCategoryType</key>     <string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key>       <true/>
  <key>NSPrincipalClass</key>              <string>NSApplication</string>
  <key>NSSupportsAutomaticTermination</key><false/>
  <key>NSSupportsSuddenTermination</key>   <false/>
  <key>NSMicrophoneUsageDescription</key>  <string>DuetPanel lets the web page use your microphone for voice input.</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> codesign (ad-hoc)"
codesign --force --sign - --timestamp=none --identifier "$BUNDLE_ID" "$APP"
codesign --verify --strict --verbose=1 "$APP"

echo "==> built $(pwd)/$APP"

if [[ "${1:-}" == "--install" ]]; then
  DEST="/Applications/${APP_NAME}.app"
  echo "==> installing to $DEST"
  osascript -e "tell application id \"${BUNDLE_ID}\" to quit" >/dev/null 2>&1 || true
  pkill -x "$APP_NAME" >/dev/null 2>&1 || true
  sleep 0.5
  rm -rf "$DEST"
  ditto "$APP" "$DEST"
  echo "==> installed. Launch with: open \"$DEST\""
fi

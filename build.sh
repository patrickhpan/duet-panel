#!/usr/bin/env bash
# Builds DuetPanel.app (release, arm64) into ./build and signs it.
#   ./build.sh                build (ad-hoc signed unless SIGN_IDENTITY is set)
#   ./build.sh --notarize     sign with Developer ID, notarize, staple, zip to dist/
#   ./build.sh --install      also copy to /Applications (quits a running copy first)
# Flags combine, e.g. ./build.sh --notarize --install
#
# Env:
#   SIGN_IDENTITY   codesign identity; "-" = ad-hoc (default). With --notarize, defaults to
#                   the first "Developer ID Application" identity in the keychain.
#   NOTARY_PROFILE  notarytool keychain profile (default: duetpanel-notary), created once with
#                   xcrun notarytool store-credentials duetpanel-notary --apple-id … --team-id …
#   VERSION, BUILD_NUMBER, BUNDLE_ID
set -euo pipefail
cd "$(dirname "$0")"

INSTALL=0
NOTARIZE=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --notarize) NOTARIZE=1 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

APP_NAME="DuetPanel"
# Changing the bundle ID moves the WebKit data store, so you'd have to log in again.
BUNDLE_ID="${BUNDLE_ID:-local.duetpanel.DuetPanel}"
# Defaults to the latest release tag (v1.2.3 -> 1.2.3).
VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//')}"
VERSION="${VERSION:-0.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"
NOTARY_PROFILE="${NOTARY_PROFILE:-duetpanel-notary}"

if [[ $NOTARIZE == 1 && -z "${SIGN_IDENTITY:-}" ]]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning \
    | sed -nE 's/.*"(Developer ID Application: [^"]+)".*/\1/p' | head -1)"
  if [[ -z "$SIGN_IDENTITY" ]]; then
    echo "error: --notarize needs a 'Developer ID Application' certificate in the keychain." >&2
    echo "       Create one in Xcode > Settings > Accounts > Manage Certificates." >&2
    exit 1
  fi
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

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

# App icon (regenerate with: swift scripts/make-icon.swift)
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>     <string>en</string>
  <key>CFBundleExecutable</key>            <string>${APP_NAME}</string>
  <key>CFBundleIconFile</key>              <string>AppIcon</string>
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

if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "==> codesign (ad-hoc)"
  codesign --force --sign - --timestamp=none --identifier "$BUNDLE_ID" "$APP"
else
  echo "==> codesign ($SIGN_IDENTITY, hardened runtime)"
  codesign --force --sign "$SIGN_IDENTITY" --options runtime --timestamp \
    --entitlements DuetPanel.entitlements --identifier "$BUNDLE_ID" "$APP"
fi
codesign --verify --strict --verbose=1 "$APP"

echo "==> built $(pwd)/$APP"

if [[ $NOTARIZE == 1 ]]; then
  mkdir -p dist
  ZIP="dist/${APP_NAME}-${VERSION}.zip"
  rm -f "$ZIP"
  echo "==> notarizing (profile: $NOTARY_PROFILE)"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  echo "==> stapling"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  rm -f "$ZIP"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
  echo "==> Gatekeeper check"
  spctl --assess --type execute --verbose=2 "$APP"
  echo "==> $(pwd)/$ZIP"
  shasum -a 256 "$ZIP"
fi

if [[ $INSTALL == 1 ]]; then
  DEST="/Applications/${APP_NAME}.app"
  echo "==> installing to $DEST"
  osascript -e "tell application id \"${BUNDLE_ID}\" to quit" >/dev/null 2>&1 || true
  pkill -x "$APP_NAME" >/dev/null 2>&1 || true
  sleep 0.5
  rm -rf "$DEST"
  ditto "$APP" "$DEST"
  echo "==> installed. Launch with: open \"$DEST\""
fi

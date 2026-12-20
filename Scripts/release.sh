#!/bin/bash
# Builds a universal Notepad4Mac.app, signs it with a Developer ID certificate, has Apple notarize it, and packs
# build/Notepad4Mac-<version>.dmg (also signed, notarized and stapled), plus its SHA-256.
#
#   SIGNING_IDENTITY="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=notary Scripts/release.sh
#
# NOTARY_PROFILE is a keychain profile created once with `xcrun notarytool store-credentials`.
# The update feed (build/appcast.xml) is signed with the Sparkle key in your login keychain (made once with Sparkle's generate_keys).
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGNING_IDENTITY:?set SIGNING_IDENTITY to your Developer ID Application certificate name}"
: "${NOTARY_PROFILE:?set NOTARY_PROFILE to a notarytool keychain profile}"
VERSION="$(tr -d '[:space:]' < VERSION)"
APP=build/Notepad4Mac.app
DMG="build/Notepad4Mac-$VERSION.dmg"

ARCHS=universal Scripts/build-app.sh

echo "== sign the app (hardened runtime), Sparkle's parts first"
SPARKLE_FW="$APP/Contents/Frameworks/Sparkle.framework"
for part in "$SPARKLE_FW/Versions/B/Autoupdate" "$SPARKLE_FW/Versions/B/Updater.app" "$SPARKLE_FW"; do
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$part"
done
codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

echo "== notarize the app"
ZIP="build/Notepad4Mac-notarize.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
rm -f "$ZIP"
xcrun stapler staple "$APP"

echo "== build the disk image"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "Notepad4Mac" -srcfolder "$STAGE" -format ULMO -ov "$DMG" >/dev/null   # LZMA: a third smaller than UDZO; macOS 10.15 and later read it
codesign --force --timestamp --sign "$SIGNING_IDENTITY" "$DMG"

echo "== notarize the disk image"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"

echo "== checks"
xcrun stapler validate "$APP"
xcrun stapler validate "$DMG"
spctl --assess -vv --type exec "$APP" 2>&1 || true
spctl --assess -vv --type open --context context:primary-signature "$DMG" 2>&1 || true
(cd build && shasum -a 256 "$(basename "$DMG")" | tee "$(basename "$DMG").sha256")
echo "Built $DMG"
Scripts/make-appcast.sh
echo "Next: publish the GitHub release with the DMG and build/appcast.xml attached (the app reads"
echo "releases/latest/download/appcast.xml), then run Scripts/update-cask.sh and commit Casks/notepad4mac.rb."

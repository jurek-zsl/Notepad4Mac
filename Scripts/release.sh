#!/bin/bash
# Builds Notepad4Mac for Apple Silicon and for Intel, signs each app with a Developer ID certificate, has Apple notarize it, and packs
# build/Notepad4Mac-<version>-arm64.dmg and build/Notepad4Mac-<version>-x86_64.dmg (also signed, notarized and stapled), each with its
# SHA-256 and its update feed (build/appcast-arm64.xml, build/appcast-x86_64.xml). Each download is about half the size of a universal app.
#
#   SIGNING_IDENTITY="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=notary Scripts/release.sh
#
# The apps installed before the split are universal and read build/appcast.xml. It must keep offering them a universal download, so
# the release that introduced the split also builds one (UNIVERSAL=1: build/Notepad4Mac-<version>.dmg and appcast.xml) and every later
# release attaches a copy of that appcast.xml (Scripts/legacy-appcast.xml, committed after the first one).
#
# NOTARY_PROFILE is a keychain profile created once with `xcrun notarytool store-credentials`.
# The feeds are signed with the Sparkle key in your login keychain (made once with Sparkle's generate_keys).
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGNING_IDENTITY:?set SIGNING_IDENTITY to your Developer ID Application certificate name}"
: "${NOTARY_PROFILE:?set NOTARY_PROFILE to a notarytool keychain profile}"
VERSION="$(tr -d '[:space:]' < VERSION)"
VARIANTS=(arm64 x86_64)
[ -z "${UNIVERSAL:-}" ] || VARIANTS+=(universal)
if [ -z "${UNIVERSAL:-}" ] && [ ! -f Scripts/legacy-appcast.xml ]; then
  echo "release: Scripts/legacy-appcast.xml is missing; run with UNIVERSAL=1 to build the universal download the old apps update to" >&2
  exit 1
fi

release_one() {
  local arch="$1" suffix="-$1"
  [ "$arch" != universal ] || suffix=""
  local out="build/$arch" app="build/$arch/Notepad4Mac.app" dmg="build/Notepad4Mac-$VERSION$suffix.dmg"
  echo "######## $arch"
  rm -rf "$out"
  ARCHS="$arch" OUT_DIR="$out" Scripts/build-app.sh

  echo "== sign the app (hardened runtime), Sparkle's parts first"
  local fw="$app/Contents/Frameworks/Sparkle.framework" part
  for part in "$fw/Versions/B/Autoupdate" "$fw/Versions/B/Updater.app" "$fw"; do
    codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$part"
  done
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$app"
  codesign --verify --deep --strict --verbose=2 "$app"

  echo "== notarize the app"
  local zip="$out/Notepad4Mac-notarize.zip"
  rm -f "$zip"
  ditto -c -k --keepParent "$app" "$zip"
  xcrun notarytool submit "$zip" --keychain-profile "$NOTARY_PROFILE" --wait
  rm -f "$zip"
  xcrun stapler staple "$app"

  echo "== build the disk image"
  local stage
  stage="$(mktemp -d)"
  cp -R "$app" "$stage/"
  ln -s /Applications "$stage/Applications"
  rm -f "$dmg"
  hdiutil create -volname "Notepad4Mac" -srcfolder "$stage" -format ULMO -ov "$dmg" >/dev/null   # LZMA: a third smaller than UDZO; macOS 10.15 and later read it
  rm -rf "$stage"
  codesign --force --timestamp --sign "$SIGNING_IDENTITY" "$dmg"

  echo "== notarize the disk image"
  xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$dmg"

  echo "== checks"
  xcrun stapler validate "$app"
  xcrun stapler validate "$dmg"
  spctl --assess -vv --type exec "$app" 2>&1 || true
  spctl --assess -vv --type open --context context:primary-signature "$dmg" 2>&1 || true
  (cd build && shasum -a 256 "$(basename "$dmg")" | tee "$(basename "$dmg").sha256")
  if [ "$arch" = universal ]; then
    Scripts/make-appcast.sh "$dmg" build/appcast.xml
    cp build/appcast.xml Scripts/legacy-appcast.xml
  else
    Scripts/make-appcast.sh "$dmg" "build/appcast-$arch.xml"
  fi
  echo "Built $dmg ($(du -k "$app" | cut -f1) KB app)"
}

for v in "${VARIANTS[@]}"; do release_one "$v"; done
[ -n "${UNIVERSAL:-}" ] || cp Scripts/legacy-appcast.xml build/appcast.xml

echo
echo "Next: publish the GitHub release with every build/Notepad4Mac-$VERSION*.dmg, its .sha256 and build/appcast*.xml attached (the apps read"
echo "releases/latest/download/appcast-<arch>.xml), then run Scripts/update-cask.sh and commit Casks/notepad4mac.rb."
[ -z "${UNIVERSAL:-}" ] || echo "Also commit Scripts/legacy-appcast.xml: later releases attach it as appcast.xml for the apps installed before the split."

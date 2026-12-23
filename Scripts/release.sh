#!/bin/bash
# Builds Notepad4Mac and Notepad4Mac DevKit for Apple Silicon and for Intel, signs each app with a Developer ID certificate, has Apple
# notarize it, and packs build/Notepad4Mac-<version>-<arch>.dmg and build/Notepad4Mac-DevKit-<version>-<arch>.dmg (also signed, notarized and
# stapled), each with its SHA-256 and its update feed (build/appcast-<arch>.xml, build/devkit-appcast-<arch>.xml). Each download is about
# half the size of a universal app. The apps read their feeds from the latest release, so every release must hold the files of both.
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

FILES=()   # everything that must be attached to the release

# release_one <arch> [devkit]
release_one() {
  local arch="$1" suffix="-$1" devkit="" name="Notepad4Mac" file="Notepad4Mac" feed="appcast"
  [ "$arch" != universal ] || suffix=""
  if [ "${2:-}" = devkit ]; then devkit=1; name="Notepad4Mac DevKit"; file="Notepad4Mac-DevKit"; feed="devkit-appcast"; fi
  local out="build/$arch${devkit:+-devkit}" dmg="build/$file-$VERSION$suffix.dmg"
  local app="$out/$name.app"
  echo "######## $name, $arch"
  rm -rf "$out"
  DEVKIT="$devkit" ARCHS="$arch" OUT_DIR="$out" Scripts/build-app.sh

  echo "== sign the app (hardened runtime), Sparkle's parts first"
  local fw="$app/Contents/Frameworks/Sparkle.framework" part
  for part in "$fw/Versions/B/Autoupdate" "$fw/Versions/B/Updater.app" "$fw"; do
    codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$part"
  done
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$app"
  codesign --verify --deep --strict --verbose=2 "$app"

  echo "== notarize the app"
  local zip="$out/$file-notarize.zip"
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
  hdiutil create -volname "$name" -srcfolder "$stage" -format ULMO -ov "$dmg" >/dev/null   # LZMA: a third smaller than UDZO; macOS 10.15 and later read it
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
    Scripts/make-appcast.sh "$dmg" "build/$feed-$arch.xml" "$name"
    FILES+=("build/$feed-$arch.xml")
  fi
  FILES+=("$dmg" "$dmg.sha256")
  echo "Built $dmg ($(du -k "$app" | cut -f1) KB app)"
}

for v in "${VARIANTS[@]}"; do
  release_one "$v"
  [ "$v" != universal ] || continue   # the universal download is only for the apps from before the split, and there was no DevKit then
  release_one "$v" devkit
  Scripts/check-separation.sh "build/$v/Notepad4Mac.app" "build/$v-devkit/Notepad4Mac DevKit.app"
done
[ -n "${UNIVERSAL:-}" ] || cp Scripts/legacy-appcast.xml build/appcast.xml
FILES+=(build/appcast.xml)

# Installed apps of both kinds look for their files in this release, so it must not go out without one of them.
missing=0
for f in "${FILES[@]}"; do [ -s "$f" ] || { echo "release: $f is missing" >&2; missing=1; }; done
for v in arm64 x86_64; do
  for f in "build/Notepad4Mac-$VERSION-$v.dmg" "build/Notepad4Mac-DevKit-$VERSION-$v.dmg" "build/appcast-$v.xml" "build/devkit-appcast-$v.xml"; do
    [[ " ${FILES[*]} " == *" $f "* ]] || { echo "release: $f was not built" >&2; missing=1; }
  done
done
[ "$missing" = 0 ] || exit 1

echo
echo "Next: publish the GitHub release with all of these attached, then run Scripts/update-cask.sh and commit Casks/notepad4mac.rb."
printf '  %s\n' "${FILES[@]}"
[ -z "${UNIVERSAL:-}" ] || echo "Also commit Scripts/legacy-appcast.xml: later releases attach it as appcast.xml for the apps installed before the split."

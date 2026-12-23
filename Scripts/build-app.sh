#!/bin/bash
# Assembles build/Notepad4Mac.app from a release build. DEVKIT=1 makes build/Notepad4Mac DevKit.app, the app for making skins, instead.
set -euo pipefail
cd "$(dirname "$0")/.."
NAME="Notepad4Mac"; BUNDLE_ID="com.local.Notepad4Mac"; ICON="AppIcon"; FEED="appcast.xml"; SCRATCH=".build"
if [ "${DEVKIT:-}" = "1" ]; then
  export DEVKIT   # Package.swift reads it
  NAME="Notepad4Mac DevKit"; BUNDLE_ID="com.local.Notepad4Mac.DevKit"; ICON="DevKitIcon"; FEED="devkit-appcast.xml"
  SCRATCH=".build/devkit"   # its own cache, so building one app does not rebuild the other
else
  unset DEVKIT
fi
[ -f Resources/AppIcon.icns ] || swift Scripts/make-icon.swift
[ -f Resources/DevKitIcon.icns ] || swift Scripts/make-icon.swift --devkit
ls Resources/Skins/*.npsz >/dev/null 2>&1 || swift Scripts/make-skins.swift   # the three original skins
VERSION="$(tr -d '[:space:]' < VERSION)"
# ARCHS=universal (the default) builds Apple Silicon + Intel in one app. ARCHS=arm64 or ARCHS=x86_64 makes that app thin: about half the
# size, for one kind of Mac (Scripts/release.sh ships those). ARCHS=native builds only for the Mac you are on, the quickest for development.
THIN=""
case "${ARCHS:-universal}" in
  native) ARCH_FLAGS=() ;;
  universal) ARCH_FLAGS=(--arch arm64 --arch x86_64) ;;
  arm64|x86_64) ARCH_FLAGS=(--arch arm64 --arch x86_64); THIN="$ARCHS" ;;   # built universal (cached), then cut down below
  *) echo "build-app: ARCHS must be universal, arm64, x86_64 or native" >&2; exit 1 ;;
esac
# -Osize makes the program about 15% smaller at the same speed (Scripts/bench-large.py); OPT=speed builds with -O instead.
OPT_FLAGS=(-Xswiftc -Osize)
[ "${OPT:-size}" = "speed" ] && OPT_FLAGS=()
swift build --scratch-path "$SCRATCH" -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} ${OPT_FLAGS[@]+"${OPT_FLAGS[@]}"}
BIN="$(swift build --scratch-path "$SCRATCH" -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} ${OPT_FLAGS[@]+"${OPT_FLAGS[@]}"} --show-bin-path)/Notepad4Mac"
OUT="${OUT_DIR:-build}"   # where the app goes
APP="$OUT/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$NAME"
# Sparkle (updates). The app is not sandboxed, so Sparkle's XPC services are not needed and are left out.
SPARKLE="$(find "$SCRATCH/artifacts"/sparkle -type d -name Sparkle.framework -path '*macos-arm64_x86_64*' | head -1)"
[ -n "$SPARKLE" ] || { echo "build-app: Sparkle.framework not found; run swift build first" >&2; exit 1; }
mkdir -p "$APP/Contents/Frameworks"
ditto "$SPARKLE" "$APP/Contents/Frameworks/Sparkle.framework"
FW="$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$FW/XPCServices" "$FW/Versions/B/XPCServices"
rm -rf "$FW/Headers" "$FW/PrivateHeaders" "$FW/Modules" "$FW/Versions/B/Headers" "$FW/Versions/B/PrivateHeaders" "$FW/Versions/B/Modules"   # build-time only
# The app itself is English only, so Sparkle's update dialogs are too (35 translations, 250 KB). KEEP_LOCALES=1 keeps them.
[ -n "${KEEP_LOCALES:-}" ] || find "$FW" -type d -name '*.lproj' ! -name Base.lproj -prune -exec rm -rf {} +
# A thin app keeps one slice of the program and of Sparkle's three executables.
if [ -n "$THIN" ]; then
  for f in "$APP/Contents/MacOS/$NAME" "$FW/Versions/B/Sparkle" "$FW/Versions/B/Autoupdate" "$FW/Versions/B/Updater.app/Contents/MacOS/Updater"; do
    lipo "$f" -thin "$THIN" -output "$f.thin" && mv "$f.thin" "$f"
  done
fi
strip -x "$APP/Contents/MacOS/$NAME" 2>/dev/null   # drop local symbols (~40% smaller); signed below
cp "Resources/$ICON.icns" "$APP/Contents/Resources/$ICON.icns"
[ "${DEVKIT:-}" = "1" ] || cp Resources/notepad4mac "$APP/Contents/Resources/notepad4mac"   # command-line launcher, see the README
# Bundled skins; the app copies them to ~/Library/Application Support/Notepad4Mac/Skins on first launch.
if ls Resources/Skins/*.npsz >/dev/null 2>&1; then mkdir -p "$APP/Contents/Resources/Skins" && cp Resources/Skins/*.npsz "$APP/Contents/Resources/Skins/"; fi
# Bundled plugins, if there are any (none now: NoteCode is an example in Examples/Plugins); the app copies them to ~/Library/Application Support/Notepad4Mac/Plugins on first launch, switched off.
if [ -d Resources/Grammars ]; then mkdir -p "$APP/Contents/Resources/Grammars" && cp Resources/Grammars/*.json "$APP/Contents/Resources/Grammars/"; fi
[ "${DEVKIT:-}" != "1" ] || { mkdir -p "$APP/Contents/Resources/DevKit" && cp Resources/DevKit/*.json "$APP/Contents/Resources/DevKit/"
  mkdir "$APP/Contents/Resources/DevKit/Guides" && cp docs/making-*.md "$APP/Contents/Resources/DevKit/Guides/"; }   # what assistants read
if [ -d Resources/Plugins ]; then mkdir -p "$APP/Contents/Resources/Plugins" && cp -R Resources/Plugins/. "$APP/Contents/Resources/Plugins/"; fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>$ICON</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>SUFeedURL</key><string>https://github.com/jurek-zsl/Notepad4Mac/releases/latest/download/$FEED</string>
  <key>SUPublicEDKey</key><string>LgGB4UagafQoRCd3G8vTbR2IljTWPFR2g7qcZBzQI78=</string>
  <key>SUEnableAutomaticChecks</key><false/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Plain Text</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSItemContentTypes</key>
      <array><string>public.plain-text</string><string>public.text</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Any File</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array><string>public.data</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST
# The DevKit opens projects, not everyday text files, so macOS must not offer it for them.
[ "${DEVKIT:-}" != "1" ] || plutil -remove CFBundleDocumentTypes "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"
echo "Built $APP"

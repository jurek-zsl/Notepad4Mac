#!/bin/bash
# Assembles build/Notepad4Mac.app from a release build.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f Resources/AppIcon.icns ] || swift Scripts/make-icon.swift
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
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} ${OPT_FLAGS[@]+"${OPT_FLAGS[@]}"}
BIN="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} ${OPT_FLAGS[@]+"${OPT_FLAGS[@]}"} --show-bin-path)/Notepad4Mac"
OUT="${OUT_DIR:-build}"   # where Notepad4Mac.app goes
APP="$OUT/Notepad4Mac.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Notepad4Mac"
# Sparkle (updates). The app is not sandboxed, so Sparkle's XPC services are not needed and are left out.
SPARKLE="$(find .build/artifacts/sparkle -type d -name Sparkle.framework -path '*macos-arm64_x86_64*' | head -1)"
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
  for f in "$APP/Contents/MacOS/Notepad4Mac" "$FW/Versions/B/Sparkle" "$FW/Versions/B/Autoupdate" "$FW/Versions/B/Updater.app/Contents/MacOS/Updater"; do
    lipo "$f" -thin "$THIN" -output "$f.thin" && mv "$f.thin" "$f"
  done
fi
strip -x "$APP/Contents/MacOS/Notepad4Mac" 2>/dev/null   # drop local symbols (~40% smaller); signed below
if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi
cp Resources/notepad4mac "$APP/Contents/Resources/notepad4mac"   # command-line launcher, see the README
# Bundled skins; the app copies them to ~/Library/Application Support/Notepad4Mac/Skins on first launch.
if ls Resources/Skins/*.npsz >/dev/null 2>&1; then mkdir -p "$APP/Contents/Resources/Skins" && cp Resources/Skins/*.npsz "$APP/Contents/Resources/Skins/"; fi
# Bundled plugins, if there are any (none now: NoteCode is an example in Examples/Plugins); the app copies them to ~/Library/Application Support/Notepad4Mac/Plugins on first launch, switched off.
if [ -d Resources/Grammars ]; then mkdir -p "$APP/Contents/Resources/Grammars" && cp Resources/Grammars/*.json "$APP/Contents/Resources/Grammars/"; fi
if [ -d Resources/Plugins ]; then mkdir -p "$APP/Contents/Resources/Plugins" && cp -R Resources/Plugins/. "$APP/Contents/Resources/Plugins/"; fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Notepad4Mac</string>
  <key>CFBundleDisplayName</key><string>Notepad4Mac</string>
  <key>CFBundleIdentifier</key><string>com.local.Notepad4Mac</string>
  <key>CFBundleExecutable</key><string>Notepad4Mac</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>SUFeedURL</key><string>https://github.com/jurek-zsl/Notepad4Mac/releases/latest/download/appcast.xml</string>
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
codesign --force --deep --sign - "$APP"
echo "Built $APP"

#!/bin/bash
# Checks that the normal app contains none of Notepad4Mac DevKit, and prints the size of both programs.
# Usage: Scripts/check-separation.sh build/Notepad4Mac.app "build/Notepad4Mac DevKit.app"
set -euo pipefail
[ $# = 2 ] || { echo "usage: $0 <normal.app> <devkit.app>" >&2; exit 1; }
MARK=DevKitController   # a class only the DevKit has
program() { echo "$1/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$1/Contents/Info.plist")"; }
NORMAL="$(program "$1")"; DEVKIT="$(program "$2")"
count() { strings -a "$1" | grep -c "$MARK" || true; }
# Looking in the DevKit as well proves that the mark can be found at all.
[ "$(count "$DEVKIT")" -gt 0 ] || { echo "check-separation: $MARK is not in the DevKit, so this check proves nothing" >&2; exit 1; }
[ "$(count "$NORMAL")" = 0 ] || { echo "check-separation: the normal app contains $MARK" >&2; exit 1; }
for f in "$NORMAL" "$DEVKIT"; do printf '%10d  %s\n' "$(stat -f %z "$f")" "$f"; done

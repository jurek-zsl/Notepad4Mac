#!/bin/bash
# Points Casks/notepad4mac.rb at a release: its version and the DMG's SHA-256.
#   Scripts/update-cask.sh            uses the VERSION file and build/Notepad4Mac-<version>.dmg.sha256 (from Scripts/release.sh)
#   Scripts/update-cask.sh 1.2.0 <sha256>
# Run it after the release is published (the cask downloads the DMG from the GitHub release), then commit the cask.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-$(tr -d '[:space:]' < VERSION)}"
sha="${2:-}"
if [ -z "$sha" ]; then
  file="build/Notepad4Mac-$version.dmg.sha256"
  [ -f "$file" ] || { echo "update-cask: $file not found; build the release first or pass the SHA-256" >&2; exit 1; }
  sha="$(cut -d' ' -f1 "$file")"
fi
[[ "$sha" =~ ^[0-9a-f]{64}$ ]] || { echo "update-cask: '$sha' is not a SHA-256" >&2; exit 1; }
[[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo "update-cask: '$version' is not a version number" >&2; exit 1; }
sed -i '' -e "s/^  version \".*\"/  version \"$version\"/" -e "s/^  sha256 \".*\"/  sha256 \"$sha\"/" Casks/notepad4mac.rb
echo "update-cask: Casks/notepad4mac.rb is now $version ($sha)"

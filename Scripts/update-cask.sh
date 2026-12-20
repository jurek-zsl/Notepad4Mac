#!/bin/bash
# Points Casks/notepad4mac.rb at a release: its version and the SHA-256 of each download (Apple Silicon and Intel).
#   Scripts/update-cask.sh            uses the VERSION file and build/Notepad4Mac-<version>-<arch>.dmg.sha256 (from Scripts/release.sh)
#   Scripts/update-cask.sh 1.6.0 <arm64 sha256> <x86_64 sha256>
# Run it after the release is published (the cask downloads the DMG from the GitHub release), then commit the cask.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-$(tr -d '[:space:]' < VERSION)}"
sha_arm="${2:-}"
sha_intel="${3:-}"
fromfile() {
  local file="build/Notepad4Mac-$version-$1.dmg.sha256"
  [ -f "$file" ] || { echo "update-cask: $file not found; build the release first or pass both SHA-256 values" >&2; exit 1; }
  cut -d' ' -f1 "$file"
}
[ -n "$sha_arm" ] || sha_arm="$(fromfile arm64)"
[ -n "$sha_intel" ] || sha_intel="$(fromfile x86_64)"
for sha in "$sha_arm" "$sha_intel"; do
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]] || { echo "update-cask: '$sha' is not a SHA-256" >&2; exit 1; }
done
[[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo "update-cask: '$version' is not a version number" >&2; exit 1; }
sed -i '' -e "s/^  version \".*\"/  version \"$version\"/" \
          -e "s/^  sha256 arm:.*/  sha256 arm:   \"$sha_arm\",/" \
          -e "s/^         intel: .*/         intel: \"$sha_intel\"/" Casks/notepad4mac.rb
echo "update-cask: Casks/notepad4mac.rb is now $version (arm64 $sha_arm, x86_64 $sha_intel)"

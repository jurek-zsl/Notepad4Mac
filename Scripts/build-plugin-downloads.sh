#!/bin/bash
# Packs every plugin we ship (Resources/Plugins and Examples/Plugins) into Plugins/<folder-name>.n4mplugin,
# the folder people download from. Run it again after changing a plugin; the test suite fails if a download is stale.
#
#   Scripts/build-plugin-downloads.sh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Plugins
rm -f Plugins/*.n4mplugin
for folder in Resources/Plugins/*/ Examples/Plugins/*/; do
  [ -f "$folder/plugin.json" ] || continue
  name="$(basename "$folder")"
  Scripts/pack-plugin.sh "$folder" -o "Plugins/$name.n4mplugin" >/dev/null
  echo "Plugins/$name.n4mplugin"
done

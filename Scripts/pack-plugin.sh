#!/bin/bash
# Turns a plugin folder into a Notepad4Mac plugin (.n4mplugin), checking it against the app's limits first.
#
#   Scripts/pack-plugin.sh my-plugin/                makes my-plugin.n4mplugin next to the folder
#   Scripts/pack-plugin.sh my-plugin/ -o out/My.n4mplugin
#   Scripts/pack-plugin.sh my-plugin/ --install      also copies the folder into the plugins folder, so the app lists it
#   Scripts/pack-plugin.sh my-plugin/ --watch        installs it, then again every time a file in the folder changes;
#                                                    with the plugin on, the app reloads it when you save
#
# See docs/making-plugins.md for what goes in the folder. Needs only tools that ship with macOS (zip, plutil, rsync).
set -euo pipefail

PLUGINS_DIR="${NOTEPAD_PLUGINSDIR:-$HOME/Library/Application Support/Notepad4Mac/Plugins}"
MAX_FILES=256
MAX_MANIFEST=$((256 * 1024))
MAX_TOTAL=$((32 * 1024 * 1024))

usage() { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; }
fail() { echo "pack-plugin: $*" >&2; exit 1; }

folder="" out="" install=0 watch=0
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    -o|--output) [ $# -ge 2 ] || fail "-o needs a file name"; out="$2"; shift ;;
    --install) install=1 ;;
    --watch) watch=1; install=1 ;;
    -*) fail "unknown option $1 (try --help)" ;;
    *) [ -z "$folder" ] || fail "only one folder at a time"; folder="$1" ;;
  esac
  shift
done
[ -n "$folder" ] || { usage; exit 1; }
[ -d "$folder" ] || fail "$folder is not a folder"
folder="${folder%/}"
command -v zip >/dev/null || fail "the zip tool is missing"

base="$(basename "$(cd "$folder" && pwd)")"
[ -n "$out" ] || out="$(dirname "$folder")/$base.n4mplugin"
case "$out" in *.n4mplugin) ;; *) fail "the output file must end in .n4mplugin" ;; esac

# Checks the folder and sets $id. Returns 1 (after saying why) if it cannot be packed.
check() {
  local problems=0 manifest="$folder/plugin.json" size count total main api
  [ -f "$manifest" ] || { echo "pack-plugin: $folder has no plugin.json" >&2; return 1; }
  size=$(stat -f %z "$manifest")
  [ "$size" -le "$MAX_MANIFEST" ] || { echo "pack-plugin: plugin.json is $((size / 1024)) KB; the limit is $((MAX_MANIFEST / 1024)) KB" >&2; problems=1; }
  plutil -convert xml1 -o /dev/null "$manifest" >/dev/null 2>&1 || { echo "pack-plugin: plugin.json is not valid JSON" >&2; return 1; }
  id="$(plutil -extract id raw -o - "$manifest" 2>/dev/null || true)"
  if [ -z "$id" ] || ! printf '%s' "$id" | grep -Eq '^[a-z0-9]([a-z0-9.-]{0,98}[a-z0-9])?$' || printf '%s' "$id" | grep -q '\.\.'; then
    echo "pack-plugin: \"id\" must be 1 to 100 lowercase letters, digits, dots or dashes (for example com.you.my-plugin)" >&2; problems=1
  fi
  for key in name version; do
    plutil -extract "$key" raw -o - "$manifest" >/dev/null 2>&1 || { echo "pack-plugin: plugin.json has no \"$key\"" >&2; problems=1; }
  done
  api="$(plutil -extract apiVersion raw -o - "$manifest" 2>/dev/null || true)"
  [ "$api" = "1" ] || { echo "pack-plugin: \"apiVersion\" must be 1 (this build of the app supports API 1)" >&2; problems=1; }
  main="$(plutil -extract main raw -o - "$manifest" 2>/dev/null || true)"
  if [ -n "$main" ]; then
    case "$main" in /*|*..*|*\\*) echo "pack-plugin: \"main\" must be a path inside the folder" >&2; problems=1 ;; esac
    [ -f "$folder/$main" ] || { echo "pack-plugin: \"main\" names $main, which is not in the folder" >&2; problems=1; }
  fi
  if find "$folder" -type l ! -path '*/.*' | grep -q .; then
    echo "pack-plugin: the folder contains symbolic links, which a plugin may not use" >&2; problems=1
  fi
  count=$(find "$folder" -type f ! -path '*/.*' ! -name '.*' | wc -l | tr -d ' ')
  total=$(find "$folder" -type f ! -path '*/.*' ! -name '.*' -exec stat -f %z {} + | awk '{s+=$1} END{print s+0}')
  [ "$count" -le "$MAX_FILES" ] || { echo "pack-plugin: $count files; the limit is $MAX_FILES" >&2; problems=1; }
  [ "$total" -le "$MAX_TOTAL" ] || { echo "pack-plugin: $((total / 1024 / 1024)) MB in all; the limit is $((MAX_TOTAL / 1024 / 1024)) MB" >&2; problems=1; }
  [ "$problems" -eq 0 ]
}

# Writes the zip beside its destination first, then moves it into place, so nothing ever sees a half-written file.
pack_to() {
  local dest="$1" tmp
  mkdir -p "$(dirname "$dest")"
  dest="$(cd "$(dirname "$dest")" && pwd)/$(basename "$dest")"   # absolute: zip runs from inside the plugin folder
  tmp="$(mktemp "$(dirname "$dest")/.pack-plugin.XXXXXX")"
  rm -f "$tmp"
  tmp="$tmp.zip"
  ( cd "$folder" && zip -qrX "$tmp" . -x '.*' -x '*/.*' -x '__MACOSX/*' ) || { rm -f "$tmp"; return 1; }
  mv -f "$tmp" "$dest"
}

# The app reads plugins from folders named by id; the copy is staged first and swapped in with a rename.
install_to() {
  local target="$PLUGINS_DIR/$id" stage
  mkdir -p "$PLUGINS_DIR"
  stage="$(mktemp -d "$PLUGINS_DIR/.pack-plugin.XXXXXX")"
  rsync -a --exclude '.*' "$folder/" "$stage/" || { rm -rf "$stage"; return 1; }
  rm -rf "$target.old"
  [ -d "$target" ] && mv "$target" "$target.old"
  mv "$stage" "$target"
  rm -rf "$target.old"
}

build() {
  check || return 1
  pack_to "$out" || return 1
  echo "pack-plugin: wrote $out ($(( $(stat -f %z "$out") / 1024 )) KB)"
  if [ "$install" -eq 1 ]; then
    install_to || return 1
    echo "pack-plugin: installed $PLUGINS_DIR/$id"
  fi
}

if [ "$watch" -eq 0 ]; then build; exit $?; fi

# Watch mode: a failed check is reported and the loop carries on, so fixing the problem is enough.
signature() { find "$folder" -type f ! -path '*/.*' -exec stat -f '%N %m %z' {} + 2>/dev/null | sort | shasum | cut -d' ' -f1; }
echo "pack-plugin: watching $folder (Ctrl-C to stop)"
last=""
while true; do
  now="$(signature)"
  if [ "$now" != "$last" ]; then
    last="$now"
    build || echo "pack-plugin: not updated; fix the above and save again" >&2
  fi
  sleep 0.5
done

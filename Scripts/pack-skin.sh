#!/bin/bash
# Turns a folder of skin files into a Notepad4Mac skin (.npsz), checking it against the app's limits first.
#
#   Scripts/pack-skin.sh MySkin/                  makes MySkin.npsz next to the folder
#   Scripts/pack-skin.sh MySkin/ -o out/Fancy.npsz
#   Scripts/pack-skin.sh MySkin/ --install        also puts it in the skins folder, so the app lists it
#   Scripts/pack-skin.sh MySkin/ --watch          installs it, then again every time a file in the folder changes;
#                                                 with the skin chosen in the app, open windows update when you save
#
# See docs/making-skins.md for what goes in the folder. Needs only tools that ship with macOS (zip, sips).
set -euo pipefail

SKINS_DIR="${NOTEPAD_SKINS_DIR:-$HOME/Library/Application Support/Notepad4Mac/Skins}"
MAX_ENTRIES=256
MAX_FILE=$((8 * 1024 * 1024))
MAX_TOTAL=$((32 * 1024 * 1024))
MAX_ART=512
MAX_BITMAP=2048
KNOWN="notepad.txt pledit.txt pledit.bmp titlebar.bmp npmenu.bmp npstatus.bmp main.bmp eqmain.bmp
art-top-left.png art-top-right.png art-bottom-left.png art-bottom-right.png art-center.png
art-top-left.bmp art-top-right.bmp art-bottom-left.bmp art-bottom-right.bmp art-center.bmp"

usage() { sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; }
fail() { echo "pack-skin: $*" >&2; exit 1; }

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
[ -n "$out" ] || out="$(dirname "$folder")/$base.npsz"
case "$out" in *.npsz) ;; *) fail "the output file must end in .npsz" ;; esac

is_known() {
  local lower; lower="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  for k in $KNOWN; do [ "$k" = "$lower" ] && return 0; done
  return 1
}

# Prints "width height" of an image, or nothing if it cannot be read.
dimensions() { sips -g pixelWidth -g pixelHeight "$1" 2>/dev/null | awk '/pixelWidth/{w=$2} /pixelHeight/{h=$2} END{if (w && h) print w, h}'; }

# Checks the folder and fills $files with the names to pack. Returns 1 (after saying why) if it cannot be packed.
check() {
  files=() ; local problems=0 count=0 total=0 name size w h limit
  for path in "$folder"/*; do
    [ -e "$path" ] || continue
    name="$(basename "$path")"
    if [ -d "$path" ]; then echo "pack-skin: skipping folder $name/ (files must sit directly in the skin folder)" >&2; continue; fi
    if ! is_known "$name"; then echo "pack-skin: skipping $name (not a file a skin uses)" >&2; continue; fi
    size=$(stat -f %z "$path")
    if [ "$size" -gt "$MAX_FILE" ]; then echo "pack-skin: $name is $((size / 1024)) KB; the limit is $((MAX_FILE / 1024 / 1024)) MB per file" >&2; problems=1; fi
    case "$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')" in
      art-*) limit=$MAX_ART ;;
      *.bmp) limit=$MAX_BITMAP ;;
      *) limit=0 ;;
    esac
    if [ "$limit" -gt 0 ]; then
      read -r w h <<<"$(dimensions "$path")" || true
      if [ -z "${w:-}" ]; then echo "pack-skin: $name is not a readable image" >&2; problems=1
      elif [ "$w" -gt "$limit" ] || [ "$h" -gt "$limit" ]; then echo "pack-skin: $name is ${w}x${h}; the limit is ${limit}x${limit}" >&2; problems=1; fi
    fi
    count=$((count + 1)); total=$((total + size)); files+=("$name")
  done
  [ "$count" -gt 0 ] || { echo "pack-skin: no skin files in $folder (see docs/making-skins.md)" >&2; return 1; }
  [ "$count" -le "$MAX_ENTRIES" ] || { echo "pack-skin: $count files; the limit is $MAX_ENTRIES" >&2; problems=1; }
  [ "$total" -le "$MAX_TOTAL" ] || { echo "pack-skin: $((total / 1024 / 1024)) MB in all; the limit is $((MAX_TOTAL / 1024 / 1024)) MB" >&2; problems=1; }
  [ "$problems" -eq 0 ]
}

# Writes the zip next to its destination first, then moves it into place, so the app never sees a half-written file.
pack_to() {
  local dest="$1" tmp
  mkdir -p "$(dirname "$dest")"
  dest="$(cd "$(dirname "$dest")" && pwd)/$(basename "$dest")"   # absolute: zip runs from inside the skin folder
  tmp="$(mktemp "$(dirname "$dest")/.pack-skin.XXXXXX")"
  rm -f "$tmp"
  tmp="$tmp.zip"
  ( cd "$folder" && zip -qX -D "$tmp" "${files[@]}" ) || { rm -f "$tmp"; return 1; }
  mv -f "$tmp" "$dest"
}

build() {
  check || return 1
  pack_to "$out" || return 1
  echo "pack-skin: wrote $out (${#files[@]} files, $(( $(stat -f %z "$out") / 1024 )) KB)"
  if [ "$install" -eq 1 ]; then
    pack_to "$SKINS_DIR/$(basename "$out")" || return 1
    echo "pack-skin: installed $SKINS_DIR/$(basename "$out")"
  fi
}

if [ "$watch" -eq 0 ]; then build; exit $?; fi

# Watch mode: a failed check is reported and the loop carries on, so fixing the problem is enough.
signature() { find "$folder" -maxdepth 1 -type f ! -name '.*' -exec stat -f '%N %m %z' {} + 2>/dev/null | sort | shasum | cut -d' ' -f1; }
echo "pack-skin: watching $folder (Ctrl-C to stop)"
last=""
while true; do
  now="$(signature)"
  if [ "$now" != "$last" ]; then
    last="$now"
    build || echo "pack-skin: not updated; fix the above and save again" >&2
  fi
  sleep 0.5
done

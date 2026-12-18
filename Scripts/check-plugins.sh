#!/bin/bash
# Launches the debug build with throwaway plugins and checks what the app reports about them (see DebugHooks.swift).
#   good plugin   -> On
#   broken plugin -> Invalid
#   looping plugin-> switched off, the app still exits normally
#   no plugins    -> no JavaScript engine is created
set -euo pipefail
cd "$(dirname "$0")/.."
swift build >/dev/null
BIN="$(swift build --show-bin-path)/Notepad4Mac"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/plugins/hello" "$WORK/plugins/looper" "$WORK/plugins/broken" "$WORK/empty"
cat > "$WORK/plugins/hello/plugin.json" <<'JSON'
{"id":"dev.example.hello","name":"Hello","version":"1.0.0","apiVersion":1,"main":"main.js",
 "contributes":{"commands":[{"id":"hello.say","title":"Say Hello"}],
   "keybindings":[{"command":"hello.say","key":"cmd+shift+h"}],
   "menus":{"Plugins":[{"command":"hello.say"}]},
   "statusItems":[{"id":"hello.s","align":"right"}]}}
JSON
cat > "$WORK/plugins/hello/main.js" <<'JS'
n4m.commands.register('hello.say', function () { n4m.ui.toast('Hello from a plugin'); });
n4m.ui.statusItem('hello.s', { text: 'Hello plugin' });
JS
cat > "$WORK/plugins/looper/plugin.json" <<'JSON'
{"id":"dev.example.looper","name":"Looper","version":"1.0.0","apiVersion":1,"main":"main.js"}
JSON
echo 'while (true) {}' > "$WORK/plugins/looper/main.js"
echo '{nope' > "$WORK/plugins/broken/plugin.json"

run() {   # run <plugins dir> <enabled ids> <report file> [snapshot png]
  local extra=()
  [ -n "${4:-}" ] && extra=(NOTEPAD_SNAPSHOT="$4" NOTEPAD_SNAPSHOTDELAY=1.5)
  env NOTEPAD_PLUGINSDIR="$1" NOTEPAD_PLUGINS="$2" NOTEPAD_PLUGINLIMIT=0.1 NOTEPAD_NOSESSION=1 \
    NOTEPAD_RECOVERYDIR="$WORK/recovery" NOTEPAD_PLUGINREPORT="$3" NOTEPAD_PLUGINREPORTDELAY=2 NOTEPAD_EXIT_AFTER_REPORT=1 \
    ${extra[@]+"${extra[@]}"} "$BIN"
}

fail() { echo "FAIL: $1"; cat "$2"; exit 1; }

run "$WORK/plugins" "dev.example.hello,dev.example.looper" "$WORK/report.txt" "${SNAPSHOT:-}"
grep -q '^dev.example.hello | On$' "$WORK/report.txt" || fail "hello should be On" "$WORK/report.txt"
grep -q '^dev.example.looper | Switched off' "$WORK/report.txt" || fail "looper should be switched off" "$WORK/report.txt"
grep -q '^broken | Invalid' "$WORK/report.txt" || fail "broken should be invalid" "$WORK/report.txt"
grep -q '^engines=2$' "$WORK/report.txt" || fail "two engines expected (hello and looper)" "$WORK/report.txt"

run "$WORK/plugins" "" "$WORK/off.txt"
grep -q '^dev.example.hello | Off$' "$WORK/off.txt" || fail "hello should be Off when not enabled" "$WORK/off.txt"
grep -q '^engines=0$' "$WORK/off.txt" || fail "no engine should exist with every plugin off" "$WORK/off.txt"

run "$WORK/empty" "" "$WORK/none.txt"
grep -q '^engines=0$' "$WORK/none.txt" || fail "no engine with no plugins" "$WORK/none.txt"
echo "check-plugins: ok"

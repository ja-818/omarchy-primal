#!/bin/bash
# Tests for bin/primal: the layout cycle, key names, and sync (in a sandbox). Touches nothing of yours.
#   bash tests/cli_test.sh
set -u
tool="$(dirname "$0")/../bin/primal"
fail=0 count=0
check() {
  count=$((count + 1))
  local got
  got=$("$tool" "${@:2}")
  if [[ $got != "$1" ]]; then
    echo "FAIL: primal ${*:2} -> '$got', expected '$1'"
    fail=$((fail + 1))
  fi
}

check scrolling next-mode dwindle
check floating next-mode scrolling
check primal next-mode floating
check dwindle next-mode primal
check primal next-mode dwindle back
check floating next-mode primal back
check scrolling next-mode floating back
check dwindle next-mode scrolling back
check dwindle next-mode something-else

check "SHIFT+SUPER+K" key-id "SUPER + SHIFT + K"
check "SHIFT+SUPER+K" key-id "shift+super+k"
check "ALT+CTRL+DELETE" key-id "CONTROL + ALT + Delete"
check "MOD3+SHIFT+RETURN" key-id "MOD3 + SHIFT + Return"

# sync, in a sandbox: its own config, state and runtime folders, and a hyprctl that only takes notes.
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/bin" "$sandbox/config/omarchy" "$sandbox/run/primal"
printf '#!/bin/sh\necho "$*" >>"%s/hyprctl.log"\n' "$sandbox" >"$sandbox/bin/hyprctl"
chmod +x "$sandbox/bin/hyprctl"
sync_case() { # expected-reloads marker shell.json-after-seconds description
  count=$((count + 1))
  rm -f "$sandbox/hyprctl.log" "$sandbox/config/omarchy/shell.json"
  if [[ $2 == none ]]; then rm -f "$sandbox/run/primal/loaded"; else echo "$2" >"$sandbox/run/primal/loaded"; fi
  echo '{"bar":{"layout":{"left":[]}}}' >"$sandbox/config/omarchy/shell.json"
  (sleep "$3" && echo '{"bar":{"layout":{"left":[{"id":"ja818.primal"}]}}}' >"$sandbox/config/omarchy/shell.json") &
  PATH="$sandbox/bin:$PATH" XDG_CONFIG_HOME="$sandbox/config" XDG_RUNTIME_DIR="$sandbox/run" \
    HYPRLAND_INSTANCE_SIGNATURE=test "$tool" sync
  wait
  local got
  got=$(grep -c '^reload' "$sandbox/hyprctl.log" 2>/dev/null)
  if [[ ${got:-0} != "$1" ]]; then
    echo "FAIL: sync, $4: ${got:-0} reloads, expected $1"
    fail=$((fail + 1))
  fi
}
sync_case 1 off 0.5 "the plugin is turned on and shell.json is saved a moment later"
sync_case 0 on 0 "Primal is already on"
sync_case 0 none 0 "Primal isn't in the Hyprland config"

echo "$count tests, $fail failed"
(( fail == 0 ))

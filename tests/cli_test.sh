#!/bin/bash
# Tests for bin/primal's pure parts (the layout cycle, key names). Touches nothing.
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

echo "$count tests, $fail failed"
(( fail == 0 ))

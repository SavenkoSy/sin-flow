#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

options '{"coordinator":"on","front_max_live":0}'

reset
runrun
workerok
mk front-m
addu front-m u1 -
addu front-m u2 -
co open front-m u1 >/dev/null
run co close front-m u1
eq "case 18: a live unit is refused" "$rc" 1
has "case 18: the hint" "$out" "--stop"
eq "case 18: still live" "$(cellof front-m u1 state)" live
sets front-m u2 state merged handle term_u2 dispatch ctx_u2
clear
run co close front-m u2
eq "case 18: a merged unit closes" "$rc" 0
eq "case 18: release" "$(count 'orchestration worker-release --dispatch ctx_u2 --json')" 1
eq "case 18: terminal close" "$(count 'orca terminal close --terminal term_u2 --tab --json')" 1
eq "case 18: closed" "$(cellof front-m u2 state)" closed
addu front-m u3 -
sets front-m u3 state merged handle term_u3
printf '{"ok":false,"error":{"code":"runtime_error","message":"tab_not_found"}}' > "$FAKE/terminal-close.json"
echo 1 > "$FAKE/terminal-close.rc"
run co close front-m u3
eq "case 18: a tab that is gone still closes the unit" "$(cellof front-m u3 state)" closed
printf '{"ok":false,"error":{"code":"terminal_handle_stale","message":"the handle is old"}}' > "$FAKE/terminal-close.json"
sets front-m u3 state merged
run co close front-m u3
eq "case 18: a stale handle counts as a closed tab" "$rc:$(cellof front-m u3 state)" 0:closed
printf '{"ok":false,"error":{"code":"runtime_error","message":"busy"}}' > "$FAKE/terminal-close.json"
sets front-m u3 state merged
run co close front-m u3
eq "case 18: another close error exits 4" "$rc" 4
eq "case 18: and keeps the state" "$(cellof front-m u3 state)" merged
case_done

ctrl_c=$'\x03'
busy='{"ok":true,"result":{"terminals":[{"handle":"term_u1","agentIdentity":"claude"}]}}'
quit='{"ok":true,"result":{"terminals":[{"handle":"term_u1","agentIdentity":null}]}}'

reset
runrun
mk front-st
addu front-st u1 -
sets front-st u1 state live handle term_u1 dispatch ctx_u1
printf '%s' "$busy" > "$FAKE/terminal-list.1.json"
printf '%s' "$busy" > "$FAKE/terminal-list.2.json"
printf '%s' "$quit" > "$FAKE/terminal-list.json"
clear
run co close front-st u1 --stop
eq "case 42: exit 0" "$rc" 0
eq "case 42: two Ctrl-C to the tab of the unit" "$(count "orca terminal send --terminal term_u1 --text $ctrl_c --json")" 2
eq "case 42: no other send" "$(count 'orca terminal send')" 2
last_send=$(grep -nF 'orca terminal send' "$CALLS" | tail -1 | cut -d: -f1)
release_line=$(line_of 'orchestration worker-release --dispatch ctx_u1')
close_line=$(line_of 'orca terminal close --terminal term_u1 --tab')
[ -n "$release_line" ] && [ -n "$close_line" ] || fail "case 42: a call is missing: $(cat "$CALLS")"
[ "$last_send" -lt "$release_line" ] && [ "$release_line" -lt "$close_line" ] || fail "case 42: the order is $last_send $release_line $close_line"
eq "case 42: closed" "$(cellof front-st u1 state)" closed
case_done

reset
runrun
mk front-busy
addu front-busy u1 -
sets front-busy u1 state live handle term_u1 dispatch ctx_u1
printf '%s' "$busy" > "$FAKE/terminal-list.json"
clear
rc=0
err=$(co close front-busy u1 --stop 2>&1 >/dev/null) || rc=$?
eq "case 43: exit 0" "$rc" 0
eq "case 43: the send calls stop at the bound" "$(count 'orca terminal send')" 3
has "case 43: the warning names the tab" "$err" "term_u1"
eq "case 43: one warning line" "$(wc -l <<<"$err" | tr -d ' ')" 1
eq "case 43: the tab is closed" "$(count 'orca terminal close --terminal term_u1 --tab --json')" 1
eq "case 43: closed" "$(cellof front-busy u1 state)" closed
case_done

reset
runrun
mk front-keep
addu front-keep u1 -
sets front-keep u1 state live handle term_u1
printf '%s' "$busy" > "$FAKE/terminal-list.json"
clear
run co close front-keep u1
eq "case 44: a live unit without --stop is refused" "$rc" 1
eq "case 44: no key goes to the tab" "$(count 'orca terminal send')" 0
eq "case 44: no orca call" "$(wc -c < "$CALLS" | tr -d ' ')" 0
case_done

live() { reset; runrun; mk "$1"; addu "$1" u1 -; sets "$1" u1 state live handle term_u1 dispatch ctx_u1; clear; }
closed_as_today() {
  eq "$1: exit 0" "$rc" 0
  eq "$1: the tab is closed" "$(count 'orca terminal close --terminal term_u1 --tab --json')" 1
  eq "$1: closed" "$(cellof "$2" u1 state)" closed
}

live front-last
for n in 1 2 3; do printf '%s' "$busy" > "$FAKE/terminal-list.$n.json"; done
printf '%s' "$quit" > "$FAKE/terminal-list.json"
rc=0
err=$(co close front-last u1 --stop 2>&1 >/dev/null) || rc=$?
closed_as_today "case 45" front-last
eq "case 45: a send for each try" "$(count 'orca terminal send')" 3
eq "case 45: an agent that leaves on the last Ctrl-C gives no warning" "$err" ""
case_done

live front-nosend
printf '%s' "$busy" > "$FAKE/terminal-list.1.json"
printf '%s' "$busy" > "$FAKE/terminal-list.2.json"
printf '%s' "$quit" > "$FAKE/terminal-list.json"
echo 1 > "$FAKE/terminal-send.rc"
run co close front-nosend u1 --stop
closed_as_today "case 46" front-nosend
eq "case 46: a failed send does not stop the tries" "$(count 'orca terminal send')" 2
case_done

live front-nolist
printf '%s' "$busy" > "$FAKE/terminal-list.json"
echo 1 > "$FAKE/terminal-list.rc"
rc=0
err=$(co close front-nolist u1 --stop 2>&1 >/dev/null) || rc=$?
closed_as_today "case 47" front-nolist
eq "case 47: no send after a failed list" "$(count 'orca terminal send')" 0
eq "case 47: a failed list is tried again up to the bound" "$(count 'orca terminal list')" 4
has "case 47: the warning names the tab" "$err" "term_u1"
eq "case 47: one warning line" "$(wc -l <<<"$err" | tr -d ' ')" 1
case_done

live front-relist
printf '{"ok":false,"error":{"code":"runtime_error","message":"busy"}}' > "$FAKE/terminal-list.1.json"
printf '%s' "$busy" > "$FAKE/terminal-list.2.json"
printf '%s' "$quit" > "$FAKE/terminal-list.json"
rc=0
err=$(co close front-relist u1 --stop 2>&1 >/dev/null) || rc=$?
closed_as_today "case 51" front-relist
eq "case 51: a busy agent after a failed list gets a Ctrl-C" "$(count "orca terminal send --terminal term_u1 --text $ctrl_c --json")" 1
eq "case 51: no warning when the agent leaves" "$err" ""
case_done

n=52
for bad in '' 'not json'; do
  live "front-bad$n"
  printf '%s' "$bad" > "$FAKE/terminal-list.1.json"
  printf '%s' "$busy" > "$FAKE/terminal-list.2.json"
  printf '%s' "$quit" > "$FAKE/terminal-list.json"
  rc=0
  err=$(co close "front-bad$n" u1 --stop 2>&1 >/dev/null) || rc=$?
  closed_as_today "case $n" "front-bad$n"
  eq "case $n: a busy agent after the list [$bad] gets a Ctrl-C" "$(count "orca terminal send --terminal term_u1 --text $ctrl_c --json")" 1
  eq "case $n: no warning when the agent leaves" "$err" ""
  case_done

  live "front-stuck$n"
  printf '%s' "$bad" > "$FAKE/terminal-list.json"
  rc=0
  err=$(co close "front-stuck$n" u1 --stop 2>&1 >/dev/null) || rc=$?
  closed_as_today "case $n, list stays [$bad]" "front-stuck$n"
  eq "case $n: no send while the list is [$bad]" "$(count 'orca terminal send')" 0
  has "case $n: the warning names the tab, list [$bad]" "$err" "term_u1"
  eq "case $n: one warning line, list [$bad]" "$(wc -l <<<"$err" | tr -d ' ')" 1
  case_done
  n=$((n + 1))
done

live front-gone
printf '{"ok":true,"result":{"terminals":[{"handle":"term_other","agentIdentity":"claude"}]}}' > "$FAKE/terminal-list.json"
run co close front-gone u1 --stop
closed_as_today "case 48" front-gone
eq "case 48: no send to a handle that the list does not have" "$(count 'orca terminal send')" 0
case_done

live front-notab
sets front-notab u1 handle -
clear
run co close front-notab u1 --stop
eq "case 49: exit 0" "$rc" 0
eq "case 49: a unit with no tab reads no tab list" "$(count 'orca terminal list')" 0
eq "case 49: closed" "$(cellof front-notab u1 state)" closed
case_done

live front-bound
printf '%s' "$busy" > "$FAKE/terminal-list.json"
run env -u FLOW_FRONT_STOP_TRIES ORCA_TERMINAL_HANDLE=term_coord sin-flow-front close front-bound u1 --stop
closed_as_today "case 50" front-bound
eq "case 50: the default bound is 20 tries" "$(count 'orca terminal send')" 20
case_done

reset
eq "case 14: no consuming check in any call of the suite" "$(grep -c 'orchestration check' "$ALL" || true)" 0
case_done

echo "front-close: $cases cases ok"

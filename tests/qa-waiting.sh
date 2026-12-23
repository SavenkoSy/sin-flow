#!/usr/bin/env bash
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export FLOW_HOME="$scratch/flow"
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

run() {
  out=$("$root/bin/sin-flow-qa" "$@" 2>&1)
  rc=$?
}

row() { local IFS=$'\t'; printf '%s\n' "$*"; }

list="$FLOW_HOME/work/demo/qa-waiting.tsv"
run waiting demo
expect_eq "waiting with no file rc" 0 "$rc"
expect_eq "waiting with no file" "" "$out"

run wait demo 7 abc1234 https://github.com/o/r/pull/7
expect_eq "wait rc" 0 "$rc"
expect_eq "wait prints nothing" "" "$out"
run wait demo 8 bcd2345 https://github.com/o/r/pull/8
run waiting demo
expect_eq "waiting prints each row" "$(row 7 abc1234 https://github.com/o/r/pull/7 "$(date +%F)"; row 8 bcd2345 https://github.com/o/r/pull/8 "$(date +%F)")" "$out"

run wait demo 7 cde3456 https://github.com/o/r/pull/9
run waiting demo
expect_eq "wait with a known id replaces the row" "$(row 8 bcd2345 https://github.com/o/r/pull/8 "$(date +%F)"; row 7 cde3456 https://github.com/o/r/pull/9 "$(date +%F)")" "$out"

run done demo 77
expect_eq "done of an unknown id rc" 0 "$rc"
expect_eq "done of an unknown id keeps the rows" 2 "$(wc -l < "$list" | tr -d ' ')"

run done demo 8
expect_eq "done rc" 0 "$rc"
run waiting demo
expect_eq "done removes the row" "$(row 7 cde3456 https://github.com/o/r/pull/9 "$(date +%F)")" "$out"

run done demo 7
run waiting demo
expect_eq "waiting after the last done" "" "$out"
run done demo 7
expect_eq "done with no list rc" 0 "$rc"

run wait demo "7 8" abc1234 https://github.com/o/r/pull/7
expect_eq "wait with a space in the id rc" 2 "$rc"
run wait demo 7 abc1234
expect_eq "wait with three values rc" 2 "$rc"

run wait demo 9 def4567 https://github.com/o/r/pull/9
run hold demo 9
expect_eq "first hold rc" 0 "$rc"
expect_eq "first hold" "held: 9, blocked in 1 of 3 rounds" "$out"
run waiting demo
expect_eq "hold counts the round in a fifth column" "$(row 9 def4567 https://github.com/o/r/pull/9 "$(date +%F)" 1)" "$out"
run hold demo 9
expect_eq "second hold" "held: 9, blocked in 2 of 3 rounds" "$out"
run hold demo 9
expect_eq "third hold rc" 1 "$rc"
expect_eq "third hold" "removed: 9, blocked in 3 rounds" "$out"
run waiting demo
expect_eq "the third hold removes the row" "" "$out"
run hold demo 9
expect_eq "hold of an id not in the list rc" 2 "$rc"
run wait demo 9 def4567 https://github.com/o/r/pull/9
run hold demo 9
run wait demo 9 efa5678 https://github.com/o/r/pull/10
run hold demo 9
expect_eq "a new wait starts the count again" "held: 9, blocked in 1 of 3 rounds" "$out"
run done demo 9

echo "qa-waiting: $cases cases passed"

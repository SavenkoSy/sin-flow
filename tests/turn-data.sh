#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
turn="$root/bin/sin-flow-turn"
scratch=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
unset FLOW_GATE_TURN FLOW_TURN_SLOTS FLOW_TURN_WAIT FLOW_TURN_IDLE CLAUDE_CODE_DISABLE_BACKGROUND_TASKS
export FLOW_HOME="$scratch/home"
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
eq() { cases=$((cases + 1)); [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"; }
until_true() { local _; for _ in $(seq 1 100); do "$@" && return 0; sleep 0.1; done; return 1; }
rows() { [ -f "$FLOW_HOME/turn.log" ] && tail -n +2 "$FLOW_HOME/turn.log" | wc -l | tr -d ' ' || echo 0; }
rows_are() { [ "$(rows)" = "$1" ]; }

mkdir -p "$FLOW_HOME" "$scratch/repo/.git"
cd "$scratch/repo"

rc=0; out=$("$turn" 2>&1) || rc=$?
eq "no command" "2 usage: sin-flow-turn <command> [argument...]" "$rc $out"
mkdir -p "$scratch/no-perl"
eq "a machine with no perl runs the command" "a b" "$(PATH="$scratch/no-perl" /bin/bash "$turn" /bin/echo "a b" 2>&1)"

command -v perl >/dev/null || { echo "turn-data: $cases cases ok, no perl"; exit 0; }

rc=0; out=$(echo text | "$turn" bash -c 'cat; echo "$1"; exit 7' - "one two") || rc=$?
eq "the input, the arguments and the exit code stay" "7 text one two" "$rc $(paste -sd ' ' - <<<"$out")"
until_true rows_are 1 || fail "a job writes one row, got $(rows)"
eq "the row names the repo and the kind" "repo data job" "$(tail -1 "$FLOW_HOME/turn.log" | cut -f4,5 | tr '\t' ' ')"

job='echo in >> "$1"; sleep 1.5; echo out >> "$1"'
export FLOW_TURN_SLOTS=1
"$turn" bash -c "$job" - "$scratch/order" 2>"$scratch/err" & "$turn" bash -c "$job" - "$scratch/order" 2>>"$scratch/err" & wait
eq "one slot: two jobs run one after the other" "in out in out" "$(paste -sd ' ' - <"$scratch/order")"
eq "the job that waits says so" 1 "$(grep -c 'this data job waits for a slot' "$scratch/err")"
until_true rows_are 3 || fail "each job writes one row, got $(rows)"

rm -f "$scratch/order"
export FLOW_TURN_SLOTS=0
"$turn" bash -c "$job" - "$scratch/order" & "$turn" bash -c "$job" - "$scratch/order" & wait
eq "no slots: nothing waits" "in in out out" "$(paste -sd ' ' - <"$scratch/order")"

echo "turn-data: $cases cases ok"

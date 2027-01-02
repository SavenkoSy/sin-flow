#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'jobs -p | xargs kill 2>/dev/null || true; pkill -f "^sleep 98[789]\.$$\$" || true; rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
gate="$root/bin/sin-flow-gate"
work="$scratch/work"
export FLOW_HOME="$scratch/home"
unset FLOW_GATE_TURN FLOW_TURN_WAIT FLOW_TURN_IDLE NODE_OPTIONS RUBYOPT CLAUDE_CODE_DISABLE_BACKGROUND_TASKS
export FLOW_TURN_SLOTS=1
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

mkdir -p "$work" "$scratch/repo"
cd "$scratch/repo"
git init -q -b main
git commit -q --allow-empty -m base

one="$scratch/turn-one" two="$scratch/turn-two" order="$scratch/turn-order"
mkdir -p "$one" "$two"
echo "echo one-in >> $order; sleep 3; echo one-out >> $order; echo '3 examples, 0 failures'" > "$one/slow.commands"
echo "echo two-in >> $order; echo two-out >> $order; echo '3 examples, 0 failures'" > "$two/fast.commands"
bash "$gate" run "$one/gate.log" "$one/slow.commands" >"$one/out" &
first=$!
expect_eq "a live gate of the same folder refuses a second" "4" "$(sleep 1; bash "$gate" run "$one/gate-second.log" "$two/fast.commands" >/dev/null; echo $?)"
for _ in $(seq 1 40); do [ -s "$order" ] && break; sleep 0.1; done
expect_eq "a gate of another folder waits and ends green" "green" "$(bash "$gate" run "$two/gate.log" "$two/fast.commands")"
wait "$first"
expect_eq "the first gate ends green" "green" "$(cat "$one/out")"
expect_eq "two gates run one after the other" "one-in one-out two-in two-out" "$(paste -sd ' ' - <"$order")"
expect_eq "the log says that the gate waits" "1" "$(grep -c '^sin-flow: this gate waits for a slot (gate of repo since [0-9:]*, pid [0-9]*). In a Bash call, use run_in_background\.' "$two/gate.log")"
expect_eq "the seconds leave out the wait" "1" "$(sed -n 's/^=== secs \([0-9]*\) ===$/\1/p' "$two/gate.log" | awk '{print ($1 <= 1)}')"
git clone -q "$scratch/repo" "$scratch/clone" 2>/dev/null
mkdir -p "$scratch/fast"
printf '#!/bin/sh\nexit 0\n' > "$scratch/fast/sleep"
chmod +x "$scratch/fast/sleep"
echo "touch $scratch/held; while [ ! -e $scratch/release ]; do /bin/sleep 0.1; done; echo '1 passed'" > "$one/hold.commands"
bash "$gate" run "$one/gate-hold.log" "$one/hold.commands" >/dev/null &
first=$!
for _ in $(seq 1 100); do [ -e "$scratch/held" ] && break; sleep 0.1; done
(cd "$scratch/clone" && exec bash "$gate" run "$two/gate-queued.log" "$two/fast.commands" >/dev/null) &
second=$!
for _ in $(seq 1 100); do grep -q 'waits for a slot' "$two/gate-queued.log" 2>/dev/null && break; sleep 0.1; done
expect_eq "a gate writes its log before its turn" "1 0" "$(grep -c '^commands:' "$two/gate-queued.log") $(grep -c '^=== exit' "$two/gate-queued.log")"
expect_eq "the wait for a gate in the queue is no error" $'running\n4' "$(rc=0; PATH="$scratch/fast:$PATH" bash "$gate" wait "$two/gate-queued.log" || rc=$?; echo "$rc")"
touch "$scratch/release"
wait "$first" "$second"
expect_eq "the gate of the queue ends green" "green" "$(bash "$gate" wait "$two/gate-queued.log")"
echo 'exit 7' > "$two/seven.commands"
expect_eq "the exit code of the command comes through" "red: exit 7 (exit 7)" "$(bash "$gate" run "$two/gate-7.log" "$two/seven.commands" || true)"
echo 'kill -9 $PPID' > "$two/dies.commands"
bash "$gate" run "$two/gate-dies.log" "$two/dies.commands" >/dev/null 2>&1 || true
expect_eq "a dead holder frees the turn" "green" "$(bash "$gate" run "$two/gate-after.log" "$two/fast.commands")"
echo "bash $gate run $one/inner.log $two/fast.commands; echo '3 examples, 0 failures'" > "$two/nested.commands"
expect_eq "a gate inside a gate does not wait for itself" "green" "$(bash "$gate" run "$two/gate-nested.log" "$two/nested.commands")"

if command -v perl >/dev/null; then
  until_true() { local _; for _ in $(seq 1 100); do "$@" && return 0; sleep 0.1; done; return 1; }
  has() { grep -qx "$1" "$order" 2>/dev/null; }
  lives() { [ -n "$(ps -axo command= | grep "^[s]leep $1")" ]; }
  gone() { ! lives "$1"; }
  rm -f "$order"
  printf '%s\n' "echo one-a >> $order; sleep 1; echo '1 passed'" "echo one-b >> $order; sleep 1; echo '1 passed'" "echo one-c >> $order; echo '1 passed'" > "$one/lines.commands"
  bash "$gate" run "$one/gate.log" "$one/lines.commands" >/dev/null &
  first=$!
  until_true has one-a
  bash "$gate" run "$two/gate.log" "$two/fast.commands" >/dev/null
  wait "$first"
  expect_eq "a gate of three lines takes one turn" "one-a one-b one-c two-in two-out" "$(paste -sd ' ' - <"$order")"

  mkdir -p "$scratch/tool"
  echo 'console.log(process.env.FLOW_GATE_TURN || "light")' > "$scratch/tool/tsc"
  if command -v node >/dev/null; then
    echo "NODE_OPTIONS='--require $root/bin/turn.cjs' node $scratch/tool/tsc --noEmit > $scratch/seen; echo '1 passed'" > "$two/inner.commands"
    expect_eq "a type check inside a gate shares its turn" "green gate" "$(bash "$gate" run "$two/gate-inner.log" "$two/inner.commands") $(cat "$scratch/seen")"
  fi

  rm -f "$order"
  echo "echo up >> $order; sleep 987.$$ & sleep 987.$$; echo never" > "$one/hang.commands"
  bash "$gate" run "$one/gate.log" "$one/hang.commands" >"$one/out" &
  first=$!
  until_true has up
  until_true lives 987.$$
  expect_eq "stop names the folder" "stopped: the gate of $one" "$(bash "$gate" stop "$one/gate.log")"
  got=0; wait "$first" || got=$?
  expect_eq "a stopped gate ends with 143" "143" "$got"
  expect_eq "a stopped gate leaves no process" "0" "$(until_true gone 987.$$; echo $?)"
  expect_eq "a stopped gate leaves no lock" "" "$(ls "$one"/gate.pid "$one"/gate.child 2>/dev/null)"
  expect_eq "wait reads a stopped gate as red" "red: stopped" "$(bash "$gate" wait "$one/gate.log" | cut -c1-12)"
  expect_eq "stop with no gate says so" "no gate runs in $one" "$(bash "$gate" stop "$one")"

  rm -f "$order"
  bash "$gate" run "$one/gate.log" "$one/hang.commands" >/dev/null &
  first=$!
  until_true has up
  until_true lives 987.$$
  kill "$first"; wait "$first" 2>/dev/null || true
  expect_eq "a plain kill of the gate ends its command" "0" "$(until_true gone 987.$$; echo $?)"

  rm -f "$order"
  bash "$gate" run "$one/gate.log" "$one/hang.commands" >/dev/null 2>&1 &
  first=$!
  until_true has up
  kill -9 "$first"; wait "$first" 2>/dev/null || true
  expect_eq "after kill -9 the command is an orphan" "0" "$(until_true lives 987.$$; echo $?)"
  expect_eq "wait says that the gate died" "$(printf 'red: the gate died before its end, run it again\n1')" "$(bash "$gate" wait "$one/gate.log" && echo 0 || echo 1)"
  expect_eq "stop also ends the orphan of a dead gate" "stopped: the gate of $one" "$(bash "$gate" stop "$one")"
  expect_eq "the orphan is gone" "0" "$(until_true gone 987.$$; echo $?)"

  echo "kill -9 \$PPID; sleep 989.$$; echo never" > "$one/early.commands"
  bash "$gate" run "$one/gate.log" "$one/early.commands" >/dev/null 2>&1 || true
  until_true lives 989.$$
  expect_eq "stop knows the command of a gate that died at its start" "stopped: the gate of $one 0" "$(bash "$gate" stop "$one") $(until_true gone 989.$$; echo $?)"

  rm -f "$order"
  echo "echo up >> $order; sleep 8; echo down >> $order; echo '1 passed'" > "$one/idle.commands"
  FLOW_TURN_IDLE=2 bash "$gate" run "$one/gate.log" "$one/idle.commands" >/dev/null &
  first=$!
  until_true has up
  bash "$gate" run "$two/gate.log" "$two/fast.commands" >/dev/null
  wait "$first"
  expect_eq "a gate that only waits gives its turn back" "up two-in two-out down" "$(paste -sd ' ' - <"$order")"

  rm -f "$order"
  bash "$gate" run "$one/gate.log" "$one/slow.commands" >/dev/null &
  first=$!
  until_true has one-in
  echo done > code.txt
  echo "grep -q done code.txt && echo canary >> $order && echo '1 passed'" > code.test.sh
  expect_eq "a canary runs" "CANARY reverted: red CANARY restored: green tests 1" "$(bash "$gate" canary "$work" turn main bash code.txt code.test.sh | sed 's/^CANARY base.*code.txt //')"
  wait "$first"
  expect_eq "a canary waits for its turn" "one-in one-out canary" "$(paste -sd ' ' - <"$order")"

  rm -f "$order"
  echo "[ -f code.txt ] && exit 0; echo reverted >> $order; sleep 988.$$" > code.test.sh
  bash "$gate" canary "$work" turn main bash code.txt code.test.sh >/dev/null &
  first=$!
  until_true has reverted
  until_true lives 988.$$
  kill "$first"; wait "$first" 2>/dev/null || true
  expect_eq "a stopped canary puts the code back and leaves no process" "done 0" "$(cat code.txt) $(until_true gone 988.$$; echo $?)"
  rm -f code.txt code.test.sh
fi

echo "ok: $cases cases"

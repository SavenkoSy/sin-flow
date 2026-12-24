#!/usr/bin/env bash
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
server="$root/bin/sin-flow-server"
scratch=$(mktemp -d)
work="$scratch/work"
mkdir -p "$work"
cases=0

clean() {
  local file
  for file in "$scratch"/*.pid; do [ ! -s "$file" ] || kill -KILL "$(cat "$file")" 2>/dev/null; done
  rm -rf "$scratch"
}
trap clean EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

wait_file() {
  local i
  for ((i = 0; i < 100; i++)); do [ ! -s "$1" ] || return 0; sleep 0.1; done
  fail "no file: $1"
}

live() {
  local stat
  stat=$(ps -o stat= -p "$1" 2>/dev/null)
  case "$stat" in ''|Z*) echo no ;; *) echo yes ;; esac
}

start() {
  "$server" run "$work" "$1" "$2" >/dev/null 2>&1 &
  disown
}

stop() { out=$(PATH="${stub:+$stub:}$PATH" "$server" stop "$work" 2>&1); rc=$?; }

export S="$scratch"

stop
expect_eq "no file rc" 0 "$rc"
expect_eq "no file" "no server" "$out"

start web 'echo $$ >"$S/web.pid"; echo "$PWD" >"$S/web.cwd"; sleep 300 & echo $! >"$S/child.pid"; wait'
wait_file "$scratch/child.pid"
expect_eq "run keeps the folder" "$PWD" "$(cat "$scratch/web.cwd")"
expect_eq "the file holds the pid of the command" "$(cat "$scratch/web.pid")" "$(cut -f1 "$work/web.server")"
expect_eq "the command leads its process group" "$(cat "$scratch/web.pid")" "$(ps -o pgid= -p "$(cat "$scratch/child.pid")" | tr -d ' ')"
again=$("$server" run "$work" web true 2>&1)
expect_eq "a second run with the same name rc" 2 $?
case "$again" in *"web runs already"*) ;; *) fail "a second run: got [$again]" ;; esac
stop
expect_eq "stop rc" 0 "$rc"
expect_eq "stop" "stopped: web, 2 processes" "$out"
expect_eq "the leader is dead" no "$(live "$(cat "$scratch/web.pid")")"
expect_eq "the child is dead" no "$(live "$(cat "$scratch/child.pid")")"
expect_eq "the file is gone" no "$([ -f "$work/web.server" ] && echo yes || echo no)"

start stubborn 'perl -e '\''$SIG{TERM} = "IGNORE"; open F, ">", "$ENV{S}/stubborn.pid"; print F $$; close F; sleep 1 while 1'\'' & wait'
wait_file "$scratch/stubborn.pid"
stop
expect_eq "a child that ignores TERM" "stopped: stubborn, 2 processes" "$out"
expect_eq "a child that ignores TERM is dead" no "$(live "$(cat "$scratch/stubborn.pid")")"

start far 'bash -c '\''perl -e "setpgrp(0, 0); exec @ARGV" sleep 300 & echo $! >"$S/far.pid"; wait'\'' & wait'
wait_file "$scratch/far.pid"
sleep 0.5
far=$(cat "$scratch/far.pid")
expect_eq "the grandchild has its own process group" "$far" "$(ps -o pgid= -p "$far" | tr -d ' ')"
stop
expect_eq "a grandchild in another process group" "stopped: far, 3 processes" "$out"
expect_eq "a grandchild in another process group is dead" no "$(live "$far")"

start orphan 'sleep 300 & echo $! >"$S/orphan.pid"; echo $$ >"$S/leader.pid"'
wait_file "$scratch/leader.pid"
sleep 0.5
expect_eq "the leader died first" no "$(live "$(cat "$scratch/leader.pid")")"
again=$("$server" run "$work" orphan true 2>&1)
expect_eq "a run beside the child of a dead leader rc" 2 $?
stop
expect_eq "a leader that died before the stop" "stopped: orphan, 1 processes" "$out"
expect_eq "the child of a dead leader is dead" no "$(live "$(cat "$scratch/orphan.pid")")"

sleep 300 &
echo $! >"$scratch/other.pid"
disown
printf '%s\tThu Jan 1 00:00:00 1970\n' "$(cat "$scratch/other.pid")" >"$work/other.server"
stop
expect_eq "a pid with another start time rc" 0 "$rc"
expect_eq "a pid with another start time" "gone: other" "$out"
expect_eq "the other program lives" yes "$(live "$(cat "$scratch/other.pid")")"
expect_eq "the file of the other program is gone" no "$([ -f "$work/other.server" ] && echo yes || echo no)"

stub="$scratch/bin"
mkdir -p "$stub"
printf '#!/usr/bin/env bash\ncase "$*" in *-axo*) echo "99999999 1 99999999 S Thu Jan 1 00:00:00 2026" ;; *) echo "Thu Jan 1 00:00:00 2026" ;; esac\n' >"$stub/ps"
chmod +x "$stub/ps"
printf '99999999\tThu Jan 1 00:00:00 2026\n' >"$work/stuck.server"
stop
expect_eq "a process that stays rc" 1 "$rc"
expect_eq "a process that stays" "alive: stuck 99999999" "$out"
expect_eq "the file of a process that stays" yes "$([ -f "$work/stuck.server" ] && echo yes || echo no)"

echo "server: $cases cases passed"

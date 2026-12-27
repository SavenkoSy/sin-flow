#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
unset FLOW_FRONT FLOW_UNIT CLAUDE_CODE_REMOTE ORCA_TERMINAL_HANDLE $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export HOME="$scratch/home" CALLS="$scratch/calls" OPT="$scratch/opt" CLAUDE_PLUGIN_ROOT="$scratch/plugin"
export FLOW_HOME="$HOME/.claude/sin-flow"
sweeps="$FLOW_HOME/sweep"
mkdir -p "$FLOW_HOME" "$CLAUDE_PLUGIN_ROOT/bin" "$scratch/stub"
printf '#!/bin/sh\nexit 0\n' > "$scratch/stub/orca"
printf '#!/bin/sh\ncat "$OPT/$2" 2>/dev/null || true\n' > "$CLAUDE_PLUGIN_ROOT/bin/sin-flow-profile"
printf '#!/bin/sh\necho "front $*" >> "$CALLS"\necho noise\nsleep "$(cat "$OPT/slow" 2>/dev/null || echo 0)"\nexit "$(cat "$OPT/rc" 2>/dev/null || echo 0)"\n' > "$CLAUDE_PLUGIN_ROOT/bin/sin-flow-front"
chmod +x "$scratch/stub/orca" "$CLAUDE_PLUGIN_ROOT/bin/"*
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
fresh() { rm -rf "$sweeps" "$OPT"; mkdir -p "$OPT"; echo on > "$OPT/coordinator"; echo on > "$OPT/close_finished"; : > "$CALLS"; }
fire() {
  local rc=0
  out=$(echo '{"hook_event_name":"Stop"}' | env PATH="${P:-$scratch/stub:$PATH}" "$@" bash "$root/hooks/scripts/tab-sweep.sh" 2>&1) || rc=$?
  [ "$rc:$out" = "0:" ] || fail "the hook must be silent and exit 0, got $rc [$out]"
}
sweeps_are() {
  local _
  for _ in $(seq 1 50); do [ "$(grep -c . "$CALLS" || true)" -lt "$2" ] || break; sleep 0.1; done
  sleep 0.5
  [ "$(grep -c 'front sweep' "$CALLS" || true)" = "$2" ] || fail "$1: want $2 sweeps, got [$(cat "$CALLS")]"
  cases=$((cases + 1))
}

fresh; fire env; sweeps_are "a turn ends" 1
fire env; sweeps_are "a second turn in 10 minutes" 1
touch -t "$(date -v-11M +%Y%m%d%H%M 2>/dev/null || date -d '11 minutes ago' +%Y%m%d%H%M)" "$sweeps"/stamp-none
fire env; sweeps_are "11 minutes later" 2
fresh; echo off > "$OPT/close_finished"; fire env; sweeps_are "option off" 0
fresh; rm "$OPT/coordinator"; fire env; sweeps_are "no coordinator option" 0
fresh; fire env CLAUDE_CODE_REMOTE=true; sweeps_are "a cloud session" 0
fresh; P=/usr/bin:/bin fire env; sweeps_are "no Orca" 0
fresh; echo 3 > "$OPT/rc"; fire env; sweeps_are "another sweep runs" 1
[ ! -e "$sweeps/stamp-none" ] || fail "another sweep runs: the stamp must go"
fresh; echo 1 > "$OPT/rc"; fire env; sweeps_are "a failed sweep" 1
fresh; fire env; sweeps_are "no front" 1
fire env FLOW_FRONT=front-a; sweeps_are "a front has its own turn" 2
mkdir -p "$FLOW_HOME/fronts/front-b"
printf 'run_1\tterm_b\n' > "$FLOW_HOME/fronts/front-b/coordinator"
fire env ORCA_TERMINAL_HANDLE=term_b; sweeps_are "a coordinator has the turn of its front" 3
[ -e "$sweeps/stamp-front-b" ] || fail "no stamp of the front of the coordinator"
fresh; echo 4 > "$OPT/slow"; start=$(date +%s); fire env
[ $(($(date +%s) - start)) -lt 4 ] || fail "the hook waits for the sweep"
sweeps_are "a slow sweep" 1

jq -e '[.hooks.Stop[].hooks[].command | select(contains("tab-sweep.sh"))] | length == 1' "$root/hooks/hooks.json" >/dev/null || fail "hooks.json does not start tab-sweep.sh"

echo "tab-sweep: $((cases + 1)) cases ok"

#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/stub"
export PATH="$scratch/stub:$root/bin:$PATH"
unset FLOW_FRONT FLOW_UNIT FLOW_FRONT_STAGE FLOW_FRONT_OPEN FLOW_CONFIG_DIR CLAUDE_CODE_ENTRYPOINT $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export FLOW_HOME="$scratch/home" CLAUDE_CONFIG_DIR="$scratch/home" FLOW_QUEUE_POLL=1 FLOW_QUEUE_SETTLE=0
mkdir -p "$FLOW_HOME"
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }

options() {
  jq -n --argjson o "$1" '{pluginConfigs: {"sin-flow@test": {options: $o}}}' > "$CLAUDE_CONFIG_DIR/settings.json"
}

plain="$scratch/plain"
mkdir -p "$plain"
touch "$plain/plan.md"

options '{"handoff":"print","tab_plugins_off":"lsp-a@market lsp-b@market"}'
out=$(sin-flow-handoff --probe --cwd "$plain" plan "$plain/plan.md" | sed -n 2p)
case "$out" in *"--settings '{\"enabledPlugins\":{\"lsp-a@market\":false,\"lsp-b@market\":false}}'"*) ok ;; *) fail "plan tab: want both plugins off, got [$out]" ;; esac
out=$(sin-flow-handoff --probe --cwd "$plain" exec "$plain/plan.md" | sed -n 2p)
case "$out" in *"--settings '{\"enabledPlugins\":{\"lsp-a@market\":false,\"lsp-b@market\":false}}'"*) ok ;; *) fail "exec tab: want both plugins off, got [$out]" ;; esac
out=$(sin-flow-handoff --probe --cwd "$plain" --name w --prompt "Wait" | sed -n 2p)
case "$out" in *--settings*) fail "prompt tab: want no --settings, got [$out]" ;; *) ok ;; esac
options '{"handoff":"print"}'
out=$(sin-flow-handoff --probe --cwd "$plain" plan "$plain/plan.md" | sed -n 2p)
case "$out" in *--settings*) fail "no option: want no --settings, got [$out]" ;; *) ok ;; esac

printf '#!/bin/sh\nprintf "System-wide memory free percentage: %%s%%%%\\n" "$(cat %s/free)"\n' "$scratch" > "$scratch/stub/memory_pressure"
chmod +x "$scratch/stub/memory_pressure"
printf '#!/bin/sh\necho "$FLOW_NAME" >> %s/opened\n' "$scratch" > "$scratch/launch.sh"
chmod +x "$scratch/launch.sh"
options "$(jq -n --arg h "$scratch/launch.sh" '{handoff: $h, memory_floor: 25}')"

echo 50 > "$scratch/free"
out=$(sin-flow-handoff --cwd "$plain" --name first plan "$plain/plan.md")
[ "$(cat "$scratch/opened" 2>/dev/null)" = first ] || fail "free memory: want the tab at once, got [$out]"
ok

echo 10 > "$scratch/free"
out=$(sin-flow-handoff --cwd "$plain" --name second plan "$plain/plan.md")
case "$out" in queued:*) ok ;; *) fail "low memory: want queued, got [$out]" ;; esac
sleep 2
[ "$(grep -c second "$scratch/opened" || true)" = 0 ] || fail "low memory: the tab opened before memory was free"
ok
echo 40 > "$scratch/free"
for _ in $(seq 1 20); do grep -q second "$scratch/opened" && break; sleep 0.5; done
grep -q second "$scratch/opened" || fail "queue: the tab did not open after memory was free"
ok
[ ! -d "$FLOW_HOME/tab-queue.lock" ] || { sleep 1; [ ! -d "$FLOW_HOME/tab-queue.lock" ] || fail "queue: the lock stays"; }
ok

options "$(jq -n --arg h "$scratch/launch.sh" '{handoff: $h, memory_floor: 0}')"
echo 5 > "$scratch/free"
sin-flow-handoff --cwd "$plain" --name third plan "$plain/plan.md" >/dev/null
grep -q third "$scratch/opened" || fail "floor 0: want the tab at once"
ok

echo "handoff-limits: $cases cases ok"

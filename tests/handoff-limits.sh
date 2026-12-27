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

plain=$(cd "$plain" && pwd -P)
cat > "$scratch/stub/orca" <<'STUB'
#!/bin/sh
case "$1 $2" in
  "worktree list") printf '{"result":{"worktrees":[{"id":"r::1","path":"%s","displayName":"x"}]}}\n' "$PLAIN" ;;
  "terminal create") echo '{"result":{"terminal":{"handle":"term_7"}}}' ;;
  *) echo '{"result":{}}' ;;
esac
STUB
chmod +x "$scratch/stub/orca"
export PLAIN=$plain
tabs="$FLOW_HOME/tabs.tsv"
last() { tail -1 "$tabs" | cut -f"$1"; }
work="$FLOW_HOME/work/demo/gh-9"
mkdir -p "$work"
touch "$work/plan.md"
rm -f "$tabs"

options '{"handoff":"orca","coordinator":"on","memory_floor":0}'
out=$(sin-flow-handoff --cwd "$plain" --name exec-gh-9 --close-shell term_3 exec "$work/plan.md")
[ "$(head -1 "$tabs")" = "$(printf 'ts\thandle\tcwd\tstage\tid\tfront\taccount\tname')" ] || fail "tabs: the header is [$(head -1 "$tabs")]"
[ "$(last 2-8)" = "$(printf 'term_7\t%s\texec\tgh-9\t-\t%s\texec-gh-9' "$plain" "$CLAUDE_CONFIG_DIR")" ] || fail "tabs: the row is [$(last 2-8)]"
[[ $(last 1) =~ ^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$ ]] || fail "tabs: the time is [$(last 1)]"
[ "$(awk -F'\t' '$2 == "term_3" { print $4 $7 }' "$tabs")" = shell- ] || fail "tabs: no row of the shell tab"
case "$out" in *"handle: "*) fail "tabs: the handle line is for a front only, got [$out]" ;; esac
ok
sin-flow-handoff --cwd "$plain" --name qa-gh-9 --prompt "/sin-flow:qa demo gh-9 gh-10" >/dev/null
[ "$(last 4-5)" = "$(printf 'qa\tgh-9,gh-10')" ] || fail "tabs: the QA row is [$(last 4-5)]"
ok
out=$(sin-flow-handoff --front f1 --unit u1 --place local --cwd "$plain" --name f1-exec exec "$work/plan.md")
[ "$(last 6)" = f1 ] || fail "tabs: the front is [$(last 6)]"
grep -qx 'handle: term_7' <<<"$out" || fail "a front needs the handle line, got [$out]"
grep -qx "account: $CLAUDE_CONFIG_DIR" <<<"$out" || fail "the account line holds the folder only, got [$out]"
ok
n=$(wc -l < "$tabs")
sin-flow-handoff --probe --cwd "$plain" --name p --close-shell term_4 exec "$work/plan.md" >/dev/null
[ "$(wc -l < "$tabs")" = "$n" ] || fail "tabs: a probe writes no row"
ok
options '{"handoff":"orca","memory_floor":25}'
echo 10 > "$scratch/free"
sin-flow-handoff --cwd "$plain" --name later exec "$work/plan.md" >/dev/null
echo 60 > "$scratch/free"
for _ in $(seq 1 40); do grep -q later "$tabs" && break; sleep 0.5; done
[ "$(last 8)" = later ] || fail "tabs: a tab of the queue has no row"
ok

echo "handoff-limits: $cases cases ok"

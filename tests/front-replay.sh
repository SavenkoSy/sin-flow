#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }

plugin="$scratch/plugin"
export STUB_LOG="$scratch/log"
: > "$STUB_LOG"
home="$scratch/home"
cache="$home/.claude/state/sessions/s1.flow-stage"
mkdir -p "$plugin/hooks/scripts" "$plugin/bin" "$home/.claude/state/sessions" "$scratch/cwd"
cp "$root/hooks/scripts/front-replay.sh" "$root/hooks/scripts/stage.sh" "$plugin/hooks/scripts/"
cat > "$plugin/bin/sin-flow-profile" <<'STUB'
#!/usr/bin/env bash
[ "$1" != key ] || { echo "key-of-$(basename "$2")"; exit 0; }
[ "$1 $2" = "user coordinator" ] || exit 1
echo "${STUB_OPTION:-on}"
STUB
cat > "$plugin/bin/sin-flow-front" <<'STUB'
#!/usr/bin/env bash
[ "$1" != log ] || echo "$*" >> "$STUB_LOG"
[ "$1" = whoami ] || exit 1
printf '%s' "${STUB_WHOAMI:-}"
STUB
chmod +x "$plugin/bin/sin-flow-profile" "$plugin/bin/sin-flow-front"

hook() {
  local source=$1
  jq -cn --arg s "$source" '{session_id: "s1", source: $s}' \
    | HOME="$home" CLAUDE_PLUGIN_ROOT="$plugin" bash "$plugin/hooks/scripts/front-replay.sh"
}

reset() { rm -f "$cache"; }

reset
out=$(STUB_OPTION=off STUB_WHOAMI="coordinator front-a /x" FLOW_FRONT=front-a FLOW_UNIT=u1 FLOW_FRONT_STAGE=plan hook compact)
[ -z "$out" ] || fail "case 1: option off prints [$out]"
[ ! -e "$cache" ] || fail "case 1: option off wrote the cache"
ok

reset
out=$(STUB_WHOAMI="coordinator front-a /x" FLOW_FRONT=front-a FLOW_UNIT=u1 FLOW_FRONT_STAGE=plan hook startup)
[ -z "$out" ] || fail "case 2: startup prints [$out]"
[ "$(cat "$cache")" = "plan u1 sin-flow:plan" ] || fail "case 2: cache is [$(cat "$cache" 2>/dev/null)]"
ok

reset
out=$(STUB_WHOAMI="coordinator front-a /x" FLOW_FRONT=front-a FLOW_UNIT=u1 FLOW_FRONT_STAGE=plan hook clear)
[ -z "$out" ] || fail "case 2b: clear prints [$out]"
ok

echo "exec x sin-flow:exec" > "$cache"
FLOW_FRONT=front-a FLOW_UNIT=u1 FLOW_FRONT_STAGE=plan hook startup >/dev/null
[ "$(cat "$cache")" = "exec x sin-flow:exec" ] || fail "case 3: an existing cache changed"
ok

: > "$cache"
FLOW_FRONT=front-a FLOW_UNIT=u1 FLOW_FRONT_STAGE=plan hook startup >/dev/null
[ "$(cat "$cache")" = "plan u1 sin-flow:plan" ] || fail "case 3b: an empty cache stayed empty"
ok

reset
out=$(STUB_WHOAMI="coordinator front-a /x" FLOW_FRONT=front-a FLOW_UNIT=u1 FLOW_FRONT_STAGE=plan CLAUDE_PLUGIN_ROOT= bash "$plugin/hooks/scripts/front-replay.sh" <<<'{"session_id":"s1","source":"compact"}')
[ -z "$out" ] && [ ! -e "$cache" ] || fail "case 3c: empty plugin root: out [$out]"
ok

out=$(STUB_WHOAMI="coordinator front-a /x" FLOW_FRONT=front-a FLOW_UNIT=u1 FLOW_FRONT_STAGE=plan HOME="$home" CLAUDE_PLUGIN_ROOT="$plugin" PATH="$scratch/nopath" /bin/bash "$plugin/hooks/scripts/front-replay.sh" <<<'{"session_id":"s1","source":"compact"}')
[ -z "$out" ] && [ ! -e "$cache" ] || fail "case 3d: no jq: out [$out]"
ok

reset
FLOW_FRONT=front-a FLOW_UNIT=u1 FLOW_FRONT_STAGE=bogus hook startup >/dev/null
[ ! -e "$cache" ] || fail "case 4: a bogus stage wrote the cache"
ok

reset
FLOW_FRONT=front-a FLOW_UNIT=u1 FLOW_FRONT_STAGE=plan hook startup >/dev/null
[ "$(cut -d' ' -f2 "$cache")" = u1 ] || fail "case 4a: field 2 is [$(cut -d' ' -f2 "$cache" 2>/dev/null)]"
key=$(HOME="$home" CLAUDE_PLUGIN_ROOT="$plugin" bash -c 'source "$CLAUDE_PLUGIN_ROOT/hooks/scripts/stage.sh"; flow_repo_key "$1" plan "$(cut -d" " -f2 "$2")"' _ "$scratch/cwd" "$cache")
[ "$key" = "key-of-cwd" ] || fail "case 4a: key is [$key]"
ok

reset
out=$(STUB_WHOAMI="coordinator front-a /fronts/front-a" hook compact | jq -r '.hookSpecificOutput.additionalContext')
case "$out" in *"front-a"*"/fronts/front-a"*"sin-flow-front inbox"*) ;; *) fail "case 5: got [$out]" ;; esac
case "$out" in *"$plugin/skills/coordinator/SKILL.md again"*"front.md"*"sin-flow-front status front-a"*) ;; *) fail "case 5: the skill comes first: got [$out]" ;; esac
case "$out" in *"do not investigate"*) fail "case 5: it still forbids a check of a fact" ;; *"a fact for the owner you read yourself"*) ;; *) fail "case 5: who checks a fact: got [$out]" ;; esac
[ "$(STUB_WHOAMI="coordinator front-a /fronts/front-a" hook compact | jq -r '.hookSpecificOutput.hookEventName')" = SessionStart ] || fail "case 5: event name"
ok

out=$(STUB_WHOAMI="worker front-a u1 plan /fronts/front-a" hook compact | jq -r '.hookSpecificOutput.additionalContext')
case "$out" in *"unit u1"*"front-a"*"stage plan"*"$plugin/skills/coordinator/reference/worker.md"*"sin-flow-front ask"*) ;; *) fail "case 6: got [$out]" ;; esac
ok

out=$(STUB_WHOAMI="" hook compact)
[ -z "$out" ] || fail "case 7: prints [$out]"
ok

out=$(STUB_WHOAMI="coordinator front-a /fronts/front-a" hook resume | jq -r '.hookSpecificOutput.additionalContext')
case "$out" in *"sin-flow-front inbox"*) ;; *) fail "case 8: got [$out]" ;; esac
ok

precompact() {
  jq -cn --arg a "${1:-}" '{session_id: "s1", hook_event_name: "PreCompact", trigger: "auto"} + (if $a == "" then {} else {agent_id: $a, agent_type: "general-purpose"} end)' \
    | HOME="$home" CLAUDE_PLUGIN_ROOT="$plugin" bash "$plugin/hooks/scripts/front-replay.sh"
}

out=$(STUB_WHOAMI="coordinator front-a /fronts/front-a" precompact)
case "$out" in *"coordinates the front front-a"*"/fronts/front-a/front.md"*) ;; *) fail "case 8b: got [$out]" ;; esac
ok

[ "$(cat "$STUB_LOG")" = "log front-a coordinator compact: auto" ] || fail "case 8b: the log is [$(cat "$STUB_LOG")]"
ok

out=$(STUB_WHOAMI="coordinator front-a /fronts/front-a" precompact agent-1)
[ -z "$out" ] && [ "$(wc -l < "$STUB_LOG" | tr -d ' ')" = 1 ] || fail "case 8d: a compaction of a subagent prints [$out], log [$(cat "$STUB_LOG")]"
ok

out=$(STUB_WHOAMI="worker front-a u1 plan /fronts/front-a" precompact)
[ -z "$out" ] || fail "case 8c: a worker prints [$out]"
ok

jq -e '.hooks.SessionStart | map(select(has("matcher") | not)) | .[0].hooks | map(.command) | any(contains("front-replay.sh"))' "$root/hooks/hooks.json" >/dev/null || fail "case 9: manifest"
ok

jq -e '.hooks.PreCompact | .[0].hooks | map(.command) | any(contains("front-replay.sh"))' "$root/hooks/hooks.json" >/dev/null || fail "case 10: manifest"
ok

echo "ok: $cases cases"

#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

plugin="$scratch/plugin"
mkdir -p "$plugin/hooks/scripts" "$plugin/bin" "$scratch/home/.claude/state/sessions" "$scratch/product" "$scratch/bare"
cp "$root/hooks/scripts/exec-guard.sh" "$root/hooks/scripts/stage.sh" "$plugin/hooks/scripts/"
cat > "$plugin/bin/sin-flow-profile" <<'STUB'
#!/usr/bin/env bash
[ "$1" = key ] || exit 1
case "$PWD" in
  */plugin) [ -z "${NO_PLUGIN_KEY:-}" ] || exit 1; echo flow ;;
  */product) echo shop ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$plugin/bin/sin-flow-profile"

run() {
  local stage=$1 cwd=$2 kind=$3 prompt=$4
  echo "$stage 7 sin-flow:$stage" > "$scratch/home/.claude/state/sessions/s1.flow-stage"
  jq -cn --arg c "$cwd" --arg k "$kind" --arg p "$prompt" \
    '{session_id: "s1", tool_name: "Agent", cwd: $c, tool_input: {subagent_type: $k, prompt: $p}}' \
    | HOME="$scratch/home" CLAUDE_PLUGIN_ROOT="$plugin" bash "$plugin/hooks/scripts/exec-guard.sh"
}

denied() {
  cases=$((cases + 1))
  jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$2" >/dev/null 2>&1 || fail "$1: no deny ($2)"
}

allowed() {
  cases=$((cases + 1))
  [ -z "$2" ] || fail "$1: want no output, got $2"
}

run_skill() {
  echo "ingest 7 sin-flow:ingest" > "$scratch/home/.claude/state/sessions/s1.flow-stage"
  jq -cn --arg c "$scratch/product" --arg s "$1" \
    '{session_id: "s1", tool_name: "Skill", cwd: $c, tool_input: {skill: $s}}' \
    | HOME="$scratch/home" CLAUDE_PLUGIN_ROOT="$plugin" bash "$plugin/hooks/scripts/exec-guard.sh"
}

reason_is() {
  cases=$((cases + 1))
  [ "$(jq -r '.hookSpecificOutput.permissionDecisionReason // empty' <<<"$2")" = "$3" ] || fail "$1: reason is $(jq -r '.hookSpecificOutput.permissionDecisionReason // empty' <<<"$2")"
}

brief="work_dir: /h/.claude/sin-flow/work/flow/fix-1"
missing_brief='~/.claude/sin-flow/work/shop/7/briefs/unit-U1.md'
ingest_text='sin-flow:ingest ends with an exit. Write the seed, then run sin-flow-handoff as skills/ingest/reference/exits.md says. The next stage starts in its own session.'

denied "an implementer for the plugin from a product run" "$(run exec "$scratch/product" sin-flow:implementer "$brief")"
denied "a shipper for the plugin from a product run" "$(run exec "$scratch/product" sin-flow:shipper "mode: local $brief")"
denied "a short agent name" "$(run exec "$scratch/product" shipper "$brief")"
allowed "an analyst reads the plugin work folder" "$(run exec "$scratch/product" sin-flow:read-only-analyst "$brief")"
allowed "an implementer for the product" "$(run exec "$scratch/product" sin-flow:implementer "work_dir: /h/.claude/sin-flow/work/shop/7")"
allowed "a run of the plugin repo" "$(run exec "$plugin" sin-flow:implementer "$brief")"
allowed "a folder with no profile" "$(run exec "$scratch/bare" sin-flow:implementer "$brief")"
allowed "the plan stage" "$(run plan "$scratch/product" sin-flow:implementer "$brief")"
allowed "no profile for the plugin" "$(NO_PLUGIN_KEY=1 run exec "$scratch/product" sin-flow:implementer "$brief")"

reason_is "ingest runs plan in-session" "$(run_skill sin-flow:plan)" "$ingest_text"
reason_is "ingest runs exec in-session" "$(run_skill sin-flow:exec)" "$ingest_text"
reason_is "ingest dispatches an implementer" "$(run ingest "$scratch/product" sin-flow:implementer "$brief")" "$ingest_text"
reason_is "a brief is missing" "$(run exec "$scratch/product" sin-flow:implementer "read $missing_brief")" "The brief $scratch/home/.claude/sin-flow/work/shop/7/briefs/unit-U1.md does not exist. Write it in its own message, check it with test -s, then dispatch again."
reason_is "the plugin work folder in a product run" "$(run exec "$scratch/product" sin-flow:implementer "$brief")" 'This exec works on one repo, and the prompt names the work folder of the flow plugin. Record the plugin defect with sin-flow-inbox add exec "<defect>", take that part out of the prompt, and dispatch again.'

hooks_json="$root/hooks/hooks.json"
cases=$((cases + 1))
jq -e '[.hooks.PreToolUse[].hooks[].command] | (map(test("stage-guard\\.sh")) | any) and (map(test("agent-guard\\.sh")) | any)' "$hooks_json" >/dev/null || fail "hooks.json lacks stage-guard.sh or agent-guard.sh"
cases=$((cases + 1))
jq -e '.hooks.PreToolUse | map(select(.hooks[0].command | test("rule-guard\\.sh|stage-guard\\.sh|agent-guard\\.sh")) | .hooks[0].command | capture("(?<n>[a-z-]+)\\.sh").n) == ["rule-guard","stage-guard","agent-guard"]' "$hooks_json" >/dev/null || fail "stage-guard.sh and agent-guard.sh do not follow rule-guard.sh"
cases=$((cases + 1))
jq -e '.hooks.PreToolUse[] | select(.hooks[0].command | test("stage-guard\\.sh")) | .matcher == "Bash|Skill|Agent|AskUserQuestion|EnterWorktree|Edit|Write|MultiEdit|NotebookEdit|Read|Artifact" and .hooks[0].timeout == 15' "$hooks_json" >/dev/null || fail "stage-guard.sh entry matcher or timeout"
cases=$((cases + 1))
jq -e '.hooks.PreToolUse[] | select(.hooks[0].command | test("agent-guard\\.sh")) | .matcher == "Bash|Edit|Write|MultiEdit|NotebookEdit|Read|Grep|Glob|Artifact" and .hooks[0].timeout == 15' "$hooks_json" >/dev/null || fail "agent-guard.sh entry matcher or timeout"

echo "ok: $cases cases"

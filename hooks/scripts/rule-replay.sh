#!/bin/bash
set -u
[ $# -ge 2 ] || { echo "usage: rule-replay.sh <rule> <transcript.jsonl>..." >&2; exit 2; }
rule=$1
shift
case "$rule" in
  plan-ask) export CLAUDE_PLUGIN_OPTION_HOOK_PLAN_ASK=block CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=off CLAUDE_PLUGIN_OPTION_HOOK_NEVER=off ;;
  impl-suite) export CLAUDE_PLUGIN_OPTION_HOOK_PLAN_ASK=off CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=block CLAUDE_PLUGIN_OPTION_HOOK_NEVER=off ;;
  never) export CLAUDE_PLUGIN_OPTION_HOOK_PLAN_ASK=off CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=off CLAUDE_PLUGIN_OPTION_HOOK_NEVER=block ;;
  *) echo "unknown rule: $rule (rules: plan-ask impl-suite never)" >&2; exit 2 ;;
esac
export CLAUDE_PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export RULE_GUARD_REPLAY=1
guard="${CLAUDE_PLUGIN_ROOT}/hooks/scripts/rule-guard.sh"
calls=0
matches=0

replay_file() {
  local file=$1 sid=$2 main=$3 agent_id=$4 agent_type=$5 hook_input hit
  while IFS= read -r hook_input; do
    calls=$((calls + 1))
    case "$hook_input" in '{'*) ;; *) continue ;; esac
    hit=$(printf '%s' "$hook_input" | bash "$guard" 2>/dev/null)
    [ -n "$hit" ] || continue
    matches=$((matches + 1))
    printf '%s\t%s\n' "$hit" "$file"
  done < <(jq -c --arg sid "$sid" --arg tp "$main" --arg aid "$agent_id" --arg atype "$agent_type" '
    select(.type == "assistant") | .cwd as $cwd | .message.content | arrays | .[] | select(.type == "tool_use")
    | if (.name | IN("Bash", "AskUserQuestion", "Edit", "Write", "MultiEdit", "NotebookEdit")) then
        {session_id: $sid, transcript_path: $tp, cwd: ($cwd // ""), hook_event_name: "PreToolUse", tool_name: .name, tool_input: .input}
        + (if $aid == "" then {} else {agent_id: $aid} end)
        + (if $atype == "" then {} else {agent_type: $atype} end)
      else "-" end' "$file" 2>/dev/null)
}

for transcript in "$@"; do
  [ -f "$transcript" ] || continue
  sid=$(basename "$transcript" .jsonl)
  replay_file "$transcript" "$sid" "$transcript" "" ""
  for sub in "${transcript%.jsonl}"/subagents/agent-*.jsonl; do
    [ -f "$sub" ] || continue
    agent_id=$(basename "$sub" .jsonl)
    agent_id=${agent_id#agent-}
    agent_type=$(jq -r '.agentType // empty' "${sub%.jsonl}.meta.json" 2>/dev/null)
    replay_file "$sub" "$sid" "$transcript" "$agent_id" "$agent_type"
  done
done

printf 'REPLAY %s · calls %s · matches %s\n' "$rule" "$calls" "$matches"
exit 0

#!/bin/bash
set -u
input=$(cat)
sid=$(jq -r '.session_id // empty' <<<"$input")
tp=$(jq -r '.transcript_path // empty' <<<"$input")
tool=$(jq -r '.tool_name // empty' <<<"$input")
[ -n "$sid" ] || exit 0
source "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/stage.sh"
stage_line=$(flow_stage "$sid" "$tp")
[ -n "$stage_line" ] || exit 0
stage=${stage_line%% *}

deny() {
  jq -cn --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

case "$stage:$tool" in
  ingest:Skill)
    skill=$(jq -r '.tool_input.skill // empty' <<<"$input")
    if printf '%s' "$skill" | grep -Eq '^sin-flow:(plan|exec)$'; then
      deny "sin-flow:ingest never runs downstream stages in-session — end with an exit and hand off"
    fi
    ;;
  ingest:Agent)
    kind=$(jq -r '.tool_input.subagent_type // empty' <<<"$input")
    case "$kind" in implementer|sin-flow:implementer) deny "sin-flow:ingest never dispatches an implementer — end with an exit and hand off" ;; esac
    ;;
  exec:Agent)
    kind=$(jq -r '.tool_input.subagent_type // empty' <<<"$input")
    case "$kind" in implementer|sin-flow:implementer|shipper|sin-flow:shipper) ;; *) exit 0 ;; esac
    case "$kind" in implementer|sin-flow:implementer)
      while IFS= read -r brief; do
        brief=${brief/#\~/$HOME}
        [ -s "$brief" ] || deny "brief $brief does not exist yet — write it in its own message, check it with test -s, then dispatch"
      done < <(jq -r '.tool_input.prompt // empty' <<<"$input" | grep -oE '(~|/Users/[^/ ]+)/\.claude/sin-flow/work/[^ `"]+/briefs/[^ `"]+\.md' | grep -vE -- 'report[^/]*\.md$' | sort -u)
      ;;
    esac
    profile="${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-profile"
    own=$(cd "$(jq -r '.cwd // empty' <<<"$input")" 2>/dev/null && "$profile" key 2>/dev/null) || exit 0
    plugin=$(cd "${CLAUDE_PLUGIN_ROOT}" && "$profile" key 2>/dev/null) || exit 0
    [ -n "$plugin" ] && [ "$own" != "$plugin" ] || exit 0
    if jq -r '.tool_input.prompt // empty' <<<"$input" | grep -Fq "/sin-flow/work/$plugin/"; then
      deny "sin-flow:exec of one repo never changes the flow plugin — record the defect with sin-flow-inbox add exec and go on"
    fi
    ;;
esac
exit 0

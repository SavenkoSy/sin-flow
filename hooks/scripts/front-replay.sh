#!/bin/bash
set -u
[ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
[ "$("${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-profile" user coordinator 2>/dev/null)" = on ] || exit 0
input=$(cat)
[ -z "$(jq -r '.agent_id // empty' <<<"$input")" ] || exit 0
sid=$(jq -r '.session_id // empty' <<<"$input")
source=$(jq -r '.source // empty' <<<"$input")
if [ "$(jq -r '.hook_event_name // empty' <<<"$input")" = PreCompact ]; then
  read -r role front dir _ <<<"$("${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-front" whoami 2>/dev/null)"
  [ "$role" = coordinator ] || exit 0
  "${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-front" log "$front" coordinator "compact: $(jq -r '.trigger // "?"' <<<"$input")" >/dev/null 2>&1
  echo "This session coordinates the front $front. Its state is in $dir/front.md. Keep each promise to the owner, each open owner question, each decision that front.md does not hold, and the id of each running timer and watch. Write the state of a PR or a unit as a past reading with its time, to be read again."
  exit 0
fi
cache="$HOME/.claude/state/sessions/$sid.flow-stage"
if [ -n "$sid" ] && [ -n "${FLOW_FRONT:-}" ] && [ -n "${FLOW_UNIT:-}" ] && [ ! -s "$cache" ]; then
  case "${FLOW_FRONT_STAGE:-}" in
    setup|sync|ingest|plan|exec|review|qa|learning)
      mkdir -p "$(dirname "$cache")"
      printf '%s %s sin-flow:%s\n' "$FLOW_FRONT_STAGE" "$FLOW_UNIT" "$FLOW_FRONT_STAGE" > "$cache"
      ;;
  esac
fi
case "$source" in compact|resume) ;; *) exit 0 ;; esac
who=$("${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-front" whoami 2>/dev/null)
[ -n "$who" ] || exit 0
read -r role front a b c <<<"$who"
case "$role" in
  coordinator)
    msg="You are the coordinator of the front $front. Your state is in $a. Read ${CLAUDE_PLUGIN_ROOT}/skills/coordinator/SKILL.md again, because it can be newer than the text that you hold. Read \`front.md\`, then run \`sin-flow-front status $front\` and \`sin-flow-front inbox $front\` before your next action. You do not write code. A long investigation goes to a unit or a subagent, and a fact for the owner you read yourself. Only you open and close the tabs of this front. Do not ask the owner a question that \`front.md\` answers."
    ;;
  worker)
    msg="You are the unit $a of the front $front, in the stage $b. Read ${CLAUDE_PLUGIN_ROOT}/skills/coordinator/reference/worker.md again. Send each question with \`sin-flow-front ask\`, never to the user. Do not open a tab. Your seed or plan holds the decided points: do not ask them again."
    ;;
  *) exit 0 ;;
esac
jq -cn --arg m "$msg" '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$m}}'

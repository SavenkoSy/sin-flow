#!/bin/bash
set -u
[ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
[ "$(jq -r '.source // empty' <<<"$input")" = compact ] || exit 0
sid=$(jq -r '.session_id // empty' <<<"$input")
[ -n "$sid" ] || exit 0
source "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/stage.sh"
read -r stage n _ <<<"$(flow_stage "$sid" "$(jq -r '.transcript_path // empty' <<<"$input")")"
case "${stage:-}" in ''|coordinator) exit 0 ;; esac
msg="This is a sin-flow:$stage session on ${n:-x}, and its context was compacted. Go on in this session from the first open step. The files on disk hold the state. Before your next action, read ${CLAUDE_PLUGIN_ROOT}/skills/$stage/SKILL.md again. Then read the files of this work again: the seed or the plan, and the ledger."
jq -cn --arg m "$msg" '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$m}}'

#!/usr/bin/env bash
set -u
[ "${CLAUDE_CODE_REMOTE:-}" != true ] && [ -n "${ORCA_TERMINAL_HANDLE:-}" ] && [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
bin="${CLAUDE_PLUGIN_ROOT}/bin"
mine=$(awk -F'\t' -v h="$ORCA_TERMINAL_HANDLE" '$2 == h { print $3 "\t" FILENAME }' "${FLOW_HOME:-$HOME/.claude/sin-flow}"/fronts/*/coordinator 2>/dev/null | sort -r | cut -f2)
[ -n "$mine" ] || exit 0
[ "$("$bin/sin-flow-profile" user coordinator 2>/dev/null)" = on ] || exit 0
input=$(cat)
found=$(jq -r -L "$bin" 'include "front-say";
  select((.stop_hook_active | not) and ((.agent_id // "") == "")) | (.last_assistant_message // "")
  | [(if ends_in_question then "asks" else "-" end), (reply_codes | join(", "))] | select(. != ["-", ""]) | @tsv' <<<"$input" 2>/dev/null)
[ -n "$found" ] || exit 0

front=$(basename "$(dirname "$(head -1 <<<"$mine")")")
asked=$(while IFS= read -r bound; do awk -F'\t' 'NR > 1 && $7 == "open" { print $5 }' "$(dirname "$bound")/questions.tsv" 2>/dev/null; done <<<"$mine")
turn=$(tail -c 4000000 "$(jq -r '.transcript_path // "/dev/null"' <<<"$input")" 2>/dev/null | jq -cRn -L "$bin" 'include "front-say"; turn_start' 2>/dev/null)
jq -c -L "$bin" --arg asked "$asked" --arg front "$front" --argjson turn "${turn:-null}" 'include "front-say"; stop_reason($front; $asked | split("\n"); $turn) | {decision: "block", reason: .}' <<<"$input" 2>/dev/null
exit 0

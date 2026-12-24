#!/bin/bash
set -euo pipefail
command="cd $(printf %q "$FLOW_CWD") && $FLOW_PROMPT"
list="" err=""
for try in 1 2 3; do
  list=$(orca worktree list --json 2>/dev/null) && break
  err=1
  list=""
  sleep "${FLOW_ORCA_RETRY:-10}"
done
[ -n "$list" ] || { echo "The Orca runtime did not answer 'orca worktree list' 3 times. Check 'orca status', then hand off again" >&2; exit 4; }
rows=$(jq -r --arg p "$FLOW_CWD" --arg c "${ORCA_WORKTREE_ID:-}" --arg w "${FLOW_WORKSPACE:-}" '
  [.result.worktrees[]? | select(.path == $p or .id == $c)]
  | sort_by([.path != $p, (if $w == "" then (.id | contains("::workspace:")) else .displayName != $w end)]) | .[].id' <<<"$list") || rows=""
while IFS= read -r id; do
  [ -n "$id" ] || continue
  cmd=(orca terminal create --worktree "id:$id" --title "$FLOW_NAME" --command "$command" --json)
  if [ "${1:-}" = --probe ]; then printf '%q ' "${cmd[@]}"; echo; exit 0; fi
  out=$("${cmd[@]}" 2>/dev/null) && { [ -z "${FLOW_FRONT_OPEN:-}" ] || jq -r '"handle: " + (.result.terminal.handle // "")' <<<"$out"; exit 0; }
done <<< "$rows"
echo "Orca shows no workspace for $FLOW_CWD and this terminal is not in a shown one: add the folder as a workspace in Orca, then hand off again" >&2
exit 3

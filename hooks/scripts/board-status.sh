#!/bin/bash
set -u
input=$(cat)
cmd=$(jq -r '.tool_input.command // empty' <<<"$input")
case "$cmd" in
  *"gh pr create"*|*"gh pr ready"*|*"gh pr merge"*|*"merge.sh"*) ;;
  *) exit 0 ;;
esac
cwd=$(jq -r '.cwd // empty' <<<"$input")
[ -n "$cwd" ] && [ -d "$cwd" ] || exit 0
"${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-worktree" --board "$cwd" >/dev/null 2>&1
exit 0

#!/bin/bash
set -uf
[ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
profile="${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-profile"
IFS=$'\037' read -r sid cwd agent_id path < <(jq -r '[.session_id, .cwd, .agent_id, .tool_input.file_path] | map((. // "") | tostring | gsub("[\n\u001f]"; " ")) | join("\u001f")' 2>/dev/null)
[ -n "${path:-}" ] || exit 0
case "$path" in /*) ;; *) path=$cwd/$path ;; esac
[ -f "$path" ] && [ ! -L "$path" ] || exit 0
source "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/segments.sh" 2>/dev/null || exit 0
source "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/size-rules.sh" 2>/dev/null || exit 0

cdir=$(cd "${path%/*}/" 2>/dev/null && pwd -P) || exit 0
size_keys "$cdir" || exit 0
size=$(wc -c < "$path")
size=${size##* }
[ "$size" -gt "$limit" ] || exit 0
name=$cdir/${path##*/}
name=${name#"$top"/}
marks="$HOME/.claude/state/sessions/$sid.size-note"
mark="${agent_id:-main}"$'\t'"$top/$name"
! grep -qxF -- "$mark" "$marks" 2>/dev/null || exit 0
! skipped "$name" || exit 0
! is_binary "$path" || exit 0
! git -C "$top" check-ignore -q -- "$name" 2>/dev/null || exit 0
mode=new
! git -C "$top" --literal-pathspecs ls-files --error-unmatch -- "$name" >/dev/null 2>&1 || mode=work
! was_large "$mode" "$name" || exit 0
{ mkdir -p "${marks%/*}" && printf '%s\n' "$mark" >> "$marks"; } 2>/dev/null
jq -cn --arg m "$name is $size bytes. The commit refuses a file over $limit. Move one group of cases or functions to a new file now, and name it in FILES." \
  '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $m}}'
exit 0

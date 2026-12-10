#!/bin/bash
set -u
[ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0
[ "$("${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-profile" user ponytail 2>/dev/null)" = on ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
jq -n --rawfile rules "${CLAUDE_PLUGIN_ROOT}/hooks/ponytail.md" \
  '{hookSpecificOutput: {hookEventName: "SubagentStart", additionalContext: $rules}}'

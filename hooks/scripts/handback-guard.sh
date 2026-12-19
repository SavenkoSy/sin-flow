#!/bin/bash
set -u
command -v jq >/dev/null 2>&1 || exit 0
msg=$(jq -r '.tool_input.message // empty' 2>/dev/null | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
[ "$msg" = placeholder ] || exit 0
jq -n '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: "Nothing was sent: the report is the word placeholder. Wait for the results of your other tool calls. Then call SubagentHandback alone, with the full return block."}}'

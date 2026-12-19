#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }

guard() { jq -cn --arg m "$1" '{tool_name: "SubagentHandback", tool_input: {message: $m}}' | bash "$root/hooks/scripts/handback-guard.sh"; }
decision() { guard "$1" | jq -r '.hookSpecificOutput.permissionDecision // empty'; }

[ "$(decision placeholder)" = deny ] || fail "placeholder: want deny"
ok
[ "$(decision $' Placeholder\n')" = deny ] || fail "Placeholder with spaces: want deny"
ok
out=$(guard $'MODE: gate\nSTATUS: green\nNOTE: placeholder rows replaced')
[ -z "$out" ] || fail "full report: want no output, got [$out]"
ok
out=$(guard "")
[ -z "$out" ] || fail "empty message: want no output, got [$out]"
ok
out=$(echo '{}' | bash "$root/hooks/scripts/handback-guard.sh")
[ -z "$out" ] || fail "no tool_input: want no output, got [$out]"
ok
entry=$(jq -r '.hooks.PreToolUse[] | select(.hooks[].command | test("handback-guard\\.sh")) | .matcher' "$root/hooks/hooks.json")
[ "$entry" = SubagentHandback ] || fail "hooks.json: want one PreToolUse entry with matcher SubagentHandback, got [$entry]"
ok

echo "handback-guard: $cases cases ok"

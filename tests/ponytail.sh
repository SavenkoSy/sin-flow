#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export CLAUDE_PLUGIN_ROOT="$root"
HOME=$(mktemp -d)
export HOME
trap 'rm -rf "$HOME"' EXIT
unset CLAUDE_CONFIG_DIR $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
hook="$root/hooks/scripts/ponytail.sh"
input='{"hook_event_name":"SubagentStart","agent_type":"sin-flow:implementer"}'
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

out=$(bash "$hook" <<<"$input")
[ -z "$out" ] || fail "default off: want no output, got [$out]"
cases=$((cases + 1))

out=$(CLAUDE_PLUGIN_OPTION_PONYTAIL=off bash "$hook" <<<"$input")
[ -z "$out" ] || fail "off: want no output, got [$out]"
cases=$((cases + 1))

out=$(CLAUDE_PLUGIN_OPTION_PONYTAIL=on bash "$hook" <<<"$input")
[ "$(jq -r .hookSpecificOutput.hookEventName <<<"$out")" = SubagentStart ] || fail "on: wrong event in [$out]"
[ "$(jq -r .hookSpecificOutput.additionalContext <<<"$out")" = "$(cat "$root/hooks/ponytail.md")" ] || fail "on: context is not hooks/ponytail.md"
cases=$((cases + 1))

[ "$(jq -r '.hooks.SubagentStart[] | select(.hooks[].command | contains("ponytail.sh")) | .matcher' "$root/hooks/hooks.json")" = '^sin-flow:implementer$' ] \
  || fail "hooks.json: the ponytail hook must match only the implementer"
cases=$((cases + 1))

echo "ponytail: $cases cases ok"

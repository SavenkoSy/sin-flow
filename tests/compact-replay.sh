#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export CLAUDE_PLUGIN_ROOT="$root"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export HOME="$scratch"
cases=0
mkdir -p "$HOME/.claude/state/sessions"

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }
replay() {
  rm -f "$HOME/.claude/state/sessions/s1.flow-stage"
  [ "$1" = - ] || echo "$1 7 sin-flow:$1" > "$HOME/.claude/state/sessions/s1.flow-stage"
  jq -cn --arg s "$2" '{session_id: "s1", source: $s, transcript_path: ""}' | bash "$root/hooks/scripts/compact-replay.sh"
}

for stage in ingest plan exec review qa learning; do
  out=$(replay "$stage" compact | jq -r '.hookSpecificOutput.additionalContext')
  case "$out" in *"sin-flow:$stage session on 7"*"/skills/$stage/SKILL.md"*) ok ;; *) fail "$stage: got [$out]" ;; esac
done
[ -z "$(replay exec startup)" ] && ok || fail "startup: want no output"
[ -z "$(replay exec resume)" ] && ok || fail "resume: want no output"
[ -z "$(replay - compact)" ] && ok || fail "no stage: want no output"
[ -z "$(replay coordinator compact)" ] && ok || fail "coordinator: front-replay.sh speaks there"
jq -e '[.hooks.SessionStart[].hooks[].command] | any(contains("compact-replay.sh"))' "$root/hooks/hooks.json" >/dev/null && ok || fail "manifest"

echo "compact-replay: $cases cases ok"

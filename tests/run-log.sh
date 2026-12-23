#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export HOME="$scratch/home"
unset FLOW_HOME FLOW_RUNS_LOG $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
mkdir -p "$HOME/.claude/sin-flow/profiles/demo"
: > "$HOME/.claude/sin-flow/profiles/demo/profile.md"
log="$HOME/.claude/sin-flow/runs.tsv"
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

hook() {
  local tp="$scratch/$1.jsonl"
  jq -cn --arg e "$1" --arg c "$scratch" '{type:"user",entrypoint:$e,cwd:$c,message:{content:"<command-name>/sin-flow:plan</command-name><command-args>GH-1</command-args>"}}' > "$tp"
  jq -cn --arg s "$1" --arg tp "$tp" '{session_id:$s,transcript_path:$tp}' | CLAUDE_PLUGIN_ROOT="$root" bash "$root/hooks/scripts/run-log.sh"
}

hook cli
grep -q "	cli	" "$log" || fail "a session of the terminal writes no row"
cases=$((cases + 1))

hook sdk-cli
grep -q "	sdk-cli	" "$log" && fail "a headless call writes a row"
cases=$((cases + 1))

FLOW_RUNS_LOG="$scratch/run-row.tsv" hook sdk-cli
grep -q "	sdk-cli	" "$scratch/run-row.tsv" || fail "the cloud caller writes no row"
cases=$((cases + 1))

echo "ok: $cases cases"

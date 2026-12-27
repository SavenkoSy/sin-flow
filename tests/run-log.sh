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

named() {
  jq -cn --arg c "$scratch" --arg a "$2" '{type:"user",entrypoint:"cli",cwd:$c,message:{content:("<command-name>/sin-flow:plan</command-name><command-args>" + $a + "</command-args>")}}' > "$scratch/$1.jsonl"
  jq -cn --arg s "$1" --arg tp "$scratch/$1.jsonl" '{session_id:$s,transcript_path:$tp}' | CLAUDE_PLUGIN_ROOT="$root" bash "$root/hooks/scripts/run-log.sh"
  [ "$(awk -F'\t' -v s="$1" '$5 == s { print $4 }' "$log")" = "$3" ] || fail "$1: the id of '$2' is not $3"
  cases=$((cases + 1))
}
named slug-path "/x/work/demo/ruby-cpu/seed.md" ruby-cpu
named slug-continue "/x/work/demo/ruby-cpu/plan.md continue: from Step 5" ruby-cpu
named ticket-path "/x/work/demo/gh-12/plan.md" 12
named outside-path "/x/plans/foo.md continue: GH-55" 55
named ticket-word "GH-12" 12

echo "ok: $cases cases"

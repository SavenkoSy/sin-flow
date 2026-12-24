#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export CLAUDE_PLUGIN_ROOT="$root"
unset CTX_GUARD_THRESHOLD LIMIT_GUARD_THRESHOLD LIMIT_GUARD_7D_THRESHOLD CLAUDE_CONFIG_DIR $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

run_guard() {
  local stage=$1 tokens=$2 options=$3 sid transcript
  sid=${fixed_sid:-case-$RANDOM-$RANDOM}
  HOME=${fixed_home:-$(mktemp -d "$scratch/home.XXXXXX")}
  export HOME
  mkdir -p "$HOME/.claude/sin-flow"
  [ -z "$options" ] || jq -n --argjson o "$options" '{pluginConfigs: {"sin-flow@test": {options: $o}}}' > "$HOME/.claude/settings.json"
  transcript="$HOME/transcript.jsonl"
  jq -cn --arg c "<command-name>/sin-flow:$stage</command-name><command-args>${cargs:-GH-1}</command-args>" '{type:"user",message:{content:$c}}' > "$transcript"
  [ -z "$tokens" ] || jq -cn --argjson t "$tokens" '{type:"assistant",message:{usage:{input_tokens:$t}}}' >> "$transcript"
  if [ -n "${used_pct:-}${total:-}${limit_5h:-}" ]; then
    mkdir -p "$HOME/.claude/state/sessions"
    jq -cn --arg u "${used_pct:-}" --arg l "${limit_5h:-}" --arg w "${win:-}" --arg t "${total:-}" --arg r "${reset_s:-}" --argjson now "$(date -u +%s)" \
      '(if $u == "" then {} else {used_pct: ($u | tonumber)} end) + (if $w == "" then {} else {window: ($w | tonumber)} end) + (if $t == "" then {} else {total_input_tokens: ($t | tonumber)} end) + (if $l == "" then {} else {limit_5h: ($l | tonumber), limit_7d: 10, config_home: "/x/home"} end) + (if $r == "" then {} else {limit_5h_reset: ($now + ($r | tonumber))} end)' \
      > "$HOME/.claude/state/sessions/$sid.json"
  fi
  jq -cn --arg sid "$sid" --arg tp "$transcript" '{session_id:$sid,transcript_path:$tp}' | bash "$root/hooks/scripts/ctx-guard.sh"
}

message() { jq -r '.hookSpecificOutput.additionalContext // empty' | cut -d. -f1; }

out=$(run_guard setup 900000 "")
expect_eq "case 1" "" "$out"

out=$(run_guard plan 450000 "" | message)
expect_eq "case 2" "CTX GUARD: context at 45 % (threshold 40 %)" "$out"

out=$(run_guard plan 450000 '{"context_guard": 50}')
expect_eq "case 3" "" "$out"

out=$(CTX_GUARD_THRESHOLD=30 run_guard plan 450000 '{"context_guard": 50}' | message)
expect_eq "case 4" "CTX GUARD: context at 45 % (threshold 30 %)" "$out"

out=$(run_guard plan 450000 '{"context_window": 200000}' | message)
expect_eq "case 5" "CTX GUARD: context at 45 % (threshold 40 %)" "$out"

out=$(used_pct=55 run_guard plan "" "" | message)
expect_eq "case 6" "CTX GUARD: context at 55 % (threshold 40 %)" "$out"

out=$(used_pct=55 run_guard plan 250000 "")
expect_eq "case 6b: the transcript wins over the percent" "" "$out"

out=$(used_pct=55 total=250000 run_guard plan "" "")
expect_eq "case 6c: the token count wins over the percent" "" "$out"

out=$(used_pct=20 total=450000 run_guard plan 10000 "" | message)
expect_eq "case 6d: the token count wins over the transcript" "CTX GUARD: context at 45 % (threshold 40 %)" "$out"

out=$(total=340000 win=400000 run_guard plan 10000 "" | message)
expect_eq "case 6e: the token count in a small window" "CTX GUARD: context at 40 % of 1M tokens, 85 % of this 400k window (threshold 40 %)" "$out"

out=$(run_guard plan 450000 '{"context_guard": "abc"}' | message)
expect_eq "case 7" "CTX GUARD: context at 45 % (threshold 40 %)" "$out"

out=$(run_guard plan 450000 '{"context_guard": "50"}')
expect_eq "case 8" "" "$out"

out=$(CLAUDE_PLUGIN_OPTION_CONTEXT_GUARD=50 run_guard plan 450000 "")
expect_eq "case 9" "" "$out"

limit_head="LIMIT GUARD: account home is at 95 % of the 5-hour limit and 10 % of the 7-day limit (thresholds 90 % 5-hour, 98 % 7-day, read from the status line)"

out=$(limit_5h=95 run_guard plan 10000 "" | message)
expect_eq "case 10" "$limit_head" "$out"

out=$(limit_5h=95 run_guard plan 10000 '{"limit_guard": "off"}')
expect_eq "case 11" "" "$out"

out=$(limit_5h=95 run_guard plan 10000 '{"limit_guard": "on"}' | message)
expect_eq "case 12" "$limit_head" "$out"

out=$(CLAUDE_PLUGIN_OPTION_LIMIT_GUARD=off limit_5h=95 run_guard plan 10000 "")
expect_eq "case 13" "" "$out"

out=$(limit_5h=95 reset_s=330 run_guard plan 10000 "" | jq -r '.hookSpecificOutput.additionalContext')
case "$out" in "LIMIT GUARD: account home is at 95 % of the 5-hour limit and 10 % of the 7-day limit, resets in 5 min"*"do not hand off"*) ;; *) fail "case 14: got [$out]" ;; esac

out=$(used_pct=43 win=400000 run_guard plan "" "")
expect_eq "case 15" "" "$out"

out=$(used_pct=85 win=400000 run_guard plan "" "" | message)
expect_eq "case 16" "CTX GUARD: context at 40 % of 1M tokens, 85 % of this 400k window (threshold 40 %)" "$out"

out=$(limit_5h=95 reset_s=-300 run_guard plan 10000 "" | jq -r '.hookSpecificOutput.additionalContext')
case "$out" in *"resets in 0 min"*"do not hand off"*) ;; *) fail "case 17: a reset that already passed: got [$out]" ;; esac

out=$(limit_5h=95 reset_s=7200 run_guard plan 10000 "" | jq -r '.hookSpecificOutput.additionalContext')
case "$out" in *"resets in 120 min"*"This is a sin-flow:plan session"*|*"resets in 119 min"*"This is a sin-flow:plan session"*) ;; *) fail "case 18: a far reset keeps the old rule: got [$out]" ;; esac

out=$(cargs=front-a run_guard coordinator 450000 '{"coordinator": "on"}' | jq -r '.hookSpecificOutput.additionalContext')
case "$out" in *"sin-flow-front successor"*) ;; *) fail "case 19: coordinator rule: got [$out]" ;; esac

out=$(run_guard plan 850000 '{"context_guard": 0}')
expect_eq "case 19c: 0 turns the guard off" "" "$out"

out=$(cargs=front-a run_guard coordinator 450000 "")
expect_eq "case 19b option off" "" "$out"

out=$(run_guard exec 450000 "" | jq -r '.hookSpecificOutput.additionalContext')
case "$out" in *"skills/exec/reference/handoff.md"*) ;; *) fail "case 19c: exec reminder names handoff.md: got [$out]" ;; esac

out=$(run_guard plan 450000 "" | jq -r '.hookSpecificOutput.additionalContext')
case "$out" in *"skills/plan/reference/finish.md"*) ;; *) fail "case 19d: plan reminder names finish.md: got [$out]" ;; esac

again() { used_pct=$1 fixed_sid=again fixed_home="$scratch/home-again" run_guard plan "" "" | message; }
again_line="CTX GUARD: context at 45 % (threshold 40 %)"
expect_eq "case 19e: above the threshold" "$again_line" "$(again 45)"
expect_eq "case 19f: the same level is quiet" "" "$(again 45)"
expect_eq "case 19g: below the threshold" "" "$(again 10)"
expect_eq "case 19h: above it again" "$again_line" "$(again 45)"

out=$(used_pct=81 total=330000 win=1000000 run_guard plan "" "" | message)
expect_eq "case 19i: 80 % of the auto-compact window" "CTX GUARD: context at 40 % (threshold 40 %)" "$out"

source "$root/hooks/scripts/stage.sh"
HOME=$(mktemp -d "$scratch/home.XXXXXX")
mkdir -p "$HOME/.claude"
jq -n '{pluginConfigs: {"sin-flow@test": {options: {coordinator: "on"}}}}' > "$HOME/.claude/settings.json"
jq -cn '{type:"user",message:{content:"<command-name>/sin-flow:coordinator</command-name><command-args>front-a</command-args>"}}' > "$HOME/transcript.jsonl"
out=$(flow_stage case-20-stage "$HOME/transcript.jsonl")
expect_eq "case 20" "coordinator front-a sin-flow:coordinator" "$out"

rm "$HOME/.claude/settings.json"
out=$(flow_stage case-20b-stage "$HOME/transcript.jsonl")
expect_eq "case 20b option off" "" "$out"

echo "ok: 31 cases"

#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export CLAUDE_PLUGIN_ROOT="$root"
unset FLOW_HOME RULE_GUARD_REPLAY CLAUDE_CONFIG_DIR $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
scratch=$(mktemp -d)
scratch=$(cd "$scratch" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
export HOME="$scratch/home"
flow="$HOME/.claude/sin-flow"
log="$flow/hook-log.tsv"
guard="$root/hooks/scripts/rule-guard.sh"
replay="$root/hooks/scripts/rule-replay.sh"
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

write_profile() {
  printf -- '---\nkey: demo\nrepo.slug: example-org/demo-repo\nmeasure.doc: none\ngates.commands: `bundle exec rspec`, `bundle exec rubocop`\ngates.spec_cmd: bundle exec rspec\n%s---\n' "$1" > "$flow/profiles/demo/profile.md"
}

mkdir -p "$flow/profiles/demo" "$scratch/demo-repo/app" "$scratch/no-profile"
git -C "$scratch/demo-repo" init -q
git -C "$scratch/demo-repo" remote add origin https://github.com/example-org/demo-repo.git
write_profile ""

fixtures="$scratch/rule-hooks"
cp -R "$root/tests/fixtures/rule-hooks" "$fixtures"
while IFS= read -r file; do
  sed "s#/example/#$scratch/#g" "$file" > "$file.tmp"
  mv "$file.tmp" "$file"
done < <(find "$fixtures" -name '*.jsonl')

transcripts() { find "$fixtures/$1" -maxdepth 1 -name '*.jsonl' | sort; }

marked_inputs() {
  local main sub
  while IFS= read -r main; do
    for sub in "$main" "${main%.jsonl}"/subagents/agent-*.jsonl; do
      [ -f "$sub" ] || continue
      jq -c --arg sid "$(basename "$main" .jsonl)" --arg tp "$main" --arg sub "$sub" --arg main "$main" \
        --arg atype "$(jq -r '.agentType // empty' "${sub%.jsonl}.meta.json" 2>/dev/null || true)" '
        .cwd as $cwd | select(.type == "assistant") | .message.content[] | select(.type == "tool_use" and (.id | startswith("deny-")))
        | {session_id: $sid, transcript_path: $tp, cwd: $cwd, tool_name: .name, tool_input: .input}
        + (if $sub == $main then {} else {agent_id: ($sub | split("/") | last | ltrimstr("agent-") | rtrimstr(".jsonl")), agent_type: $atype} end)' "$sub"
    done
  done < <(transcripts "$1/deny")
}

log_rows() { [ -f "$log" ] && awk 'NR > 1' "$log" | wc -l | tr -d ' ' || echo 0; }

ask_text='sin-flow:plan asks the user no question. Decide the point, write it as a `Ruling:` line in the plan, and go on. If no path is safe, set `status: blocked — <why>` in the plan header and end the turn.'
suite_text='An implementer runs only the spec files that its brief names. Run `bundle exec rspec <those files>`. If the brief orders this exact command, write `RULING_NEEDED: the brief orders a whole-project run` in the return block and finish.'

for rule in plan-ask impl-suite; do
  case "$rule" in
    plan-ask) option=CLAUDE_PLUGIN_OPTION_HOOK_PLAN_ASK text=$ask_text marked=1 ;;
    impl-suite) option=CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE text=$suite_text marked=2 ;;
  esac
  inputs=$(marked_inputs "$rule")
  expect_eq "$rule marked calls" "$marked" "$(grep -c . <<<"$inputs")"

  rm -f "$log"
  while IFS= read -r hook_input; do
    out=$(printf '%s' "$hook_input" | bash "$guard")
    expect_eq "$rule off output" "" "$out"
  done <<<"$inputs"
  expect_eq "$rule off log" "0" "$(log_rows)"

  while IFS= read -r hook_input; do
    out=$(printf '%s' "$hook_input" | env "$option=log" bash "$guard")
    expect_eq "$rule log output" "" "$out"
  done <<<"$inputs"
  expect_eq "$rule log rows" "$marked" "$(log_rows)"
  expect_eq "$rule log columns" "$rule log" "$(awk -F'\t' 'NR == 2 { print $4, $5 }' "$log")"
  expect_eq "$rule log header" "time sid stage rule mode agent_type tool detail" "$(sed -n 1p "$log" | tr '\t' ' ')"

  rm -f "$log"
  while IFS= read -r hook_input; do
    out=$(printf '%s' "$hook_input" | env "$option=block" bash "$guard")
    expect_eq "$rule block decision" "deny" "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$out")"
    expect_eq "$rule block text" "$text" "$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$out")"
  done <<<"$inputs"
  expect_eq "$rule block rows" "$marked" "$(log_rows)"

  rm -f "$log"
  out=$(bash "$replay" "$rule" $(transcripts "$rule/allow") | tail -1)
  expect_eq "$rule replay allow" "matches 0" "${out##* · }"
  out=$(bash "$replay" "$rule" $(transcripts "$rule/deny") | tail -1)
  expect_eq "$rule replay deny" "matches $marked" "${out##* · }"
  expect_eq "$rule replay log" "0" "$(log_rows)"
done

out=$(bash "$replay" impl-suite $(transcripts impl-suite/deny))
out=$(sed -n 1p <<<"$out" | cut -f1,2)
expect_eq "replay match line" "MATCH impl-suite	bundle exec rspec" "$out"

inputs=$(marked_inputs impl-suite)
first=$(sed -n 1p <<<"$inputs")

write_profile 'gates.whole_project: ["bin/ci"]
'
out=$(printf '%s' "$first" | CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=block bash "$guard")
expect_eq "whole_project replaces gates.commands" "" "$out"
out=$(jq -c '.tool_input.command = "cd app && bin/ci"' <<<"$first" | CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=block bash "$guard" | jq -r '.hookSpecificOutput.permissionDecision')
expect_eq "whole_project entry" "deny" "$out"
out=$(jq -c '.tool_input.command = "bin/ci --fast"' <<<"$first" | CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=block bash "$guard")
expect_eq "whole_project plus one argument" "" "$out"
write_profile 'gates.whole_project: not a list
'
out=$(printf '%s' "$first" | CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=block bash "$guard")
expect_eq "whole_project unreadable" "" "$out"
write_profile ""

out=$(jq -c '.agent_type = ""' <<<"$first" | CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=block bash "$guard")
expect_eq "no agent type" "" "$out"
out=$(jq -c '.agent_type = "implementer"' <<<"$first" | CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=block bash "$guard" | jq -r '.hookSpecificOutput.permissionDecision')
expect_eq "short agent type" "deny" "$out"
out=$(jq -c '.tool_input.command = "echo \"open quote && bundle exec rspec"' <<<"$first" | CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=block bash "$guard")
expect_eq "open quote" "" "$out"
out=$(printf 'not json' | CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=block bash "$guard"; echo "rc $?")
expect_eq "bad input" "rc 0" "$out"
out=$(printf '%s' "$first" | CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=loud bash "$guard")
expect_eq "unknown mode" "" "$out"
mv "$flow/profiles/demo" "$flow/profiles/demo.away"
out=$(printf '%s' "$first" | CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=block bash "$guard"; echo "rc $?")
expect_eq "no profile" "rc 0" "$out"
mv "$flow/profiles/demo.away" "$flow/profiles/demo"

jq -n --argjson o '{"hook_impl_suite": "block"}' '{pluginConfigs: {"sin-flow@test": {options: $o}}}' > "$HOME/.claude/settings.json"
out=$(printf '%s' "$first" | bash "$guard" | jq -r '.hookSpecificOutput.permissionDecision')
expect_eq "stored option" "deny" "$out"
out=$(printf '%s' "$first" | CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE=off bash "$guard")
expect_eq "environment wins over the stored option" "" "$out"
rm "$HOME/.claude/settings.json"
expect_eq "manifest defaults" "off off" "$(jq -r '.userConfig | "\(.hook_plan_ask.default) \(.hook_impl_suite.default)"' "$root/.claude-plugin/plugin.json")"

jq -e . "$root/hooks/hooks.json" >/dev/null || fail "hooks.json is not valid JSON"
expect_eq "Stop keeps work-commit" "1" "$(jq '[.hooks.Stop[].hooks[].command | select(test("work-commit\\.sh"))] | length' "$root/hooks/hooks.json")"
expect_eq "rule-guard entry" "Bash|AskUserQuestion 15" "$(jq -r '.hooks.PreToolUse[] | select(.hooks[0].command | test("rule-guard\\.sh")) | "\(.matcher) \(.hooks[0].timeout)"' "$root/hooks/hooks.json")"
expect_eq "exec-guard entry" "1" "$(jq '[.hooks.PreToolUse[].hooks[].command | select(test("exec-guard\\.sh"))] | length' "$root/hooks/hooks.json")"

echo "ok: $cases cases"

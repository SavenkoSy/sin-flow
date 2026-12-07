#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$root/skills/learning/scripts"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

export HOME="$scratch/home"
export FLOW_HOME="$scratch/flow"
export FLOW_LEARNING_DIR="$scratch/learning"
proj="$HOME/.claude/projects/-demo"
mkdir -p "$proj" "$FLOW_HOME" "$FLOW_LEARNING_DIR"
runs="$scratch/rows.tsv"
printf 'date\trepo\tstage\tn\tsession_id\taccount\tmodel\tstart\tend\tturns\tuser_turns\tctx_first_k\tctx_last_k\thandoff\tlimit_hits\tskill\n' > "$runs"

row() { printf '2026-01-02\tacme\t%s\t%s\t%s\tmain\topus\t-\t-\t%s\t%s\t10\t100\t%s\t0\tsin-flow:%s\n' "$1" "$2" "$3" "$4" "$5" "${6:-0}" "$1" >> "$runs"; }
assistant() { jq -nc --arg id "$2" --arg m "${3:-claude-opus-9}" --arg t "2026-01-02T10:${4:-00}:00.000Z" '{type:"assistant", timestamp:$t, message:{id:$id, model:$m, usage:{input_tokens:1000, cache_creation_input_tokens:0, cache_read_input_tokens:100000, output_tokens:1000}, content:[{type:"text", text:"working"}]}}' >> "$1"; }
user() { jq -nc --arg x "$2" --arg t "2026-01-02T10:${3:-01}:00.000Z" '{type:"user", timestamp:$t, message:{content:$x}}' >> "$1"; }
session() {
  local sid=$1 messages=$2 i
  for i in $(seq 1 "$messages"); do assistant "$proj/$sid.jsonl" "m$i"; done
}

for k in 01 02 03 04 05 06 07 08 09 10 11 12; do
  turns=10; user_turns=1
  [ "$k" = 02 ] && user_turns=5
  [ "$k" = 07 ] && turns=1
  row exec "$k" "sess$k-0000-0000" "$turns" "$user_turns"
  session "sess$k-0000-0000" 2
done
row exec 13 "sess13-0000-0000" 10 1
row plan 1 "plan01-0000-0000" 10 0 1
row plan 2 "plan02-0000-0000" 10 0 1
session plan01-0000-0000 1
session plan02-0000-0000 1

assistant "$proj/sess01-0000-0000.jsonl" m1
user "$proj/sess02-0000-0000.jsonl" "please do it another way" 05
assistant "$proj/sess02-0000-0000.jsonl" m9 claude-opus-9 06
jq -nc '{type:"attachment", timestamp:"2026-01-02T10:30:00.000Z", attachment:{text:"CTX GUARD: context is above the limit"}}' >> "$proj/sess03-0000-0000.jsonl"
user "$proj/sess04-0000-0000.jsonl" $'[Subagent hand-back]\nMODE: gate\nSTATUS: red\nPROFILE: acme\nNOTE: 3 failures\n' 20
user "$proj/sess05-0000-0000.jsonl" $'[Subagent hand-back]\nMODE: gate\nSTATUS: red\nPROFILE: acme\n' 10
user "$proj/sess05-0000-0000.jsonl" $'[Subagent hand-back]\nMODE: gate\nSTATUS: green\nPROFILE: acme\n' 12
user "$proj/sess05-0000-0000.jsonl" $'[Subagent hand-back]\nMODE: ship\nSTATUS: done\nPROFILE: acme\nPR: https://example.com/acme/shop/pull/7 (created)\n' 14
user "$proj/sess05-0000-0000.jsonl" $'[Subagent hand-back]\nMODE: commit\nSTATUS: done\nPROFILE: acme\n' 55
user "$proj/sess05-0000-0000.jsonl" $'[Subagent hand-back]\nthe template says\nMODE: gate | local | commit | ship\nSTATUS: green | red | done | blocked\n' 56
mkdir -p "$proj/sess06-0000-0000/subagents"
for i in 1 2 3; do assistant "$proj/sess06-0000-0000/subagents/agent-a.jsonl" "s$i" claude-fable-9; done
assistant "$proj/sess06-0000-0000/subagents/agent-a.jsonl" s3 claude-fable-9

agent() {
  local dir="$proj/$1-0000-0000/subagents" file
  mkdir -p "$dir"
  file="$dir/agent-$2.jsonl"
  jq -nc --arg t "$3" --arg d "$4" '{agentType:$t, description:$d}' > "$dir/agent-$2.meta.json"
  jq -nc --arg x "$5" '{type:"user", message:{content:$x}}' >> "$file"
  jq -nc --arg id "c$(wc -l < "$file" | tr -d ' ')" --argjson out "$6" '{type:"assistant", message:{id:$id, model:"model-of-no-family", usage:{output_tokens:$out}}}' >> "$file"
}
resume='The coordinator sent a message while you were working:'
agent sess08 a sin-flow:implementer "Unit A: the cursor" "Unit A of plan 7. Brief: briefs/unit-A.md" 300
agent sess08 b sin-flow:reviewer "Lens code" "LENS: code" 700
agent sess09 a sin-flow:implementer "Unit A: the cursor" "Unit A of plan 8." 500
agent sess09 b sin-flow:shipper "Final gate" $'mode: gate\nlabel: final' 500
agent sess09 c sin-flow:shipper "Open the PR" $'mode: ship\nprofile: acme' 400
agent sess10 a sin-flow:implementer "Unit A: the cursor" "Unit A of plan 9." 60
jq -nc --arg x "$resume fix round 1" '{type:"user", message:{content:[{type:"tool_result", content:"ok"}, {type:"text", text:$x}]}}' >> "$proj/sess10-0000-0000/subagents/agent-a.jsonl"
jq -nc '{type:"assistant", message:{id:"after-a-tool-result", model:"model-of-no-family", usage:{output_tokens:40}}}' >> "$proj/sess10-0000-0000/subagents/agent-a.jsonl"
agent sess10 a sin-flow:implementer "Unit A: the cursor" "$resume"$'\nFix round 1. The coverage audit found one requirement with no test.' 600
agent sess10 a sin-flow:implementer "Unit A: the cursor" "$resume"$'\nThe user reviewed the page. Rename the button.' 100
agent sess10 b sin-flow:read-only-analyst "Coverage audit of unit A" "What did the brief require that no test asserts?" 200
agent sess11 a sin-flow:implementer "Visual check 9" "Follow reference/visual-check.md." 900
agent sess11 b sin-flow:implementer "Unit B: the form" "Unit B of plan 9." 100
agent sess12 a sin-flow:implementer "Unit A: the cursor" "Unit A of plan 10." 400
agent sess12 b sin-flow:qa-designer "Conditions" "Write the conditions." 600
agent sess12 c general-purpose "Draw a diagram" "Draw the flow." 500
agent sess12 d sin-flow:read-only-analyst "Read the callers" "List each caller of the cursor." 100
tail -1 "$proj/sess12-0000-0000/subagents/agent-d.jsonl" >> "$proj/sess12-0000-0000/subagents/agent-d.jsonl"

out="$scratch/out"
"$S/scorecard.sh" "$runs" "$out" >/dev/null
field() { awk -F'\t' -v sid="$1" -v c="$2" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == c) k = i; next } $4 == sid { print $k }' "$out/sessions.tsv"; }

[ "$(wc -l < "$out/sessions.tsv" | tr -d ' ')" = 16 ] || fail "case 1: 15 rows and a header, got $(wc -l < "$out/sessions.tsv")"
[ "$(field sess01-0 cost)" = 0.09 ] || fail "case 2: a repeated message id counts once, cost $(field sess01-0 cost)"
[ "$(field sess01-0 ctx_max_k)" = 101 ] || fail "case 3: ctx_max_k $(field sess01-0 ctx_max_k)"
[ "$(field sess13-0 transcript)" = no ] || fail "case 4: a row with no transcript says no"
[ "$(field sess03-0 guard_events)" = 1 ] || fail "case 5: guard_events $(field sess03-0 guard_events)"
[ "$(field sess03-0 events)" = "guard@01-02T10:30" ] || fail "case 5: events $(field sess03-0 events)"
[ "$(field sess04-0 final_gate)" = red ] || fail "case 6: final_gate $(field sess04-0 final_gate)"
[ "$(field sess05-0 gates)/$(field sess05-0 red_gates)/$(field sess05-0 final_gate)/$(field sess05-0 fix_rounds)" = 2/1/green/1 ] || fail "case 7: gates of sess05: $(field sess05-0 gates)/$(field sess05-0 red_gates)/$(field sess05-0 final_gate)/$(field sess05-0 fix_rounds)"
[ "$(field sess05-0 pr)" = "https://example.com/acme/shop/pull/7" ] || fail "case 8: pr $(field sess05-0 pr)"
[ "$(field sess05-0 max_gap_min)" = 41 ] || fail "case 9: max_gap_min $(field sess05-0 max_gap_min)"
[ "$(field sess06-0 cost_by_family)" = "fable=0.20,opus=0.09" ] || fail "case 10: cost_by_family $(field sess06-0 cost_by_family)"
[ "$(field sess06-0 cost_sub)/$(field sess06-0 sub_agents)" = 0.20/1 ] || fail "case 10: subagent cost $(field sess06-0 cost_sub)/$(field sess06-0 sub_agents)"

"$S/flag.sh" "$out" 2026-01-02 >/dev/null
pick() { awk -F'\t' -v sid="$1" '$4 == sid { print $6 ":" $7 }' "$out/flags.tsv"; }
[ "$(pick sess02-0)" = flag:turns ] || fail "case 11: user turns above the median: $(pick sess02-0)"
[ "$(pick sess03-0)" = flag:guard ] || fail "case 12: a guard event: $(pick sess03-0)"
[ "$(pick sess04-0)" = flag:gate ] || fail "case 13: a red final gate: $(pick sess04-0)"
[ "$(pick sess05-0)" = sample:- ] || [ "$(pick sess05-0)" = skip:- ] || fail "case 14: a red gate that ended green is clean: $(pick sess05-0)"
[ "$(pick sess06-0)" = flag:cost ] || fail "case 15: cost above the p90: $(pick sess06-0)"
[ "$(pick sess07-0)" = flag:short ] || fail "case 16: a short session: $(pick sess07-0)"
[ "$(pick sess13-0)" = missing:- ] || fail "case 17: no transcript: $(pick sess13-0)"
count() { awk -F'\t' -v st="$1" -v p="$2" 'NR > 1 && $1 == st && $6 == p' "$out/flags.tsv" | wc -l | tr -d ' '; }
[ "$(count exec flag)/$(count exec sample)/$(count exec skip)" = 5/2/5 ] || fail "case 18: exec picks $(count exec flag)/$(count exec sample)/$(count exec skip)"
[ "$(count plan sample)" = 2 ] || fail "case 19: a stage with two clean rows reads both"
cp "$out/flags.tsv" "$scratch/first.tsv"
"$S/flag.sh" "$out" 2026-01-02 >/dev/null
cmp -s "$out/flags.tsv" "$scratch/first.tsv" || fail "case 20: the same date gives the same sample"

stage() { awk -F'\t' -v st="$1" -v c="$2" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == c) k = i; next } $4 == st { print $k }' "$out/stages.tsv"; }
[ "$(stage exec sessions_n)/$(stage exec no_transcript)/$(stage exec red_final_gates)/$(stage exec prs)/$(stage exec readers)" = 13/1/1/1/3 ] || fail "case 21: exec summary $(stage exec sessions_n)/$(stage exec no_transcript)/$(stage exec red_final_gates)/$(stage exec prs)/$(stage exec readers)"
[ "$(stage plan zero_user_turn_sessions)/$(stage plan handoffs)/$(stage plan readers)" = 2/2/1 ] || fail "case 22: plan summary"

header=$(head -1 "$out/stages.tsv")
[ "${header##*readers}" = $'\tcorrected_prs\tcorrected_qa_found\tbuild_out_pct\tverify_out_pct\tother_out_pct\tverify_share\tverify_sessions\towner_wait_h\tclean_prs\tprs_per_user_turn' ] || fail "case 30: the header ends with the outcome columns and the class columns"
[ "$(cut -f17 <<<"$header")" = post_pr_defects ] || fail "case 30: post_pr_defects stays column 17"
[ "$(stage exec corrected_prs)/$(stage exec corrected_qa_found)" = na/na ] || fail "case 31: no outcome file gives na: $(stage exec corrected_prs)/$(stage exec corrected_qa_found)"
printf 'pr\trepo\tmerged_at\tdays\tcorrected\tcommits\tqa_found\np1\tacme\t-\t14\tyes\tabc\tyes\np2\tacme\t-\t14\tyes\tdef\tno\np3\tacme\t-\t14\tno\t-\tyes\n' > "$out/outcome-new.tsv"
"$S/flag.sh" "$out" 2026-01-02 >/dev/null
[ "$(stage exec corrected_prs)/$(stage exec corrected_qa_found)" = 2/3/1 ] || fail "case 32: exec outcome $(stage exec corrected_prs)/$(stage exec corrected_qa_found)"
[ "$(stage plan corrected_prs)/$(stage plan corrected_qa_found)" = na/na ] || fail "case 32: another stage stays na"
rm "$out/outcome-new.tsv"
"$S/flag.sh" "$out" 2026-01-02 >/dev/null
[ "$(stage exec owner_wait_h)/$(stage exec clean_prs)" = na/na ] || fail "case 43: no owner file gives na: $(stage exec owner_wait_h)/$(stage exec clean_prs)"
[ "$(stage exec prs_per_user_turn)" = 0.06 ] || fail "case 44: PRs for each user turn: $(stage exec prs_per_user_turn)"
[ "$(stage plan owner_wait_h)/$(stage plan clean_prs)/$(stage plan prs_per_user_turn)" = na/na/na ] || fail "case 45: another stage stays na"
printf 'pr\trepo\tstate\twait_h\tlate_commits\np1\tacme\tMERGED\t50.0\t2\np2\tacme\tMERGED\t1.0\t0\np3\tacme\tMERGED\t3.0\t1\np4\tacme\tMERGED\t2.0\t0\np5\tacme\tMERGED\t4.0\t0\np6\tacme\tOPEN\t-\t3\n' > "$out/owner.tsv"
"$S/flag.sh" "$out" 2026-01-02 >/dev/null
[ "$(stage exec owner_wait_h)/$(stage exec clean_prs)" = 3.0/3/5 ] || fail "case 46: the median wait of 5 merged PRs and the PRs with no later commit: $(stage exec owner_wait_h)/$(stage exec clean_prs)"
printf 'pr\trepo\tstate\twait_h\tlate_commits\np1\tacme\tMERGED\t50.0\t2\np2\tacme\tMERGED\t1.0\t0\n' > "$out/owner.tsv"
"$S/flag.sh" "$out" 2026-01-02 >/dev/null
[ "$(stage exec owner_wait_h)/$(stage exec clean_prs)" = na/1/2 ] || fail "case 47: under 5 merged PRs the wait is na: $(stage exec owner_wait_h)/$(stage exec clean_prs)"
rm "$out/owner.tsv"
"$S/flag.sh" "$out" 2026-01-02 >/dev/null

card="$FLOW_LEARNING_DIR/scorecard.tsv"
printf 'date\told\theader\n' > "$card"
"$S/scorecard.sh" append "$out" exec=4 >/dev/null
[ "$(head -1 "$card")" = "$(head -1 "$out/stages.tsv")" ] || fail "case 23: a header-only card with other columns is replaced"
[ "$(wc -l < "$card" | tr -d ' ')" = 3 ] || fail "case 23: two stage rows, got $(wc -l < "$card")"
[ "$(awk -F'\t' '$4 == "exec" { print $17 }' "$card")/$(awk -F'\t' '$4 == "plan" { print $17 }' "$card")" = 4/na ] || fail "case 24: post_pr_defects"
"$S/scorecard.sh" append "$out" >/dev/null 2>&1
[ "$(wc -l < "$card" | tr -d ' ')" = 3 ] || fail "case 25: a second append of one run adds no row"

turns=$("$S/turns.sh" "$out" exec)
grep -q '^## sess02-0 acme 02$' <<<"$turns" || fail "case 26: turns names the session"
grep -q 'USER: please do it another way' <<<"$turns" || fail "case 26: turns holds the user line"
[ "$(grep -c 'ASSISTANT: working' <<<"$turns")" = 2 ] || fail "case 27: one assistant line before and one after"

mkdir -p "$FLOW_LEARNING_DIR/2026-01-02"
printf '# Digest\n\n- Stage exec.\n- Sessions covered:\n  aaaaaaa1 aaaaaaa2\n  aaaaaaa3\n- Read: aaaaaaa1\n- No transcript: bbbbbbb1\n\n## 1. Timeline\ncccccccc\n' > "$FLOW_LEARNING_DIR/2026-01-02/flow-exec.md"
[ "$("$S/covered-sids.sh" | tr '\n' ' ')" = "aaaaaaa1 aaaaaaa2 aaaaaaa3 " ] || fail "case 28: only the Sessions covered block counts: $("$S/covered-sids.sh" | tr '\n' ' ')"

all_flagged="$scratch/all-flagged"
mkdir -p "$all_flagged"
awk -F'\t' 'NR == 1 || $4 == "sess03-0"' "$out/sessions.tsv" > "$all_flagged/sessions.tsv"
"$S/flag.sh" "$all_flagged" 2026-01-02 >/dev/null
[ "$(awk -F'\t' 'NR > 1 { print $4 ":" $6 }' "$all_flagged/flags.tsv")" = "sess03-0:flag" ] || fail "case 29: a run with no clean session keeps its flagged rows: $(cat "$all_flagged/flags.tsv")"

classes() { echo "$(field "$1" out_build)/$(field "$1" out_verify)/$(field "$1" out_other)"; }
[ "$(classes sess08-0)" = 300/700/0 ] || fail "case 33: an implementer is BUILD and a reviewer is VERIFY: $(classes sess08-0)"
[ "$(classes sess09-0)" = 500/500/400 ] || fail "case 34: a shipper gate is VERIFY and a shipper ship is OTHER: $(classes sess09-0)"
[ "$(classes sess10-0)" = 200/800/0 ] || fail "case 35: each resumed segment gets its own class, and a tool result starts no segment: $(classes sess10-0)"
[ "$(classes sess11-0)" = 100/900/0 ] || fail "case 36: the visual check is VERIFY: $(classes sess11-0)"
[ "$(classes sess12-0)" = 400/600/600 ] || fail "case 37: a QA agent is VERIFY, and other agents are OTHER with a repeated message id counted once: $(classes sess12-0)"
[ "$(classes sess06-0)" = 0/0/0 ] || fail "case 38: an agent with no prompt has no class: $(classes sess06-0)"
[ "$(stage exec build_out_pct)/$(stage exec verify_out_pct)/$(stage exec other_out_pct)" = 25/58/17 ] || fail "case 39: exec class shares $(stage exec build_out_pct)/$(stage exec verify_out_pct)/$(stage exec other_out_pct)"
[ "$(stage exec verify_share)/$(stage exec verify_sessions)" = 70/5 ] || fail "case 40: the median of 50, 60, 70, 80 and 90 on 5 sessions: $(stage exec verify_share)/$(stage exec verify_sessions)"
[ "$(stage plan verify_out_pct)/$(stage plan verify_share)/$(stage plan verify_sessions)" = na/na/na ] || fail "case 41: another stage stays na"
few="$scratch/few"
mkdir -p "$few"
grep -v $'\tsess12-0\t' "$out/sessions.tsv" > "$few/sessions.tsv"
"$S/flag.sh" "$few" 2026-01-02 >/dev/null
[ "$(awk -F'\t' '$4 == "exec" { print $(NF - 4) "/" $(NF - 3) }' "$few/stages.tsv")" = na/4 ] || fail "case 42: under 5 sessions the share is na: $(awk -F'\t' '$4 == "exec" { print $(NF - 4) "/" $(NF - 3) }' "$few/stages.tsv")"

echo "ok: 47 cases"

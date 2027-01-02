#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

options '{"coordinator":"on","front_max_live":0}'
export CLAUDE_CODE_SESSION_ID=s1
live_tab() { printf '{"ok":true,"result":{"terminals":[{"handle":"term_u1","title":"x","agentIdentity":"claude"}]}}' > "$FAKE/terminal-list.json"; }
n=0
begin() {
  n=$((n + 1))
  ft="ft$n"
  reset
  runrun
  workerok
  mk "$ft"
  addu "$ft" u1 -
  sets "$ft" u1 stage ingest state live handle term_u1 dispatch ctx_u1 cwd "$scratch"
  printf '{"ok":true,"result":{"messageId":"msg_a1"}}' > "$FAKE/ask.json"
  live_tab
  worker "$ft" u1 ask "Which name does the button have?
Search or Find" >/dev/null
  worker "$ft" u1 want sin-flow:plan /p/seed.md - - "$scratch" plan-x >/dev/null
  clear
}
brief() { cat "$FLOW_HOME/fronts/$ft/briefs/u1-plan.txt"; }

begin
run co inbox "$ft"
has "case 1: an open question does not hold the next stage" "$out" "run now: sin-flow-front next $ft 2, an open question of u1 does not hold it"
run co answer "$ft" 1 owner "Find"
eq "case 1: exit 0" "$rc" 0
has "case 1: the line" "$out" "answered 1: the next stage of u1 gets it"
eq "case 1: the old tab gets nothing" "$(count 'orchestration reply') $(count 'orchestration send')" "0 0"
eq "case 1: the row waits" "$(mailcell "$ft" 1 state)" answered-unsent
worker "$ft" u1 report done "seed ready" >/dev/null
rm -f "$FAKE/terminal-list.json"
run co next "$ft" 2
eq "case 1: next: $out" "$rc" 0
has "case 1: the brief of the next stage" "$(brief)" "An answer that came after the hand-off. It replaces the default in the file: Which name does the button have? Search or Find → Find"
eq "case 1: then it is answered" "$(mailcell "$ft" 1 state)" answered
co set "$ft" u1 state planned
co open "$ft" u1 >/dev/null
lacks "case 1: a later brief does not repeat it" "$(brief)" "An answer that came"
case_done

begin
worker "$ft" u1 report done "seed ready" >/dev/null
rm -f "$FAKE/terminal-list.json"
co next "$ft" 2 >/dev/null
co set "$ft" u1 dispatch ctx_plan
clear
run co answer "$ft" 1 owner "Find"
eq "case 2: a stage that runs gets it" "$(count 'orchestration send --to dispatch:ctx_plan --subject answer 1 --body Find --json') $(count 'orchestration reply')" "1 0"
eq "case 2: answered" "$(mailcell "$ft" 1 state)" answered
case_done

begin
co seen "$ft" 2
addu "$ft" u2 -
sets "$ft" u2 dispatch ctx_u2 state live
worker "$ft" u2 ask "And the color?" >/dev/null
clear
co answer "$ft" 3 owner "Blue" >/dev/null
eq "case 3: with no hand-off the reply goes back" "$(count 'orchestration reply --id msg_a1 --body Blue --json')" 1
run co inbox "$ft"
lacks "case 3: no hand-off row" "$out" "run now:"
case_done

begin
sets "$ft" u1 place cloud
co answer "$ft" 1 owner "Find" >/dev/null
sets "$ft" u1 state planned stage exec target /p/seed.md extra -
clear
printf 'already: a cloud session works on demo 12-3 since today\n' > "$FAKE/handoff.out"
run co open "$ft" u1
eq "case 4: a session that runs already did not get it, so the row stays" "$rc $(mailcell "$ft" 1 state)" "0 answered-unsent"
has "case 4: in the inbox" "$(co inbox "$ft")" "answered-unsent"
sets "$ft" u1 state planned
rm "$FAKE/handoff.out"
clear
run co open "$ft" u1
has "case 4: the cloud session gets the late answer: $out" "$(grep '^handoff ' "$CALLS")" "sin-flow:exec /p/seed.md An answer that came after the hand-off. It replaces the default in the file: Which name does the button have? Search or Find → Find"
eq "case 4: then it is answered" "$rc $(mailcell "$ft" 1 state)" "0 answered"
case_done

begin
worker "$ft" u1 report done "seed ready" >/dev/null
co seen "$ft" 3
run co next "$ft" 2
eq "case 5: a report that was marked as seen is a report: $out" "$rc" 0
begin
worker "$ft" u1 report done "the seed is ready" >/dev/null
co seen "$ft" 3
worker "$ft" u1 want sin-flow:exec /p/plan.md - - "$scratch" exec-x >/dev/null
run co next "$ft" 4
eq "case 5: an old report is no report of this stage" "$rc $out" "3 waits: the report of u1"
case_done

begin
mk other
printf 'run_other\tterm_other\tx\n' > "$FLOW_HOME/fronts/other/coordinator"
clear
run co tell "$ft" other "The list of homes is on stage now"
eq "case 6: tell" "$rc $out" "0 told: other"
eq "case 6: it goes to the Run of the other front" "$(count "orchestration send --to run:run_other --subject from the coordinator of $ft --body The list of homes is on stage now --json")" 1
has "case 6: the log" "$(tail -1 "$FLOW_HOME/fronts/$ft/log.tsv")" "tell other: The list of homes"
run co tell "$ft" nobody "x"
eq "case 6: no such front" "$rc" 1
: > "$FLOW_HOME/fronts/other/coordinator"
run co tell "$ft" other "x"
eq "case 6: a front with no coordinator" "$rc" 1
has "case 6: its line" "$out" "no coordinator runs other"
run env ORCA_TERMINAL_HANDLE=term_x sin-flow-front tell "$ft" other "x"
eq "case 6: only the coordinator" "$rc" 1
printf '{"ok":false,"error":{"message":"run not found"}}' > "$FAKE/send.json"
echo 1 > "$FAKE/send.rc"
printf 'run_other\tterm_other\tx\n' > "$FLOW_HOME/fronts/other/coordinator"
run co tell "$ft" other "x"
eq "case 6: a failed send" "$rc" 4
has "case 6: its cause" "$out" "not sent: run not found"
case_done

begin
printf '{"ok":false,"error":{"message":"no agent"}}' > "$FAKE/worker-start.json"
echo 1 > "$FAKE/worker-start.rc"
sets "$ft" u1 state planned handle -
run co open "$ft" u1
has "case 7: a tab with no agent names the way out" "$out" "next: sin-flow-front close $ft u1, then sin-flow-front set $ft u1 state planned, then sin-flow-front open $ft u1"
run co open "$ft" u1
has "case 7: a second open too" "$out" "waits: u1 is tab-only, not planned. next: sin-flow-front close $ft u1"
case_done

echo "front-talk: $cases cases ok"

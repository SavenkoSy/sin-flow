#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-merge-lib.sh"

fresh
word
for n in 21 22 23 24 25 26 27 28 29; do pr "$n" "src/f$n.ts" "echo $n > src/f$n.ts" 1; unit "u$n" "$n"; done
edit 21 '.statusCheckRollup[0].conclusion = "FAILURE"'
edit 22 '.author.login = "colleague"'
decision 23 human ui
decision 24 human human-path
decision 25 human review
decision 26 human state; edit 26 '.isDraft = true | .mergeStateStatus = "DRAFT"'
edit 27 '.mergeStateStatus = "DIRTY"'
edit 28 '.headRefOid = "1111111111111111111111111111111111111111"'
edit 29 '.reviewDecision = "CHANGES_REQUESTED"'
run co merge fm --dry
has "case 4: red" "$out" "#21 u21 · you: red: ci"
has "case 4: another person" "$out" "#22 u22 · the owner: a PR of colleague"
has "case 4: ui" "$out" "#23 u23 · the owner: ui"
has "case 4: a CI file" "$out" "#24 u24 · the owner: human-path"
has "case 4: review is for the coordinator" "$out" "#25 u25 · you: settle: review"
has "case 4: conflict" "$out" "#27 u27 · you: a conflict with stage"
has "case 4: no decision for the head" "$out" "#28 u28 · you: run sin-flow-automerge"
has "case 4: changes" "$out" "#29 u29 · you: the reviewer asks for changes"
eq "case 4: only the draft that the exec reported is ready" "$(order)" "26 "
run co settle fm u23 ui "looks fine"
eq "case 4: ui is not to settle" "$rc" 2
co settle fm u25 review "two low rows" >/dev/null
co word fm pr u23 "yes, merge it" >/dev/null
co word fm repo demo stage "go, CI files too" human-path >/dev/null
run co merge fm
eq "case 4: the settled one, the one with his word, the CI one and the draft: $out" "$(awk -F'\t' '$12 == "merged" { printf "%s ", $1 }' "$(units fm)")" "u23 u24 u25 u26 "
eq "case 4: a draft is made ready first" "$(count 'gh pr ready 26 -R acme/app')" 1
edit 22 '.headRefOid = "2222222222222222222222222222222222222222"'
co word fm repo demo none "stop, I look myself" >/dev/null
run co merge fm --dry
has "case 4: he took the word back" "$out" "#28 u28 · the owner: no standing word"
case_done

fresh 'qa.check: on
coordinator.merge: stage "always, until I say stop"
'
pr 31 src/alone.ts 'echo b > src/alone.ts' 5
unit u31 31
run co merge fm --dry
eq "case 5: the word of the profile holds in each front" "$(order)" "31 "
printf '%s' '{"allow":["Owner Word: `sin-flow-front merge` in acme/app is approved"]}' > "$FAKE/auto.json"
run co rights fm
has "case 5: who, where and by which rule" "$out" 'demo: this coordinator merges into stage, by his word in the profile demo: "always, until I say stop"'
has "case 5: GitHub is asked" "$out" "GitHub allows squash"
has "case 5: the auto mode rule" "$out" 'the auto mode rule "Owner Word" names it'
has "case 5: the honest test" "$out" 'run `sin-flow-front merge fm` in this session'
printf '%s' '{"allow":["Other: x"]}' > "$FAKE/auto.json"
echo '{"viewerPermission":"READ","squashMergeAllowed":true}' > "$GH/repo"
run co rights fm
has "case 5: a missing rule is a gap" "$out" 'GAP: no auto mode rule names `sin-flow-front merge` for acme/app'
has "case 5: a missing right is a gap" "$out" "GAP: GitHub gives READ"
profile
run co rights fm
has "case 5: no word" "$out" "demo: the owner merges, base stage. No standing word. ASK him before he goes"
case_done

one
run co merge fm --dry
eq "case 9: ready one time" "$(order)" "61 "
: > "$GH/down.61"
run co merge fm --dry
eq "case 9: an unread PR is not ready" "$(order)" ""
has "case 9: the reason" "$out" "#61 u61 · wait: gh gave no answer"
rm "$GH/down.61"
: > "$GH/nouser"
run co merge fm --dry
has "case 9: no login is no answer" "$out" "wait: gh does not say who is signed in"
rm "$GH/nouser"
case_done

late_case() {
  one
  late 61 "$2"
  run co merge fm
  nothing "case 10: $1"
  has "case 10: $1: the reason" "$out" "#61 u61 not merged: $3"
}
late_case "a red check" '{"statusCheckRollup":[{"name":"ci","conclusion":"FAILURE"}]}' "red: ci"
late_case "a running check" '{"statusCheckRollup":[{"name":"ci","status":"IN_PROGRESS"}]}' "the checks run"
late_case "changes requested" '{"reviewDecision":"CHANGES_REQUESTED"}' "the reviewer asks for changes"
late_case "another base" '{"baseRefName":"production"}' "its base is production now, not stage"
late_case "a new head" '{"headRefOid":"1111111111111111111111111111111111111111"}' "a newer commit came in"
late_case "a draft" '{"isDraft":true,"mergeStateStatus":"DRAFT"}' "a person turned it into a draft after the report"
late_case "blocked" '{"mergeStateStatus":"BLOCKED"}' "the merge state is BLOCKED"
late_case "merged by a person" '{"state":"MERGED"}' "it is MERGED already"
one
late 61 '{"mergeStateStatus":"UNKNOWN"}'
echo '{"mergeStateStatus":"CLEAN"}' > "$GH/pr.61.3"
run co merge fm
eq "case 10: UNKNOWN is read again" "$rc $(count 'gh pr merge 61')" "0 1"
case_done

one
edit 61 '.reviews = [{author: {login: "rev"}, state: "APPROVED", submittedAt: "2026-01-01T00:00:00Z"}, {author: {login: "rev"}, state: "CHANGES_REQUESTED", submittedAt: "2026-01-02T00:00:00Z"}, {author: {login: "rev"}, state: "COMMENTED", body: "", submittedAt: "2026-01-03T00:00:00Z"}]'
run co merge fm --dry
has "case 12: a change request with an empty decision" "$out" "you: the reviewer asks for changes: rev"
edit 61 '.reviews = [] | .latestReviews = [{author: {login: "rev"}, state: "CHANGES_REQUESTED"}] | .reviewDecision = "APPROVED"'
run co merge fm --dry
has "case 12: one reviewer against an approval" "$out" "you: the reviewer asks for changes: rev"
one 'review.request: rev
'
run co merge fm --dry
has "case 12: a review was asked" "$out" "wait: no review yet"
edit 61 '.latestReviews = [{author: {login: "rev"}, state: "APPROVED"}]'
run co merge fm --dry
eq "case 12: an approval counts with an empty decision" "$(order)" "61 "
one 'merge.after_approval: lead
'
edit 61 '.latestReviews = [{author: {login: "rev"}, state: "APPROVED"}]'
run co merge fm --dry
has "case 12: the approval of the named person" "$out" "wait: no approval of lead yet"
case_done

one
comment() { jq -n --arg u "$1" '[{id: 5, user: {login: $u}, created_at: "2026-01-02T00:00:00Z", body: "wait\nplease"}]' > "$GH/talk.issues.61.comments"; }
comment colleague
run co merge fm --dry
has "case 13: a comment with no answer" "$out" "you: a comment has no answer: colleague wait please"
comment 'deploy[bot]'
run co merge fm --dry
eq "case 13: a bot is no person" "$(order)" "61 "
rm "$GH/talk.issues.61.comments"
edit 61 '.reviews = [{author: {login: "colleague"}, state: "COMMENTED", body: "not today", submittedAt: "2026-01-02T00:00:00Z"}]'
echo '[{"id":7,"state":"COMMENTED","body":"not today","user":{"login":"colleague","type":"User"},"submitted_at":"2026-01-02T00:00:00Z"}]' > "$GH/talk.pulls.61.reviews"
run co merge fm --dry
has "case 13: the text of a review" "$out" "you: a comment has no answer: colleague not today"
edit 61 '.comments = [{author: {login: "me"}, createdAt: "2026-01-03T00:00:00Z"}]'
run co merge fm --dry
eq "case 13: an answer ends it" "$(order)" "61 "
case_done

one
edit 61 '.isDraft = true | .mergeStateStatus = "DRAFT"'
run co merge fm
nothing "case 14: a draft after the report" 0
has "case 14: the owner decides" "$out" "the owner: a person turned it into a draft after the report"
co word fm pr u61 "yes, the draft too" >/dev/null
run co merge fm
eq "case 14: his yes for the draft" "$rc $(count 'gh pr ready 61') $(count 'gh pr merge 61')" "0 1 1"
one
co word fm pr u61 "yes" >/dev/null
edit 61 '.isDraft = true | .mergeStateStatus = "DRAFT"'
run co merge fm
nothing "case 14: a yes before the draft" 0
case_done

one
red > "$GH/runs"
run co merge fm
nothing "case 15: a red base" 5
has "case 15: no run again of a commit of another person" "$out" "the failed jobs do not run again by themselves: this front did not merge feedfacef"
eq "case 15: no run again" "$(count 'gh run rerun')" 0
has "case 15: the way out" "$out" "nothing merges into stage. Only the PR that repairs it: sin-flow-front merge fm --repair <unit>"
pr 62 src/shared.ts 'sed -i.b s/one/ONE/ src/shared.ts; rm -f src/*.b' 6
unit u62 62
rm -f "$GH/runs.n"
red > "$GH/runs.1"
green > "$GH/runs"
run co merge fm --repair u62
has "case 15: the repair is named" "$out" "u62 goes in as the repair of stage"
eq "case 15: only the repair merges: $out" "$rc $(cellof fm u61 state) $(cellof fm u62 state)" "0 pr merged"
run co merge fm --repair nobody
eq "case 15: an unknown unit" "$rc" 1
clear
run co merge fm --repair u61
nothing "case 15: a repair of a green base" 3
has "case 15: the base is not red" "$out" "stage is not red, so nothing goes in as a repair"
run co merge fm --dry --repair u61
eq "case 15: no dry repair" "$rc" 2
one
echo '[{"databaseId":1,"status":"in_progress","conclusion":null,"workflowName":"CI","headBranch":"stage"}]' > "$GH/runs"
run co merge fm
nothing "case 15: a base with no result" 5
has "case 15: no result" "$out" "no result for feedfacef after"
lacks "case 15: no result is not red" "$out" "--repair"
green > "$GH/runs.1"
rm -f "$GH/runs.n"
run co merge fm
eq "case 15: no result after the merge" "$rc $(cellof fm u61 state)" "5 merged"
has "case 15: the QA opens" "$out" "next: sin-flow-front open fm qa-demo"
case_done

one 'coordinator.merge: stage "always"
qa.check: on
'
mk fb
co word fb repo demo stage "here too" >/dev/null
run co word fm repo demo none "stop, all of it"
has "case 20: the other front is named" "$out" "the front fb too: none"
mk fc
for one in fm fb fc; do
  run co rights "$one" demo
  has "case 20: no word in $one" "$out" "demo: the owner merges, base stage. STOPPED: he took his word back at $(date -u '+%Y-%m-%d')"
done
co word fb repo demo stage "go again" >/dev/null
run co rights fb demo
has "case 20: a new word" "$out" "demo: this coordinator merges into stage, by his word in front.md"
run co rights fc demo
has "case 20: it holds for its front only" "$out" "STOPPED"
has "case 20: the way back" "$out" "\`profile\` in place of the branch starts the word of the profile again"
run co word fm repo demo profile "always again"
has "case 20: the profile word starts again in the other front" "$out" "the front fc too: as the profile says"
mk fe
for one in fm fc fe; do
  run co rights "$one" demo
  has "case 20: the word of the profile in $one" "$out" "demo: this coordinator merges into stage, by his word in the profile demo"
done
co word fm repo demo none "stop" >/dev/null
run co rights fe demo
has "case 20: a second stop" "$out" "STOPPED"
case_done

fresh '' ''
run co word fm repo demo stage "in stage without me"
has "case 21: the word names the gap" "$out" 'GAP: the profile demo has no `merge.auto: shadow`'
run co rights fm demo
has "case 21: the start card names it" "$out" 'GAP: the profile demo has no `merge.auto: shadow`'
pr 61 src/alone.ts 'echo b > src/alone.ts' 5
unit u61 61
rm "$FLOW_HOME/automerge.tsv"
run co merge fm --dry
has "case 21: his yes is the way" "$out" "the owner: no merge.auto in the profile demo, so it needs his yes"
co word fm pr u61 "yes" >/dev/null
run co merge fm --dry
eq "case 21: with his yes" "$(order)" "61 "
case_done

one
co word fm pr u61 "yes, merge it" >/dev/null
co word fm repo demo none "stop, merge nothing" >/dev/null
run co merge fm
nothing "case 23: a stop ends the yes to one PR" 0
has "case 23: the owner decides" "$out" "#61 u61 · the owner: no standing word"
co word fm pr u61 'this one now, "merge: demo none " is over' >/dev/null
run co merge fm
eq "case 23: a yes after the stop holds" "$rc $(cellof fm u61 state)" "0 merged"
one
co word fm repo demo none "wait" >/dev/null
mk fb
addu fb u71 -; sets fb u71 pr "$(url 61)" state pr
co word fb pr u71 "yes" >/dev/null
run co merge fb --dry
eq "case 23: a yes in another front" "$(order)" "61 "
co word fm repo demo none "stop, all fronts" >/dev/null
run co merge fb --dry
eq "case 23: a stop in this front ends it" "$(order)" ""
case_done

one
echo '[{"databaseId":1,"status":"completed","conclusion":"success","workflowName":"CI","headBranch":"stage"},{"databaseId":2,"status":"waiting","conclusion":"","workflowName":"Release","headBranch":"stage"},{"databaseId":3,"status":"completed","conclusion":"action_required","workflowName":"Fork","headBranch":"stage"}]' > "$GH/runs"
echo '{"workflowName":"Release","jobs":[{"name":"build","status":"completed","conclusion":"success","steps":[]},{"name":"deploy","status":"waiting","conclusion":"","steps":[]}]}' > "$GH/jobs"
run co merge fm
eq "case 24: a deploy that waits for an approval is no red check" "$rc $(cellof fm u61 state)" "0 merged"
has "case 24: it is named" "$out" "Not a check: Fork, Release waits for an approval"
one
echo '[{"databaseId":2,"status":"waiting","conclusion":"","workflowName":"CI","headBranch":"stage"}]' > "$GH/runs"
echo '{"workflowName":"CI","jobs":[{"name":"test","status":"completed","conclusion":"failure","steps":[]},{"name":"deploy","status":"waiting","conclusion":"","steps":[]}]}' > "$GH/jobs"
run co merge fm
nothing "case 24: a failed test beside a deploy that waits" 5
has "case 24: it is red" "$out" "red: CI at feedfacef"
case_done

for kind in name deployment; do
  one
  green > "$GH/runs.1"
  red > "$GH/runs"
  echo 'FAIL x' > "$GH/log"
  if [ "$kind" = name ]; then echo '{"workflowName":"CI","jobs":[{"name":"all","status":"completed","conclusion":"failure","steps":[{"name":"Deploy to stage"}]}]}' > "$GH/jobs"
  else echo '[{"log_url":"https://github.com/acme/app/actions/runs/9/job/5"}]' > "$GH/deploys"; fi
  run co merge fm
  eq "case 25: a red run that deploys, by its $kind" "$rc $(cellof fm u61 state) $(count 'gh run rerun')" "5 merged 0"
  has "case 25: the line, by its $kind" "$out" "the failed jobs do not run again by themselves: the run 9 can deploy"
done
one
green > "$GH/runs.1"
echo '[{"databaseId":9,"status":"completed","conclusion":"failure","workflowName":"CI","headBranch":"stage","attempt":2}]' > "$GH/runs"
echo 'FAIL x' > "$GH/log"
run co merge fm
eq "case 25: a second attempt does not run again" "$rc $(count 'gh run rerun')" "5 0"
case_done

echo "front-merge-word: $cases cases ok"

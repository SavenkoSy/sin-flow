#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-merge-lib.sh"

export FLOW_FRONT_WAIT_SLEEP=0.1 FLOW_FRONT_WAIT_MAX=0
at() { perl -MTime::Local=timegm -e '@t = $ARGV[0] =~ /^(\d+)-(\d+)-(\d+) (\d+):(\d+)/; print timegm(0, $t[4], $t[3], $t[2], $t[1] - 1, $t[0])' "$1"; }
clock() { FLOW_FRONT_NOW=$(at "$1"); export FLOW_FRONT_NOW; }
approve() { edit "$1" ".reviewDecision = \"APPROVED\" | .reviews = [{author: {login: \"bot\"}, state: \"APPROVED\", submittedAt: \"2026-12-27T10:00:00Z\"}, {author: {login: \"Lead\"}, state: \"APPROVED\", submittedAt: \"$2\"}]"; }
by_lead() {
  fresh 'merge.by: lead
merge.zone: Europe/Kyiv
'
  rm -rf "${FLOW_HOME:?}/reminders"
  pr 61 src/alone.ts 'echo b > src/alone.ts' 5
  edit 61 '.title = "Faster list"'
  unit u61 61
}
due() { grep -F 'reminder due:' <<<"$out" || true; }
waits() { run co wait "${1:-fm}"; }

by_lead
run co rights fm
has "case 1: who merges" "$out" "demo: lead merges, base stage, as the profile says"
run co merge fm --dry
has "case 1: no approval yet" "$out" "#61 u61 · wait: lead merges here and has not approved it yet"
approve 61 2026-12-28T14:20:00Z
run co merge fm
has "case 1: approved" "$out" "#61 u61 · wait: lead merges, approved 2026-12-28T14:20:00Z"
nothing "case 1" 0
edit 61 '.reviews += [{author: {login: "bot"}, state: "APPROVED", submittedAt: "2026-12-28T18:00:00Z"}]'
run co merge fm --dry
has "case 1: a later approval of another person does not count" "$out" "#61 u61 · wait: lead merges, approved 2026-12-28T14:20:00Z"
edit 61 '.reviewDecision = "" | .reviews |= map(select(.author.login == "bot"))'
run co merge fm --dry
has "case 1: only another person approved" "$out" "#61 u61 · wait: lead merges here and has not approved it yet"
approve 61 2026-12-28T14:20:00Z
edit 61 '.isDraft = true'
run co merge fm --dry
has "case 1: a draft" "$out" "#61 u61 · you: it is a draft, so lead cannot merge it"
edit 61 '.isDraft = false | .author.login = "colleague"'
run co merge fm --dry
has "case 1: the PR of another person" "$out" "#61 u61 · the owner: no standing word for a merge into stage"
edit 61 '.author.login = "me"'
echo '[{"id":1,"state":"COMMENTED","body":"why?","submitted_at":"2026-12-28T15:00:00Z","user":{"login":"rev","type":"User"}}]' > "$GH/talk.pulls.61.reviews"
edit 61 '.reviews += [{author: {login: "rev"}, state: "COMMENTED", body: "why?", submittedAt: "2026-12-28T15:00:00Z"}]'
run co merge fm --dry
has "case 1: a comment with no answer" "$out" "#61 u61 · you: a comment has no answer"
case_done

by_lead
approve 61 2026-12-28T14:20:00Z
word
run co merge fm --dry
eq "case 2: a standing word of the owner comes first" "$(order)" "61 "
fresh 'merge.by: me
'
pr 61 src/alone.ts 'echo b > src/alone.ts' 5
unit u61 61
run co merge fm --dry
has "case 2: the user is the one who merges" "$out" "#61 u61 · the owner: no standing word"
case_done

by_lead
approve 61 2026-12-28T10:00:00Z
clock "2026-12-28 11:59"
waits
has "case 3: the approval is news" "$out" "lead merges, approved 2026-12-28T10:00:00Z"
eq "case 3: no reminder before two hours" "$(due)" ""
clock "2026-12-28 12:00"
waits
eq "case 3: after two hours" "$(due)" "$(printf 'reminder due: %s · lead\tready text: "Faster list" %s is approved and green. Please merge it' "$(url 61)" "$(url 61)")"
waits
eq "case 3: one time in a day" "$(due)" ""
mk fo
addu fo u61 -
sets fo u61 pr "$(url 61)" state pr
waits fo
eq "case 3: one mark for all fronts" "$(due)" ""
clock "2026-12-29 06:59"
waits
eq "case 3: 08:59 in that zone" "$(due)" ""
clock "2026-12-29 07:00"
waits
has "case 3: the next working day" "$(due)" "reminder due: $(url 61)"
eq "case 3: one mark stays" "$(ls "$FLOW_HOME/reminders" | wc -l | tr -d ' ')" 1
case_done

by_lead
approve 61 2027-01-01T14:30:00Z
for when in "2027-01-01 16:30" "2027-01-02 11:00" "2027-01-03 11:00"; do
  clock "$when"
  waits
  eq "case 4: no reminder at $when" "$(due)" ""
done
clock "2027-01-04 07:30"
waits
has "case 4: Monday" "$(due)" "reminder due:"
case_done

by_lead
approve 61 2026-12-28T10:00:00Z
edit 61 '.baseRefName = "feature"'
clock "2026-12-28 13:00"
echo '[{"number":60}]' > "$GH/based"
waits
eq "case 5: a PR on top of an open PR" "$(due)" ""
: > "$GH/based"
waits
eq "case 5: GitHub gives no list" "$(due)" ""
echo '[]' > "$GH/based"
waits
has "case 5: a release branch" "$(due)" "reminder due:"
case_done

unset FLOW_FRONT_NOW
fresh
pr 71 src/alone.ts 'echo b > src/alone.ts' 5
unit u71 71
word
co set fm u71 state live
run co merge fm --dry
has "case 6: no report and no yes" "$out" "#71 u71 · wait: the worker did not report it as ready"
co word fm pr u71 "yes" >/dev/null
run co merge fm --dry
eq "case 6: his yes for the PR counts with no second report" "$(order)" "71 "
case_done

fresh
word
pr 72 src/alone.ts 'echo b > src/alone.ts' 5
unit u72 72
decision 72 human gate,review
run co merge fm --dry
has "case 7: two reasons of the coordinator" "$out" "#72 u72 · you: settle: gate review"
co settle fm u72 gate "ran again, green" >/dev/null
co settle fm u72 review "two low rows" >/dev/null
run co merge fm --dry
eq "case 7: both settled" "$(order)" "72 "
case_done

echo "front-due: $cases cases ok"

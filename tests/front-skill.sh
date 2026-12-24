#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }
has() { grep -qF -- "$2" "$1" && ok || fail "$1 misses [$2]"; }

line='**Under a coordinator.** The brief of this session names a front and a unit → read `${CLAUDE_PLUGIN_ROOT}/skills/coordinator/reference/worker.md` first and follow it. In each other session, skip this line.'
for s in ingest plan exec review qa; do
  f="$root/skills/$s/SKILL.md"
  n=$(grep -cxF -- "$line" "$f" || true)
  [ "$n" = 1 ] && ok || fail "$s holds the worker line $n times"
  cloud=$(grep -n '^\*\*Cloud session\.\*\*' "$f" | cut -d: -f1)
  at=$(grep -nxF -- "$line" "$f" | cut -d: -f1)
  [ "$at" = "$((cloud + 3))" ] && [ -z "$(sed -n "$((cloud + 2))p" "$f")" ] && ok || fail "$s: the worker line is not after the cloud line and one empty line"
done

skill="$root/skills/coordinator/SKILL.md"
worker="$root/skills/coordinator/reference/worker.md"

grep -qx 'name: coordinator' "$skill" && ok || fail "the skill name"
grep -q '^description: ' "$skill" && ok || fail "the skill description"
grep -qxF 'argument-hint: "<front> [adopt | continue:]"' "$skill" && ok || fail "the skill argument-hint"
has "$skill" 'The grid role of this session is `coordinator`'
has "$skill" '`qa`'

[ -f "$worker" ] && ok || fail "no worker.md"
has "$worker" 'sin-flow-front ask'
has "$worker" 'sin-flow-front report'
has "$skill" 'A question with no such line is always the owner'"'"'s.'
has "$skill" 'Answer it with a yes only when a line of `## Decisions` names the same change.'
has "$skill" 'quote that line in the answer'
has "$worker" 'only when it quotes a line of `## Decisions`'
has "$worker" 'An answer with no quoted line is no yes for such a change.'

section() { awk -v h="## $1." 'index($0, h) == 1 { f = 1; next } /^## / { f = 0 } f' "$skill"; }
at() { grep -nF -- "$2" <<<"$1" | head -1 | cut -d: -f1 || true; }

next_stage=$(section 6)
close_at=$(at "$next_stage" 'sin-flow-front close <front> <unit> --stop')
set_at=$(at "$next_stage" 'sin-flow-front set <front> <unit> <column> <value>')
open_at=$(at "$next_stage" 'sin-flow-front open <front> <unit>')
seen_at=$(at "$next_stage" 'sin-flow-front seen <front> <n>')
[ -n "$close_at" ] && [ -n "$set_at" ] && [ -n "$open_at" ] && [ -n "$seen_at" ] && ok || fail "section 6 misses the seen, the close, the set or the open"
[ "$seen_at" -lt "$close_at" ] && [ "$close_at" -lt "$set_at" ] && [ "$set_at" -lt "$open_at" ] && ok || fail "section 6 must mark seen, close, set planned, then open"
has_in() { case "$2" in *"$3"*) ok ;; *) fail "$1 misses [$3]" ;; esac; }
case "$next_stage" in *'sin-flow-front answer'*) fail "section 6 answers a tab that ended" ;; *) ok ;; esac
has "$worker" 'sin-flow-handoff <the arguments of the stage> && sin-flow-front report done "$(cat <file>)"'
has "$skill" 'gh pr merge <number> -R <owner/repo> --<method> --match-head-commit <sha>'
has "$skill" 'His word holds for that PR at that head.'
has "$worker" 'The coordinator merges on the word of the owner'
has_in "section 6 sets the state last" "$next_stage" 'Set the state last.'

loop=$(section 4)
wake=$(awk '/^On each wake:/ { f = 1 } f' <<<"$loop")
has_in "a timer wake starts the next timer" "$wake" 'If the end of your background `sleep 1200` caused this wake, start one new background Bash `sleep 1200`.'
has_in "a mail wake starts no timer" "$wake" 'If Orca mail caused this wake, the timer still runs, so start no timer.'
has_in "a successor or a restart starts the first timer" "$wake" 'If section 1 sent you to these steps (a successor or a restart), no timer runs in this session, so start one background Bash `sleep 1200`.'
last_wake_step=$(grep -E '^[0-9]+\. ' <<<"$wake" | tail -1)
case "$last_wake_step" in *'sleep 1200'*) ok ;; *) fail "the last wake step is not the timer: $last_wake_step" ;; esac

merge_rules=$(section 7)
has_in "a done report with no merge and no PR" "$merge_rules" 'A `done` report with no `merged <sha>`, no PR and no `next` row for the unit → set the state `done`'
has_in "a done report with an open PR keeps the tab" "$merge_rules" 'A `done` report with no `merged <sha>` and an open PR in the `pr` column of `sin-flow-front status` → set the state `pr`'
has_in "a pr unit is checked on each wake" "$merge_rules" 'A unit in the state `pr` → on each wake'
has_in "a merged pr unit runs the QA step" "$merge_rules" 'A merged PR → set the state `merged`, do the QA step below'
qa_step=$(grep -F -- '- The QA step, for a PR that a person merged.' <<<"$merge_rules" || true)
[ -n "$qa_step" ] && ok || fail "section 7 has no QA step"
has_in "the QA step reads qa.check" "$qa_step" 'sin-flow-profile <key> get qa.check'
has_in "the QA step takes on and manual" "$qa_step" 'When it prints `on` or `manual`'
has_in "the QA step skips a PR with a row" "$qa_step" 'When no row holds the PR url and the inbox holds no `next` row of the stage `qa` for the unit'
has_in "the QA step writes the waiting row" "$qa_step" 'sin-flow-qa wait <key> <id> <mergeCommit.oid> <pr>'
has_in "the QA step opens the QA stage only for on" "$qa_step" 'With `on`, then do steps 2 to 4 of section 6 with the stage `sin-flow:qa`'
before_wait=${qa_step%%sin-flow-qa wait <key>*}
case "$before_wait" in *'sin-flow-qa waiting <key>'*) ok ;; *) fail "the QA step must read the waiting list before it writes a row" ;; esac

has_in "a draft PR is made ready before the merge" "$merge_rules" 'run `gh pr ready <number> -R <owner/repo>` first'
has_in "the merge commit is read after the merge" "$merge_rules" '`gh pr view <number> -R <owner/repo> --json mergeCommit --jq .mergeCommit.oid`'
has_in "the unit of an own merge stays live" "$merge_rules" '`sin-flow-front set <front> <unit> state live`'
has_in "the worker gets the merge commit" "$merge_rules" 'Send `merged <merge commit>` to the worker'
has_in "a go-ahead block sets the state pr" "$merge_rules" 'or that waits for the go-ahead before a merge → set the state `pr`'
has "$worker" 'sends `merged <merge commit>` as mail'
has "$worker" '`merge.sh` only removes the branch and the worktree and updates the base'
has "$worker" 'sin-flow-front report blocked "go-ahead to merge <PR url>"'
grep -qF 'go-ahead before the merge. See' "$worker" && fail "worker.md still lists the go-ahead as an ask" || ok

team_loop="$root/skills/exec/reference/team-loop.md"
has "$team_loop" 'a `WAKE merged` takes this same path'
has "$team_loop" 'the `qa.check: manual` line of `reference/after-pr.md` § Solo step 4'
grep -qF '`qa.check: manual` → `sin-flow-qa wait <key> <id> <sha> <PR url>`' "$root/skills/exec/reference/after-pr.md" && ok || fail "after-pr.md misses the manual wait line that team-loop.md names"

start=$(section 1)
for entry in '`continue:` in the arguments' 'The front exists and `continue:` is absent'; do
  entry_line=$(grep -F -- "$entry" <<<"$start")
  has_in "the resume path goes to the wake steps" "$entry_line" 'go to the wake steps of section 4'
done

request_at=$(at "$start" 'fronts/<front>/request.md')
home_at=$(at "$start" 'sin-flow-front home <front>')
start_at=$(at "$start" 'Run `sin-flow-front start <front>`.')
[ -n "$request_at" ] && [ -n "$home_at" ] && [ -n "$start_at" ] && [ "$request_at" -lt "$home_at" ] && [ "$home_at" -lt "$start_at" ] && ok || fail "a new front must write the request, run home, then start"
has_in "the opened home stops this session" "$start" '`home: opened` → tell the user in one line where the coordinator runs, and stop.'
has_in "the start folder gives its CLAUDE.md" "$start" 'Read the `CLAUDE.md` of that folder one time'
has_in "the previous tab closes only when it is idle" "$start" 'When it shows that the tab is idle, run `orca terminal close --terminal <handle> --tab`.'
has_in "a later task writes its ids to the row" "$merge_rules" 'write its `dispatchId` and its `taskId` to the columns `dispatch` and `task`'
has "$worker" 'sin-flow-front report done --task <id> --dispatch <id> "<the message>"'

close_rules=$(section 8)
has_in "section 8 never closes a pr unit" "$close_rules" 'Leave the tab of a unit in the state `pr` open.'
has_in "section 8 names tab-only" "$close_rules" 'A unit in the state `tab-only`'
tab_close=$(at "$close_rules" 'Run `sin-flow-front close <front> <unit>`. Then set the state `planned`')
tab_open=$(at "$close_rules" 'Then run `sin-flow-front open <front> <unit>`.')
[ -n "$tab_close" ] && [ "$tab_close" = "$tab_open" ] && ok || fail "the tab-only rule must close, set planned, then open"
has_in "section 8 names starting" "$close_rules" 'A unit that stays in the state `starting` with no tab means that an `open` died. Run `sin-flow-front set <front> <unit> state planned`. Then run `sin-flow-front open <front> <unit>`.'

front="$root/bin/sin-flow-front"
coord_subs=" home start add open adopt set seen log status inbox answer steer close account successor codex take whois sweep "
worker_subs=" ask report want whoami "
for sub in $(grep -ohE 'sin-flow-front [a-z]+' "$skill" | awk '{print $2}' | sort -u); do
  case "$coord_subs" in *" $sub "*) ok ;; *) fail "SKILL.md names sin-flow-front $sub, not a coordinator subcommand" ;; esac
  grep -qE "^  $sub\) |^  $sub \| |\| $sub[ )|]" "$front" && ok || fail "$sub is not in the dispatch of bin/sin-flow-front"
done
for sub in $(grep -ohE 'sin-flow-front [a-z]+' "$worker" | awk '{print $2}' | sort -u); do
  case "$worker_subs" in *" $sub "*) ok ;; *) fail "worker.md names sin-flow-front $sub, not a worker subcommand" ;; esac
  grep -qE "^  $sub\) |\| $sub[ )|]" "$front" && ok || fail "$sub is not in the dispatch of bin/sin-flow-front"
done
for flag in $(grep -ohE 'sin-flow-front [a-z]+( <[a-z-]+>)* --[a-z]+' "$skill" "$worker" | grep -oE -- '--[a-z]+$' | sort -u); do
  grep -qF -- "$flag" "$front" "$root/bin/front-close.sh" && ok || fail "bin/sin-flow-front has no $flag"
done
for flag in $(grep -ohE 'sin-flow-handoff( [^ `]+)* --[a-z]+' "$skill" "$worker" | grep -oE -- '--[a-z]+$' | sort -u); do
  grep -qF -- "$flag" "$root/bin/sin-flow-handoff" && ok || fail "bin/sin-flow-handoff has no $flag"
done

grep -qE '^\| `/sin-flow:coordinator` \|' "$root/README.md" && ok || fail "README.md misses the coordinator row"
grep -E '"description": "Ticket-to-PR' "$root/.claude-plugin/plugin.json" | grep -qF 'coordinator' && ok || fail "plugin.json description misses coordinator"
grep -E '"description": "Ticket-to-PR' "$root/.claude-plugin/marketplace.json" | grep -qF 'coordinator' && ok || fail "marketplace.json description misses coordinator"
grep -E '^- `stage`:' "$root/skills/learning/SKILL.md" | grep -qF '`coordinator`' && ok || fail "learning stage list misses coordinator"

echo "front-skill: $cases cases ok"

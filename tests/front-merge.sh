#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-merge-lib.sh"

fresh
pr 1 src/shared.ts 'sed -i.b s/one/ONE/ src/shared.ts; rm -f src/*.b' 40
pr 2 src/shared.ts 'sed -i.b s/nine/NINE/ src/shared.ts; rm -f src/*.b' 10
pr 3 src/alone.ts 'echo b > src/alone.ts' 90
pr 4 .github/workflows/ci.yml 'echo fast > .github/workflows/ci.yml' 5
pr 5 db/migrate/1_x.rb 'echo m > db/migrate/1_x.rb' 1
for n in 1 2 3 4 5; do unit "u$n" "$n"; done
run co merge fm --dry
eq "case 1: with no word nothing merges" "$rc" 0
has "case 1: the owner decides" "$out" "#3 u3 · the owner: no standing word for a merge into stage"
has "case 1: the end" "$out" "nothing is ready to merge"
word
has "case 1: the word is a line of Decisions" "$(front_md)" 'merge: demo into stage · "in stage without me"'
run co merge fm --dry
eq "case 1: a dry run exits 0" "$rc" 0
eq "case 1: CI, then no overlap, then the smaller overlap, then the migration" "$(order)" "4 3 2 1 5 "
has "case 1: the overlap is named" "$out" "#2 u2 · shares src/shared.ts with #1"
has "case 1: the migration is a set of its own" "$out" "$(printf 'set 2:\n  5. #5 u5 · a migration, alone and last')"
eq "case 1: two sets" "$(grep -c '^ *set ' <<<"$out")" 2
eq "case 1: a dry run merges nothing" "$(count 'gh pr merge')" 0
eq "case 1: no trial ref stays" "$(git -C "$app" for-each-ref refs/sin-flow)" ""
has "case 1: the live line counts the ready PRs" "$(cat "$FLOW_HOME/fronts/fm/line")" "merge 5 PR"
case_done

clear
run co merge fm
eq "case 2: the merge exits 0: $out" "$rc" 0
eq "case 2: five merges, each at its head" "$(count '--squash --match-head-commit')" 5
eq "case 2: the state of a unit" "$(cellof fm u1 state)" merged
eq "case 2: one QA row for each PR" "$(count 'qa wait demo gh-')" 5
has "case 2: the row holds id, commit and PR" "$(cat "$CALLS")" "qa wait demo gh-5 $(printf '%040d' 5) $(url 5)"
has "case 2: the base" "$out" "green: stage at"
has "case 2: one QA unit" "$out" "next: sin-flow-front open fm qa-demo"
eq "case 2: the QA unit takes the whole list" "$(cellof fm qa-demo stage)|$(cellof fm qa-demo target)|$(cellof fm qa-demo extra)|$(cellof fm qa-demo state)" "sin-flow:qa|demo|-|planned"
[ "$(cellof fm qa-demo cwd)" != "$app" ] || fail "case 2: the QA unit works in the main checkout"
eq "case 2: the lock is gone" "$(ls "$FLOW_HOME/fronts/fm/.merge.pid" 2>/dev/null)" ""
clear
run co merge fm
has "case 2: a second call" "$out" "nothing is ready to merge"
eq "case 2: no second merge" "$rc $(count 'gh pr merge')" "0 0"
case_done

fresh 'qa.check: manual
'
word
pr 11 src/alone.ts 'echo b > src/alone.ts' 5
pr 12 src/alone.ts 'echo c > src/alone.ts' 9
unit u11 11; unit u12 12
run co merge fm
has "case 3: a conflict leaves the set" "$out" "out: #12 u12: a conflict with the set in src/alone.ts"
eq "case 3: the other one merges" "$(cellof fm u11 state) $(cellof fm u12 state)" "merged pr"
eq "case 3: manual opens no QA unit" "$(cellof fm qa-demo state)" ""
eq "case 3: manual writes the row" "$(count 'qa wait demo gh-11')" 1
case_done

fresh
word
pr 41 src/alone.ts 'echo b > src/alone.ts' 5
pr 42 src/shared.ts 'sed -i.b s/one/ONE/ src/shared.ts; rm -f src/*.b' 6
pr 43 db/migrate/1_x.rb 'echo m > db/migrate/1_x.rb' 1
unit u41 41; unit u42 42; unit u43 43
red > "$GH/runs.2"
run co merge fm
eq "case 6: a machine fault runs again one time" "$rc $(count 'gh run rerun 9 -R acme/app --failed')" "0 1"
case_done

for n in 41 42 43; do edit "$n" '.state = "OPEN" | .mergeCommit = null'; sets fm "u$n" state pr; done
rm -f "$GH"/runs.*
green > "$GH/runs.1"
red > "$GH/runs"
echo 'FAIL src/shared.ts > adds one' > "$GH/log"
clear
run co merge fm
eq "case 7: a red base exits 5" "$rc" 5
has "case 7: the bad PR" "$out" "the bad PR: #42 u42, the failed log names src/shared.ts"
eq "case 7: the next set does not start" "$(cellof fm u43 state)" pr
has "case 7: the merged PRs get their QA on a red base too" "$out" "next: sin-flow-front open fm qa-demo"
echo 'FAIL something else' > "$GH/log"
for n in 41 42; do edit "$n" '.state = "OPEN" | .mergeCommit = null'; sets fm "u$n" state pr; done
rm -f "$GH/runs.n"
run co merge fm
has "case 7: no file in the log: the search" "$out" "git bisect start $(printf '%040d' 42) feedface"
case_done

fresh
word
pr 51 src/alone.ts 'echo b > src/alone.ts' 5
unit u51 51
echo '[{"databaseId":3,"status":"completed","conclusion":"cancelled","workflowName":"CI","headBranch":"stage"}]' > "$GH/runs.2"
run co merge fm
eq "case 8: a newer merge took the run over" "$rc" 0
has "case 8: the line" "$out" "a newer merge feedfacef holds 000000000 and has the run now"
eq "case 8: no run again" "$(count 'gh run rerun')" 0
edit 51 '.state = "OPEN" | .mergeCommit = null'; sets fm u51 state pr
: > "$GH/refuse.51"
run co merge fm
eq "case 8: a refused merge exits 4" "$rc" 4
has "case 8: the reason" "$out" "refused: GraphQL: not mergeable"
eq "case 8: the unit waits" "$(cellof fm u51 state)" pr
case_done

git -C "$app" push -q origin stage:production
one
pr 62 src/shared.ts 'sed -i.b s/one/ONE/ src/shared.ts; rm -f src/*.b' 6
unit u62 62
edit 62 '.baseRefName = "production"'
run co word fm pr u62 "yes, release it"
has "case 11: the word holds the base" "$out" "merge: u62 at $(jq -r '.headRefOid[:9]' "$GH/pr.62") into production"
run co merge fm --dry
has "case 11: one group for stage" "$out" "$(printf 'demo → stage\n  set 1:\n  1. #61')"
has "case 11: one group for production" "$out" "$(printf 'demo → production\n  set 1:\n  1. #62')"
sed 's/"stage"/"production"/' "$GH/runs" > "$GH/t" && jq -s add "$GH/runs" "$GH/t" > "$GH/t2" && mv "$GH/t2" "$GH/runs"
run co merge fm
has "case 11: production is checked" "$out" "green: production at 000000000"
has "case 11: stage is checked" "$out" "green: stage at 000000000"
one
edit 61 '.author.login = "colleague"'
co word fm pr u61 "yes" >/dev/null
edit 61 '.baseRefName = "production"'
run co merge fm --dry
eq "case 11: a yes for stage is no yes for production" "$(order)" ""
has "case 11: the owner decides again" "$out" "the owner: no standing word for a merge into production"
case_done

one
pr 63 db/migrate/1_x.rb 'echo m > db/migrate/1_x.rb' 1
unit u63 63
: > "$GH/nosha.61"
run co merge fm
eq "case 16: no merge commit and the old base: stop" "$rc $(cellof fm u61 state) $(cellof fm u63 state)" "5 merged pr"
has "case 16: the reason" "$out" "GitHub does not show the merge commit on stage yet"
one
: > "$GH/nosha.61"
echo '{"sha":"beadbeadbeadbeadbeadbeadbeadbeadbeadbead"}' > "$GH/moved"
run co merge fm
eq "case 16: the head of the base takes its place" "$rc" 0
has "case 16: it is checked" "$out" "green: stage at beadbeadb"
one
: > "$GH/queue.61"
run co merge fm
eq "case 16: a merge queue" "$rc $(cellof fm u61 state)" "4 pr"
has "case 16: the queue" "$out" "GitHub took the merge and the PR is still open"
case_done

one
echo '[]' > "$GH/runs"
run co merge fm
has "case 17: a base with no checks" "$out" "green: stage runs no check on"
one
mv "$scratch/origin.git" "$scratch/away.git"
run co merge fm
mv "$scratch/away.git" "$scratch/origin.git"
nothing "case 17: a failed fetch"
has "case 17: the fetch" "$out" "trial: the fetch failed:"
one
git -C "$app" push -qf origin "stage:refs/pull/61/head"
run co merge fm
nothing "case 17: a push during the trial" 3
has "case 17: the push" "$out" "out: #61 u61: a newer commit came in"
one
sed -i.b "s#^repo.path:.*#repo.path: $scratch/none#" "$FLOW_HOME/profiles/demo/profile.md"
run co merge fm --dry
has "case 17: no checkout" "$out" "so no trial merge"
eq "case 17: the order stands" "$(order)" "61 "
case_done

one
pr 62 src/f62.ts 'echo b > src/f62.ts' 6; unit u62 62
pr 63 src/f63.ts 'echo b > src/f63.ts' 7; unit u63 63
FLOW_FRONT_SET_MAX=2 run co merge fm --dry
eq "case 18: a set holds no more than its limit" "$(grep -c '^ *set ' <<<"$out")" 2
case_done

one
hold() { printf '%s\t%s\n' "$1" "$2" > "$FLOW_HOME/fronts/fm/.merge.pid"; }
hold $$ "$(LC_ALL=C TZ=UTC0 ps -o lstart= -p $$ | sed 's/ *$//')"
run co merge fm
has "case 19: one merge for a front" "$out" "merge: one runs already"
hold $$ "Thu Jan  1 00:00:00 1970"
mkdir -p "$FLOW_HOME/merge-locks"
perl -e 'use Fcntl ":flock"; open(my $f, ">>", $ARGV[0]); flock($f, LOCK_EX); open(my $g, ">", $ARGV[1]); close $g; sleep 60' "$FLOW_HOME/merge-locks/acme-app" "$scratch/held" &
holder=$!
for i in $(seq 1 100); do [ ! -f "$scratch/held" ] || break; sleep 0.1; done
FLOW_FRONT_LOCK_TRIES=2 run co merge fm
nothing "case 19: another front merges in the repo" 3
has "case 19: the line" "$out" "acme/app: another front merges there now, this run waits for it"
kill "$holder"; wait "$holder" 2>/dev/null || true
hold $$ "Thu Jan  1 00:00:00 1970"
: > "$GH/probe"
run co merge fm
[ -f "$GH/held" ] || fail "case 19: a run holds the lock of its repo"
eq "case 19: a reused process id and an old lock file hold nothing" "$rc $(cellof fm u61 state)" "0 merged"
case_done

one
run co merge fm
first=$(cellof fm qa-demo cwd)
trees=$(git -C "$app" worktree list | wc -l)
pr 62 src/f62.ts 'echo b > src/f62.ts' 6; unit u62 62
run co merge fm
has "case 22: a planned QA unit is named again" "$out" "next: sin-flow-front open fm qa-demo"
eq "case 22: it keeps its workspace" "$(cellof fm qa-demo cwd) $(git -C "$app" worktree list | wc -l)" "$first $trees"
sets fm qa-demo state live
pr 63 src/f63.ts 'echo b > src/f63.ts' 6; unit u63 63
run co merge fm
has "case 22: a live QA unit takes the rows" "$out" "qa: qa-demo runs and takes the new rows next"
sets fm qa-demo state closed
pr 64 src/f64.ts 'echo b > src/f64.ts' 6; unit u64 64
sleep 1
run co merge fm
eq "case 22: a closed one starts again" "$(cellof fm qa-demo state)" planned
[ "$(cellof fm qa-demo cwd)" != "$first" ] || fail "case 22: a closed QA unit needs a new workspace"
case_done

echo "front-merge: $cases cases ok"

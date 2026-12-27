#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export FLOW_FRONT_MERGE_SLEEP=0 FLOW_FRONT_STAGE_SLEEP=0 FLOW_FRONT_STAGE_TRIES=8 FLOW_FRONT_STAGE_NONE=2 CLAUDE_CODE_SESSION_ID=s1
export GH="$scratch/gh"
cat > "$scratch/stub/gh" <<'STUB'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >> "$CALLS"
expr=. n=${3##*/}
args=("$@")
for i in "${!args[@]}"; do [ "${args[$i]}" != --jq ] || expr=${args[$((i + 1))]}; done
next() { local k; k=$(($(cat "$GH/$1.n" 2>/dev/null || echo 0) + 1)); echo "$k" > "$GH/$1.n"; if [ -f "$GH/$1.$k" ]; then cat "$GH/$1.$k"; else cat "$GH/$1"; fi; }
case "$1 $2" in
  "pr view") jq -r "$expr" "$GH/pr.$n" ;;
  "pr ready") jq '.isDraft = false | .mergeStateStatus = "CLEAN"' "$GH/pr.$n" > "$GH/t" && mv "$GH/t" "$GH/pr.$n" ;;
  "pr merge")
    [ ! -f "$GH/refuse.$n" ] || { echo "GraphQL: not mergeable" >&2; exit 1; }
    sha=$(printf '%040d' "$n")
    jq --arg s "$sha" '.state = "MERGED" | .mergeCommit = {oid: $s}' "$GH/pr.$n" > "$GH/t" && mv "$GH/t" "$GH/pr.$n" ;;
  "repo view") cat "$GH/repo" ;;
  "run list") next runs ;;
  "run view") cat "$GH/log" ;;
  "run rerun") ;;
  "api user") echo me ;;
  "api "*/status) next marks | jq -c "$expr" ;;
  "api "*/compare/*) echo '{"status":"ahead"}' | jq -r "$expr" ;;
  "api "*/commits/*) jq -r "$expr" "$GH/basehead" ;;
  *) exit 1 ;;
esac
STUB
cat > "$scratch/stub/claude" <<'STUB'
#!/usr/bin/env bash
[ "$1 $2" = "auto-mode config" ] && cat "$FAKE/auto.json" 2>/dev/null
STUB
cat > "$scratch/stub/sin-flow-qa" <<'STUB'
#!/usr/bin/env bash
printf 'qa %s\n' "$*" >> "$CALLS"
cat "$FAKE/qa.out" 2>/dev/null || true
STUB
cat > "$scratch/stub/sin-flow-cloud" <<'STUB'
#!/usr/bin/env bash
printf 'cloud %s\n' "$*" >> "$CALLS"
[ "$1" != place ] || printf 'local\tthe cloud is off\n'
STUB
chmod +x "$scratch/stub/"*

app="$scratch/app"
git init -q -b stage "$app"
echo .claude/ >> "$app/.git/info/exclude"
mkdir -p "$app/src" "$app/.github/workflows"
printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven\neight\nnine\n' > "$app/src/shared.ts"
echo a > "$app/src/alone.ts"
echo ci > "$app/.github/workflows/ci.yml"
git -C "$app" add . && git -C "$app" commit -qm base
git init -q --bare "$scratch/origin.git"
git -C "$app" remote add origin "$scratch/origin.git"
git -C "$app" push -q origin stage
mkdir -p "$FLOW_HOME/profiles/demo"
profile() { printf -- '---\nkey: demo\nrepo.slug: acme/app\nrepo.path: %s\nrepo.base: stage\n%s---\n' "$app" "${1:-}" > "$FLOW_HOME/profiles/demo/profile.md"; }

url() { echo "https://github.com/acme/app/pull/$1"; }
pr() {
  local n=$1 file=$2 cmd=$3 size=$4 head
  git -C "$app" checkout -q -B "b$n" stage
  mkdir -p "$app/$(dirname "$file")"
  (cd "$app" && eval "$cmd")
  git -C "$app" add . && git -C "$app" commit -qm "$n"
  head=$(git -C "$app" rev-parse HEAD)
  git -C "$app" push -qf origin "HEAD:refs/pull/$n/head"
  git -C "$app" checkout -q stage
  jq -n --argjson n "$n" --arg h "$head" --arg f "$file" --argjson s "$size" '{number: $n, title: "t", author: {login: "me"}, state: "OPEN", isDraft: false, baseRefName: "stage", headRefOid: $h, mergeStateStatus: "CLEAN", reviewDecision: "",
    additions: $s, deletions: 0, changedFiles: 1, files: [{path: $f}], reviews: [], comments: [], statusCheckRollup: [{name: "ci", conclusion: "SUCCESS", startedAt: "2026-01-01T00:00:00Z"}], mergeCommit: null}' > "$GH/pr.$n"
  decision "$n" merge -
}
edit() { jq "$2" "$GH/pr.$1" > "$GH/t" && mv "$GH/t" "$GH/pr.$1"; }
decision() { printf '2026-01-01\tdemo\t%s\t%s\ton\t%s\t%s\n' "$(url "$1")" "$(jq -r .headRefOid "$GH/pr.$1")" "$2" "$3" >> "$FLOW_HOME/automerge.tsv"; }
green() { echo '[{"databaseId":1,"status":"completed","conclusion":"success","workflowName":"CI","headBranch":"stage"}]'; }
red() { echo '[{"databaseId":9,"status":"completed","conclusion":"failure","workflowName":"CI","headBranch":"stage"}]'; }
fresh() {
  reset
  rm -rf "$FLOW_HOME/fronts" "$GH" "$FLOW_HOME/automerge.tsv"
  mkdir -p "$GH"
  profile "${1:-qa.check: on
}"
  options '{"coordinator":"on","front_max_live":0}'
  runrun
  green > "$GH/runs"
  echo '{"statuses":[]}' > "$GH/marks"
  echo '{"sha":"feedfacefeedfacefeedfacefeedfacefeedface"}' > "$GH/basehead"
  echo '{"viewerPermission":"WRITE","squashMergeAllowed":true,"mergeCommitAllowed":true,"rebaseMergeAllowed":true}' > "$GH/repo"
  mk fm
}
unit() { addu fm "$1" -; sets fm "$1" pr "$(url "$2")" state pr id "gh-$2" target "/w/gh-$2/plan.md"; }
word() { co word fm repo demo stage "in stage without me" >/dev/null; }
order() { grep -E '^  +[0-9]+\. #' <<<"$out" | sed -E 's/^ *[0-9]+\. #([0-9]+).*/\1/' | tr '\n' ' '; }
front_md() { cat "$FLOW_HOME/fronts/fm/front.md"; }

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

fresh
word
pr 41 src/alone.ts 'echo b > src/alone.ts' 5
pr 42 src/shared.ts 'sed -i.b s/one/ONE/ src/shared.ts; rm -f src/*.b' 6
pr 43 db/migrate/1_x.rb 'echo m > db/migrate/1_x.rb' 1
unit u41 41; unit u42 42; unit u43 43
red > "$GH/runs.1"
run co merge fm
eq "case 6: a machine fault runs again one time" "$rc $(count 'gh run rerun 9 -R acme/app --failed')" "0 1"
case_done

for n in 41 42 43; do edit "$n" '.state = "OPEN" | .mergeCommit = null'; sets fm "u$n" state pr; done
rm -f "$GH"/runs.*
red > "$GH/runs"
echo 'FAIL src/shared.ts > adds one' > "$GH/log"
clear
run co merge fm
eq "case 7: a red base exits 5" "$rc" 5
has "case 7: the bad PR" "$out" "the bad PR: #42 u42, the failed log names src/shared.ts"
eq "case 7: the next set does not start" "$(cellof fm u43 state)" pr
eq "case 7: no QA on a red base" "$(grep -c 'sin-flow-front open' <<<"$out" || true)" 0
echo 'FAIL something else' > "$GH/log"
for n in 41 42; do edit "$n" '.state = "OPEN" | .mergeCommit = null'; sets fm "u$n" state pr; done
run co merge fm
has "case 7: no file in the log: the search" "$out" "git bisect start $(printf '%040d' 42) feedface"
case_done

fresh
word
pr 51 src/alone.ts 'echo b > src/alone.ts' 5
unit u51 51
echo '[{"databaseId":3,"status":"completed","conclusion":"cancelled","workflowName":"CI","headBranch":"stage"}]' > "$GH/runs.1"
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

echo "front-merge: $cases cases ok"

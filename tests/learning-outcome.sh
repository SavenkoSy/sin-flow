#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$root/skills/learning/scripts"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

export HOME="$scratch/home"
export CLAUDE_CONFIG_DIR="$HOME/.claude"
export FLOW_HOME="$scratch/flow"
export FLOW_LEARNING_DIR="$scratch/learning"
export FIX="$scratch/fixtures"
mkdir -p "$HOME" "$FLOW_HOME" "$FIX" "$scratch/bin" "$scratch/run"

cat > "$scratch/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FIX/calls"
arg() { local want=$1; shift; for a in "$@"; do case "$a" in "$want="*) printf '%s\n' "${a#*=}"; return ;; esac; done; }
case "$1 $2" in
  "pr view") cat "$FIX/pr-${3##*/}.json" ;;
  "api -X")
    if [ "$(arg sha "$@")" = gone ]; then echo '{"message":"Not Found","status":"404"}'; exit 1; fi
    f="$FIX/list-$(arg path "$@" | tr / _).json"; if [ -f "$f" ]; then cat "$f"; else echo '[]'; fi ;;
  "api graphql") cat "$FIX/blame-$(arg oid "$@").json" ;;
  "api repos/"*/commits/*) cat "$FIX/commit-${2##*/}.json" ;;
  "api repos/"*) [ -f "$FIX/repo-${2##*/}" ] || exit 1; cat "$FIX/repo-${2##*/}" ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$scratch/bin/gh"
export PATH="$scratch/bin:$PATH"

pr() { jq -n --arg s "$2" --arg at "$3" --arg m "$4" --arg c "$5" --arg f "$6" '{state: $s, mergedAt: (if $at == "" then null else $at end), mergeCommit: (if $m == "" then null else {oid: $m} end), commits: [{oid: $c}], files: [{path: $f}], baseRefName: "main", title: "[GH-41] Show the total"}' > "$FIX/pr-$1.json"; }
later() { jq -n --arg f "$1" --arg p "$2" --arg m "${3:-[GH-41] Show the total of an empty list (#90)}" '{commit: {message: $m}, files: [{filename: "other.rb", patch: "@@ -1,1 +1,1 @@\n-x\n+y"}, {filename: $f, patch: $p}]}'; }
ranges() { jq -n --argjson r "$1" '{data: {repository: {object: {blame: {ranges: ($r | map({startingLine: .[0], endingLine: .[1], commit: {oid: .[2]}}))}}}}}'; }

pr 1 MERGED 2020-01-01T10:00:00Z merge1 own1 app/a.rb
pr 2 MERGED 2020-01-01T10:00:00Z merge2 own2 app/b.rb
pr 3 MERGED "$(date -u +%FT%TZ)" merge3 own3 app/c.rb
pr 4 OPEN "" "" own4 app/d.rb
echo '[{"sha": "merge1", "parents": [{"sha": "base1"}]}, {"sha": "fix1aaaaaaaa", "parents": [{"sha": "parent1"}]}]' > "$FIX/list-app_a.rb.json"
echo '[{"sha": "fix2bbbbbbbb", "parents": [{"sha": "parent2"}]}]' > "$FIX/list-app_b.rb.json"
later app/a.rb $'@@ -3,4 +3,4 @@ def a\n line3\n line4\n-line5\n+line5 fixed\n line6' > "$FIX/commit-fix1aaaaaaaa.json"
later app/b.rb $'@@ -19,3 +19,2 @@\n line19\n-line20\n line21' > "$FIX/commit-fix2bbbbbbbb.json"
ranges '[[1, 4, "old"], [5, 6, "merge1"], [7, 9, "old"]]' > "$FIX/blame-parent1.json"
ranges '[[1, 10, "own2"], [11, 30, "old"]]' > "$FIX/blame-parent2.json"

printf 'stage\trepo\tpr\n' > "$scratch/run/sessions.tsv"
for n in 1 2 3 4; do printf 'exec\tacme\thttps://github.com/o/r/pull/%s\n' "$n" >> "$scratch/run/sessions.tsv"; done
printf 'exec\tacme\tnone\nexec\tacme\thttps://github.com/o/r/pull/1\n' >> "$scratch/run/sessions.tsv"
printf 'date\tkey\tid\tpr\tmerge\tround\tverdict\tp0\tp1\tblocked\tbugs\n' > "$FLOW_HOME/qa.tsv"
printf '2020-01-02\tacme\tGH-1\thttps://github.com/o/r/pull/1\tmerge1\t1\tFAIL\t1\t2\t0\t1\n' >> "$FLOW_HOME/qa.tsv"
printf '2020-01-02\tacme\tGH-2\thttps://github.com/o/r/pull/2\tmerge2\t1\tPASS\t1\t2\t0\t0\n' >> "$FLOW_HOME/qa.tsv"
printf '2020-01-03\tacme\tGH-2\thttps://github.com/o/r/pull/2\tmerge2\t2\tFAIL\t1\t2\t0\t1\n' >> "$FLOW_HOME/qa.tsv"

out=$("$S/outcome.sh" "$scratch/run")
[ "$out" = "outcome off" ] || fail "case 1: the default is off: got $out"
[ ! -e "$FLOW_LEARNING_DIR" ] && [ ! -e "$scratch/run/outcome-new.tsv" ] && [ ! -e "$FIX/calls" ] || fail "case 1: off writes no file and calls nothing"

export CLAUDE_PLUGIN_OPTION_OUTCOME_DAYS=14
out=$("$S/outcome.sh" "$scratch/run")
card="$FLOW_LEARNING_DIR/outcome.tsv"
row() { awk -F'\t' -v pr="https://github.com/o/r/pull/$1" '$1 == pr' "$card" | cut -f3-; }
[ "$out" = "$scratch/run/outcome-new.tsv" ] || fail "case 2: it prints the file of new rows: got $out"
[ "$(wc -l < "$FLOW_LEARNING_DIR/prs.tsv" | tr -d ' ')" = 5 ] || fail "case 3: four PRs and a header in prs.tsv, got $(wc -l < "$FLOW_LEARNING_DIR/prs.tsv")"
[ "$(row 1)" = $'2020-01-01T10:00:00Z\t14\tyes\tfix1aaaa\tyes' ] || fail "case 4: a removed line that blame gives to the merge commit: $(row 1)"
[ "$(row 2)" = $'2020-01-01T10:00:00Z\t14\tno\t-\tyes' ] || fail "case 5: other lines of the same file, and a FAIL of any round: $(row 2)"
[ -z "$(row 3)" ] || fail "case 6: an open window gets no row"
[ -z "$(row 4)" ] || fail "case 7: a PR that is not merged gets no row"
cmp -s "$card" "$scratch/run/outcome-new.tsv" || fail "case 8: outcome-new.tsv holds the rows of this run"
grep -q 'since=2020-01-01T10:00:00Z -f until=2020-01-15T10:00:00Z' "$FIX/calls" || fail "case 9: the window of the commit list"
grep -q 'commits/merge1' "$FIX/calls" && fail "case 10: it read the merge commit as a later commit"

: > "$FIX/calls"
out=$("$S/outcome.sh" "$scratch/run")
[ -z "$out" ] || fail "case 11: a second run prints no file: got $out"
[ "$(wc -l < "$card" | tr -d ' ')" = 3 ] || fail "case 11: a second run adds no row, got $(wc -l < "$card")"
[ "$(wc -l < "$FLOW_LEARNING_DIR/prs.tsv" | tr -d ' ')" = 5 ] || fail "case 11: a second run adds no PR"
grep -q 'pull/1 ' "$FIX/calls" && fail "case 12: a PR with a row is read again"

mkdir -p "$scratch/miss"
: > "$scratch/miss/sessions.tsv"
: > "$FIX/calls"
out=$("$S/outcome.sh" --misses "$scratch/miss")
[ -z "$out" ] && [ ! -s "$FIX/calls" ] || fail "case 13: no outcome file gives no miss row: got $out"
printf 'pr\trepo\tmerged_at\tdays\tcorrected\tcommits\tqa_found\n' > "$scratch/miss/outcome-new.tsv"
printf 'https://github.com/o/r/pull/1\tacme\t-\t14\tyes\tfix1aaaa\tyes\n' >> "$scratch/miss/outcome-new.tsv"
printf 'https://github.com/o/r/pull/2\tacme\t-\t14\tno\t-\tno\n' >> "$scratch/miss/outcome-new.tsv"
printf 'https://github.com/o/r/pull/5\tacme\t-\t14\tyes\tfix5cccc,fix6dddd\tno\n' >> "$scratch/miss/outcome-new.tsv"
later app/e.rb '@@ -1,1 +1,1 @@' > "$FIX/commit-fix5cccc.json"
echo '{}' > "$FIX/commit-fix6dddd.json"
out=$("$S/outcome.sh" --misses "$scratch/miss")
[ "$out" = $'acme\t5\tfix5cccc\tother.rb,app/e.rb\nacme\t5\tfix6dddd\t-' ] || fail "case 14: one row for each commit of a corrected PR that the QA check did not find: got $out"
grep -q 'commits/fix1aaaa' "$FIX/calls" && fail "case 15: it read a commit of a PR that the QA check found"
cmp -s "$card" "$scratch/run/outcome-new.tsv" || fail "case 16: --misses changed the card"
unset CLAUDE_PLUGIN_OPTION_OUTCOME_DAYS
: > "$FIX/calls"
out=$("$S/outcome.sh" --misses "$scratch/miss")
[ -z "$out" ] && [ ! -s "$FIX/calls" ] || fail "case 17: off prints no miss row: got $out"

export CLAUDE_PLUGIN_OPTION_OUTCOME_DAYS=14
jq '.baseRefName = "gone" | .files = [{path: "app/f.rb"}, {path: "app/g.rb"}]' "$FIX/pr-1.json" | jq '.commits = [{oid: "own6"}] | .mergeCommit = {oid: "merge6"}' > "$FIX/pr-6.json"
jq '.baseRefName = "gone"' "$FIX/pr-2.json" > "$FIX/pr-7.json"
printf 'main\n' > "$FIX/repo-r"
echo '[{"sha": "fix6eeeeeeee", "parents": [{"sha": "parent6"}]}]' > "$FIX/list-app_f.rb.json"
cp "$FIX/list-app_f.rb.json" "$FIX/list-app_g.rb.json"
jq -n '{commit: {message: "[GH-41] Round the total"}, files: [{filename: "app/f.rb", patch: "@@ -2,1 +2,1 @@\n-x\n+y"}, {filename: "app/g.rb", patch: "@@ -2,1 +2,1 @@\n-x\n+y"}]}' > "$FIX/commit-fix6eeeeeeee.json"
ranges '[[1, 9, "own6"]]' > "$FIX/blame-parent6.json"
mkdir -p "$scratch/run2"
printf 'stage\trepo\tpr\nexec\tacme\thttps://github.com/o/r/pull/6\nexec\tacme\thttps://github.com/o/s/pull/7\n' > "$scratch/run2/sessions.tsv"
: > "$FIX/calls"
"$S/outcome.sh" "$scratch/run2" > "$scratch/run2/out" 2> "$scratch/run2/err"
[ "$(row 6)" = $'2020-01-01T10:00:00Z\t14\tyes\tfix6eeee\tno' ] || fail "case 18: a base branch that is gone falls back to the default branch: $(row 6)"
[ "$(grep -c 'commits/fix6eeeeeeee' "$FIX/calls")" = 1 ] || fail "case 19: a later commit on two files of one PR is fetched once: $(grep -c 'commits/fix6eeeeeeee' "$FIX/calls")"
[ -z "$(awk -F'\t' '$1 == "https://github.com/o/s/pull/7"' "$card")" ] || fail "case 20: no branch gives no row, the PR stays open"
grep -q 'pull/7: no branch gone on o/s' "$scratch/run2/err" || fail "case 21: no branch prints one line: $(cat "$scratch/run2/err")"
grep -q 'jq: error' "$scratch/run2/err" && fail "case 22: a 404 list prints no jq error"

mkdir -p "$scratch/serial"
FLOW_LEARNING_DIR="$scratch/serial" OUTCOME_JOBS=1 "$S/outcome.sh" "$scratch/run" > /dev/null 2>&1
FLOW_LEARNING_DIR="$scratch/serial" OUTCOME_JOBS=1 "$S/outcome.sh" "$scratch/run2" > /dev/null 2>&1
diff <(sort "$scratch/serial/outcome.tsv") <(sort "$card") > /dev/null || fail "case 23: one job and eight jobs write the same rows"

mkdir -p "$scratch/run3"
printf 'stage\trepo\tpr\nexec\tacme\thttps://github.com/o/r/pull/8\n' > "$scratch/run3/sessions.tsv"
jq '.commits = [{oid: "own8"}] | .mergeCommit = {oid: "merge8"} | .files = [{path: "app/h.rb"}]' "$FIX/pr-1.json" > "$FIX/pr-8.json"
echo '[{"sha": "feat8ffffffff", "parents": [{"sha": "parent8"}]}]' > "$FIX/list-app_h.rb.json"
later app/h.rb $'@@ -2,1 +2,1 @@\n-x\n+y' '[GH-77] Add a currency picker (#91)' > "$FIX/commit-feat8ffffffff.json"
ranges '[[1, 9, "own8"]]' > "$FIX/blame-parent8.json"
"$S/outcome.sh" "$scratch/run3" > /dev/null
[ "$(row 8)" = $'2020-01-01T10:00:00Z\t14\ttouched\tfeat8fff\tno' ] || fail "case 24: a later commit of a different ticket is no correction: $(row 8)"
[ -z "$("$S/outcome.sh" --misses "$scratch/run3")" ] || fail "case 25: a touched PR gives no miss row"

echo "ok: 25 cases"

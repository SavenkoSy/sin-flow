#!/usr/bin/env bash
set -uo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/qa-lib.sh"
export CLAUDE_PID=$$
list="$FLOW_HOME/work/demo/qa-waiting.tsv"
log="$FLOW_HOME/qa.tsv"
url() { echo "https://github.com/o/r/pull/$1"; }
logged() { tail -n +2 "$log" 2>/dev/null; }
today=$(date +%F)

run wait demo 7 abc1234 "$(url 7)"
run wait demo 8 bcd2345 "$(url 8)"
run nothing demo 7 abc1234 "$(url 7)"
expect_eq "nothing rc" 0 "$rc"
expect_eq "nothing prints nothing" "" "$out"
expect_eq "nothing writes one row" "$(row "$today" demo 7 "$(url 7)" abc1234 1 NOTHING 0/0 0/0 0 0)" "$(logged)"
expect_eq "nothing removes only its row" 8 "$(cut -f1 "$list")"

run nothing demo 8 bcd2345
expect_eq "nothing with three values rc" 2 "$rc"
run nothing demo 8 "" "$(url 8)"
expect_eq "nothing with an empty value rc" 2 "$rc"
run nothing ../demo 8 bcd2345 "$(url 8)"
expect_eq "nothing with a key that is a path rc" 2 "$rc"
expect_eq "a refused call writes no row" 1 "$(logged | wc -l | tr -d ' ')"
expect_eq "a refused call keeps the waiting row" 8 "$(cut -f1 "$list")"

rm -f "$list" "$log"
run wait demo id1 aaa1111 "$(url 1)"
run wait demo id2 bbb2222 "$(url 2)"
run wait demo id3 ccc3333 "$(url 3)"
mkdir -p "$FLOW_HOME/work/demo/qa-set-1/qa"
{ row id1 aaa1111 "$(url 1)"; row id2 bbb2222 "$(url 2)"; } > "$FLOW_HOME/work/demo/qa-set-1/qa/set.tsv"
run nothing demo qa-set-1 set set
expect_eq "nothing of a set rc" 0 "$rc"
expect_eq "nothing of a set writes one row for each PR" "$(row "$today" demo qa-set-1 "$(url 1)" aaa1111 1 NOTHING 0/0 0/0 0 0; row "$today" demo qa-set-1 "$(url 2)" bbb2222 1 NOTHING 0/0 0/0 0 0)" "$(logged)"
expect_eq "nothing of a set removes the row of each PR" id3 "$(cut -f1 "$list")"

rm -f "$list" "$log"
printf '#!/usr/bin/env bash\nexit 1\n' > "$scratch/bin/sin-flow-gh"
chmod +x "$scratch/bin/sin-flow-gh"
mkdir -p "$repo/docs"
echo a > "$repo/docs/a.md"
git -C "$repo" add -A
git -C "$repo" commit -q -m "docs (#5)"
docs=$(git -C "$repo" rev-parse HEAD)
keys "qa.live_cmd=echo $docs" "qa.live_wait=0"
run wait demo id5 "$docs" "$(url 5)"
run set demo "$repo"
expect_eq "set drops a docs PR" "NOTHING id5 $(url 5): 1 files, each one a test, a doc or CI" "$out"
expect_eq "set writes the row of a docs PR" "$(row "$today" demo id5 "$(url 5)" "$docs" 1 NOTHING 0/0 0/0 0 0)" "$(logged)"
run waiting demo
expect_eq "set removes the waiting row of a docs PR" "" "$out"

new_qa
plan=$(mktemp -d "$scratch/plan.XXXXXX")
cat > "$plan/progress.md" <<'EOT'
Ruling: the list keeps the old order
Ruling (owner through the front, 10:12): the import runs at night
- Ruling K1: the null stays
New order of the owner: no mail on a test run
Owner (10:20): the button is blue
Owner 11:05 the page has no filter
Owner round 1 return
Ruling needed: who pays
unit 1: done
EOT
run decisions "$qa" "$plan"
expect_eq "each form of a ruling reaches the QA agents" "$(sed -n 1,6p "$plan/progress.md")" "$(cat "$qa/decisions.md")"

echo "qa-nothing: $cases cases passed"

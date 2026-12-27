#!/usr/bin/env bash
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export FLOW_HOME="$scratch/flow"
export CLAUDE_PID=$$
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

run() {
  out=$("$root/bin/sin-flow-qa" "$@" 2>&1)
  rc=$?
}

row() { local IFS=$'\t'; printf '%s\n' "$*"; }

list="$FLOW_HOME/work/demo/qa-waiting.tsv"
run waiting demo
expect_eq "waiting with no file rc" 0 "$rc"
expect_eq "waiting with no file" "" "$out"

run wait demo 7 abc1234 https://github.com/o/r/pull/7
expect_eq "wait rc" 0 "$rc"
expect_eq "wait prints nothing" "" "$out"
run wait demo 8 bcd2345 https://github.com/o/r/pull/8
run waiting demo
expect_eq "waiting prints each row" "$(row 7 abc1234 https://github.com/o/r/pull/7 "$(date +%F)"; row 8 bcd2345 https://github.com/o/r/pull/8 "$(date +%F)")" "$out"

run wait demo 7 cde3456 https://github.com/o/r/pull/9
run waiting demo
expect_eq "wait with a known id replaces the row" "$(row 8 bcd2345 https://github.com/o/r/pull/8 "$(date +%F)"; row 7 cde3456 https://github.com/o/r/pull/9 "$(date +%F)")" "$out"

run done demo 77
expect_eq "done of an unknown id rc" 0 "$rc"
expect_eq "done of an unknown id keeps the rows" 2 "$(wc -l < "$list" | tr -d ' ')"

run done demo 8
expect_eq "done rc" 0 "$rc"
run waiting demo
expect_eq "done removes the row" "$(row 7 cde3456 https://github.com/o/r/pull/9 "$(date +%F)")" "$out"

run done demo 7
run waiting demo
expect_eq "waiting after the last done" "" "$out"
run done demo 7
expect_eq "done with no list rc" 0 "$rc"

run wait demo "7 8" abc1234 https://github.com/o/r/pull/7
expect_eq "wait with a space in the id rc" 2 "$rc"
run wait demo 7 abc1234
expect_eq "wait with three values rc" 2 "$rc"

run wait demo 9 def4567 https://github.com/o/r/pull/9
run hold demo 9
expect_eq "first hold rc" 0 "$rc"
expect_eq "first hold" "held: 9, blocked in 1 of 3 rounds" "$out"
run waiting demo
expect_eq "hold counts the round in a fifth column" "$(row 9 def4567 https://github.com/o/r/pull/9 "$(date +%F)" 1)" "$out"
run hold demo 9
expect_eq "second hold" "held: 9, blocked in 2 of 3 rounds" "$out"
run hold demo 9
expect_eq "third hold rc" 1 "$rc"
expect_eq "third hold" "removed: 9, blocked in 3 rounds" "$out"
run waiting demo
expect_eq "the third hold removes the row" "" "$out"
run hold demo 9
expect_eq "hold of an id not in the list rc" 2 "$rc"
run wait demo 9 def4567 https://github.com/o/r/pull/9
run hold demo 9
run wait demo 9 efa5678 https://github.com/o/r/pull/10
run hold demo 9
expect_eq "a new wait starts the count again" "held: 9, blocked in 1 of 3 rounds" "$out"
run done demo 9

repo="$scratch/repo"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t FLOW_QA_POLL=0
mkdir -p "$scratch/bin"
cat > "$scratch/bin/sin-flow-profile" <<'EOF'
#!/usr/bin/env bash
case "$2 $3" in "get qa.live_cmd") echo "cat $LIVE_FILE" ;; "get qa.live_wait") echo 0 ;; *) exit 1 ;; esac
EOF
printf '#!/usr/bin/env bash\nexit 1\n' | tee "$scratch/bin/gh" > "$scratch/bin/sin-flow-gh"
chmod +x "$scratch"/bin/*
export PATH="$scratch/bin:$PATH" LIVE_FILE="$scratch/live"
git init -q "$repo"
git -C "$repo" commit -q --allow-empty -m start
pull() {
  mkdir -p "$repo/$(dirname "$2")"
  echo "$1" >> "$repo/$2"
  git -C "$repo" add -A
  git -C "$repo" commit -q -m "change (#$1)"
  git -C "$repo" rev-parse HEAD
}
url() { echo "https://github.com/o/r/pull/$1"; }
a=$(pull 1 app/a.rb); b=$(pull 2 app/b.rb); c=$(pull 3 docs/c.md); d=$(pull 4 app/d.rb)
set_of() { sed -n 's/^SET \([^ ]*\) .*/\1/p' <<<"$out"; }

run set demo "$repo"
expect_eq "set with no list" "SET none" "$out"

for n in 1:$a 2:$b 3:$c 4:$d; do run wait demo "id${n%%:*}" "${n#*:}" "$(url "${n%%:*}")"; done
run hold demo id1
echo "$c" > "$LIVE_FILE"
run set demo "$repo"
expect_eq "set takes the live row, skips a held row and drops a docs PR" "$(printf 'HELD id1 %s\nNOT LIVE id4 %s: live commit %s does not hold %s\nNOTHING id3 %s: 1 files, each one a test, a doc or CI\nITEM id2 %s %s' "$(url 1)" "$(url 4)" "$c" "$d" "$(url 3)" "$b" "$(url 2)")" "$out"
expect_eq "one live row makes no set folder" "" "$(ls "$FLOW_HOME/work/demo" | grep qa-set)"
run wait demo id5 "$d" "$(url 5)"
expect_eq "a wait during a run joins it" "JOINED: a QA session of demo runs and takes this row next" "$out"
run done demo id2
run done demo id5
echo "$a" > "$LIVE_FILE"
run set demo "$repo"
expect_eq "a row that this run took and kept is not taken again" "$(printf 'HELD id1 %s\nSET none' "$(url 1)")" "$out"
run wait demo id2 "$b" "$(url 2)"
expect_eq "a wait after the run ends opens a session" "" "$out"

echo "$d" > "$LIVE_FILE"
mkdir -p "$FLOW_HOME/work/demo/fix"
printf 'qa-of: id9\nqa-round: 1\n' > "$FLOW_HOME/work/demo/fix/plan.md"
run wait demo fix "$d" "$(url 4)"
run set demo "$repo"
name=$(set_of)
qa="$FLOW_HOME/work/demo/$name/qa"
expect_eq "two live rows make one set, and a fix round stays alone" "$(printf 'HELD id1 %s\nITEM fix %s %s\nSET %s %s\n  PR %s id2\n  PR %s id4' "$(url 1)" "$d" "$(url 4)" "$name" "$qa" "$(url 2)" "$(url 4)")" "$out"
expect_eq "the set holds the files of each PR" "$(printf 'app/b.rb\napp/d.rb')" "$(cat "$qa/files.txt")"
expect_eq "the set has a live line" "LIVE $d via qa.live_cmd" "$(cat "$qa/live.txt")"
run hold demo "$name"
expect_eq "hold keeps the set as one row" "held: $name, blocked in 1 of 3 rounds" "$out"
run waiting demo
expect_eq "the rows of a held set leave the list" "$(printf 'id1\nfix\n%s' "$name")" "$(cut -f1 <<<"$out")"
run set demo "$repo" "$name"
expect_eq "a held set that is named is one item" "ITEM $name $d $(url 2)" "$out"
run done demo "$name"
run set demo "$repo" all
expect_eq "all takes a held row too" "$(printf 'ITEM fix %s %s\nITEM id1 %s %s' "$d" "$(url 4)" "$a" "$(url 1)")" "$out"
run done demo fix
run done demo id1

run wait demo id1 "$a" "$(url 1)"
run wait demo id2 "$b" "$(url 2)"
run set demo "$repo" id1 id2 id7
name=$(set_of)
run wait demo id1 "$d" "$(url 4)"
run done demo "$name"
run waiting demo
expect_eq "done of a set keeps a row that came later" "id1	$d	$(url 4)	$(date +%F)" "$out"
touch -t 202001010000 "$FLOW_HOME/work/demo/qa-running"
run wait demo id2 "$b" "$(url 2)"
expect_eq "a run that died is not joined" "" "$out"

rm -f "$FLOW_HOME/work/demo/qa-waiting.tsv" "$FLOW_HOME/work/demo/qa-running"
sleep 60 & session=$!
trap 'kill "$session" 2>/dev/null; rm -rf "$scratch"' EXIT
run wait demo id1 "$a" "$(url 1)"
CLAUDE_PID=$session run set demo "$repo"
run wait demo id2 "$b" "$(url 2)"
expect_eq "a session that lives is joined" "JOINED: a QA session of demo runs and takes this row next" "$out"
mark="$FLOW_HOME/work/demo/qa-running"
touch -t "$(date -v-60M +%Y%m%d%H%M 2>/dev/null || date -d '60 minutes ago' +%Y%m%d%H%M)" "$mark"
run ready demo "$repo"
expect_eq "another session does not renew the mark" "" "$(find "$mark" -mmin -30)"
CLAUDE_PID=$session run ready demo "$repo"
expect_eq "the session renews its mark" "$mark" "$(find "$mark" -mmin -30)"
sed "1s/20[0-9][0-9]\$/1999/" "$mark" > "$scratch/mark" && cp "$scratch/mark" "$mark"
run wait demo id2 "$b" "$(url 2)"
expect_eq "another process with the same number is not joined" "" "$out"
rm -f "$mark"
CLAUDE_PID=$session run set demo "$repo"
kill "$session"; wait "$session" 2>/dev/null
run wait demo id2 "$b" "$(url 2)"
expect_eq "a session that died is not joined" "" "$out"
run set demo "$repo"
expect_eq "the rows of a session that died are taken again" 1 "$(grep -cw id1 <<<"$out")"

rm -f "$FLOW_HOME/work/demo/qa-waiting.tsv" "$mark"
CLAUDE_PID="" run wait demo id1 "$a" "$(url 1)"
CLAUDE_PID="" run set demo "$repo"
CLAUDE_PID="" run set demo "$repo"
expect_eq "with no process id a kept row is still not taken twice" "SET none" "$out"
CLAUDE_PID="" run wait demo id2 "$b" "$(url 2)"
expect_eq "with no process id nothing is joined" "" "$out"

rm -f "$FLOW_HOME/work/demo/qa-waiting.tsv" "$mark"
for n in 1 2 3 4 5 6 7 8 9; do last=$(pull "1$n" "app/n$n.rb"); run wait demo "n$n" "$last" "$(url "1$n")"; done
echo "$last" > "$LIVE_FILE"
run set demo "$repo"
expect_eq "a set takes 8 rows, the newest first" "n9 n8 n7 n6 n5 n4 n3 n2 " "$(sed -n 's/^  PR [^ ]* //p' <<<"$out" | tr '\n' ' ')"
run set demo "$repo"
expect_eq "the oldest row stays for the next run" "ITEM n1 $(cut -f1,2 "$FLOW_HOME/work/demo/qa-waiting.tsv" | awk '$1 == "n1" { print $2 }') $(url 11)" "$out"

echo "qa-waiting: $cases cases passed"

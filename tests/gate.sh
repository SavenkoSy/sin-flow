#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
gate="$root/bin/sin-flow-gate"
work="$scratch/work"
export FLOW_HOME="$scratch/home"
unset FLOW_GATE_TURN
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

expect_exit() {
  local name=$1 want=$2 got=0
  shift 2
  "$@" >/dev/null 2>&1 || got=$?
  expect_eq "$name" "$want" "$got"
}

mkdir -p "$work" "$scratch/repo" "$scratch/empty" "$scratch/plain"
cd "$scratch/repo"
git init -q -b main
echo one > tracked.txt
git add tracked.txt
git commit -q -m base
base=$(git rev-parse HEAD)

echo 'echo "3 examples, 0 failures"' > "$work/pass.commands"
echo 'echo "3 examples, 1 failure"; exit 1' > "$work/fail.commands"
echo 'true' > "$work/true.commands"

expect_exit "no record at all refuses" 1 bash "$gate" green-for "$work" "$base"
expect_exit "a missing work folder refuses" 1 bash "$gate" green-for "$scratch/absent" "$base"

echo two > tracked.txt
echo new > added.txt
expect_eq "green run prints green" "green" "$(bash "$gate" run "$work/gate-final.log" "$work/pass.commands")"
expect_eq "green run writes the record" "1" "$([ -f "$work/gate-final.log.green" ] && echo 1)"
expect_eq "record names the head" "head $base" "$(sed -n 1p "$work/gate-final.log.green")"
expect_eq "green run keeps the tail" "1" "$([ -f "$work/gate-final.log.tail" ] && echo 1)"
expect_eq "a finished run removes its lock" "0" "$([ -f "$work/gate.pid" ] && echo 1 || echo 0)"
echo $$ >"$work/gate.pid"
expect_exit "a live gate of the same folder refuses a second" 4 bash "$gate" run "$work/gate-second.log" "$work/pass.commands"
rm -f "$work/gate.pid"
expect_eq "log keeps the entry line" "=== exit 0 · tests 3 ===" "$(tail -1 "$work/gate-final.log")"
expect_exit "the head under the tested changes refuses" 1 bash "$gate" green-for "$work" "$base"
expect_eq "refusal line" "no green gate for $base" "$(bash "$gate" green-for "$work" "$base" || true)"

git add tracked.txt added.txt
git commit -q -m work
tested=$(git rev-parse HEAD)
expect_exit "the commit of the tested tree passes" 0 bash "$gate" green-for "$work" "$tested"
expect_eq "pass line" "green gate for $tested" "$(bash "$gate" green-for "$work" "$tested")"
expect_exit "another work folder refuses" 1 bash "$gate" green-for "$scratch/empty" "$tested"

echo three > tracked.txt
git commit -q -am later
later=$(git rev-parse HEAD)
expect_exit "a commit after the gate refuses" 1 bash "$gate" green-for "$work" "$later"
expect_exit "an unknown sha refuses" 1 bash "$gate" green-for "$work" 0000000000000000000000000000000000000000

expect_eq "true-only run prints green" "green" "$(bash "$gate" run "$work/gate-canary-1.log" "$work/true.commands")"
expect_eq "true-only run writes no record" "" "$(ls "$work/gate-canary-1.log.green" 2>/dev/null)"
expect_exit "true-only run does not open the ship" 1 bash "$gate" green-for "$work" "$later"

echo note > untracked-note.md
expect_eq "green run on the committed tree" "green" "$(bash "$gate" run "$work/gate-fix.log" "$work/pass.commands")"
expect_exit "an untracked file left out of the commit still passes" 0 bash "$gate" green-for "$work" "$later"

expect_eq "red run prints red" "red: echo \"3 examples, 1 failure\"; exit 1 (exit 1)" "$(bash "$gate" run "$work/gate-fix.log" "$work/fail.commands" || true)"
expect_eq "red run removes the old record" "" "$(ls "$work/gate-fix.log.green" 2>/dev/null)"
expect_exit "red run closes the ship" 1 bash "$gate" green-for "$work" "$later"

cd "$scratch/plain"
expect_eq "green run outside a repo prints green" "green" "$(bash "$gate" run "$work/gate-plain.log" "$work/pass.commands")"
expect_eq "green run outside a repo writes no record" "" "$(ls "$work/gate-plain.log.green" 2>/dev/null)"
cd "$scratch/repo"

expect_eq "verdict without a canary log" "Unit u1: complete (abc123, audit clean)" "$(bash "$gate" verdict "$work" u1 abc123 clean)"
printf 'CANARY none: no code file in the unit\n' > "$work/canary-u2.log"
expect_eq "verdict with canary none" "Unit u2: complete (abc123, audit clean, canary none)" "$(bash "$gate" verdict "$work" u2 abc123 clean)"
printf 'CANARY reverted: green\nCANARY restored: green tests 4\n' > "$work/canary-u3.log"
expect_eq "verdict with a green revert" "Unit u3: not proven: its specs pass with its code reverted" "$(bash "$gate" verdict "$work" u3 abc123 clean)"
printf 'CANARY reverted: red\nCANARY restored: green tests 4\n' > "$work/canary-u4.log"
expect_eq "verdict with a red revert" "Unit u4: complete (abc123, audit skipped, canary red, 4 tests)" "$(bash "$gate" verdict "$work" u4 abc123 skipped)"
: > "$work/canary-u5.log"
expect_eq "verdict with an empty canary log" "Unit u5: not proven: its specs fail with its code in place" "$(bash "$gate" verdict "$work" u5 abc123 clean)"

echo 'echo two > tracked.txt; echo "3 examples, 0 failures"' > "$work/writes.commands"
expect_eq "a gate that writes a tracked file is red" "red: echo two > tracked.txt; echo \"3 examples, 0 failures\" wrote tracked files (1 in git diff)" "$(bash "$gate" run "$work/gate-writes.log" "$work/writes.commands" || true)"
expect_eq "a red write lists the file in the tail" "tracked.txt" "$(cat "$work/gate-writes.log.tail")"
git checkout -q -- tracked.txt
echo 'echo scratch > untracked.txt; echo "3 examples, 0 failures"' > "$work/untracked.commands"
expect_eq "a gate that writes an untracked file stays green" "green" "$(bash "$gate" run "$work/gate-untracked.log" "$work/untracked.commands")"
rm -f untracked.txt
echo dirty > added.txt
echo 'echo two > tracked.txt; git add tracked.txt; echo "3 examples, 0 failures"' > "$work/stages.commands"
bash "$gate" run "$work/gate-stages.log" "$work/stages.commands" >/dev/null || true
expect_eq "a red write lists only the files the gate wrote" "tracked.txt" "$(cat "$work/gate-stages.log.tail")"
git reset -q -- tracked.txt
git checkout -q -- tracked.txt added.txt

one="$scratch/turn-one" two="$scratch/turn-two" order="$scratch/turn-order"
mkdir -p "$one" "$two"
echo "echo one-in >> $order; sleep 3; echo one-out >> $order; echo '3 examples, 0 failures'" > "$one/slow.commands"
echo "echo two-in >> $order; echo two-out >> $order; echo '3 examples, 0 failures'" > "$two/fast.commands"
bash "$gate" run "$one/gate.log" "$one/slow.commands" >"$one/out" &
first=$!
for _ in $(seq 1 40); do [ -s "$order" ] && break; sleep 0.1; done
expect_eq "a gate of another folder waits and ends green" "green" "$(bash "$gate" run "$two/gate.log" "$two/fast.commands")"
wait "$first"
expect_eq "the first gate ends green" "green" "$(cat "$one/out")"
expect_eq "two gates run one after the other" "one-in one-out two-in two-out" "$(paste -sd ' ' - <"$order")"
expect_eq "the log says that the gate waits" "1" "$(grep -c '^=== waits: another gate' "$two/gate.log")"
expect_eq "the seconds leave out the wait" "1" "$(sed -n 's/^=== secs \([0-9]*\) ===$/\1/p' "$two/gate.log" | awk '{print ($1 <= 1)}')"
echo 'exit 7' > "$two/seven.commands"
expect_eq "the exit code of the command comes through" "red: exit 7 (exit 7)" "$(bash "$gate" run "$two/gate-7.log" "$two/seven.commands" || true)"
echo 'kill -9 $PPID' > "$two/dies.commands"
bash "$gate" run "$two/gate-dies.log" "$two/dies.commands" >/dev/null 2>&1 || true
expect_eq "a dead holder frees the turn" "green" "$(bash "$gate" run "$two/gate-after.log" "$two/fast.commands")"
echo "bash $gate run $one/inner.log $two/fast.commands; echo '3 examples, 0 failures'" > "$two/nested.commands"
expect_eq "a gate inside a gate does not wait for itself" "green" "$(bash "$gate" run "$two/gate-nested.log" "$two/nested.commands")"

notes_home="$scratch/notes-home"
notes_work="$notes_home/.claude/sin-flow/work/demo/7"
mkdir -p "$notes_work/probes" "$scratch/notes-bin" "$scratch/notes-repo/docs"
printf '#!/usr/bin/env bash\necho "${STUB_GLOBS:-}"\n' > "$scratch/notes-bin/sin-flow-profile"
chmod +x "$scratch/notes-bin/sin-flow-profile"
cd "$scratch/notes-repo"
git init -q -b main .
echo old > CLAUDE.md
git add -A
git commit -qm base
notes() { printf '%s\n' "$1" | HOME="$notes_home" PATH="$scratch/notes-bin:$PATH" bash "$gate" notes demo || true; }
echo new > CLAUDE.md
cp CLAUDE.md "$notes_work/probes/CLAUDE.after.md"
expect_eq "a tracked file that equals a probe copy passes" "" "$(notes CLAUDE.md)"
echo evidence > docs/rules.md
cp docs/rules.md "$notes_work/probes/rules.md"
expect_eq "a new file that equals a note and that no plan names is a hit" "L1 docs/rules.md" "$(notes docs/rules.md)"
echo 'Write `other-docs/rules.md` and docs/rules.mdx.' > "$notes_work/plan.md"
expect_eq "a longer path in the plan does not name the file" "L1 docs/rules.md" "$(notes docs/rules.md)"
echo 'Write `docs/rules.md`.' > "$notes_work/plan.md"
expect_eq "a new file that the plan names passes" "" "$(notes docs/rules.md)"
cp "$notes_work/plan.md" docs/plan-7.md
expect_eq "a copy of the plan is a hit" "L1 docs/plan-7.md" "$(notes docs/plan-7.md)"
ln -s "$notes_work/plan.md" docs/link.md
expect_eq "a link into the notes is a hit" "L1 docs/link.md" "$(notes docs/link.md)"
expect_eq "a new path that a glob names is a hit" "L1 docs/rules.md" "$(STUB_GLOBS='docs/*.md' notes docs/rules.md)"

echo "ok: $cases cases"

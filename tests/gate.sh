#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'jobs -p | xargs kill 2>/dev/null; rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
gate="$root/bin/sin-flow-gate"
work="$scratch/work"
export FLOW_HOME="$scratch/home"
unset FLOW_GATE_TURN FLOW_TURN_WAIT FLOW_TURN_IDLE NODE_OPTIONS RUBYOPT
export FLOW_TURN_SLOTS=1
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

mkdir -p "$scratch/tools"
for tool in npm yarn pnpm bundle; do printf '#!/usr/bin/env bash\necho installed\n' > "$scratch/tools/$tool"; done
chmod +x "$scratch/tools"/*
run_tools() { printf '%s\n' "$2" > "$work/$1.commands"; PATH="$scratch/tools:$PATH" bash "$gate" run "$work/$1.log" "$work/$1.commands"; }
for install in 'npm ci' 'npm install' 'yarn install' 'pnpm install' 'bundle install' 'cd . && npm ci' 'cd . && bundle install --quiet' 'rm -f none && cd . && npm ci' $'npm ci\nbundle install'; do
  expect_eq "an install run prints green: $install" "green" "$(run_tools install "$install")"
  expect_eq "an install run writes no record: $install" "" "$(ls "$work/install.log.green" 2>/dev/null)"
  expect_eq "wait reads an install run as green: $install" "green" "$(bash "$gate" wait "$work/install.log")"
done
for real in $'npm ci\necho checked' 'npm ci && echo checked' 'npm run install-check'; do
  expect_eq "a run with a real gate prints green: $real" "green" "$(run_tools real "$real")"
  expect_eq "a run with a real gate writes the record: $real" "1" "$([ -f "$work/real.log.green" ] && echo 1)"
  rm -f "$work/real.log.green"
done

expect_eq "red run prints red" "red: echo \"3 examples, 1 failure\"; exit 1 (exit 1)" "$(bash "$gate" run "$work/gate-fix.log" "$work/fail.commands" || true)"
expect_eq "red run removes the old record" "" "$(ls "$work/gate-fix.log.green" 2>/dev/null)"
expect_exit "red run closes the ship" 1 bash "$gate" green-for "$work" "$later"

cd "$scratch/plain"
expect_eq "green run outside a repo prints green" "green" "$(bash "$gate" run "$work/gate-plain.log" "$work/pass.commands")"
expect_eq "green run outside a repo writes no record" "" "$(ls "$work/gate-plain.log.green" 2>/dev/null)"
cd "$scratch/repo"

expect_exit "wait reads a red run as red" 1 bash "$gate" wait "$work/gate-fix.log"

count_of() { printf "$1" > "$work/count.log"; bash "$gate" count "$work/count.log"; }
expect_eq "the spec reporter of node counts pass and fail" "3" "$(count_of '✔ one (0.5ms)\nℹ tests 5\nℹ suites 1\nℹ pass 2\nℹ fail 1\nℹ cancelled 0\nℹ skipped 1\nℹ todo 1\nℹ duration_ms 34.9\n')"
expect_eq "the spec reporter with colors counts" "2" "$(count_of '\033[34mℹ tests 2\033[39m\n\033[34mℹ pass 2\033[39m\n\033[34mℹ fail 0\033[39m\n')"
expect_eq "the tap reporter of node counts pass and fail" "3" "$(count_of 'TAP version 13\nok 1 - 9 passed\n1..4\n# tests 4\n# suites 0\n# pass 2\n# fail 1\n# cancelled 0\n# skipped 1\n# todo 0\n')"
expect_eq "tape counts with two spaces" "2" "$(count_of '# tests 2\n# pass  2\n\n# ok\n')"
expect_eq "two node runs in one command add up" "5" "$(count_of 'ℹ tests 5\nℹ pass 5\nℹ fail 0\nℹ tests 0\nℹ pass 0\nℹ fail 0\n')"
expect_eq "a file with no matching test is no test (spec)" "0" "$(count_of '\033[32m✔ sub/a.test.js \033[90m(31.08ms)\033[39m\033[39m\nℹ tests 1\nℹ pass 1\nℹ fail 0\n')"
expect_eq "a file with no matching test is no test (tap)" "1" "$(count_of 'ok 1 - sub/a.test.js\nok 2 - adds two numbers\n# tests 2\n# pass 2\n# fail 0\n')"
expect_eq "a node run that skips each test counts 0" "0" "$(count_of 'ℹ tests 4\nℹ pass 0\nℹ fail 0\nℹ skipped 4\n')"
expect_eq "a check that ends in 0 failed has no test count" "" "$(count_of '12 pages checked\n0 failed\n')"
expect_eq "0 failed after a passed line keeps the count" "5" "$(count_of '5 passed\n0 failed\n')"
expect_eq "0 passed is no test" "0" "$(count_of '0 passed, 0 failed\n')"
expect_eq "10 failed counts" "10" "$(count_of '10 failed\n')"
expect_eq "a log with no test summary counts none" "" "$(count_of 'built 4 files\n')"
if command -v node >/dev/null; then
  mkdir -p "$scratch/node"
  echo "require('node:test').test('one', () => {})" > "$scratch/node/a.test.js"
  for reporter in spec tap; do
    echo "node --test --test-reporter=$reporter $scratch/node/a.test.js" > "$work/node.commands"
    expect_eq "node $reporter runs green" "green" "$(bash "$gate" run "$work/node.log" "$work/node.commands")"
    expect_eq "node $reporter counts one test" "=== exit 0 · tests 1 ===" "$(tail -1 "$work/node.log")"
    none="node --test --test-reporter=$reporter --test-name-pattern=absent $scratch/node/a.test.js"
    echo "$none" > "$work/node.commands"
    expect_eq "node $reporter with 0 tests is red" "red: $none ran 0 tests" "$(bash "$gate" run "$work/node.log" "$work/node.commands" || true)"
  done
fi

git init -q -b main "$scratch/crypt"
cd "$scratch/crypt"
echo '*.enc diff=vault' > .gitattributes
echo cipher-one > app.enc
echo 'grep -q cipher-two app.enc && echo "1 examples, 0 failures"' > app.test.sh
git add -A
git commit -q -m base
git config diff.vault.textconv 'echo CLEAR-SECRET; cat'
echo cipher-two > app.enc
expect_eq "the driver prints the marker in a plain diff" "1" "$(git diff | grep -c 'CLEAR-SECRET' | awk '{print ($1 > 0)}')"
expect_eq "the canary reverts and restores a file with a textconv driver" "CANARY base: $(git rev-parse HEAD | cut -c1-12) · reverted: app.enc CANARY reverted: red CANARY restored: green tests 1" "$(bash "$gate" canary "$work" crypt main bash app.enc app.test.sh)"
expect_eq "the canary patch holds the stored text" "1" "$(grep -c '^+cipher-two$' "$work/canary-crypt.patch")"
expect_eq "the canary patch holds no text of the driver" "0" "$(grep -c 'CLEAR-SECRET' "$work/canary-crypt.patch" || true)"
git config --unset diff.vault.textconv
printf 'a\000one' > logo.bin
echo 'grep -q two logo.bin && echo "1 examples, 0 failures"' > logo.test.sh
git add -A
git commit -q -m binary
printf 'a\000two' > logo.bin
expect_eq "the canary reverts and restores a binary file" "CANARY base: $(git rev-parse HEAD | cut -c1-12) · reverted: logo.bin CANARY reverted: red CANARY restored: green tests 1" "$(bash "$gate" canary "$work" binary main bash logo.bin logo.test.sh)"
expect_eq "the binary file is back" "two" "$(tail -c 3 logo.bin)"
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
expect_eq "the log says that the gate waits" "1" "$(grep -c '^sin-flow: this gate waits for its turn, a gate of repo runs' "$two/gate.log")"
expect_eq "the seconds leave out the wait" "1" "$(sed -n 's/^=== secs \([0-9]*\) ===$/\1/p' "$two/gate.log" | awk '{print ($1 <= 1)}')"
echo 'exit 7' > "$two/seven.commands"
expect_eq "the exit code of the command comes through" "red: exit 7 (exit 7)" "$(bash "$gate" run "$two/gate-7.log" "$two/seven.commands" || true)"
echo 'kill -9 $PPID' > "$two/dies.commands"
bash "$gate" run "$two/gate-dies.log" "$two/dies.commands" >/dev/null 2>&1 || true
expect_eq "a dead holder frees the turn" "green" "$(bash "$gate" run "$two/gate-after.log" "$two/fast.commands")"
echo "bash $gate run $one/inner.log $two/fast.commands; echo '3 examples, 0 failures'" > "$two/nested.commands"
expect_eq "a gate inside a gate does not wait for itself" "green" "$(bash "$gate" run "$two/gate-nested.log" "$two/nested.commands")"

if command -v perl >/dev/null; then
  until_true() { local _; for _ in $(seq 1 100); do "$@" && return 0; sleep 0.1; done; return 1; }
  has() { grep -qx "$1" "$order" 2>/dev/null; }
  lives() { [ -n "$(ps -axo command= | grep "^[s]leep $1")" ]; }
  gone() { ! lives "$1"; }
  rm -f "$order"
  printf '%s\n' "echo one-a >> $order; sleep 1; echo '1 passed'" "echo one-b >> $order; sleep 1; echo '1 passed'" "echo one-c >> $order; echo '1 passed'" > "$one/lines.commands"
  bash "$gate" run "$one/gate.log" "$one/lines.commands" >/dev/null &
  first=$!
  until_true has one-a
  bash "$gate" run "$two/gate.log" "$two/fast.commands" >/dev/null
  wait "$first"
  expect_eq "a gate of three lines takes one turn" "one-a one-b one-c two-in two-out" "$(paste -sd ' ' - <"$order")"

  mkdir -p "$scratch/tool"
  echo 'console.log(process.env.FLOW_GATE_TURN || "light")' > "$scratch/tool/tsc"
  if command -v node >/dev/null; then
    echo "NODE_OPTIONS='--require $root/bin/turn.cjs' node $scratch/tool/tsc --noEmit > $scratch/seen; echo '1 passed'" > "$two/inner.commands"
    expect_eq "a type check inside a gate shares its turn" "green gate" "$(bash "$gate" run "$two/gate-inner.log" "$two/inner.commands") $(cat "$scratch/seen")"
  fi

  rm -f "$order"
  echo "echo up >> $order; sleep 987.$$ & sleep 987.$$; echo never" > "$one/hang.commands"
  bash "$gate" run "$one/gate.log" "$one/hang.commands" >"$one/out" &
  first=$!
  until_true has up
  until_true lives 987.$$
  expect_eq "stop names the folder" "stopped: the gate of $one" "$(bash "$gate" stop "$one/gate.log")"
  got=0; wait "$first" || got=$?
  expect_eq "a stopped gate ends with 143" "143" "$got"
  expect_eq "a stopped gate leaves no process" "0" "$(until_true gone 987.$$; echo $?)"
  expect_eq "a stopped gate leaves no lock" "" "$(ls "$one"/gate.pid "$one"/gate.child 2>/dev/null)"
  expect_eq "wait reads a stopped gate as red" "red: stopped" "$(bash "$gate" wait "$one/gate.log" | cut -c1-12)"
  expect_eq "stop with no gate says so" "no gate runs in $one" "$(bash "$gate" stop "$one")"

  rm -f "$order"
  bash "$gate" run "$one/gate.log" "$one/hang.commands" >/dev/null &
  first=$!
  until_true has up
  until_true lives 987.$$
  kill "$first"; wait "$first" 2>/dev/null || true
  expect_eq "a plain kill of the gate ends its command" "0" "$(until_true gone 987.$$; echo $?)"

  rm -f "$order"
  bash "$gate" run "$one/gate.log" "$one/hang.commands" >/dev/null 2>&1 &
  first=$!
  until_true has up
  kill -9 "$first"; wait "$first" 2>/dev/null || true
  expect_eq "after kill -9 the command is an orphan" "0" "$(until_true lives 987.$$; echo $?)"
  expect_eq "stop also ends the orphan of a dead gate" "stopped: the gate of $one" "$(bash "$gate" stop "$one")"
  expect_eq "the orphan is gone" "0" "$(until_true gone 987.$$; echo $?)"

  rm -f "$order"
  echo "echo up >> $order; sleep 8; echo down >> $order; echo '1 passed'" > "$one/idle.commands"
  FLOW_TURN_IDLE=2 bash "$gate" run "$one/gate.log" "$one/idle.commands" >/dev/null &
  first=$!
  until_true has up
  bash "$gate" run "$two/gate.log" "$two/fast.commands" >/dev/null
  wait "$first"
  expect_eq "a gate that only waits gives its turn back" "up two-in two-out down" "$(paste -sd ' ' - <"$order")"

  rm -f "$order"
  bash "$gate" run "$one/gate.log" "$one/slow.commands" >/dev/null &
  first=$!
  until_true has one-in
  echo done > code.txt
  echo "grep -q done code.txt && echo canary >> $order && echo '1 passed'" > code.test.sh
  expect_eq "a canary runs" "CANARY reverted: red CANARY restored: green tests 1" "$(bash "$gate" canary "$work" turn main bash code.txt code.test.sh | sed 's/^CANARY base.*code.txt //')"
  wait "$first"
  expect_eq "a canary waits for its turn" "one-in one-out canary" "$(paste -sd ' ' - <"$order")"

  rm -f "$order"
  echo "[ -f code.txt ] && exit 0; echo reverted >> $order; sleep 988.$$" > code.test.sh
  bash "$gate" canary "$work" turn main bash code.txt code.test.sh >/dev/null &
  first=$!
  until_true has reverted
  until_true lives 988.$$
  kill "$first"; wait "$first" 2>/dev/null || true
  expect_eq "a stopped canary puts the code back and leaves no process" "done 0" "$(cat code.txt) $(until_true gone 988.$$; echo $?)"
  rm -f code.txt code.test.sh
fi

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

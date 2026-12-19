#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
make="$root/skills/learning/scripts/make-apply.sh"
scratch=$(cd "$(mktemp -d)" && pwd -P)
trap 'chmod -R u+w "$scratch" 2>/dev/null; rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

export CLAUDE_PLUGIN_ROOT="$scratch/plugin"
export FLOW_HOME="$scratch/flow"
day="$scratch/learning/2026-01-02"
mkdir -p "$CLAUDE_PLUGIN_ROOT/skills/demo" "$CLAUDE_PLUGIN_ROOT/scripts" "$FLOW_HOME/profiles/acme" "$day"
printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven\n' > "$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md"
printf '[ ! -e "%s/red" ]\n' "$scratch" > "$CLAUDE_PLUGIN_ROOT/scripts/check-layers.sh"
printf 'key: acme\n' > "$FLOW_HOME/profiles/acme/profile.md"

propose() { mkdir -p "$(dirname "$day/$1")"; cat > "$day/$1"; }
sed 's/^one$/ONE/' "$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md" | propose flow-exec/proposed/plugin/skills/demo/SKILL.md
sed 's/^seven$/SEVEN/' "$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md" | propose flow-plan/proposed/plugin/skills/demo/SKILL.md
printf 'a new file\n' | propose flow-exec/proposed/plugin/skills/demo/new.md
printf 'key: acme\nbase: main\n' | propose flow-exec/proposed/user/profiles/acme/profile.md
cat "$CLAUDE_PLUGIN_ROOT/scripts/check-layers.sh" | propose flow-plan/proposed/plugin/scripts/check-layers.sh

"$make" "$day" >/dev/null || fail "case 1: make-apply fails on changes that do not overlap"
t="$day/apply/targets.tsv"
[ "$(head -1 "$t")" = "$(printf 'layer\troot\tpath\ttarget\tsha256\tproposed\tstages')" ] || fail "case 2: the column order"
[ "$(wc -l < "$t" | tr -d ' ')" = 4 ] || fail "case 3: three targets, a copy equal to the live file is left out: $(cat "$t")"
cell() { awk -F'\t' -v p="$1" -v c="$2" '$3 == p { print $c }' "$t"; }
[ "$(cell skills/demo/SKILL.md 1)|$(cell skills/demo/SKILL.md 4)|$(cell skills/demo/SKILL.md 7)" = "plugin|$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md|flow-exec,flow-plan" ] || fail "case 4: the plugin row: $(grep SKILL "$t")"
[ "$(cell profiles/acme/profile.md 1)|$(cell profiles/acme/profile.md 4)" = "profile|$FLOW_HOME/profiles/acme/profile.md" ] || fail "case 5: the profile row"
[ "$(cell skills/demo/new.md 5)" = absent ] || fail "case 6: a new file has sha absent"
[ "$(sed -n '1p;7p' "$day/apply/proposed/plugin/skills/demo/SKILL.md" | tr '\n' ' ')" = "ONE SEVEN " ] || fail "case 7: two stages on one file are merged"
grep -q '^+base: main' "$day/apply/patches.diff" || fail "case 8: patches.diff holds the profile change"

echo "edited by another session" >> "$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md"
rc=0; bash "$day/apply/apply-plugin.sh" >/dev/null || rc=$?
[ "$rc" = 3 ] || fail "case 9: a changed live file stops the apply, rc $rc"
[ ! -e "$CLAUDE_PLUGIN_ROOT/skills/demo/new.md" ] || fail "case 9: nothing is applied after a sha miss"
sed -i.bak '$d' "$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md" && rm "$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md.bak"

bash "$day/apply/apply-user.sh" >/dev/null || fail "case 10: apply-user fails"
grep -q '^base: main$' "$FLOW_HOME/profiles/acme/profile.md" || fail "case 10: the profile is not applied"
[ "$(cat "$scratch/learning/backups/2026-01-02/profiles/acme/profile.md")" = "key: acme" ] || fail "case 11: the backup holds the old profile"
[ "$(head -1 "$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md")" = one ] || fail "case 12: apply-user leaves the plugin alone"

touch "$scratch/red"
rc=0; bash "$day/apply/apply-plugin.sh" >/dev/null || rc=$?
[ "$rc" = 5 ] || fail "case 13: a failed layer check stops the apply, rc $rc"
[ "$(head -1 "$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md")" = one ] || fail "case 13: the skill is restored"
[ ! -e "$CLAUDE_PLUGIN_ROOT/skills/demo/new.md" ] || fail "case 13: the new file is removed"
rm "$scratch/red"

bash "$day/apply/apply-plugin.sh" >/dev/null || fail "case 14: apply-plugin fails"
[ "$(sed -n '1p;7p' "$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md" | tr '\n' ' ')" = "ONE SEVEN " ] || fail "case 14: the skill is not applied"
[ -f "$CLAUDE_PLUGIN_ROOT/skills/demo/new.md" ] || fail "case 14: the new file is not applied"
[ "$(head -1 "$scratch/learning/backups/2026-01-02/skills/demo/SKILL.md")" = one ] || fail "case 15: the backup holds the old skill"
[ ! -e "$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md.new" ] || fail "case 16: no .new file is left"

sed 's/^one$/UNO/' "$day/flow-exec/proposed/plugin/skills/demo/SKILL.md" | sed 's/^ONE$/UNO/' | propose flow-sync/proposed/plugin/skills/demo/SKILL.md
printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven\n' > "$CLAUDE_PLUGIN_ROOT/skills/demo/SKILL.md"
rc=0; out=$("$make" "$day" 2>&1) || rc=$?
[ "$rc" = 1 ] || fail "case 17: two stages on the same line must stop, rc $rc"
grep -q 'plugin/skills/demo/SKILL.md' <<<"$out" || fail "case 17: the conflict names the file: $out"
printf 'UNO\ntwo\nthree\nfour\nfive\nsix\nSEVEN\n' | propose merged/proposed/plugin/skills/demo/SKILL.md
"$make" "$day" >/dev/null || fail "case 18: a merged copy resolves the conflict"
[ "$(head -1 "$day/apply/proposed/plugin/skills/demo/SKILL.md")" = UNO ] || fail "case 18: the merged copy wins"

day2="$scratch/learning/2026-01-03"
mkdir -p "$CLAUDE_PLUGIN_ROOT/skills/zdir" "$day2"
printf 'a1\n' > "$CLAUDE_PLUGIN_ROOT/skills/demo/a.md"
printf 'b1\n' > "$CLAUDE_PLUGIN_ROOT/skills/zdir/b.md"
day="$day2"
printf 'a2\n' | propose flow-exec/proposed/plugin/skills/demo/a.md
printf 'b2\n' | propose flow-exec/proposed/plugin/skills/zdir/b.md
"$make" "$day2" >/dev/null || fail "case 19: make-apply fails on two targets"
chmod a-w "$CLAUDE_PLUGIN_ROOT/skills/zdir"
if touch "$CLAUDE_PLUGIN_ROOT/skills/zdir/probe" 2>/dev/null; then
  rm -f "$CLAUDE_PLUGIN_ROOT/skills/zdir/probe"
  echo "skip: cases 20 and 21 need a folder that the user cannot write"
else
  rc=0; bash "$day2/apply/apply-plugin.sh" >/dev/null 2>&1 || rc=$?
  [ "$rc" = 4 ] || fail "case 20: a failed copy stops the apply, rc $rc"
  [ "$(cat "$CLAUDE_PLUGIN_ROOT/skills/demo/a.md")" = a1 ] || fail "case 21: the target applied before the failure is restored"
  [ "$(cat "$CLAUDE_PLUGIN_ROOT/skills/zdir/b.md")" = b1 ] || fail "case 21: the failed target keeps its text"
fi
chmod u+w "$CLAUDE_PLUGIN_ROOT/skills/zdir"

day3="$scratch/learning/2026-01-04"
mkdir -p "$day3"
day="$day3"
printf 'a3\n' | propose flow-exec/proposed/plugin/skills/demo/a.md
"$make" "$day3" >/dev/null || fail "case 22: make-apply fails on one target"
mkdir -p "$scratch/learning/backups"
chmod a-w "$scratch/learning/backups"
if mkdir "$scratch/learning/backups/probe" 2>/dev/null; then
  rmdir "$scratch/learning/backups/probe"
  echo "skip: case 23 needs a folder that the user cannot write"
else
  rc=0; out=$(bash "$day3/apply/apply-plugin.sh" 2>&1) || rc=$?
  [ "$rc" = 4 ] || fail "case 23: a failed backup stops the apply, rc $rc: $out"
  [ "$(cat "$CLAUDE_PLUGIN_ROOT/skills/demo/a.md")" = a1 ] || fail "case 23: nothing is replaced after a failed backup"
fi
chmod u+w "$scratch/learning/backups"

day4="$scratch/learning/2026-01-05"
mkdir -p "$day4"
day="$day4"
base=$(shasum -a 256 "$CLAUDE_PLUGIN_ROOT/skills/demo/a.md" | cut -d' ' -f1)
printf 'a4\n' | propose flow-exec/proposed/plugin/skills/demo/a.md
printf 'plugin\tskills/demo/a.md\t%s\n' "$base" | propose flow-exec/proposed/base.tsv
printf 'a1\nedited by another session\n' > "$CLAUDE_PLUGIN_ROOT/skills/demo/a.md"
"$make" "$day4" >/dev/null || fail "case 24: make-apply fails with a base record"
[ "$(awk -F'\t' '$3 == "skills/demo/a.md" { print $5 }' "$day4/apply/targets.tsv")" = "$base" ] || fail "case 24: the expected sha is the recorded base"
rc=0; bash "$day4/apply/apply-plugin.sh" >/dev/null || rc=$?
[ "$rc" = 3 ] || fail "case 24: an edit between the copy and the build stops the apply, rc $rc"

newbase=$(shasum -a 256 "$CLAUDE_PLUGIN_ROOT/skills/demo/a.md" | cut -d' ' -f1)
printf 'plugin\tskills/demo/a.md\t%s\n' "$newbase" >> "$day4/flow-exec/proposed/base.tsv"
"$make" "$day4" >/dev/null || fail "case 25: make-apply fails with two base records"
[ "$(awk -F'\t' '$3 == "skills/demo/a.md" { print $5 }' "$day4/apply/targets.tsv")" = "$newbase" ] || fail "case 25: the last base record wins"
bash "$day4/apply/apply-plugin.sh" >/dev/null || fail "case 25: a re-recorded base lets the apply run"
[ "$(cat "$CLAUDE_PLUGIN_ROOT/skills/demo/a.md")" = a4 ] || fail "case 25: the re-recorded target is applied"

day5="$scratch/learning/2026-01-06"
mkdir -p "$day5" "$scratch/shim"
day="$day5"
printf 'a5\n' | propose flow-exec/proposed/plugin/skills/demo/a.md
"$make" "$day5" >/dev/null || fail "case 26: make-apply fails on one target"
printf '#!/usr/bin/env bash\ncase "${*: -1}" in */rollback/*) head -c 1 "$2" > "${*: -1}"; exit 1 ;; esac\nexec /bin/cp "$@"\n' > "$scratch/shim/cp"
chmod +x "$scratch/shim/cp"
cp -p "$CLAUDE_PLUGIN_ROOT/skills/demo/a.md" "$scratch/a.before"
rc=0; PATH="$scratch/shim:$PATH" bash "$day5/apply/apply-plugin.sh" >/dev/null 2>&1 || rc=$?
[ "$rc" = 4 ] || fail "case 26: a failed rollback copy stops the apply, rc $rc"
cmp -s "$scratch/a.before" "$CLAUDE_PLUGIN_ROOT/skills/demo/a.md" || fail "case 26: a partial rollback copy reached the live target"

day6="$scratch/learning/2026-01-07"
mkdir -p "$day6" "$scratch/home/.claude/hooks"
day="$day6"
printf 'old hook\n' > "$scratch/home/.claude/hooks/guard.sh"
hbase=$(shasum -a 256 "$scratch/home/.claude/hooks/guard.sh" | cut -d' ' -f1)
printf 'new hook\n' | propose flow-plan/proposed/home/.claude/hooks/guard.sh
printf 'home\t.claude/hooks/guard.sh\t%s\n' "$hbase" | propose flow-plan/proposed/home-base.tsv
HOME="$scratch/home" "$make" "$day6" >/dev/null || fail "case 27: make-apply fails on a home copy"
[ "$(awk -F'\t' '$3 == ".claude/hooks/guard.sh" { print $1 "|" $4 "|" $5 }' "$day6/apply/targets.tsv")" = "author|$scratch/home/.claude/hooks/guard.sh|$hbase" ] || fail "case 27: the home row: $(cat "$day6/apply/targets.tsv")"
bash "$day6/apply/apply-user.sh" >/dev/null
bash "$day6/apply/apply-plugin.sh" >/dev/null || true
[ "$(cat "$scratch/home/.claude/hooks/guard.sh")" = "old hook" ] || fail "case 28: apply-user and apply-plugin leave a home file alone"
bash "$day6/apply/apply-author.sh" >/dev/null || fail "case 29: apply-author fails"
[ "$(cat "$scratch/home/.claude/hooks/guard.sh")" = "new hook" ] || fail "case 29: the home file is not applied"
[ "$(cat "$scratch/learning/backups/2026-01-07/.claude/hooks/guard.sh")" = "old hook" ] || fail "case 29: the backup holds the old hook"

day7="$scratch/learning/2026-01-08"
mkdir -p "$day7"
day="$day7"
printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven\n' > "$CLAUDE_PLUGIN_ROOT/skills/demo/c.md"
cbase=$(shasum -a 256 "$CLAUDE_PLUGIN_ROOT/skills/demo/c.md" | cut -d' ' -f1)
sed 's/^one$/ONE/' "$CLAUDE_PLUGIN_ROOT/skills/demo/c.md" | propose flow-exec/proposed/plugin/skills/demo/c.md
sed 's/^seven$/SEVEN/' "$CLAUDE_PLUGIN_ROOT/skills/demo/c.md" | propose flow-plan/proposed/plugin/skills/demo/c.md
printf 'plugin\tskills/demo/c.md\t%s\n' "$cbase" | propose flow-exec/proposed/base.tsv
printf 'plugin\tskills/demo/c.md\t%s\n' "$cbase" | propose flow-plan/proposed/base.tsv
"$make" "$day7" >/dev/null || fail "case 30: make-apply fails on two copies with a base record"
bash "$day7/apply/apply-plugin.sh" >/dev/null || fail "case 30: apply-plugin fails"
[ "$(sed -n '1p;7p' "$CLAUDE_PLUGIN_ROOT/skills/demo/c.md" | tr '\n' ' ')" = "ONE SEVEN " ] || fail "case 30: the merged copy is not applied"
"$make" "$day7" >/dev/null || fail "case 31: a rebuild after the apply fails"
[ -z "$(awk -F'\t' '$3 == "skills/demo/c.md"' "$day7/apply/targets.tsv")" ] || fail "case 31: a rebuild merges against the new live file and reverts it: $(cat "$day7/apply/patches.diff")"

rm -rf "$day7/base"
rc=0; out=$("$make" "$day7" 2>&1) || rc=$?
[ "$rc" = 1 ] || fail "case 32: two copies, a live file that is not the recorded base and no base copy must stop, rc $rc"
grep -q 'plugin/skills/demo/c.md' <<<"$out" || fail "case 32: the stop names the file: $out"

day8="$scratch/learning/2026-01-09"
mkdir -p "$day8"
day="$day8"
printf 'stage hook\n' | propose flow-plan/proposed/home/.claude/hooks/guard.sh
printf 'merged hook\n' | propose merged/home/.claude/hooks/guard.sh
printf 'notes\n' | propose merged/home/targets.tsv
HOME="$scratch/home" "$make" "$day8" >/dev/null 2>&1 || fail "case 33: make-apply fails on a merged home copy"
[ "$(cat "$day8/apply/proposed/home/.claude/hooks/guard.sh")" = "merged hook" ] || fail "case 33: the merged copy under merged/home does not win"
[ -z "$(awk -F'\t' '$3 == "targets.tsv"' "$day8/apply/targets.tsv")" ] || fail "case 34: a merged file that no stage proposes becomes a target"

day9="$scratch/learning/2026-01-10"
mkdir -p "$day9" "$FLOW_HOME/work/acme/check-x"
day="$day9"
printf 'old seed\n' > "$FLOW_HOME/work/acme/check-x/seed.md"
printf 'new seed\n' | propose flow-exec/proposed/user/work/acme/check-x/seed.md
printf 'seed y\n' | propose flow-exec/proposed/user/work/acme/check-y/seed.md
printf 'user\twork/acme/check-x/seed.md\tabsent\nuser\twork/acme/check-y/seed.md\tabsent\n' | propose flow-exec/proposed/base.tsv
"$make" "$day9" >/dev/null || fail "case 35: make-apply fails on two new seeds"
rc=0; out=$(bash "$day9/apply/apply-user.sh" 2>&1) || rc=$?
[ "$rc" = 0 ] || fail "case 35: a new file that exists live stops only its own target, rc $rc: $out"
[ "$(cat "$FLOW_HOME/work/acme/check-x/seed.md")" = "old seed" ] || fail "case 35: the existing file keeps its text"
[ "$(cat "$FLOW_HOME/work/acme/check-y/seed.md")" = "seed y" ] || fail "case 36: the other target is applied"
grep -q "not applied: $FLOW_HOME/work/acme/check-x/seed.md" <<<"$out" || fail "case 36: one line names the target: $out"

day10="$scratch/learning/2026-01-11"
mkdir -p "$day10" "$FLOW_HOME/work/acme/check-z"
day="$day10"
printf 'new seed\n' | propose flow-exec/proposed/user/work/acme/check-x/seed.md
printf 'seed z\n' | propose flow-exec/proposed/user/work/acme/check-z/seed.md
printf 'user\twork/acme/check-x/seed.md\tabsent\nuser\twork/acme/check-z/seed.md\tabsent\n' | propose flow-exec/proposed/base.tsv
"$make" "$day10" >/dev/null || fail "case 37: make-apply fails on two new seeds"
chmod a-w "$FLOW_HOME/work/acme/check-z"
if touch "$FLOW_HOME/work/acme/check-z/probe" 2>/dev/null; then
  rm -f "$FLOW_HOME/work/acme/check-z/probe"
  echo "skip: case 37 needs a folder that the user cannot write"
else
  rc=0; bash "$day10/apply/apply-user.sh" >/dev/null 2>&1 || rc=$?
  [ "$rc" = 4 ] || fail "case 37: a failed copy stops the apply, rc $rc"
  [ "$(cat "$FLOW_HOME/work/acme/check-x/seed.md")" = "old seed" ] || fail "case 37: the restore removes a file that the apply did not write"
fi
chmod u+w "$FLOW_HOME/work/acme/check-z"

day="$day7"
printf 'ONE\ntwo\nthree\nfour\nfive\nsix\nSEVEN\neight\n' | propose merged/proposed/plugin/skills/demo/c.md
"$make" "$day7" >/dev/null || fail "case 38: a merged copy after a stale-base stop fails the build"
rc=0; out=$(bash "$day7/apply/apply-plugin.sh" 2>&1) || rc=$?
[ "$rc" = 0 ] || fail "case 38: the merged copy after a stale-base stop is refused, rc $rc: $out"
cmp -s "$day7/merged/proposed/plugin/skills/demo/c.md" "$CLAUDE_PLUGIN_ROOT/skills/demo/c.md" || fail "case 38: the target does not hold the merged copy"

day11="$scratch/learning/2026-01-12"
mkdir -p "$day11"
day="$day11"
printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven\n' > "$CLAUDE_PLUGIN_ROOT/skills/demo/d.md"
sed 's/^one$/ONE/' "$CLAUDE_PLUGIN_ROOT/skills/demo/d.md" | propose flow-exec/proposed/plugin/skills/demo/d.md
sed 's/^seven$/SEVEN/' "$CLAUDE_PLUGIN_ROOT/skills/demo/d.md" | propose flow-plan/proposed/plugin/skills/demo/d.md
"$make" "$day11" >/dev/null || fail "case 39: make-apply fails on two copies with no base record"
bash "$day11/apply/apply-plugin.sh" >/dev/null || fail "case 39: apply-plugin fails"
[ "$(sed -n '1p;7p' "$CLAUDE_PLUGIN_ROOT/skills/demo/d.md" | tr '\n' ' ')" = "ONE SEVEN " ] || fail "case 39: the merged copy is not applied"
"$make" "$day11" >/dev/null || fail "case 40: a rebuild after the apply fails"
[ -z "$(awk -F'\t' '$3 == "skills/demo/d.md"' "$day11/apply/targets.tsv")" ] || fail "case 40: a rebuild with no base record reverts the applied merge: $(cat "$day11/apply/patches.diff")"

echo "ok: 40 cases"

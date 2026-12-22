#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
scratch=$(cd "$scratch" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { cases=$((cases + 1)); }

export HOME="$scratch/home" FLOW_HOME="$scratch/flow" CLAUDE_PLUGIN_ROOT="$scratch/live"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

live="$scratch/live"
wt="$scratch/wt"
day="$scratch/l/2026-02-01"
make_apply="$root/skills/learning/scripts/make-apply.sh"
mkdir -p "$HOME" "$live/skills/d" "$live/scripts" "$day/flow-exec/proposed/plugin/skills/d"
git init -q -b main "$live"
echo one > "$live/skills/d/a.md"
echo true > "$live/scripts/check-layers.sh"
git -C "$live" add -A
git -C "$live" commit -q -m fixture
git -C "$live" worktree add -q "$wt" -b l
echo two > "$day/flow-exec/proposed/plugin/skills/d/a.md"

apply() {
  rc=0
  out=$(bash "$day/apply/apply-plugin.sh" 2>&1) || rc=$?
}

mkdir -p "$day/flow-exec/proposed/user" "$day/flow-exec/proposed/home/notes"
echo mine > "$day/flow-exec/proposed/user/note.md"
echo own > "$day/flow-exec/proposed/home/notes/h.md"

bash "$make_apply" "$day" >/dev/null || fail "build without a worktree"
for pair in "user|$FLOW_HOME/note.md|mine" "author|$HOME/notes/h.md|own"; do
  IFS='|' read -r layer target text <<<"$pair"
  out=$(bash "$day/apply/apply-$layer.sh" 2>&1) || fail "apply-$layer.sh with a live plugin checkout: $out"
  [ "$(cat "$target")" = "$text" ] || fail "apply-$layer.sh did not write $target: $out"
  pass
done
apply
[ "$rc" = 6 ] || fail "live checkout: want exit 6, got $rc: $out"
grep -qF "make-apply.sh $day <worktree>" <<<"$out" || fail "live checkout: the refusal does not name the next call: $out"
[ "$(cat "$live/skills/d/a.md")" = one ] || fail "live checkout: the live file changed"
pass

bash "$make_apply" "$day" "$wt" >/dev/null || fail "build with a worktree"
apply
[ "$rc" = 0 ] || fail "worktree: want exit 0, got $rc: $out"
[ "$(cat "$wt/skills/d/a.md")" = two ] || fail "worktree: the file did not change"
[ "$(cat "$live/skills/d/a.md")" = one ] || fail "worktree: the live file changed"
[ "$(cat "$scratch/l/backups/2026-02-01/skills/d/a.md")" = one ] || fail "worktree: no backup"
pass

rc=0
out=$(bash "$make_apply" "$day" "$scratch/none" 2>&1) || rc=$?
[ "$rc" = 2 ] || fail "bad second argument: want exit 2, got $rc: $out"
grep -qF 'usage: make-apply.sh' <<<"$out" || fail "bad second argument: no usage text: $out"
pass

day="$scratch/l/2026-02-02"
copy="$day/flow-exec/proposed/plugin/skills/d/a.md"
record() { printf 'plugin\tskills/d/a.md\t%s\n' "$(shasum -a 256 "$1" | cut -d' ' -f1)" >> "$day/flow-exec/proposed/base.tsv"; }
mkdir -p "$(dirname "$copy")"
printf 'one\nadded\n' > "$copy"
record "$live/skills/d/a.md"
echo newer > "$wt/skills/d/a.md"
bash "$make_apply" "$day" "$wt" >/dev/null || fail "behind: build"
apply
[ "$rc" = 3 ] || fail "behind: want exit 3, got $rc: $out"
printf 'newer\nadded\n' > "$copy"
record "$wt/skills/d/a.md"
bash "$make_apply" "$day" "$wt" >/dev/null || fail "behind: build after the rebase"
apply
[ "$rc" = 0 ] || fail "behind: want exit 0 after the rebase onto the worktree file, got $rc: $out"
[ "$(cat "$wt/skills/d/a.md")" = $'newer\nadded' ] || fail "behind: wrong worktree text"
grep -qF 'compare the sha of the worktree file' "$root/skills/learning/reference/apply.md" ||
  fail "apply.md has no step for a worktree file that is newer than the record"
pass

day="$scratch/l/2026-02-03"
copy="$day/flow-exec/proposed/plugin/skills/d/a.md"
merged="$day/merged/proposed/plugin/skills/d/a.md"
mkdir -p "$(dirname "$copy")" "$(dirname "$merged")"
printf 'one\nadded\n' | tee "$copy" > "$merged"
record "$live/skills/d/a.md"
echo newer > "$wt/skills/d/a.md"
rc=0
out=$(bash "$make_apply" "$day" "$wt" 2>&1) || rc=$?
[ "$rc" = 1 ] || fail "merged behind: want exit 1, got $rc: $out"
grep -qxF 'plugin/skills/d/a.md' <<<"$out" || fail "merged behind: the file is not named: $out"
[ ! -e "$day/apply/apply-plugin.sh" ] || fail "merged behind: an apply script exists"
[ "$(cat "$wt/skills/d/a.md")" = newer ] || fail "merged behind: the worktree file changed"
pass

printf 'newer\nadded\n' > "$merged"
printf 'plugin\tskills/d/a.md\t%s\n' "$(shasum -a 256 "$wt/skills/d/a.md" | cut -d' ' -f1)" > "$day/merged/proposed/base.tsv"
bash "$make_apply" "$day" "$wt" >/dev/null || fail "merged again: build"
apply
[ "$rc" = 0 ] || fail "merged again: want exit 0, got $rc: $out"
[ "$(cat "$wt/skills/d/a.md")" = $'newer\nadded' ] || fail "merged again: wrong worktree text"
bash "$make_apply" "$day" "$wt" >/dev/null || fail "merged again: build after the apply"
grep -qF 'D/merged/proposed/base.tsv' "$root/skills/learning/reference/apply.md" ||
  fail "apply.md has no step for a merged copy that is behind"
pass

day="$scratch/l/2026-02-04"
copy="$day/self/proposed/plugin/skills/d/a.md"
merged="$day/merged/proposed/plugin/skills/d/a.md"
mkdir -p "$(dirname "$copy")" "$(dirname "$merged")"
printf 'newer\nadded\nself\n' | tee "$copy" > "$merged"
printf 'plugin\tskills/d/a.md\t%s\n' "$(shasum -a 256 "$live/skills/d/a.md" | cut -d' ' -f1)" > "$day/self/proposed/base.tsv"
printf 'plugin\tskills/d/a.md\t%s\n' "$(shasum -a 256 "$wt/skills/d/a.md" | cut -d' ' -f1)" > "$day/merged/proposed/base.tsv"
bash "$make_apply" "$day" "$wt" >/dev/null 2>&1 || fail "stage after merged: the record of the merged copy does not win"
apply
[ "$rc" = 0 ] || fail "stage after merged: want exit 0, got $rc: $out"
[ "$(cat "$wt/skills/d/a.md")" = $'newer\nadded\nself' ] || fail "stage after merged: wrong worktree text"
pass

day="$scratch/l/2026-02-05"
mkdir -p "$day"/{flow-exec,merged}/proposed/home/notes "$day"/{flow-exec,merged}/proposed/plugin/skills/d
echo merged | tee "$day/flow-exec/proposed/home/notes/h.md" > "$day/merged/proposed/home/notes/h.md"
printf 'home\tnotes/h.md\t%s\n' "$(printf 'other\n' | shasum -a 256 | cut -d' ' -f1)" > "$day/flow-exec/proposed/base.tsv"
bash "$make_apply" "$day" "$wt" >/dev/null 2>&1 || fail "merged home copy with a record: the build stops"
pass
echo merged | tee "$day/flow-exec/proposed/plugin/skills/d/a.md" > "$day/merged/proposed/plugin/skills/d/a.md"
bash "$make_apply" "$day" "$wt" >/dev/null 2>&1 || fail "merged plugin copy with no record: the build stops"
pass

echo "learning-apply-worktree: $cases cases passed"

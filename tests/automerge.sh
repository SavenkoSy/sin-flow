#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
url=https://github.com/o/r/pull/7
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir "$scratch/bin"
cat > "$scratch/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") cat "$CASE/pr.json" ;;
  "pr checks")
    if [ -f "$CASE/checks.json" ]; then cat "$CASE/checks.json"; else echo "no checks reported on the 'feat/x' branch" >&2; exit 1; fi ;;
  *) exit 1 ;;
esac
STUB
cat > "$scratch/bin/sin-flow-profile" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "key ") echo demo ;;
  "demo get")
    v=$(sed -n "s/^$3: //p" "$CASE/profile" | head -1)
    [ -n "$v" ] || exit 1
    printf '%s\n' "$v" ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$scratch/bin/gh" "$scratch/bin/sin-flow-profile"

review_pkg() {
  local pkg="$CASE/work/final-review$1"
  mkdir -p "$pkg"
  echo "SHA=$2" > "$pkg/manifest.env"
  {
    echo "VERIFY · 1 in · 0 kept · 1 rejected · blocking no"
    [ -z "$3" ] || echo "$3"
    echo "R1 | invented | lib/a.rb:2 | claim"
    echo "BLOCKING: ${4:-no} — reason"
  } > "$pkg/verdict.md"
}

new_case() {
  local mode=$1 f
  shift
  CASE=$(mktemp -d "$scratch/case.XXXXXX")
  export CASE FLOW_HOME="$CASE/flow"
  mkdir -p "$CASE/work" "$CASE/repo/.claude"
  printf 'repo.base: main\n' > "$CASE/profile"
  [ "$mode" = absent ] || printf 'merge.auto: %s\n' "$mode" >> "$CASE/profile"
  cd "$CASE/repo"
  git init -q -b main
  echo "config/vault/" > .claude/sensitive-paths.txt
  echo one > README.md
  git add -A
  git commit -qm base
  git checkout -qb feat/x
  for f in "$@"; do
    mkdir -p "$(dirname "$f")"
    echo change > "$f"
  done
  git add -A
  git commit -q --allow-empty -m change
  head=$(git rev-parse HEAD)
  echo "tree $(git rev-parse 'HEAD^{tree}')" > "$CASE/work/gate-final.log.green"
  jq -n --arg h "$head" '{state: "OPEN", isDraft: false, baseRefName: "main", headRefName: "feat/x", headRefOid: $h}' > "$CASE/pr.json"
  echo '[{"bucket":"pass"},{"bucket":"skipping"}]' > "$CASE/checks.json"
  review_pkg "" "$head" ""
}

later_commit() {
  local f
  for f in "$@"; do
    mkdir -p "$(dirname "$f")"
    echo later > "$f"
  done
  git add -A
  git commit -qm later
  refresh_head
}

refresh_head() {
  head=$(git rev-parse HEAD)
  echo "tree $(git rev-parse 'HEAD^{tree}')" > "$CASE/work/gate-final.log.green"
  jq --arg h "$head" '.headRefOid = $h' "$CASE/pr.json" > "$CASE/pr.tmp" && mv "$CASE/pr.tmp" "$CASE/pr.json"
  review_pkg "" "$head" ""
}

visual_record() { echo "$1" > "$CASE/work/visual.green"; }

expect() {
  local name=$1 want_exit=$2 want_out=$3 want_log=$4 out got=0 row
  shift 4
  cases=$((cases + 1))
  out=$(PATH="$scratch/bin:$root/bin:$PATH" "$root/bin/sin-flow-automerge" "$url" "$CASE/work" "$@") || got=$?
  [ "$got" = "$want_exit" ] || fail "$name: want exit $want_exit, got $got ($out)"
  [ "$out" = "$want_out" ] || fail "$name: want [$want_out], got [$out]"
  if [ -z "$want_log" ]; then
    [ ! -e "$FLOW_HOME/automerge.tsv" ] || fail "$name: a log row with the mechanism off"
    return 0
  fi
  [ "$(wc -l < "$FLOW_HOME/automerge.tsv" | tr -d ' ')" = 2 ] || fail "$name: the log does not hold one header and one row"
  row=$(tail -1 "$FLOW_HOME/automerge.tsv" | cut -f2-)
  [ "$row" = "demo	$url	$head	$want_log" ] || fail "$name: log row [$row]"
}

one_reason() {
  expect "$1" 3 "AUTOMERGE on · human · $2" "on	human	$2" "${@:3}"
}

new_case off lib/a.rb
expect "off" 3 "AUTOMERGE off · human" ""

new_case absent lib/a.rb
expect "no key" 3 "AUTOMERGE off · human" ""

new_case on lib/a.rb
expect "on, all true" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on lib/a.rb
rm "$CASE/checks.json"
expect "on, no checks on the PR" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case shadow lib/a.rb
expect "shadow, all true" 3 "AUTOMERGE shadow · merge" "shadow	merge	-"
[ ! -e "$CASE/work/look.tsv" ] || fail "a look list with the decision merge"

new_case shadow db/migrate/1.rb
expect "shadow, a human path" 3 "AUTOMERGE shadow · human · human-path" "shadow	human	human-path"
[ "$(cat "$CASE/work/look.tsv")" = "human-path	db/migrate/1.rb" ] || fail "the look list does not name the migration"

new_case on lib/a.rb
rm "$CASE/work/gate-final.log.green"
one_reason "no green record" gate

new_case on lib/a.rb
echo '[{"bucket":"pass"},{"bucket":"pending"}]' > "$CASE/checks.json"
one_reason "a pending check" gate

new_case on lib/a.rb
echo '[{"bucket":"fail"}]' > "$CASE/checks.json"
one_reason "a failed check" gate

new_case on lib/a.rb
review_pkg "" "$(git rev-parse main)" ""
one_reason "a review of another tree" review

new_case on lib/a.rb
rm -r "$CASE/work/final-review"
one_reason "no review package" review

new_case on lib/a.rb
review_pkg "" "$head" "K1 | med | possible | lib/a.rb:1 | claim"
one_reason "one K row" review
[ "$(cat "$CASE/work/look.tsv")" = "review	lib/a.rb:1" ] || fail "the look list does not name the line of the finding"

new_case on lib/a.rb
review_pkg "" "$head" "" yes
one_reason "BLOCKING: yes" review

new_case on lib/a.rb
echo "lens all failed: no file" > "$CASE/work/final-review/failed.txt"
one_reason "a failed lens" review

new_case on lib/a.rb
sed -i.bak '/^VERIFY · /d' "$CASE/work/final-review/verdict.md"
rm "$CASE/work/final-review/verdict.md.bak"
one_reason "no VERIFY line" review

new_case on db/migrate/1.rb
one_reason "a migration" human-path

new_case on app/views/x.erb
one_reason "a view" ui

new_case on config/locales/en.yml
one_reason "a locale file" ui

new_case on app/views/x.erb
visual_record "$head"
expect "a green visual check on the head" 0 "AUTOMERGE on · merge" "on	merge	-"
[ ! -e "$CASE/work/look.tsv" ] || fail "a look list with the decision merge"

new_case on app/views/x.erb
old=$head
later_commit lib/b.rb
visual_record "$old"
expect "a green visual check on an older commit, no later ui path" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on app/views/x.erb
old=$head
later_commit app/views/y.erb
visual_record "$old"
one_reason "a green visual check on an older commit, a later ui path" ui
[ "$(cat "$CASE/work/look.tsv")" = "ui	app/views/x.erb
ui	app/views/y.erb" ] || fail "the look list does not name each ui path"

new_case on app/views/x.erb
visual_record "$(git commit-tree "$(git rev-parse 'HEAD^{tree}')" -m other)"
one_reason "a visual record that is not an ancestor of the head" ui

new_case on app/views/x.erb
visual_record "not-a-sha"
one_reason "a visual record that is not a sha" ui

new_case on app/views/x.erb
old=$head
later_commit config/locales/en.yml
visual_record "$old"
one_reason "a green visual check, a later locale file" ui

new_case on lib/a.rb
visual_record "$head"
expect "--ui-surface with a green visual check" 0 "AUTOMERGE on · merge" "on	merge	-" --ui-surface

new_case on lib/a.rb
old=$head
later_commit app/views/y.erb
visual_record "$old"
one_reason "--ui-surface, a green visual check, a later ui path" ui --ui-surface

new_case on lib/a.rb
git checkout -q main
echo two > two.txt
git add -A
git commit -qm second
git checkout -q feat/x
git rebase -q main
refresh_head
visual_record "$(git rev-parse main~1)"
one_reason "--ui-surface, a visual record before the fork point" ui --ui-surface

new_case on lib/a.rb
visual_record "$(git rev-parse main)"
one_reason "--ui-surface, a visual record on the fork point" ui --ui-surface

new_case on app/views/x.erb db/migrate/1.rb
visual_record "$head"
one_reason "a green visual check with a human path" human-path
[ "$(cat "$CASE/work/look.tsv")" = "human-path	db/migrate/1.rb" ] || fail "the look list names a ui path that the visual check cleared"

new_case on lib/a.rb
jq '.isDraft = true' "$CASE/pr.json" > "$CASE/pr.tmp" && mv "$CASE/pr.tmp" "$CASE/pr.json"
one_reason "a draft PR" state

new_case on lib/a.rb
jq '.baseRefName = "stage"' "$CASE/pr.json" > "$CASE/pr.tmp" && mv "$CASE/pr.tmp" "$CASE/pr.json"
one_reason "another base" state

new_case on lib/a.rb
one_reason "--ui-surface" ui --ui-surface

new_case on config/vault/a.yml
printf 'merge.human_paths: []\n' >> "$CASE/profile"
one_reason "the sensitive list with an empty human list" human-path

new_case on db/migrate/1.rb
printf 'merge.human_paths: []\n' >> "$CASE/profile"
expect "an empty human list replaces the defaults" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on lib/a.rb
printf 'sensitive_paths: lib/a.rb\n' >> "$CASE/profile"
one_reason "the profile sensitive list" human-path

new_case on lib/a.rb
git rm -q .claude/sensitive-paths.txt
echo change > config.yml
mkdir -p config/vault && echo change > config/vault/a.yml
git add -A
git commit -qm "drop the list"
head=$(git rev-parse HEAD)
echo "tree $(git rev-parse 'HEAD^{tree}')" > "$CASE/work/gate-final.log.green"
jq --arg h "$head" '.headRefOid = $h' "$CASE/pr.json" > "$CASE/pr.tmp" && mv "$CASE/pr.tmp" "$CASE/pr.json"
review_pkg "" "$head" ""
one_reason "a branch that deletes the sensitive list" human-path

new_case on lib/a.rb
printf 'merge.ui_paths: ["lib/*"]\n' >> "$CASE/profile"
one_reason "merge.ui_paths" ui

new_case on app/views/x.erb
printf 'merge.ui_paths: ["web/*"]\n' >> "$CASE/profile"
expect "merge.ui_paths replaces the defaults" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on screens/a.rb
printf 'ui.surface_paths: ["screens/"]\n' >> "$CASE/profile"
one_reason "ui.surface_paths" ui

new_case on lib/a.rb
git commit -q --amend -m "the same tree"
review_pkg "" "$(git rev-parse HEAD)" ""
[ "$(git rev-parse HEAD)" != "$head" ] || fail "the amend kept the SHA"
git checkout -q "$head"
expect "a review of another SHA with the same tree" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on lib/a.rb
echo more > lib/b.rb
git add -A
git commit -qm "not pushed"
expect "local HEAD is not the PR head" 3 "AUTOMERGE on · human · gate" "on	human	gate"

new_case on app/views/payment.erb
jq '.isDraft = true' "$CASE/pr.json" > "$CASE/pr.tmp" && mv "$CASE/pr.tmp" "$CASE/pr.json"
rm -r "$CASE/work/gate-final.log.green" "$CASE/work/final-review"
one_reason "all five reasons" gate,review,human-path,ui,state
[ "$(cat "$CASE/work/look.tsv")" = "human-path	app/views/payment.erb
ui	app/views/payment.erb" ] || fail "the look list does not name the file for each reason"

for nested in backend/Dockerfile config/.env.local backend/db/migrate/1.rb "db/migrate/міграція.rb"; do
  new_case on "$nested"
  one_reason "a default pattern at depth: $nested" human-path
done

only_human() {
  printf 'merge.human_paths: %s\nmerge.ui_paths: ["web/*"]\n' "$1" >> "$CASE/profile"
}

new_case on "app/[id]/page.tsx"
only_human '["app/[id]/page.tsx"]'
one_reason "brackets are literal" human-path

new_case on app/i/page.tsx
only_human '["app/[id]/page.tsx"]'
expect "brackets are not a class" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on zone.rb
only_human '["**/zone.rb"]'
one_reason "**/ at the root" human-path

new_case on pkg/deep/zone.rb
only_human '["**/zone.rb"]'
one_reason "**/ at depth" human-path

new_case on lib/a.rb
only_human '["./lib/a.rb"]'
one_reason "a leading ./" human-path

new_case on pkg/lib/a.rb
only_human '["/lib/a.rb"]'
expect "a leading / holds the root" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on pkg/Vault/keys/a.rb
only_human '["vault"]'
one_reason "a folder name at depth, case ignored" human-path

new_case on
one_reason "an empty change list" gate

new_case on lib/a.rb
review_pkg "" "$(git rev-parse main)" "K1 | med | reproduces | lib/a.rb:1 | claim"
review_pkg "-2" "$head" ""
expect "a clean second round at the head" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on lib/a.rb
review_pkg "-2" "$head" "K1 | low | reproduces | lib/a.rb:1 | claim"
one_reason "a second round at the head with one K row" review

new_case on lib/a.rb
echo "lens codex skipped: not installed" > "$CASE/work/final-review/failed.txt"
expect "a reviewer that did not run" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on lib/a.rb
cases=$((cases + 1))
got=0
PATH="$scratch/bin:$root/bin:$PATH" "$root/bin/sin-flow-automerge" "$url" >/dev/null 2>&1 || got=$?
[ "$got" = 2 ] || fail "usage: want exit 2, got $got"
cases=$((cases + 1))
got=0
PATH="$scratch/bin:$root/bin:$PATH" "$root/bin/sin-flow-automerge" "$url" "$CASE/none" >/dev/null 2>&1 || got=$?
[ "$got" = 2 ] || fail "no work folder: want exit 2, got $got"
[ ! -e "$FLOW_HOME/automerge.tsv" ] || fail "exit 2 wrote a log row"

echo "ok: $cases cases"

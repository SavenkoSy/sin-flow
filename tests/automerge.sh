#!/usr/bin/env bash
set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/automerge-lib.sh"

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
one_reason "a check that stays pending" gate
[ "$(wc -l < "$CASE/sleeps" | tr -d ' ')" = 14 ] || fail "a pending check: want 14 waits"

new_case on lib/a.rb
mv "$CASE/checks.json" "$CASE/checks.next"
echo '[{"bucket":"pass"},{"bucket":"pending"}]' > "$CASE/checks.json"
expect "a pending check that ends green" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on lib/a.rb
mv "$CASE/checks.json" "$CASE/checks.next"
echo 'HTTP 499' > "$CASE/checks.json"
expect "a failed read of the checks" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on lib/a.rb
echo '[{"bucket":"fail"}]' > "$CASE/checks.json"
one_reason "a failed check" gate
[ ! -e "$CASE/sleeps" ] || fail "a failed check waits"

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
review_pkg "" "$(git rev-parse main)" "K1 | med | possible | lib/a.rb:1 | claim"
review_pkg -2 "$head" "K1 | low | possible | lib/a.rb:1 | claim"
one_reason "a low row in the second package" review

new_case on lib/a.rb
review_pkg "" "$(git rev-parse main)" "K1 | med | possible | lib/a.rb:1 | claim"
review_pkg -2 "$(git rev-parse main)" "K1 | low | possible | lib/a.rb:1 | claim"
review_pkg -3 "$head" "K1 | low | possible | lib/a.rb:1 | claim"
expect "a low row in the third package" 0 "AUTOMERGE on · merge" "on	merge	-"

new_case on lib/a.rb
review_pkg "" "$(git rev-parse main)" "K1 | med | possible | lib/a.rb:1 | claim"
review_pkg -2 "$(git rev-parse main)" "K1 | low | possible | lib/a.rb:1 | claim"
review_pkg -3 "$head" "K1 | med | possible | lib/a.rb:1 | claim"
one_reason "a med row in the third package" review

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
ui	-	$no_words	-	-" ] || fail "the look list does not name the file for each reason"

for nested in backend/Dockerfile config/.env.local backend/db/migrate/1.rb "db/migrate/міграція.rb"; do
  new_case on "$nested"
  one_reason "a default pattern at depth: $nested" human-path
done

for template in .env.example config/.env.sample .env.template; do
  new_case on "$template"
  expect "an env template does not wait for a human: $template" 0 "AUTOMERGE on · merge" "on	merge	-"
done

new_case on .env.example.local
one_reason "a name that only starts like a template" human-path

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


base_merged() {
  git checkout -q main
  write_file "$1" "$2"
  git add -A
  git commit -qm "the base moves"
  git checkout -q feat/x
  git merge -q --no-edit main
  local reviewed=$head
  at_new_head
  review_pkg "" "$reviewed" ""
}

new_case on lib/a.rb
base_merged lib/other.rb more
no_ui "a merge of the base keeps the review"

new_case on lib/a.rb
echo fix >> lib/a.rb
git commit -qam fix
base_merged lib/other.rb more
review_pkg "" "$(git rev-parse HEAD~1^)" ""
one_reason "a fix commit below the merge of the base" review

new_case on lib/a.rb
printf '1\n2\n' > "$CASE/flakes"
no_ui "two failed reads of the PR"

new_case on lib/a.rb
printf '1\n2\n3\n' > "$CASE/flakes"
cases=$((cases + 1))
got=0
PATH="$scratch/bin:$root/bin:$PATH" "$root/bin/sin-flow-automerge" "$url" "$CASE/work" >/dev/null 2>&1 || got=$?
[ "$got" = 2 ] || fail "three failed reads of the PR: want exit 2, got $got"

echo "ok: $cases cases"

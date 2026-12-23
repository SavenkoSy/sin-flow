#!/usr/bin/env bash
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export FLOW_HOME="$scratch/flow"
export FLOW_QA_POLL=0
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

expect_has() {
  cases=$((cases + 1))
  case "$3" in *"$2"*) ;; *) fail "$1: want substring [$2], got [$3]" ;; esac
}

expect_not() {
  cases=$((cases + 1))
  case "$3" in *"$2"*) fail "$1: did not want [$2], got [$3]" ;; esac
}

mkdir -p "$scratch/bin" "$scratch/profile"
cat > "$scratch/bin/sin-flow-profile" <<'EOF'
#!/usr/bin/env bash
[ "$1" = demo ] || exit 2
case "$2" in
  dir) echo "$PROFILE_DIR" ;;
  get) v=$(grep "^$3=" "$PROFILE_KEYS" 2>/dev/null | head -1 | cut -d= -f2-); [ -n "$v" ] || exit 1; printf '%s\n' "$v" ;;
  *) exit 1 ;;
esac
EOF
cat > "$scratch/bin/gh" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$scratch/bin/sin-flow-profile" "$scratch/bin/gh"
export PROFILE_DIR="$scratch/profile" PROFILE_KEYS="$scratch/keys"

run() {
  out=$(PATH="$scratch/bin:$PATH" "$root/bin/sin-flow-qa" "$@" 2>&1)
  rc=$?
}

keys() { printf '%s\n' "$@" > "$PROFILE_KEYS"; }

row() { local IFS=$'\t'; printf '%s\n' "$*"; }

old_header() { row id round source surface statement expected oracle L I rpn tier run; }

header() { row id round source surface statement expected oracle L I rpn tier run quote; }

new_qa() {
  qa=$(mktemp -d "$scratch/qa.XXXXXX")
  r="$qa/r1"
  mkdir -p "$r/evidence"
  bare_scope api
  echo "LIVE def5678 via qa.live_cmd" > "$qa/live.txt"
}

bare_scope() { printf 'merge: abc1234\nsurfaces: %s\nAC1: The list shows the paid orders only.\n' "$1" > "$qa/scope.md"; }

repo="$scratch/repo"
git init -q "$repo"
git -C "$repo" commit -q --allow-empty -m merge
merged=$(git -C "$repo" rev-parse HEAD)
git -C "$repo" commit -q --allow-empty -m later
later=$(git -C "$repo" rev-parse HEAD)

keys "qa.live_cmd=echo $later"
run live demo "$merged" "$repo"
expect_eq "live with a descendant SHA rc" 0 "$rc"
expect_eq "live with a descendant SHA" "LIVE $later via qa.live_cmd" "$out"

keys "qa.live_cmd=echo build 1234567 $later"
run live demo "$merged" "$repo"
expect_eq "live takes the last SHA token of the output" "LIVE $later via qa.live_cmd" "$out"

keys "qa.live_cmd=echo $merged" "qa.live_wait=1"
run live demo "$later" "$repo"
expect_eq "live with an older SHA rc" 4 "$rc"
expect_has "live with an older SHA" "NOT DEPLOYED: live commit $merged does not hold" "$out"

keys
run live demo "$merged" "$repo"
expect_eq "live with no route rc" 4 "$rc"
expect_eq "live with no route" "NOT DEPLOYED: no live route in the profile" "$out"

scope_file() {
  cat > "$qa/scope.md" <<EOF
# QA scope: 7
ticket: 7
pr: https://github.com/o/r/pull/7
merge: abc1234
surfaces: api
## Acceptance criteria
AC1: $1
AC2: The export holds   one row for each order.
## Changed
app/a.rb | api | ${2:-4} | the export
## Features
none
## Known bugs
none
## Rulings
none
## Open
none
EOF
}

new_qa
printf 'Export\n\n- The list shows the paid orders only.\n- The export holds one row\n  for each order.\n' > "$qa/ticket.md"
scope_file "The list shows the paid orders only."
run scope "$qa"
expect_eq "scope word for word rc" 0 "$rc"
expect_eq "scope word for word" "SCOPE ok: 2 AC" "$out"

scope_file "The list shows the unpaid orders only."
run scope "$qa"
expect_eq "scope with one changed word rc" 1 "$rc"
expect_eq "scope with one changed word" "SCOPE AC1: not word for word in ticket.md" "$out"

scope_file "The list shows the paid orders only." many
run scope "$qa"
expect_eq "scope with no commit count rc" 1 "$rc"
expect_has "scope with no commit count" "SCOPE Changed row is not" "$out"

scope_file "The list shows the paid orders only."
sed -i.bak '/^AC[0-9]*:/d' "$qa/scope.md"
run scope "$qa"
expect_eq "scope with zero AC lines rc" 1 "$rc"
expect_eq "scope with zero AC lines" "SCOPE no AC line" "$out"

jq -n '{title: "Export", body: "- The list shows the paid orders only.\n- The export holds one row for each order."}' > "$qa/ticket.md"
scope_file "The list shows the paid orders only."
run scope "$qa"
expect_eq "scope on a JSON ticket.md rc" 1 "$rc"
expect_has "scope on a JSON ticket.md" "SCOPE ticket.md is JSON" "$out"
printf 'Export\n\n- The list shows the paid orders only.\n- The export holds one row\n  for each order.\n' > "$qa/ticket.md"

scope_file "The list shows the paid orders only."
sed -i.bak '/^## Rulings$/d' "$qa/scope.md"
run scope "$qa"
expect_eq "scope with an absent heading rc" 1 "$rc"
expect_has "scope with an absent heading" "SCOPE no line: ## Rulings" "$out"

files() {
  local n=$1 i
  : > "$qa/files.txt"
  for i in $(seq 1 "$n"); do echo "app/models/m$i.rb" >> "$qa/files.txt"; done
  printf 'spec/models/m1_spec.rb\ntests/x.sh\n' >> "$qa/files.txt"
}

keys 'qa.critical_paths=["*billing*"]'
new_qa
files 8
run size "$qa" demo
expect_eq "size rc" 0 "$rc"
expect_eq "size with 8 non-test files" "GAP yes: 8 non-test files" "$out"

files 7
run size "$qa" demo
expect_eq "size with 7 files and 1 surface" "GAP no" "$out"

files 8
keys 'qa.gap=off'
run size "$qa" demo
expect_eq "size with qa.gap off rc" 0 "$rc"
expect_eq "size with qa.gap off" "GAP off" "$out"
keys 'qa.gap=on'
run size "$qa" demo
expect_eq "size with qa.gap on" "GAP yes: 8 non-test files" "$out"
keys 'qa.critical_paths=["*billing*"]'
files 7

bare_scope "api ui"
run size "$qa" demo
expect_eq "size with 2 surfaces" "GAP yes: 2 surfaces" "$out"

bare_scope api
files 6
echo "app/Billing/charge.rb" >> "$qa/files.txt"
run size "$qa" demo
expect_eq "size with a critical path" "GAP yes: critical path app/Billing/charge.rb" "$out"

keys 'merge.human_paths=["*charge*"]'
run size "$qa" demo
expect_eq "size falls to the human list" "GAP yes: critical path app/Billing/charge.rb" "$out"

keys 'qa.critical_paths=Dockerfile*, db/migrate/*'
files 2
echo "backend/Dockerfile" >> "$qa/files.txt"
run size "$qa" demo
expect_eq "a comma list matches below a folder" "GAP yes: critical path backend/Dockerfile" "$out"
files 2
echo "backend/db/migrate/1.rb" >> "$qa/files.txt"
run size "$qa" demo
expect_eq "a folder pattern matches at each depth" "GAP yes: critical path backend/db/migrate/1.rb" "$out"

glob_case() {
  keys "qa.critical_paths=[\"$2\"]"
  echo "$3" > "$qa/files.txt"
  run size "$qa" demo
  expect_eq "$1" "$4" "$out"
}
glob_case "a pattern with no star is a folder prefix" "config/deploy" "apps/config/deploy/prod.yml" "GAP yes: critical path apps/config/deploy/prod.yml"
glob_case "a leading ./ is removed" "./infra/*" "infra/main.tf" "GAP yes: critical path infra/main.tf"
glob_case "**/ matches a root file" "**/secrets.yml" "secrets.yml" "GAP yes: critical path secrets.yml"
glob_case "a bracket is a literal" "app/[id]/*" "app/[id]/page.tsx" "GAP yes: critical path app/[id]/page.tsx"
glob_case "a bracket is not a class" "app/[id]/*" "app/i/page.tsx" "GAP no"
glob_case "a leading / is the repo root" "/db/*" "backend/db/x.rb" "GAP no"
glob_case "a name is not a part of a longer name" "db/migrate/*" "app/mydb/migrate/x.rb" "GAP no"

keys 'qa.critical_paths=[broken'
run size "$qa" demo
expect_eq "a list that cannot be read rc" 2 "$rc"
keys

cond() { row "$1" 1 "diff:${9:-app/a.rb}" "${7:-api}" "statement $1" "expected $1" "${6:-AC1}" "$2" "$3" "$4" "$5" "$([ "$5" = P2 ] && echo deferred || echo yes)" "${8:-shows the paid orders}"; }

good() { header; cond C01 4 4 16 P0; cond C02 3 3 9 P1; cond C03 2 4 8 P1; cond C04 1 2 2 P2; }

new_qa
good > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "conditions rc" 0 "$rc"
expect_eq "conditions" "CONDITIONS ok: P0 1 P1 2 P2 1" "$out"

{ good; cond C05 3 3 10 P1; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "conditions with a wrong rpn rc" 1 "$rc"
expect_has "conditions with a wrong rpn" "C05: rpn 10 is not L × I = 9" "$out"

{ good; row C05 1 diff:app/a.rb api s e AC1 3 3 9 P1 deferred "shows the paid orders"; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "conditions with a deferred P1 row rc" 1 "$rc"
expect_has "conditions with a deferred P1 row" "C05: a P1 row has run deferred, not yes" "$out"

{ good; cond C05 3 3 9 P1 diff:x; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "conditions with a code oracle rc" 1 "$rc"
expect_has "conditions with a code oracle" "C05: oracle diff:x is not AC<n>, map:<name> or ruling" "$out"

{ good; cond C05 3 3 9 P1 map:export; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "conditions with a map oracle rc" 0 "$rc"

{ good; cond C05 3 3 9 P2; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_has "conditions with a wrong tier" "C05: tier P2 is not P1" "$out"

{ good; printf 'C05\t1\tdiff:a\n'; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_has "conditions with a wrong column count" "C05: 3 columns, not 13" "$out"

{ header; cond C01 4 4 16 P0; cond C02 3 3 9 P1; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "a small table passes the 40 % check" "CONDITIONS ok: P0 1 P1 1 P2 0" "$out"

{ header; for i in 1 2 3 4 5; do cond "C0$i" 4 4 16 P0; done; for i in 6 7 8 9; do cond "C0$i" 3 3 9 P1; done; cond C10 1 2 2 P2; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "conditions with 5 of 10 rows at P0 rc" 1 "$rc"
expect_eq "conditions with 5 of 10 rows at P0" "CONDITIONS impact too high: 5 of 10 rows are P0" "$out"

{ header; cond C01 1 2 2 P2; cond C02 2 2 4 P2; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "conditions with zero run rows rc" 1 "$rc"
expect_has "conditions with zero run rows" "CONDITIONS zero rows with run yes" "$out"

header > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "conditions with no row rc" 5 "$rc"
expect_eq "conditions with no row" "CONDITIONS none: no row in conditions.tsv" "$out"

{ good; cond C05 3 3 9 P1 ruling api "keeps the old price"; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "a ruling in no file rc" 1 "$rc"
printf '## Decisions (locked)\n\n- The import keeps the old\n  price of a sale.\n' > "$qa/decisions.md"
run conditions "$qa"
expect_eq "a ruling quoted from decisions.md rc" 0 "$rc"
rm -f "$qa/decisions.md"

surface_case() {
  printf '%s\n' "${@:4}" > "$qa/files.txt"
  run surface "$qa"
  expect_eq "$1 rc" "$2" "$rc"
  expect_has "$1" "$3" "$out"
}
surface_case "a docs PR has no surface" 5 "SURFACE none: 3 files" CLAUDE.md .claude/skills/x/SKILL.md docs/plan.md
surface_case "a test and CI PR has no surface" 5 "SURFACE none: 2 files" src/a.test.ts .github/workflows/ci.yml
surface_case "a package file is a surface" 0 "SURFACE yes: 1 files, first package.json" package.json src/a.test.ts
surface_case "a docs page is a surface" 0 "SURFACE yes: 1 files, first docs/page.mdx" docs/page.mdx
surface_case "a lower case text file is a surface" 0 "SURFACE yes: 1 files, first app/prompts/mail.md" app/prompts/mail.md

keys
run ready demo "$repo"
expect_eq "ready with no key" "READY: no measure.preflight in the profile" "$out"
keys "measure.preflight=true"
run ready demo "$repo"
expect_eq "ready rc" 0 "$rc"
expect_eq "ready" "READY" "$out"
keys "measure.preflight=echo vpn is off; exit 1"
run ready demo "$repo"
expect_eq "not ready rc" 4 "$rc"
expect_eq "not ready" "NOT READY: vpn is off" "$out"
keys "measure.preflight=test -d .git"
run ready demo "$repo"
expect_eq "ready runs in the checkout" "READY" "$out"
keys

printf 'one\n' > "$repo/one.rb"
git -C "$repo" add one.rb
git -C "$repo" commit -q -m one
one=$(git -C "$repo" rev-parse HEAD)
printf '#!/usr/bin/env bash\nexit 1\n' > "$scratch/bin/sin-flow-gh"
chmod +x "$scratch/bin/sin-flow-gh"
run diff "$qa/d1" "$one" https://github.com/o/r/pull/7 "$repo"
expect_eq "diff from git when GitHub refuses" "DIFF git: 1 files of $one" "$out"
expect_eq "diff from git names the file" "one.rb" "$(cat "$qa/d1/files.txt")"
expect_has "diff from git holds the patch" "+one" "$(cat "$qa/d1/diff.patch")"
run diff "$qa/d2" 0123456789 https://github.com/o/r/pull/7 "$repo"
expect_eq "diff with no source rc" 2 "$rc"
printf '#!/usr/bin/env bash\ncase "$*" in *--name-only*) echo gh.rb ;; *) echo patch ;; esac\n' > "$scratch/bin/sin-flow-gh"
run diff "$qa/d3" "$one" https://github.com/o/r/pull/7 "$repo"
expect_eq "diff from GitHub" "DIFF gh: 1 files" "$out"
rm -f "$scratch/bin/sin-flow-gh"

evidence() { local id; for id in "$@"; do echo "200 ok" > "$r/evidence/$id.txt"; done; }

verdict() { run verdict "$qa" "${1:-1}" demo 7 https://github.com/o/r/pull/7; }

new_qa
good > "$qa/conditions.tsv"
{ row id status evidence note; row C01 pass evidence/C01.txt ""; row C02 pass evidence/C02.txt ""; } > "$r/results-api.tsv"
{ row id status evidence note; row C03 pass evidence/C03.txt ""; } > "$r/results-ui.tsv"
evidence C01 C02 C03
verdict
expect_eq "verdict PASS rc" 0 "$rc"
expect_eq "verdict PASS" "QA PASS · round 1 · P0 1/1 · P1 2/2 · blocked 0 · bugs 0" "$out"
expect_eq "verdict file first line" "$out" "$(head -1 "$r/verdict.md")"
expect_has "verdict counts the deferred rows" "DEFERRED: 1 P2" "$(cat "$r/verdict.md")"
expect_has "verdict keeps the evidence in the row" "| C01 | P0 | api | pass |  | evidence/C01.txt |  |" "$(cat "$r/verdict.md")"
expect_eq "verdict takes a snapshot" "$(cat "$qa/conditions.tsv")" "$(cat "$r/conditions.tsv")"
expect_eq "verdict appends one row to qa.tsv" 2 "$(wc -l < "$FLOW_HOME/qa.tsv" | tr -d ' ')"
expect_eq "the qa.tsv row" "$(row "$(date +%F)" demo 7 https://github.com/o/r/pull/7 def5678 1 PASS 1/1 2/2 0 0)" "$(tail -1 "$FLOW_HOME/qa.tsv")"
cases=$((cases + 1))
[ ! -e "$scratch/profile/qa/bugs.tsv" ] || fail "a PASS wrote bugs.tsv"

rm "$r/evidence/C02.txt"
verdict
expect_eq "verdict with no evidence file rc" 3 "$rc"
expect_eq "verdict with no evidence file" "QA PARTIAL · round 1 · P0 1/1 · P1 1/2 · blocked 1 · bugs 0" "$out"
expect_has "the row with no evidence is blocked" "| C02 | P1 | api | blocked |  | evidence/C02.txt | no evidence |" "$(cat "$r/verdict.md")"

evidence C02
: > "$r/evidence/C02.txt"
verdict
expect_has "an empty evidence file is no evidence" "| C02 | P1 | api | blocked |" "$(cat "$r/verdict.md")"

evidence C02
{ row id status evidence note; row C03 blocked "" "no test account"; } > "$r/results-ui.tsv"
verdict
expect_eq "verdict with a blocked row rc" 3 "$rc"
expect_has "verdict with a blocked row" "QA PARTIAL" "$out"
expect_has "the blocked row keeps its reason" "| C03 | P1 | api | blocked |  |  | no test account |" "$(cat "$r/verdict.md")"

rm "$r/results-ui.tsv"
verdict
expect_eq "verdict with a row that did not run rc" 3 "$rc"
expect_has "a row with no result is blocked" "| C03 | P1 | api | blocked |  |  | not run |" "$(cat "$r/verdict.md")"

new_qa
good > "$qa/conditions.tsv"
{
  row id status evidence note
  row C01 fail evidence/C01.txt "status 500"
  row C02 fail evidence/C02.txt "status 404"
  row C03 fail evidence/C03.txt "timeout"
  row X1 fail evidence/X1.png "/orders: http 500 /api/orders"
} > "$r/results-api.tsv"
{
  row id class reason bug
  row C01 bug "the export drops a row" B1
  row X1 bug "the export drops a row" B1
  row C02 app-change "ruling: archived orders are hidden" ""
  row C03 environment "the test host timed out" ""
} > "$r/triage.tsv"
{ row bug reproduced evidence; row B1 yes evidence/B1.txt; } > "$r/validated.tsv"
evidence C01 C02 C03
verdict
expect_eq "verdict FAIL rc" 1 "$rc"
expect_eq "verdict FAIL" "QA FAIL · round 1 · P0 0/1 · P1 0/2 · blocked 1 · bugs 1" "$out"
expect_has "an app-change row is ruled" "| C02 | P1 | api | ruled | app-change | evidence/C02.txt | ruling: archived orders are hidden |" "$(cat "$r/verdict.md")"
expect_has "verdict names the bug" "BUG: B1 C01,X1 $r/bugs/B1.md" "$(cat "$r/verdict.md")"
expect_has "an environment fail is blocked" "| C03 | P1 | api | blocked | environment |" "$(cat "$r/verdict.md")"
expect_has "a browser fault row is in the table" "| X1 | - | ui | fail | bug |" "$(cat "$r/verdict.md")"
expect_eq "verdict appends one row to bugs.tsv" 2 "$(wc -l < "$scratch/profile/qa/bugs.tsv" | tr -d ' ')"
expect_eq "the bugs.tsv row" "$(row "$(date +%F)" 7 B1 api "statement C01" "$r/bugs/B1.md")" "$(tail -1 "$scratch/profile/qa/bugs.tsv")"
expect_eq "verdict appends one row to rulings.tsv" 2 "$(wc -l < "$scratch/profile/qa/rulings.tsv" | tr -d ' ')"
expect_eq "the rulings.tsv row" "$(row "$(date +%F)" 7 "statement C02" "ruling: archived orders are hidden")" "$(tail -1 "$scratch/profile/qa/rulings.tsv")"

verdict
expect_eq "a second verdict of one round keeps bugs.tsv" 2 "$(wc -l < "$scratch/profile/qa/bugs.tsv" | tr -d ' ')"

{ row bug reproduced evidence; row B1 no evidence/B1.txt; } > "$r/validated.tsv"
verdict
expect_eq "verdict with a bug that is not reproduced rc" 3 "$rc"
expect_has "a bug that is not reproduced is blocked" "| C01 | P0 | api | blocked | bug | evidence/C01.txt | not reproduced |" "$(cat "$r/verdict.md")"

new_qa
good > "$qa/conditions.tsv"
{ row id status evidence note; row C01 pass evidence/C01.txt ""; row C02 fail evidence/C02.txt "status 404"; row C03 pass evidence/C03.txt ""; } > "$r/results-api.tsv"
{ row id class reason bug; row C02 app-change "ruling: archived orders are hidden" ""; } > "$r/triage.tsv"
evidence C01 C02 C03
verdict
expect_eq "a ruled row does not stop PASS rc" 0 "$rc"
expect_eq "a ruled row does not stop PASS" "QA PASS · round 1 · P0 1/1 · P1 1/2 · blocked 0 · bugs 0" "$out"
{ row id class reason bug; row C02 app-change "" ""; } > "$r/triage.tsv"
verdict
expect_eq "an app-change row with no reason rc" 3 "$rc"
expect_has "an app-change row with no reason is blocked" "| C02 | P1 | api | blocked | app-change | evidence/C02.txt | app-change with no reason |" "$(cat "$r/verdict.md")"

new_qa
good > "$qa/conditions.tsv"
mkdir -p "$qa/r0/evidence"
echo old > "$qa/r0/evidence/C02.txt"
{ row id status evidence note; row C01 pass /etc/hosts ""; row C02 pass ../r0/evidence/C02.txt ""; row C03 pass evidence/C03.txt ""; } > "$r/results-api.tsv"
evidence C03
verdict
expect_eq "evidence outside the round rc" 3 "$rc"
expect_has "an absolute evidence path is no evidence" "| C01 | P0 | api | blocked |  | /etc/hosts | no evidence |" "$(cat "$r/verdict.md")"
expect_has "evidence of another round is no evidence" "| C02 | P1 | api | blocked |  | ../r0/evidence/C02.txt | no evidence |" "$(cat "$r/verdict.md")"

{ header; row C01 1 diff:app/a.rb api s e AC1 4 4 16 P0 deferred "shows the paid orders"; cond C02 3 3 9 P1; } > "$qa/conditions.tsv"
verdict
expect_eq "verdict with a deferred P0 row rc" 2 "$rc"
expect_has "verdict with a deferred P0 row" "C01: a P0 row has run deferred, not yes" "$out"
expect_not "verdict with a deferred P0 row prints no verdict" "QA " "$out"

good > "$qa/conditions.tsv"
rm "$qa/live.txt"
verdict
expect_eq "verdict with no live.txt rc" 2 "$rc"
echo "checked by hand" > "$qa/live.txt"
verdict
expect_eq "verdict with no LIVE line rc" 2 "$rc"
echo "NOT DEPLOYED: no live route in the profile" > "$qa/live.txt"
verdict
expect_eq "verdict with NOT DEPLOYED rc" 4 "$rc"
expect_has "verdict with NOT DEPLOYED" "QA NOT DEPLOYED · round 1" "$out"
echo "LIVE abc1234 via qa.live_cmd" > "$qa/live.txt"
printf 'merge:\nsurfaces: api\n' > "$qa/scope.md"
verdict
expect_eq "verdict with an empty merge value rc" 2 "$rc"
rm "$qa/scope.md"
verdict
expect_eq "verdict with no scope.md rc" 2 "$rc"

new_qa
{ header; cond C01 1 2 2 P2; } > "$qa/conditions.tsv"
verdict
expect_eq "verdict with zero rows rc" 3 "$rc"
expect_eq "verdict with zero rows" "QA PARTIAL · round 1 · P0 0/0 · P1 0/0 · blocked 0 · bugs 0" "$out"
expect_has "verdict with zero rows says why" "NOTE: no condition ran" "$(cat "$r/verdict.md")"

new_qa
good > "$qa/conditions.tsv"
{ row id status evidence note; row C01 pass evidence/C01.txt ""; row C02 pass evidence/C02.txt ""; row C03 pass evidence/C03.txt ""; } > "$r/results-api.tsv"
evidence C01 C02 C03
verdict
expect_eq "round 1 passes rc" 0 "$rc"
mkdir -p "$qa/r2/evidence"
cp "$r/results-api.tsv" "$qa/r2/"
cp "$r"/evidence/* "$qa/r2/evidence/"
verdict 2
expect_eq "round 2 with the same rows rc" 0 "$rc"
expect_not "round 2 with the same rows has no guard line" "GUARD" "$(cat "$qa/r2/verdict.md")"

{ header; cond C01 4 4 16 P0 | sed 's/expected C01/expected less/'; cond C03 2 4 8 P1; cond C04 1 2 2 P2; } > "$qa/conditions.tsv"
{ row id status evidence note; row C01 pass evidence/C01.txt ""; row C03 pass evidence/C03.txt ""; } > "$qa/r2/results-api.tsv"
verdict 2
expect_eq "round 2 with weaker rows rc" 3 "$rc"
expect_not "round 2 with weaker rows never passes" "PASS" "$out"
expect_has "guard names a changed expected" "GUARD: C01 expected expected C01 → expected less" "$(cat "$qa/r2/verdict.md")"
expect_has "guard names a removed row" "GUARD: C02 row present → removed" "$(cat "$qa/r2/verdict.md")"

{ header; cond C01 4 4 16 P0; cond C02 3 3 9 P1; row C03 1 diff:app/a.rb api "statement C03" "expected C03" AC1 2 3 6 P2 deferred "shows the paid orders"; cond C04 1 2 2 P2; } > "$qa/conditions.tsv"
cp "$r/results-api.tsv" "$qa/r2/"
verdict 2
expect_has "guard names a lower impact" "GUARD: C03 I 4 → 3" "$(cat "$qa/r2/verdict.md")"
expect_has "guard names a row moved to deferred" "GUARD: C03 run yes → deferred" "$(cat "$qa/r2/verdict.md")"

run verdict "$qa" x demo 7 https://github.com/o/r/pull/7
expect_eq "verdict with a wrong round rc" 2 "$rc"
cat > "$scratch/bin/gh" <<'EOF'
#!/usr/bin/env bash
filter=""
prev=""
for a in "$@"; do
  [ "$prev" = --jq ] && filter=$a
  prev=$a
done
case "$2" in
  repos/o/r/commits/*) f="$GH_FIX/commit.json" ;;
  "repos/o/r/commits?"*) f="$GH_FIX/page-${2##*page=}.json" ;;
  repos/o/r/deployments/*/statuses) f="$GH_FIX/statuses.json" ;;
  "repos/o/r/deployments?"*) f="$GH_FIX/deployments.json" ;;
  repos/o/r/compare/*) f="$GH_FIX/compare.json" ;;
  *) exit 1 ;;
esac
[ -f "$f" ] || exit 1
jq -r "$filter" "$f"
EOF
export GH_FIX="$scratch/gh"
mkdir -p "$GH_FIX"
subjects() { jq -n '[$ARGS.positional[] | {commit: {message: (. + "\n\nbody")}}]' --args "$@"; }
jq -n '{commit: {message: "later (#7)\n\nthe body of the merge commit"}}' > "$GH_FIX/commit.json"
subjects "release 12" "later (#7)" merge > "$GH_FIX/page-1.json"

keys "qa.live_cmd=echo $merged" "qa.live_wait=1" "repo.slug=o/r"
run live demo "$later" "$repo"
expect_eq "live by subject rc" 0 "$rc"
expect_eq "live by subject" "LIVE $merged via subject" "$out"

keys "qa.live_cmd=echo $later" "qa.live_wait=1" "repo.slug=o/r"
run live demo "$merged" "$repo"
expect_eq "an ancestor stays live by the SHA" "LIVE $later via qa.live_cmd" "$out"

jq -n '{commit: {message: "later"}}' > "$GH_FIX/commit.json"
keys "qa.live_cmd=echo $merged" "qa.live_wait=1" "repo.slug=o/r"
subjects "release 12" later merge > "$GH_FIX/page-1.json"
run live demo "$later" "$repo"
expect_eq "a subject with no PR number rc" 4 "$rc"
expect_has "a subject with no PR number" "NOT DEPLOYED: live commit $merged does not hold" "$out"
jq -n '{commit: {message: "later (#7)"}}' > "$GH_FIX/commit.json"

subjects "release 12" "later on (#7)" merge > "$GH_FIX/page-1.json"
keys "qa.live_cmd=echo $merged" "qa.live_wait=1" "repo.slug=o/r"
run live demo "$later" "$repo"
expect_eq "no commit with the subject rc" 4 "$rc"
expect_has "no commit with the subject" "NOT DEPLOYED: live commit $merged does not hold" "$out"

subjects $(seq 1 100) > "$GH_FIX/page-1.json"
subjects other "later (#7)" > "$GH_FIX/page-2.json"
run live demo "$later" "$repo"
expect_eq "the subject on the second page" "LIVE $merged via subject" "$out"

subjects $(seq 1 100) > "$GH_FIX/page-2.json"
subjects $(seq 1 100) > "$GH_FIX/page-3.json"
subjects "later (#7)" > "$GH_FIX/page-4.json"
run live demo "$later" "$repo"
expect_eq "the subject after 300 commits rc" 4 "$rc"

subjects "later (#7)" > "$GH_FIX/page-1.json"
echo '[{"id": 1, "sha": "fedcba9"}]' > "$GH_FIX/deployments.json"
echo '[{"state": "success"}]' > "$GH_FIX/statuses.json"
echo '{"status": "diverged"}' > "$GH_FIX/compare.json"
keys "qa.environment=test" "qa.live_wait=1" "repo.slug=o/r"
run live demo "$later" "$repo"
expect_eq "an environment deployment by subject" "LIVE fedcba9 via subject" "$out"

printf '#!/usr/bin/env bash\nexit 1\n' > "$scratch/bin/gh"

new_qa
{ good; cond C05 3 3 9 P1 AC1 api "shows the unpaid orders"; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "a quote that the criterion does not hold rc" 1 "$rc"
expect_eq "a quote that the criterion does not hold" "CONDITIONS C05: quote is not word for word in AC1" "$out"

{ good; cond C05 3 3 9 P1 AC1 api "paid orders"; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "a quote of two words" "CONDITIONS C05: quote has 2 words, not 3 or more" "$out"

{ good; cond C05 3 3 9 P1 AC9 api "shows the paid orders"; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "an oracle that scope.md does not hold" "CONDITIONS C05: no AC9 line to quote" "$out"

{ good; cond C05 3 3 9 P1 ruling api "archived orders are hidden"; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "a ruling oracle with no ruling" "CONDITIONS C05: no ruling line to quote" "$out"
printf '## Rulings\n2026-01-01\t7\tthe list\tarchived   orders are hidden\n## Open\nnone\n' >> "$qa/scope.md"
run conditions "$qa"
expect_eq "a ruling oracle with its quote rc" 0 "$rc"

printf '# Feature map\n\n| feature | behaviour | roles |\n|---|---|---|\n| export | The export holds one row for each order. | admin |\n' > "$qa/map.md"
{ good; cond C05 3 3 9 P1 map:export api "one row for each order"; } > "$qa/conditions.tsv"
run conditions "$qa" "$qa/map.md"
expect_eq "a map oracle with its quote rc" 0 "$rc"
{ good; cond C05 3 3 9 P1 map:export api "one row for each client"; } > "$qa/conditions.tsv"
run conditions "$qa" "$qa/map.md"
expect_eq "a map quote that the row does not hold" "CONDITIONS C05: quote is not word for word in map:export" "$out"
{ good; cond C05 3 3 9 P1 map:import api "one row for each order"; } > "$qa/conditions.tsv"
run conditions "$qa" "$qa/map.md"
expect_eq "a map oracle with no row" "CONDITIONS C05: no map:import line to quote" "$out"

{ old_header; cond C01 4 4 16 P0 | cut -f1-12; } > "$qa/conditions.tsv"
run conditions "$qa"
expect_eq "conditions with the old header rc" 1 "$rc"
expect_has "conditions with the old header" "CONDITIONS line 1: the header is not" "$out"
{ row id status evidence note; row C01 pass evidence/C01.txt ""; } > "$r/results-api.tsv"
evidence C01
verdict
expect_eq "verdict reads a file with the old header" "QA PASS · round 1 · P0 1/1 · P1 0/0 · blocked 0 · bugs 0" "$out"

new_qa
{ header; cond C01 4 4 16 P0; cond C02 3 3 9 P1 AC1 api "" app/b.rb; cond C03 2 4 8 P1 AC1 ui; cond C04 1 2 2 P2; cond C05 3 3 9 P1 AC1 ui; } > "$qa/conditions.tsv"
{ row id status evidence note; row C01 pass evidence/C01.txt ""; row C02 pass evidence/C02.txt ""; } > "$r/results-api.tsv"
{ row id status evidence note; row C03 fail evidence/C03.png "no row"; row C05 blocked "" "no test account"; row X1 fail "" "FAULT 2x chromium+webkit /a: console.error boom"; } > "$r/results-ui.tsv"
{ row id class reason bug; row C03 bug "the list drops a row" B1; row X1 environment "a host fault" ""; } > "$r/triage.tsv"
{ row bug reproduced evidence; row B1 yes evidence/B1.txt; } > "$r/validated.tsv"
evidence C01 C02
verdict
expect_eq "round 1 with one bug" "QA FAIL · round 1 · P0 1/1 · P1 1/3 · blocked 1 · bugs 1" "$out"
expect_has "a browser line of the environment is noted" "| X1 | - | ui | noted | environment |  | environment: a host fault |" "$(cat "$r/verdict.md")"

run rerun "$qa" 2
expect_eq "rerun rc" 0 "$rc"
expect_eq "rerun names the rows that did not pass" "RERUN ui C03 C05" "$out"
mkdir -p "$qa/r2/evidence"
echo app/b.rb > "$qa/r2/files.txt"
run rerun "$qa" 2
expect_eq "rerun adds the rows that the fix touched" "$(printf 'RERUN api C02\nRERUN ui C03 C05')" "$out"
run rerun "$qa" 1
expect_eq "rerun of round 1 rc" 2 "$rc"
run rerun "$qa" 1 blocked
expect_eq "rerun of the blocked rows of one round rc" 0 "$rc"
expect_eq "rerun of the blocked rows of one round" "RERUN ui C05" "$out"
run rerun "$qa" 1 other
expect_eq "rerun with an unknown filter rc" 2 "$rc"
run rerun "$qa" 3
expect_eq "rerun with no verdict of the round before rc" 2 "$rc"

{ row id status evidence note; row C02 pass evidence/C02.txt ""; } > "$qa/r2/results-api.tsv"
{ row id status evidence note; row C03 pass evidence/C03.png ""; row C05 pass evidence/C05.png ""; } > "$qa/r2/results-ui.tsv"
for id in C02.txt C03.png C05.png; do echo ok > "$qa/r2/evidence/$id"; done
verdict 2
expect_eq "round 2 keeps the pass of round 1 rc" 0 "$rc"
expect_eq "round 2 keeps the pass of round 1" "QA PASS · round 2 · P0 1/1 · P1 3/3 · blocked 0 · bugs 0" "$out"
expect_has "a kept row names its round" "| C01 | P0 | api | pass |  | ../r1/evidence/C01.txt | from r1 |" "$(cat "$qa/r2/verdict.md")"
run rerun "$qa" 3
expect_eq "rerun after a PASS" "RERUN none" "$out"

rm "$qa/r2/results-ui.tsv"
verdict 2
expect_eq "a row that did not pass in round 1 is not kept rc" 3 "$rc"
expect_has "a row that did not pass in round 1 is not kept" "| C05 | P1 | ui | blocked |  |  | not run |" "$(cat "$qa/r2/verdict.md")"

new_qa
good > "$qa/conditions.tsv"
{ row id status evidence note; row C01 pass evidence/C01.txt ""; row C02 pass evidence/C02.txt ""; row C03 pass evidence/C03.txt ""; } > "$r/results-api.tsv"
{
  row id status evidence note
  row X1 fail "" "FAULT 2x chromium+webkit /a: console.error boom"
  row X2 fail "" "FAULT 1x webkit /a: console.error other"
  row X3 fail "" "FAULT 1x chromium /a: http 500 /api/orders"
  row X4 fail "" "FAULT 1x chromium /a: http 404 /api/orders"
} > "$r/results-ui.tsv"
{ row id class reason bug; row X1 environment "a host fault" ""; row X2 bug "no cause in the evidence" B1; row X3 bug "the server fails" B2; row X4 bug "the path is absent" B3; } > "$r/triage.tsv"
evidence C01 C02 C03
run bugs "$qa" 1
expect_eq "bugs rc" 0 "$rc"
expect_eq "bugs names the bug with a server error" "$(printf 'SKIP B1 X2: no condition row and no server error\nVALIDATE B2 X3\nSKIP B3 X4: no condition row and no server error')" "$out"
verdict
expect_eq "browser lines alone do not stop PASS rc" 0 "$rc"
expect_eq "browser lines alone do not stop PASS" "QA PASS · round 1 · P0 1/1 · P1 2/2 · blocked 0 · bugs 0" "$out"
expect_has "a browser line with no validator is noted" "| X2 | - | ui | noted | bug |  | not validated |" "$(cat "$r/verdict.md")"
{ row id class reason bug; row C01 bug "the export drops a row" B1; row X2 bug "the export drops a row" B1; } > "$r/triage.tsv"
run bugs "$qa" 1
expect_eq "bugs names the bug with a condition row" "VALIDATE B1 C01,X2" "$out"
{ row id class reason bug; row X1 environment "a host fault" ""; } > "$r/triage.tsv"
verdict
expect_eq "a browser line with no class rc" 3 "$rc"
expect_has "a browser line with no class is blocked" "| X2 | - | ui | blocked |  |  | not triaged |" "$(cat "$r/verdict.md")"
rm "$r/triage.tsv"
run bugs "$qa" 1
expect_eq "bugs with no triage file rc" 2 "$rc"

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

run nope
expect_eq "unknown mode rc" 2 "$rc"

cases=$((cases + 1))
! grep -nE '^[[:space:]]*#[^!]' "$root/bin/sin-flow-qa" || fail "a comment in bin/sin-flow-qa"

for agent in qa-scope qa-designer qa-executor-api qa-executor-ui qa-triage qa-validator; do
  file="$root/agents/$agent.md"
  cases=$((cases + 1))
  [ -f "$file" ] || fail "no agent file: $agent"
  expect_eq "$agent name" "name: $agent" "$(sed -n 2p "$file")"
  expect_has "$agent names its grid role" "\`$agent\`" "$(cat "$file")"
  cases=$((cases + 1))
  [ "$(wc -c < "$file")" -lt 2560 ] || fail "$agent is 2.5 KB or more"
done
for agent in qa-designer qa-triage; do
  expect_not "$agent has no shell" "Bash" "$(sed -n 's/^tools: //p' "$root/agents/$agent.md")"
done

echo "qa: $cases cases passed"

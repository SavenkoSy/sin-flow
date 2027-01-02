#!/usr/bin/env bash
set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/automerge-lib.sh"

screen_case() {
  new_case on
  git checkout -q main
  write_file "$1" "$2"
  git add -A
  git commit -qm old
  git checkout -q -B feat/x
  write_file "$1" "$3"
  git add -A
  git commit -qm new
  at_new_head
}

look_is() {
  local out
  cases=$((cases + 1))
  out=$(PATH="$scratch/bin:$root/bin:$PATH" "$root/bin/sin-flow-automerge" look "$CASE/work" "${@:3}") || fail "$1: look failed"
  [ "$out" = "LOOK $2" ] || fail "$1: want [LOOK $2], got [$out]"
  [ ! -e "$FLOW_HOME/automerge.tsv" ] || fail "$1: look wrote a log row"
}

for path in src/emails/a.test.ts src/components/card.spec.tsx app/components/card_component_spec.rb web/components/card_test.go \
  app/templates/test_mail.py src/components/__tests__/card.tsx src/components/__snapshots__/card.tsx.snap spec/components/card.rb \
  mobile/components/card_test.dart; do
  new_case on "$path"
  no_ui "a test file: $path"
done

for path in src/app/test/page.tsx src/components/spec/table.tsx src/components/latest.tsx app/views/tests/index.erb src/components/ab_test.tsx; do
  new_case on "$path"
  one_reason "a screen with a name like a test: $path" ui
done

new_case on src/components/card.check.tsx
printf 'merge.test_paths: ["*.check.tsx"]\n' >> "$CASE/profile"
no_ui "merge.test_paths names the test files"

new_case on src/components/card.test.tsx
printf 'merge.test_paths: ["*.check.tsx"]\n' >> "$CASE/profile"
one_reason "merge.test_paths replaces the defaults" ui

new_case on src/components/card.test.tsx src/components/card.tsx
one_reason "a test file beside a screen file" ui

screen_case src/app/page.tsx 'import * as Log from "@vendor/log";' 'import * as Log from "@/lib/log";'
no_ui "a changed import path"

screen_case src/app/page.tsx 'import {
  type Row,
  readRows,
} from "@/data";
export const a = readRows();' 'import type { Row } from "@/data/rows";
import { readRows } from "@/data/read";
export const a = readRows();'
no_ui "a split import with the same names"

screen_case app/components/card.rb 'require "json"' 'require "oj"'
no_ui "a changed require in Ruby"

screen_case app/templates/mail.py 'from app.old import send' 'from app.new import send'
no_ui "a changed import in Python"

screen_case src/app/page.tsx 'import { row } from "@/components/row";' 'import { row } from "@/components/new-row";'
one_reason "an import from a components folder" ui

screen_case src/app/page.tsx 'import "./old.css";' 'import "./new.css";'
one_reason "an import of a style file" ui

screen_case src/app/page.tsx 'import { Card } from "./card";' 'import { Card } from "./new-card";'
one_reason "a component from another file" ui

screen_case src/app/page.tsx 'import { NewCard as card, a } from "./card";' 'import { OldCard as card, a } from "./card";'
one_reason "another name behind the same alias" ui

screen_case src/app/page.tsx 'const a = read(1);' 'const a = await read(1);'
one_reason "only logic, no option" ui
grep -q '^logic	src/app/page.tsx	' "$CASE/work/ui-files.tsv" || fail "ui-files.tsv does not name the file and its kind"
[ "$(cat "$CASE/work/look.tsv")" = "ui	-	$no_words	-	-" ] || fail "the question with no picture: $(cat "$CASE/work/look.tsv")"
[ ! -e "$FLOW_HOME/same-view.tsv" ] || fail "a case with no option"

shown=(
  '<b>Old</b>~<b>New</b>'
  'a = <Card x={1} />;~a = <Card x={2} />;'
  'Save~Send'
  "Don't show this again~Show this again"
  '{total} homes~{total} houses'
  '{open && (~{shut && ('
  'const LINE = "Loading homes";~const LINE = "Searching…";'
  'label: "Save",~label: "Send",'
  'className={cn(a)}~className={cn(b)}'
  '"px-4",~"px-6",'
  'variant="ghost"~variant="solid"'
  'disabled={a}~disabled={b}'
  'const css = { padding: 4 };~const css = { padding: 8 };'
  'const label = `${n} homes`;~const label = `${n} houses`;'
  'const color = "#fff000";~const color = "#ffffff";'
  'const label = t("save");~const label = t("send");'
)

hidden=(
  'const a = read(1);~const a = read(2);'
  '  a,~  b,'
  'if (kind === "City") return a;~if (kind === "Town") return a;'
  'const [a] = useState<Row[]>([]);~const [a] = useState<Cell[]>([]);'
  'console.warn("the read failed");~console.warn("the read failed again");'
  '// an old note~// a new note'
  'onClick={save}~onClick={send}'
  'return b as Row;~return a as Row;'
)
new_case on
git checkout -q main
all=("${shown[@]}" "${hidden[@]}")
for i in "${!all[@]}"; do write_file "src/app/p$i.tsx" "${all[$i]%%~*}"; done
git add -A
git commit -qm old
git checkout -q -B feat/x
for i in "${!all[@]}"; do write_file "src/app/p$i.tsx" "${all[$i]#*~}"; done
git add -A
git commit -qm new
look_is "one file for each kind of line" visible
for i in "${!all[@]}"; do
  cases=$((cases + 1))
  want=visible
  [ "$i" -lt "${#shown[@]}" ] || want=logic
  grep -q "^$want	src/app/p$i.tsx	" "$CASE/work/ui-files.tsv" || fail "want $want for the new line: ${all[$i]#*~}"
done

screen_case src/app/page.tsx '/*
 * Old words of a note
 */
a();' '/*
 * New words of a note
 */
a();'
look_is "words in a block comment" logic

screen_case app/components/card.rb 'def title = "Old homes"' 'def title = "New homes"'
look_is "a text in a Ruby component" visible

screen_case app/components/card.rb 'def rows = Row.all' 'def rows = Row.recent'
look_is "logic in a Ruby component" logic

screen_case src/emails/send.ts 'send(1);' 'send(2);'
look_is "logic of a mail, which no page shot shows" visible

new_case on lib/a.rb
look_is "no screen file" none
look_is "no screen file and the flag" visible --ui-surface

new_case off app/views/x.erb
look_is "look with the mechanism off" off

logic_case() {
  screen_case src/app/page.tsx 'const a = read(1);' 'const a = await read(1);'
  echo "$1" > "$CASE/first"
}

compared() {
  local w
  printf 'result\tpair\tpage\tbefore\tafter\twhy\tbase\thead\tshows\tpixels_left_out\thtml_left_out\n' > "$CASE/work/same-view.tsv"
  for w in 390 1280; do
    printf 'equal\tchromium-list-%s\t/list\t/s/list-%s-before.png\t/s/list-%s.png\t-\t%s\t%s\t%s\t0\t0\n' \
      "$w" "$w" "$w" "${1:-$(git rev-parse main)}" "${2:-$head}" "${3:-src/app/page.tsx}" >> "$CASE/work/same-view.tsv"
  done
}

one_pair_is() {
  awk -F'\t' -v OFS='\t' -v r="$1" -v w="$2" 'NR == 3 { $1 = r; $6 = w } 1' "$CASE/work/same-view.tsv" > "$CASE/tmp"
  mv "$CASE/tmp" "$CASE/work/same-view.tsv"
}

logic_case 10
look_is "logic with the option" "logic · three passes"

new_case on db/seed.rb
echo 0 > "$CASE/first"
compared
printf 'merge.human_paths: []\n' >> "$CASE/profile"
one_reason "the flag with no screen file: equal pictures prove nothing" ui --ui-surface

logic_case 0
compared
no_ui "each pair is equal"
[ "$(tail -1 "$FLOW_HOME/same-view.tsv" | cut -f3-6)" = "$url	$head	equal	-" ] || fail "the case is not in the file of the flow home"

logic_case 0
compared
no_ui "the flag of the plan with equal pairs" --ui-surface

logic_case 0
one_reason "no file of the pairs" ui
grep -q 'no compare of the old and the new page' "$CASE/work/look.tsv" || fail "the question does not say that the compare is missing"

logic_case 0
compared
one_pair_is differs "52 pixels differ"
one_reason "one pair differs" ui
[ "$(cat "$CASE/work/look.tsv")" = "ui	/list	chromium-list-1280: 52 pixels differ	/s/list-1280-before.png	/s/list-1280.png" ] ||
  fail "the question does not name the pair: $(cat "$CASE/work/look.tsv")"

logic_case 0
compared
one_pair_is missing "no shot at 1280"
one_reason "one pair is missing" ui

logic_case 0
compared "" "$(git rev-parse main)"
one_reason "the new pictures are of another commit" ui

logic_case 0
compared "$head"
one_reason "the old pictures are of another commit" ui

logic_case 0
compared "" "$head+edited"
one_reason "the new pictures are of edited files" ui

logic_case 0
compared
sed -i.bak 1q "$CASE/work/same-view.tsv"
one_reason "a file with no pair" ui

logic_case 0
compared
echo 'visible: the list shows the city' > "$CASE/work/progress.md"
one_reason "the ledger names a visible change" ui
grep -q '^ui	/list	the list shows the city	/s/list-390-before.png' "$CASE/work/look.tsv" || fail "the question has not the words of the ledger: $(cat "$CASE/work/look.tsv")"

logic_case 0
compared
echo '- visible: none. No screen changes.' > "$CASE/work/progress.md"
no_ui "the ledger says that nothing is visible"

new_case on src/components/card.test.tsx
echo 'visible: the card has a new title' > "$CASE/work/progress.md"
one_reason "a test file and a visible change in the ledger" ui

new_case on lib/a.rb
echo 'visible: the card shows a new number' > "$CASE/work/progress.md"
no_ui "a visible line with no screen file, as before"

two_screens() {
  new_case on
  git checkout -q main
  write_file src/app/page.tsx 'const a = read(1);'
  write_file "src/app/(list)/row.tsx" 'const b = read(1);'
  git add -A
  git commit -qm old
  git checkout -q -B feat/x
  write_file src/app/page.tsx 'const a = await read(1);'
  write_file "src/app/(list)/row.tsx" 'const b = await read(1);'
  git add -A
  git commit -qm new
  at_new_head
  echo 0 > "$CASE/first"
}

two_screens
compared
one_reason "a changed screen file that no page shows" ui
grep -qF 'no page shows src/app/(list)/row.tsx' "$CASE/work/look.tsv" || fail "the question does not name the file: $(cat "$CASE/work/look.tsv")"
[ "$(tail -1 "$FLOW_HOME/same-view.tsv" | cut -f5)" = missing ] || fail "a screen file with no page is a case with the result equal"

two_screens
compared "" "" "src/app/page.tsx;src/app/(list)/row.tsx"
no_ui "one page shows both screen files"

logic_case 0
compared "" "" -
one_reason "a page that names no screen file" ui

logic_case 0
compared "" "" src/app/page.tsx.old
one_reason "a page that names another file" ui

left_out() {
  awk -F'\t' -v OFS='\t' 'NR > 1 { $10 = 12; $11 = 1 } 1' "$CASE/work/same-view.tsv" > "$CASE/tmp"
  mv "$CASE/tmp" "$CASE/work/same-view.tsv"
}

logic_case 1
compared
left_out
one_reason "equal pages with parts that move" ui
grep -q '24 pixels and 2 HTML parts that move on the old page are left out' "$CASE/work/look.tsv" || fail "the question does not say what was left out: $(cat "$CASE/work/look.tsv")"
grep -q 'equal to the pixel' "$CASE/work/look.tsv" && fail "the question says equal to the pixel, and pixels were left out"

logic_case 0
compared
left_out
no_ui "parts that move do not count"
grep -q '24 pixels and 2 HTML parts' "$FLOW_HOME/same-view.tsv" || fail "the list of the cases does not say what was left out"

new_case on
git checkout -q main
mkdir -p src/components
printf '\211PNG\0old' > src/components/logo.png
git add -A
git commit -qm old
git checkout -q -B feat/x
printf '\211PNG\0new' > src/components/logo.png
git add -A
git commit -qm new
at_new_head
one_reason "a changed picture in a components folder" ui
grep -q '^visible	src/components/logo.png	' "$CASE/work/ui-files.tsv" || fail "a binary file is not visible: $(cat "$CASE/work/ui-files.tsv")"

screen_case src/app/page.tsx '<b>Old</b>' '<b>New</b>'
echo 0 > "$CASE/first"
compared
one_reason "no picture clears a changed text" ui

logic_case 1
compared
one_reason "the first case goes to the person" ui
grep -q 'Case 1 of the first 1' "$CASE/work/look.tsv" || fail "the question does not count the case: $(cat "$CASE/work/look.tsv")"
rm "$FLOW_HOME/automerge.tsv"
one_reason "the same PR again is the same case" ui
[ "$(wc -l < "$FLOW_HOME/same-view.tsv" | tr -d ' ')" = 2 ] || fail "one PR and one head wrote two cases"

logic_case 1
compared
mkdir -p "$FLOW_HOME"
printf 'date\tkey\tpr\thead\tresult\tpair\twhy\n2026-01-01\tdemo\thttps://github.com/o/r/pull/6\tabc\tequal\t-\t2 pairs\n' > "$FLOW_HOME/same-view.tsv"
no_ui "the case after the first ones"

logic_case 1
compared
mkdir -p "$FLOW_HOME"
printf 'date\tkey\tpr\thead\tresult\tpair\twhy\n2026-01-01\tdemo\thttps://github.com/o/r/pull/6\tabc\tdiffers\tx\ty\n' > "$FLOW_HOME/same-view.tsv"
one_reason "a pair that differs is not one of the first cases" ui

screen_case src/app/page.tsx '<b>Old</b>' '<b>New</b>'
mkdir -p "$CASE/work/screens/x" "$CASE/work/screens/x-before"
touch "$CASE/work/screens/x/chromium-home-list-390.png" "$CASE/work/screens/x-before/chromium-home-list-390-before.png" \
  "$CASE/work/screens/x/webkit-home-list-390.png" "$CASE/work/screens/x/webkit-home-list-390-before.png" "$CASE/work/screens/x/chromium-lone-390.png"
echo 'visible: the list has a new title' > "$CASE/work/progress.md"
one_reason "pictures of a visible change" ui
[ "$(cat "$CASE/work/look.tsv")" = "ui	home list	the list has a new title	$CASE/work/screens/x-before/chromium-home-list-390-before.png	$CASE/work/screens/x/chromium-home-list-390.png" ] ||
  fail "the question has not the two pictures: $(cat "$CASE/work/look.tsv")"

screen_case src/components/card.tsx 'const a = 1' 'const b = 1'
git checkout -q feat/x
look_is "a code change of a screen" logic
git config diff.broken.textconv /usr/bin/false
mkdir -p .git/info
echo '*.tsx diff=broken' > .git/info/attributes
look_is "a code change of a screen with a text filter that fails" logic

new_case on lib/a.rb
reviewed=$head
echo other > lib/a.rb
git commit -qam other
at_new_head
review_pkg "" "$reviewed" ""
git config diff.same.textconv "echo same #"
mkdir -p .git/info
echo '*.rb diff=same' > .git/info/attributes
one_reason "an old review of a file whose text filter hides the change" review

echo "ok: $cases cases"

#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

options '{"coordinator":"on","front_max_live":0}'
printf '#!/usr/bin/env bash\n[ "$1" != place ] || printf "cloud\\texec is a cloud stage of %%s\\n" "$2"\n' > "$scratch/stub/sin-flow-cloud"
printf '#!/usr/bin/env bash\n[ "$#:$1:$2:$4" = 5:pick:--stage:--key ] || exit 2\nprintf "%%s\\tsecond: 60 percent of the week goes in 9 h\\n" "$HOME/.claude-second"\n' > "$scratch/stub/sin-flow-account"
printf '#!/usr/bin/env bash\nexit 1\n' > "$scratch/stub/claude"
cp "$scratch/stub/claude" "$scratch/stub/gh"
chmod +x "$scratch/stub/"*
d="$FLOW_HOME/fronts/fv"
line() { cat "$d/line"; }

runrun
mk fv
co add fv search demo gh-1 exec /work/app auto - app/a,app/b >/dev/null
co add fv filter demo gh-2 ingest /work/app local search app/c >/dev/null
printf '%s\n' '- 2026-01-01. An old decision.' > "$scratch/dec"
sed -i.bak '/^## Decisions/a\
\
- An old decision.
' "$d/front.md"
run co card fv "A buyer finds a home faster" "search, because the filter uses it" "filter" "the map" "the import of the first day" "You said both at once: filter waits for search"
eq "case 1: exit 0" "$rc" 0
eq "case 1: six lines" "$(grep -c '^- \*\*' <<<"$out")" 6
eq "case 1: the first line" "$(head -1 <<<"$out")" "- **Goal**: A buyer finds a home faster"
has "case 1: the last line of the card" "$out" "- **Changed from your words**: You said both at once: filter waits for search"
has "case 1: the table has the place, the account and the reasons" "$out" "| search | demo | exec | app/a,app/b | - | cloud: exec is a cloud stage of demo | second: second: 60 percent of the week goes in 9 h |"
has "case 1: a place that the coordinator set" "$out" "| filter | demo | ingest | app/c | search | local: set by the coordinator |"
has "case 1: who merges" "$out" "demo: the owner merges"
has "case 1: front.md holds the card" "$(cat "$d/front.md")" "- **Goal**: A buyer finds a home faster"
has "case 1: front.md holds the table" "$(cat "$d/front.md")" "| unit | repo | first stage |"
run co card fv "Goal two" b c d e -
has "case 1: a dash is nothing" "$out" "- **Changed from your words**: nothing"
eq "case 1: a second card replaces the first" "$(grep -c 'Goal\*\*' "$d/front.md") $(grep -c '^| unit' "$d/front.md")" "1 1"
eq "case 1: the headings stay in order" "$(grep '^## ' "$d/front.md" | tr '\n' ' ')" "## Card ## Goal ## Decisions ## Split ## Owner questions ## Hand-over "
has "case 1: the decisions stay" "$(cat "$d/front.md")" "- An old decision."
run co card fv "$(printf 'x%.0s' $(seq 1 400))" b c d e f
has "case 1: a long field is told" "$out" "cut to 170 characters: Goal"
eq "case 1: a long field is cut" "$(awk '/^- \*\*Goal/ { print (length($0) < 200) }' "$d/front.md")" 1
run co card fv a b "" d e f
eq "case 1: an empty field exits 2" "$rc" 2
has "case 1: its name" "$out" "the field 'Then' is empty"
sed -i.bak '/^## Card/,/^## Goal/{/^## Goal/!d;}' "$d/front.md"
co card fv a b c d e f >/dev/null
eq "case 1: a front of before gets the card on top" "$(grep '^## ' "$d/front.md" | head -2 | tr '\n' ' ')" "## Card ## Goal "
case_done

eq "case 2: the live line before the start" "$(line)" "Now: nothing · From you: nothing · Next: search"
co set fv search state live
eq "case 2: one runs, the other waits for it" "$(line)" "Now: 1 running · From you: nothing · Next: nothing"
button=(--about "The buyer sees a button." --decide "Which name does it have?" --option "Search: short" --option "Find: friendly" --pick "Search, it is short" --checked "stage, 20 pages, 0 with Find")
text=$(printf 'The buyer sees a button.\n\n**Decide**: Which name does it have?\n\n1. Search: short\n2. Find: friendly\n\n- **My pick**: Search, it is short\n- **Checked**: stage, 20 pages, 0 with Find')
worker fv search ask "Which name does the button have?" >/dev/null
run co question fv search 1 "name of the button" "${button[@]}"
eq "case 2: the question" "$(head -1 <<<"$out")" "q1: name of the button · $d/questions.md"
eq "case 2: the live line names it" "$(line)" "Now: 1 running · From you: 1 (name of the button) · Next: nothing · $d/questions.md"
has "case 2: the file has the full text" "$(cat "$d/questions.md")" "$text"
co question fv - "start of the release" "${button[@]}" --about "The release is ready." >/dev/null
has "case 2: the count" "$(line)" "From you: 2 (name of the button, start of the release)"
run co question fv - "a name that is far too long for one line under the prompt" "${button[@]}"
eq "case 2: a long name exits 2" "$rc" 2
run co status fv --short
eq "case 2: four lines" "$(head -4 <<<"$out")" "$(printf 'Done: 0 / 2\nNow: 1 (search exec)\nNext: nothing\nFrom you: 2 (name of the button, start of the release) · %s' "$d/questions.md")"
eq "case 2: then each open question in full" "$(sed 1,4d <<<"$out")" "$(printf '\n**name of the button**\n\n%s\n\n**start of the release**\n\n%s' "$text" "${text/The buyer sees a button./The release is ready.}")"
run co inbox fv
has "case 2: the inbox has each open question in full" "$out" "$(printf 'open question q1: unit `search`, asked ')"
has "case 2: and its text" "$out" "$(printf '**name of the button**\n\n%s' "$text")"
co answer fv 1 owner "Search, of course" >/dev/null
has "case 2: his answer leaves the line" "$(line)" "From you: 1 (start of the release)"
lacks "case 2: and the file" "$(cat "$d/questions.md")" "name of the button"
grep -qE '^- [0-9-]+ [0-9:]+ UTC\. The owner, on name of the button: "Search, of course"$' "$d/front.md" || fail "case 2: his words and the time are not in front.md"
eq "case 2: the worker gets it" "$(mailcell fv 1 answer)" "Search, of course"
co answer fv q2 owner "Monday" >/dev/null
has "case 2: a question with no mail" "$(line)" "From you: nothing"
eq "case 2: Decisions has both, before the next heading" "$(awk '/^## Decisions/ { f = 1; next } /^## / { f = 0 } f && NF' "$d/front.md" | wc -l | tr -d ' ')" 3
co set fv search state pr
run co status fv --short
has "case 2: a PR that waits is a part of the state" "$out" "Now: 1 (search pr)"
co set fv search state merged
run co status fv --short
has "case 2: done" "$out" "Done: 1 / 2 (search)"
has "case 2: next" "$out" "Next: filter"
case_done

options '{"coordinator":"on","front_max_live":0,"front_words":"Ahora|en marcha|De ti||Hecho"}'
co set fv filter state live
eq "case 3: the words of the option, and the default for an empty one" "$(line)" "Ahora: 1 en marcha · De ti: nothing · Next: nothing"
eq "case 3: the option" "$(jq -r '.userConfig.front_words.type' "$root/.claude-plugin/plugin.json")" string
case_done

options '{"coordinator":"on","front_max_live":0}'
runrun
mk fq
co add fq list-speed demo gh-1 exec /work/app local - app/a >/dev/null
co add fq search demo gh-2 exec /work/app local - app/b >/dev/null
worker fq list-speed ask "merge?" >/dev/null
q="$FLOW_HOME/fronts/fq/questions.tsv"
about="A buyer waits 4 seconds for the list of homes. The repair is ready."
ask() {
  run co question fq "$@"
}
good=(--about "$about" --decide "Does the repair go out today?" --option "Today: the list opens in 1 second" --option "Monday: nobody works on it at the weekend" --pick "Today, because the repair has no risk for the data" --checked "stage, 400 searches, 0 with an empty list")
block=$(printf '**release of the list**\n\n%s\n\n**Decide**: Does the repair go out today?\n\n1. Today: the list opens in 1 second\n2. Monday: nobody works on it at the weekend\n\n- **My pick**: Today, because the repair has no risk for the data\n- **Checked**: stage, 400 searches, 0 with an empty list' "$about")
ask list-speed 1 "release of the list" "${good[@]}"
eq "case 4: the finished block" "$rc $out" "0 $(printf 'q1: release of the list · %s\nSend the owner this block as it is:\n\n%s' "$FLOW_HOME/fronts/fq/questions.md" "$block")"
eq "case 4: the columns stay" "$(head -1 "$q")" "$(printf 'q\tts\tunit\tmail\tshort\ttext\tstate\tanswer')"
eq "case 4: one row with 8 cells" "$(awk -F'\t' 'NR == 2 { print NF, $1, $3, $4, $5, $7, $8 }' "$q")" "8 q1 list-speed 1 release of the list open -"
has "case 4: the file" "$(cat "$FLOW_HOME/fronts/fq/questions.md")" "$(printf '## q1 · release of the list\n\nUnit `list-speed`, asked ')"
has "case 4: the state for the owner has the same block" "$(co status fq --short)" "$block"
has "case 4: the inbox too" "$(co inbox fq)" "$block"
ask - "day of the call" "${good[@]}" --option "Tuesday: after the demo" --open "the load of production: no key for the replica, a person must give it"
eq "case 4: a third option and an open point" "$rc $(grep -cE '^(3\. Tuesday: after the demo|- \*\*Not checked\*\*: the load of production: no key)' <<<"$out")" "0 2"
rows=$(wc -l < "$q")
refused() {
  local name=$1 want=$2
  shift 2
  ask - "x" "$@"
  eq "case 5: $name exits 2" "$rc" 2
  has "case 5: $name is named" "$out" "$want"
  lacks "case 5: $name prints no block" "$out" "**Decide**"
  eq "case 5: $name writes no row" "$(wc -l < "$q")" "$rows"
}
refused "a question with one part" "--decide is absent" --about "$about"
has "case 5: each absent part is named" "$out" "--checked is absent: the read that can prove your pick wrong"
refused "one option" "--option: give two or three, each with what it changes, not 1" --about a --decide b --option c --pick d --checked "stage, 3 rows, none"
refused "four options" "not 4" "${good[@]}" --option c --option d
refused "a unit name" '--about: "list-speed" is the name of a unit' "${good[@]}" --about "list-speed is ready"
refused "a unit name of one word in code quotes" '--pick: "search" is the name of a unit' "${good[@]}" --pick 'Merge `search` first'
refused "a code" '--decide: "P-5" is a code of yours' "${good[@]}" --decide "Is P-5 good?"
refused "a reply code" '--decide: "P ок" is a code of yours' "${good[@]}" --decide "Say «P ок» for the plan"
refused "an earlier message" '--about: "попереднє повідомлення" points to another message' "${good[@]}" --about "Дивись попереднє повідомлення"
refused "an earlier message in English" '--about: "previous message" points to another message' "${good[@]}" --about "See the previous message"
refused "a message above" '--about: "message above" points to another message' "${good[@]}" --about "The numbers are in the message above"
refused "a PR with no title" '--about: "PR 4395" has no title' "${good[@]}" --about "PR 4395 is green"
refused "a number with no title" '--about: "#4395" has no title' "${good[@]}" --about "#4395 is green"
refused "a link of a PR with no title" '--about: "/pull/12" has no title' "${good[@]}" --about "https://example.test/o/app/pull/12 is green"
refused "a bare open point" '--open: "not checked yet": check it first, a subagent can read production' "${good[@]}" --open "not checked yet"
refused "a bare check" '--checked: "не перевіряв": check it first' "${good[@]}" --checked "не перевіряв"
refused "an unknown part" "usage:" "${good[@]}" --why x
refused "a part with no text" "usage:" "${good[@]}" --open
ask - "words that are fine" "${good[@]}" --about 'The search page of COVID-19 tests. PR 4395 "Faster list" and "Shorter name" (#4396) are green.' --decide "A plan for 2 PRs: does PR 4395 go first?"
eq "case 5: a title, a plain word and a long name pass: $out" "$rc" 0
rows=$(wc -l < "$q")
new='--decide "<what he decides, in one sentence>" --option "<one way: what it changes>" --option "<the other way: what it changes>" --pick "<your option, and why>" --checked "<the read that can prove your pick wrong, its scope and its result>"'
old_form() {
  local name=$1 want=$2
  shift 2
  ask "$@"
  eq "case 5: $name" "$rc $out" "2 sin-flow-front: not asked, a question has parts now. Fill each <...>: sin-flow-front question fq $want $new"
  eq "case 5: $name writes no row" "$(wc -l < "$q")" "$rows"
}
old_form "the old form" '- "old form" --about "Is it \"Monday\" for 5\$? Yes."' - "old form" "$(printf 'Is it "Monday" for 5$?\nYes.')"
old_form "the old form with a mail row" 'list-speed 1 "old form" --about "Is it Monday?"' list-speed 1 "old form" "Is it Monday?"
old_form "no part and no text" 'list-speed 1 "old form" --about "<what the user of the product sees, and why it matters now>"' list-speed 1 "old form"
options '{"coordinator":"on","front_max_live":0,"front_words":"|||||||||||||Рішення|Я б узяв"}'
ask - "слова власника" "${good[@]}"
has "case 5: the words of the option" "$out" "**Рішення**: Does"
has "case 5: the default for the others" "$out" "**Checked**: stage"
case_done

echo "front-view: $cases cases ok"

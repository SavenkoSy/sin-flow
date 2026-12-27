#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

options '{"coordinator":"on","front_max_live":0}'
printf '#!/usr/bin/env bash\n[ "$1" != place ] || printf "cloud\\texec is a cloud stage of %%s\\n" "$2"\n' > "$scratch/stub/sin-flow-cloud"
printf '#!/usr/bin/env bash\nprintf "%%s\\tsecond: 60 percent of the week goes in 9 h\\n" "$HOME/.claude-second"\n' > "$scratch/stub/sin-flow-account"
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
worker fv search ask "Which name does the button have?" >/dev/null
run co question fv search 1 "name of the button" "$(printf 'The buyer sees a button.\nA: Search. B: Find.')"
eq "case 2: the question" "$out" "q1: name of the button · $d/questions.md"
eq "case 2: the live line names it" "$(line)" "Now: 1 running · From you: 1 (name of the button) · Next: nothing · $d/questions.md"
has "case 2: the file has the full text" "$(cat "$d/questions.md")" "$(printf 'The buyer sees a button.\nA: Search. B: Find.')"
co question fv - "start of the release" "On Monday or on Tuesday?" >/dev/null
has "case 2: the count" "$(line)" "From you: 2 (name of the button, start of the release)"
run co question fv - "a name that is far too long for one line under the prompt" "x"
eq "case 2: a long name exits 2" "$rc" 2
run co status fv --short
eq "case 2: four lines" "$out" "$(printf 'Done: 0 / 2\nNow: 1 (search exec)\nNext: nothing\nFrom you: 2 (name of the button, start of the release) · %s' "$d/questions.md")"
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

echo "front-view: $cases cases ok"

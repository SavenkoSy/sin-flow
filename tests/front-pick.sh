#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

options '{"coordinator":"on","front_max_live":0}'
printf '#!/usr/bin/env bash\nexit 1\n' > "$scratch/stub/claude"
cp "$scratch/stub/claude" "$scratch/stub/gh"
chmod +x "$scratch/stub/"*
runrun
workerok
mk fp
d="$FLOW_HOME/fronts/fp"
q="$d/questions.tsv"
qcell() { awk -F'\t' -v q="$1" -v c="$2" '$1 == q { print $c }' "$q"; }
mkdir -p "$scratch/looks"
echo a > "$scratch/looks/kitchen one.png"
echo b > "$scratch/looks/window.png"

co add fp facts demo - exec /work/app local - app/a >/dev/null
co add fp page demo - exec /work/app local pick:new-year app/b >/dev/null
run co add fp bad demo - exec /work/app local "pick:New Year" -
eq "case 1: a bad name" "$rc" 2
run co open fp page
eq "case 1: a unit waits for his pick" "$rc" 3
has "case 1: the reason" "$out" "waits: his pick of new-year. Nobody asked him yet: sin-flow-front pick fp new-year"
run co open fp
has "case 1: the others open" "$out" "opened: facts"
has "case 1: and it waits" "$out" "page waits: his pick of new-year"
has "case 1: the card names it" "$(co card fp)" "| page | demo | exec | app/b | pick:new-year |"
eq "case 1: the live line has no next unit" "$(cat "$d/line")" "Now: 1 running · From you: nothing · Next: nothing"
has "case 1: the state" "$(co status fp)" "$(printf 'page\tdemo\texec\tlocal\t-\tplanned\t-\t-\this pick of new-year')"
case_done

run co pick fp new-year "Which look does the article get?"
eq "case 2: words only" "$rc" 2
run co pick fp new-year "Which look does the article get?" "$scratch/looks/none.png"
eq "case 2: no such file" "$rc" 2
has "case 2: its name" "$out" "no file $scratch/looks/none.png"
run co pick fp new-year "Which look does the article get?" "$scratch/looks"
eq "case 2: a folder is no drawing" "$rc" 2
run co pick fp new-year "Does the article get look P-5?" "$scratch/looks/window.png"
eq "case 2: a code" "$rc" 2
has "case 2: the code is named" "$out" '"P-5" is a code of yours'
run env ORCA_TERMINAL_HANDLE=term_x sin-flow-front pick fp new-year "Which look?" "$scratch/looks/window.png"
eq "case 2: only the coordinator asks" "$rc" 1
[ ! -e "$q" ] || fail "case 2: a refused pick wrote a row"
case_done

cd "$scratch/looks"
run co pick fp new-year "Which look does the article get?" "kitchen one.png" "$scratch/looks/window.png" https://example.test/look-3
cd "$scratch"
block=$(printf 'Which look does the article get?\n\n1. %s\n2. %s\n3. https://example.test/look-3\n\n**Decide**: one number, or none and what to change' "$scratch/looks/kitchen one.png" "$scratch/looks/window.png")
eq "case 3: exit: $out" "$rc" 0
has "case 3: the block" "$out" "$(printf 'Send the owner this block as it is:\n\n**new year**\n\n%s' "$block")"
has "case 3: what goes on" "$out" "Until he picks"
eq "case 3: the columns stay" "$(head -1 "$q")" "$(printf 'q\tts\tunit\tmail\tshort\ttext\tstate\tanswer')"
eq "case 3: the row" "$(qcell q1 3) $(qcell q1 4) $(qcell q1 5) $(qcell q1 7) $(qcell q1 8)" "pick:new-year - new year open -"
eq "case 3: each file is a numbered line of the text" "$(qcell q1 6 | awk '{ gsub(/\\n/, "\n") } 1' | sed -n 's/^[0-9]*\. //p')" "$(printf '%s\n%s\nhttps://example.test/look-3' "$scratch/looks/kitchen one.png" "$scratch/looks/window.png")"
has "case 3: the live line" "$(cat "$d/line")" "From you: 1 (new year)"
has "case 3: the state for the owner" "$(co status fp --short)" "$block"
has "case 3: the inbox" "$(co inbox fp)" "open question q1: \`pick:new-year\`, asked"
has "case 3: the file" "$(cat "$d/questions.md")" "$(printf '## q1 · new year\n\n`pick:new-year`, asked')"
run co open fp page
eq "case 3: an open question holds the unit" "$rc $out" "3 waits: his pick of new-year"
case_done

run co answer fp q1 owner "the second"
eq "case 4: an answer with no number" "$rc" 2
has "case 4: the way" "$out" "--took <number>"
run co answer fp q1 owner --took 4 "the fourth"
eq "case 4: no such drawing" "$rc" 2
run co answer fp q1 ledger --took 2 "as decided"
eq "case 4: nobody picks for him" "$rc" 2
eq "case 4: the row stays open" "$(qcell q1 7)" open
run co answer fp q1 owner --took none "both are too dark"
eq "case 4: none" "$rc" 0
has "case 4: it says what is next" "$out" "pick:new-year still waits. Draw again, then run sin-flow-front pick fp new-year"
eq "case 4: the row" "$(qcell q1 7) $(qcell q1 8)" "answered took none · both are too dark"
run co open fp page
eq "case 4: the unit waits for the next drawing" "$rc" 3
case_done

co pick fp new-year "Which look does the article get?" "$scratch/looks/window.png" >/dev/null
co pick fp new-year "Which look does the article get?" "$scratch/looks/window.png" "$scratch/looks/kitchen one.png" >/dev/null
eq "case 5: a newer drawing takes the place of the open one" "$(qcell q2 7) $(qcell q2 8) $(qcell q3 7)" "answered replaced by q3 open"
run co answer fp q3 owner "the kitchen, with snow" --took 2
eq "case 5: exit: $out" "$rc" 0
run co answer fp q2 owner "no, the window" --took 1
eq "case 5: an answer to an old drawing" "$rc" 1
has "case 5: the newer question is named" "$out" "q2 is an old question of pick:new-year, the newest is q3"
eq "case 5: the old row stays" "$(qcell q2 8)" "replaced by q3"
run co answer fp q3 owner "the kitchen, with snow" --took 2
has "case 5: the file is named" "$out" "picked q3: 2, $scratch/looks/kitchen one.png"
eq "case 5: the row" "$(qcell q3 7) $(qcell q3 8)" "answered took 2 · the kitchen, with snow"
grep -qE '^- [0-9-]+ [0-9:]+ UTC\. The owner, on new year, he took 2 \(.*/kitchen one\.png\): "the kitchen, with snow"$' "$d/front.md" || fail "case 5: no decision line: $(cat "$d/front.md")"
has "case 5: the live line" "$(cat "$d/line")" "Next: page"
run co open fp page
eq "case 5: the unit opens: $out" "$rc $(cellof fp page state)" "0 live"
has "case 5: its brief has the pick" "$(cat "$d/briefs/page-exec.txt")" "The user picked this look: $scratch/looks/kitchen one.png. The words of the user: \"the kitchen, with snow\"."
case_done

printf '#!/usr/bin/env bash\n[ "$1" != place ] || printf "cloud\\texec is a cloud stage\\n"\n' > "$scratch/stub/sin-flow-cloud"
co add fp story demo - exec /work/app auto pick:new-year app/c >/dev/null
eq "case 5: a unit with a pick runs where its file is" "$(cellof fp story place)" local
co add fp film demo - exec /work/app cloud pick:new-year app/d /p/plan.md >/dev/null
clear
run co open fp film
eq "case 5: a place that the coordinator named: $out" "$rc $(cellof fp film state)" "0 live"
has "case 5: the cloud session gets the pick" "$(grep '^handoff ' "$CALLS")" "sin-flow:exec /p/plan.md The user picked this look: $scratch/looks/kitchen one.png. The words of the user: \"the kitchen, with snow\"."
case_done

co question fp - "day" --about "The page is ready." --decide "Which day?" --option "Monday: a calm start" --option "Friday: more readers" --pick "Monday, calm" --checked "the plan, 2 days free" >/dev/null
run co answer fp q4 owner --took 1 "Monday"
eq "case 6: a plain question takes no number" "$rc" 2
run co answer fp q4 owner "Monday"
eq "case 6: and is answered as before" "$rc $(qcell q4 8)" "0 Monday"
options '{"coordinator":"on","front_max_live":0,"front_words":"|||||||||||||Рішення||||номер або жоден"}'
has "case 6: the words of the option" "$(co pick fp song "Which song?" "$scratch/looks/window.png")" "**Рішення**: номер або жоден"
words=$(jq -r '.userConfig.front_words.description' "$root/.claude-plugin/plugin.json")
has "case 6: the option lists each label" "$words" "$(. "$root/bin/front-view.sh"; printf '%s. An empty' "$front_words")"
case_done

options '{}'
for sub in pick tell; do
  run co "$sub" fp a b c
  eq "case 7: $sub with the option off: $out" "$rc" 2
  has "case 7: $sub: the message" "$out" "the option coordinator is off"
done
case_done

echo "front-pick: $cases cases ok"

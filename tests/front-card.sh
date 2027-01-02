#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

options '{"coordinator":"on","front_max_live":0}'
export BOARD="$scratch/board"
mkdir -p "$BOARD" "$FLOW_HOME/profiles/demo/board" "$scratch/w"
cat > "$scratch/stub/gh" <<'STUB'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >> "$CALLS"
n=$(tr ' ' '\n' <<<"$*" | sed -n 's/^n=//p' | head -1)
case "$1 $2" in
  "api graphql") [ -f "$BOARD/$n" ] || { echo "gh: HTTP 502" >&2; exit 1; }; cat "$BOARD/$n" ;;
  "issue edit") [ ! -f "$BOARD/no-assign" ] || { echo "no right to assign" >&2; exit 1; } ;;
  "project item-edit") [ ! -f "$BOARD/no-move" ] || { echo "no right to move" >&2; exit 1; } ;;
  "project item-add") echo '{"id":"item_new"}' ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$scratch/stub/gh"
profile() { printf -- '---\nkey: demo\nrepo.slug: acme/app\n%s---\n' "${1-tracker.board: acme#3
tracker.write.status: on
tracker.write.assign: on
}" > "$FLOW_HOME/profiles/demo/profile.md"; }
card() {
  jq -n --arg status "$2" --arg who "${3:-}" --arg state "${4:-OPEN}" '{data: {viewer: {login: "me"},
    repository: {issue: {state: $state, assignees: {nodes: ($who | split(",") | map(select(. != "") | {login: .}))},
      projectItems: {nodes: (if $status == "none" then [] else [{id: "item_x", project: {id: "other"}, fieldValueByName: {name: "QA"}}, {id: "item_1", project: {id: "board_1"}, fieldValueByName: (if $status == "" then null else {name: $status} end)}] end)}}},
    repositoryOwner: {projectV2: {id: "board_1", field: {id: "field_1", options: [{id: "o1", name: "Todo"}, {id: "o2", name: "Reopened"}, {id: "o3", name: "In Progress"}, {id: "o4", name: "QA"}]}}}}}' > "$BOARD/$1"
}
head_of() { printf -- '# x\n\n%s\n\n## Intent\n\nsource: https://github.com/acme/app/issues/99\n' "$1" > "$scratch/w/plan.md"; }
moved() { count "gh project item-edit --id ${1:-item_1} --project-id board_1 --field-id field_1 --single-select-option-id o3"; }
assigned() { count "gh issue edit $1 -R acme/app --add-assignee @me"; }
writes() { echo $(($(count 'gh issue edit') + $(count 'gh project '))); }
n=0
begin() {
  n=$((n + 1))
  reset
  rm -f "${BOARD:?}"/*
  runrun
  workerok
  mk "fc$n"
  co add "fc$n" u demo "${1:--}" "${2:-exec}" /work/app "${3:-local}" - - "${4:-$scratch/w/plan.md}" >/dev/null
  clear
}
opens() { run co open "fc$n" u; }

profile
head_of "source: https://github.com/acme/app/issues/5
source: https://github.com/acme/app/issues/6
ticket: gh-5 and GH-6. Both are open."
begin
card 5 Reopened me
card 6 Reopened
opens
eq "case 1: open: $out" "$rc" 0
has "case 1: opened" "$out" "opened: u in term_new1"
eq "case 1: both cards move, only the free one is assigned" "$(moved) $(assigned 5) $(assigned 6)" "2 0 1"
has "case 1: the line" "$out" "card: #5 is In Progress now"
has "case 1: the line of the free one" "$out" "card: #6 is yours and In Progress now"
eq "case 1: a line in the text is no ticket" "$(count 'n=99')" 0
[ "$(line_of 'orchestration worker-start')" -lt "$(line_of 'gh api graphql')" ] || fail "case 1: the card moves before the worker started"
case_done

begin gh-7 plan local "the button is dead"
card 7 Todo colleague,other
opens
eq "case 2: a colleague keeps the card" "$rc $(writes)" "0 0"
has "case 2: the line" "$out" "held: #7 by colleague,other"
head_of "ticket: none"
begin gh-7
card 7 "In Progress" me
opens
eq "case 2: a card that is right already" "$rc $(writes) $(grep -c card: <<<"$out" || true)" "0 0 0"
begin gh-7
card 7 QA ""
opens
eq "case 2: a card in a later column stays there" "$(moved) $(assigned 7)" "0 1"
has "case 2: it says so" "$out" "card: #7 is yours now, and it stays in QA"
begin gh-7
card 7 Todo "" CLOSED
opens
eq "case 2: a closed ticket" "$rc $(writes)" "0 0"
case_done

begin gh-8
card 8 none
opens
eq "case 3: a ticket that is not on the board goes on it" "$(count 'gh project item-add 3 --owner acme --url https://github.com/acme/app/issues/8 --format json') $(moved item_new)" "1 1"
begin gh-8
card 8 ""
opens
eq "case 3: a card with no status" "$(moved)" 1
head_of "source: https://github.com/acme/app/issues/9
ticket: a-story"
begin
card 9 Todo
opens
eq "case 3: with no ticket number the source counts" "$(moved)" 1
head_of "source: https://github.com/acme/app/issues/9
ticket: none"
begin
opens
eq "case 3: ticket none: the source is only a fact" "$(count 'gh ')" 0
begin gh-9-qa1 ingest local "demo https://github.com/acme/app/issues/10, gh-11 and gh-12-qa1"
card 10 Todo
card 11 Todo
opens
eq "case 3: an ingest with the tickets in its words" "$(moved) $(count 'n=12') $(count 'n=9')" "2 0 0"
begin - ingest local "https://github.com/else/where/issues/10"
card 10 none
opens
eq "case 3: a ticket of another repo does not come on this board" "$(writes)" 0
case_done

head_of "ticket: gh-5"
begin
opens
eq "case 4: GitHub down does not stop the start" "$rc $(cellof "fc$n" u state)" "0 live"
has "case 4: one line" "$out" "card: #5 not read: gh: HTTP 502"
begin
card 5 Todo
touch "$BOARD/no-move" "$BOARD/no-assign"
opens
eq "case 4: no right" "$rc" 0
has "case 4: the reason" "$out" "card: #5 not written: no right to assign, no right to move"
case_done

none() {
  begin "${2:-gh-5}" "${3:-exec}"
  card 5 Todo
  [ -z "${4:-}" ] || co set "fc$n" u extra "$4"
  clear
  opens
  eq "case 5: $1" "$rc $(count 'gh ')" "0 0"
}
none "the QA stage" gh-5 qa
none "the review stage" gh-5 review
none "a continued stage" gh-5 exec "continue: a new review comment"
profile 'tracker.board: acme#3
'
none "no switch"
profile 'tracker.write.status: on
tracker.write.assign: on
'
none "no board"
profile 'tracker.board: acme#3
tracker.write.status: on
repo.fork: me/app
'
none "the repo of another team"
profile 'tracker.board: acme#3
tracker.write.assign: own
'
begin gh-5
card 5 Todo
opens
eq "case 5: only the assignee" "$(moved) $(assigned 5)" "0 1"
profile 'tracker.board: acme#3
tracker.write.status: on
'
begin gh-5
card 5 Todo
opens
eq "case 5: only the status" "$(moved) $(assigned 5)" "1 0"
case_done

profile
begin gh-5 exec cloud
card 5 Todo
opens
eq "case 6: a cloud unit: $out" "$rc $(moved)" "0 1"
case_done

cat > "$scratch/adapter" <<'STUB'
#!/usr/bin/env bash
printf 'adapter %s\n' "$*" >> "$CALLS"
case "$1" in
  supports) [ ! -f "$BOARD/no-supports" ] || { echo "no session" >&2; exit 1; }; printf 'assign\nstatus\n' ;;
  read) [ ! -f "$BOARD/no-read" ] || { printf 'HTTP 401\nsign in again\n' >&2; exit 1; }
    [ ! -f "$BOARD/rows" ] || { cat "$BOARD/rows"; exit 0; }
    printf '[{"n":"AB-1","s":"Todo","a":[]},{"n":5,"s":"Todo","a":["colleague"]},{"n":6,"s":"Todo","a":["me"],"u":"https://t.test/6"}]' ;;
esac
STUB
chmod +x "$scratch/adapter"
echo '{"owner":"me"}' > "$FLOW_HOME/profiles/demo/board/state.json"
profile "tracker.adapter: $scratch/adapter
tracker.write.status: on
tracker.write.assign: own
"
head_of "ticket: AB-1"
begin
opens
eq "case 7: an adapter: $out" "$(count 'adapter write assign demo AB-1 me') $(count 'adapter write status demo AB-1 In progress') $(count 'gh ')" "1 1 0"
head_of "ticket: none"
begin gh-5
opens
eq "case 7: a colleague keeps it" "$(count 'adapter write')" 0
has "case 7: the line" "$out" "held: #5 by colleague"
head_of "ticket: https://t.test/6"
begin
opens
eq "case 7: mine" "$(count 'adapter write assign') $(count 'adapter write status demo 6 In progress')" "0 1"
case_done

echo '{"owner":"me","scope":{"statuses":["Todo","In progress","QA"]}}' > "$FLOW_HOME/profiles/demo/board/state.json"
row() {
  begin gh-5
  printf '[{"n":5,"s":"%s","a":[%s]}]' "$1" "$2" > "$BOARD/rows"
  opens
}
row QA ""
eq "case 8: a later column stays: $out" "$(count 'adapter write assign demo 5 me') $(count 'adapter write status')" "1 0"
has "case 8: it says so" "$out" "card: #5 is yours now, and it stays in QA"
row Todo ""
eq "case 8: an earlier column moves" "$(count 'adapter write status demo 5 In progress')" 1
row "In Progress" '"colleague"'
eq "case 8: a colleague works on it" "$(count 'adapter write')" 0
has "case 8: the line" "$out" "held: #5 by colleague"
row "In Progress" '"me"'
eq "case 8: a ticket that is right already" "$(count 'adapter write') $(grep -c card: <<<"$out" || true)" "0 0"
case_done

for call in no-read no-supports; do
  begin gh-5
  touch "$BOARD/$call"
  opens
  eq "case 9: $call does not stop the start" "$rc $(cellof "fc$n" u state) $(count 'adapter write')" "0 live 0"
  eq "case 9: $call: one line" "$(grep card: <<<"$out")" "card: not read: $([ "$call" = no-read ] && echo "HTTP 401" || echo "no session")"
done
begin gh-5
echo "<html>" > "$BOARD/rows"
opens
has "case 9: an answer that is no list" "$out" "card: not read: "
case_done

echo "front-card: $cases cases ok"

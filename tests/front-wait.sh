#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

options '{"coordinator":"on","front_max_live":0}'
export FLOW_FRONT_WAIT_SLEEP=0.2 FLOW_FRONT_WAIT_MAX=2 CLAUDE_CODE_SESSION_ID=s1
cat > "$scratch/stub/gh" <<'EOS'
#!/usr/bin/env bash
[ ! -f "$FAKE/gh.rc" ] || exit 1
expr=.
args=("$@")
for i in "${!args[@]}"; do case "${args[$i]}" in --jq | -q) expr=${args[$((i + 1))]} ;; esac; done
case "$1 $2" in
  "pr view") jq -r "$expr" "$FAKE/gh.json" ;;
  "api user") echo me ;;
  "api --paginate") echo '[]' ;;
  *) exit 1 ;;
esac
EOS
cat > "$scratch/stub/sin-flow-qa" <<'EOS'
#!/usr/bin/env bash
printf 'qa %s\n' "$*" >> "$CALLS"
EOS
chmod +x "$scratch/stub/gh" "$scratch/stub/sin-flow-qa"
mkdir -p "$FLOW_HOME/profiles/demo"
printf -- '---\nkey: demo\nrepo.slug: a/b\nrepo.base: main\ncoordinator.merge: main\nqa.check: on\n---\n' > "$FLOW_HOME/profiles/demo/profile.md"
url=https://github.com/a/b/pull/1
printf '2026-01-01\tdemo\t%s\tabcdef0123456\ton\tmerge\t-\n' "$url" > "$FLOW_HOME/automerge.tsv"
pr() { printf '{"author":{"login":"me"},"state":"%s","isDraft":false,"baseRefName":"main","mergeStateStatus":"CLEAN","headRefOid":"abcdef0123456","files":[],"mergeCommit":{"oid":"0123456789abcdef"},"reviews":[],"comments":[%s],"statusCheckRollup":[{"name":"ci","conclusion":"%s"}]}' "$1" "$2" "$3" > "$FAKE/gh.json"; }
live_tab() { printf '{"ok":true,"result":{"terminals":[{"handle":"term_u1","title":"x","agentIdentity":"claude"}]}}' > "$FAKE/terminal-list.json"; }

reset
runrun
mk fw
addu fw u1 -
sets fw u1 state pr pr "$url" handle term_u1 dispatch ctx_u1 stage sin-flow:exec
live_tab
pr OPEN '' ''
run co wait fw
eq "case 1: exits 0" "$rc" 0
has "case 1: running checks are no news" "$out" "no news"
pr OPEN '' SUCCESS
run co wait fw
has "case 1: ready" "$out" "$(printf 'pr u1\tready')"
run co wait fw
has "case 1: the same news comes one time" "$out" "no news"
has "case 1: the live line has it" "$(cat "$FLOW_HOME/fronts/fw/line")" "Next: merge 1 PR"
touch "$FAKE/gh.rc"
run co wait fw
has "case 1: GitHub down is no news" "$out" "no news"
eq "case 1: a PR that was not read is not ready" "$(awk -F'\t' '$1 == "u1" { print $2 }' "$FLOW_HOME/fronts/fw/prs.tsv")" unread
lacks "case 1: the live line does not count it" "$(cat "$FLOW_HOME/fronts/fw/line")" "merge 1 PR"
rm "$FAKE/gh.rc"
run co wait fw
has "case 1: GitHub back with the same state is no news" "$out" "no news"
pr OPEN '{"author":{"login":"me"}},{"author":{"login":"rev"}}' SUCCESS
run co wait fw
has "case 1: a comment of another person" "$out" "1 comments"
pr OPEN '' FAILURE
run co wait fw
has "case 1: red" "$out" "work · red: ci"
case_done

echo 1 > "$FAKE/all.rc"
worker fw u1 report note "x" >/dev/null 2>&1
worker fw u1 report blocked "no key" >/dev/null 2>&1
run co wait fw
has "case 2: Orca down: the ledger wakes" "$out" "u1 blocked"
run co wait fw
has "case 2: a row that was told is no news" "$out" "no news"
rm "$FAKE/all.rc"
worker fw u1 ask "which way" >/dev/null
run co inbox fw
run co wait fw
has "case 2: a row that inbox printed is no news" "$out" "no news"
sets fw u1 state live pr -
printf '{"ok":true,"result":{"terminals":[]}}' > "$FAKE/terminal-list.json"
run co wait fw
has "case 2: a tab that only the list does not have is no news" "$out" "no news"
printf '{"ok":false,"error":{"code":"runtime_error","message":"busy"}}' > "$FAKE/terminal-show.json"
echo 1 > "$FAKE/terminal-show.rc"
run co wait fw
has "case 2: a busy Orca is no dead tab" "$out" "no news"
printf '{"ok":false,"error":{"code":"terminal_not_found","message":"no such tab"}}' > "$FAKE/terminal-show.json"
echo 1 > "$FAKE/terminal-show.rc"
run co wait fw
has "case 2: a dead tab" "$out" "$(printf 'tab u1\tgone')"
(FLOW_FRONT_WAIT_MAX=20 co wait fw > "$scratch/w1" 2>&1 & echo $! > "$scratch/w1.pid")
for i in $(seq 1 100); do [ ! -f "$FLOW_HOME/fronts/fw/.wait-s1.pid" ] || break; sleep 0.1; done
run co wait fw
has "case 2: one wait for a session" "$out" "one runs already"
printf '%s\tThu Jan  1 00:00:00 1970\n' "$$" > "$FLOW_HOME/fronts/fw/.wait-s2.pid"
CLAUDE_CODE_SESSION_ID=s2 FLOW_FRONT_WAIT_MAX=0 run co wait fw
lacks "case 2: a process id that another program has now holds nothing" "$out" "one runs already"
echo $(($(date +%s) - 1)) > "$FLOW_HOME/fronts/fw/.room"
for i in $(seq 1 200); do [ ! -s "$scratch/w1" ] || break; sleep 0.1; done
has "case 2: an account that has room again" "$(cat "$scratch/w1")" "has room now: run sin-flow-front open fw"
[ ! -e "$FLOW_HOME/fronts/fw/.wait-s1.pid" ] || sleep 1
[ ! -e "$FLOW_HOME/fronts/fw/.wait-s1.pid" ] || fail "case 2: the pid file stays"
case_done

reset
runrun
rm -rf "$FLOW_HOME/fronts"
mk fp
addu fp u1 -
sets fp u1 state pr pr "$url" id gh-7
pr MERGED '' SUCCESS
run co wait fp
eq "case 3: a merge by a person sets the state" "$(cellof fp u1 state)" merged
eq "case 3: and writes the QA row" "$(count "qa wait demo gh-7 0123456789abcdef $url")" 1
has "case 3: and gives the QA unit" "$out" "sin-flow-front open fp qa-demo"
sets fp u1 state live handle term_u1
live_tab
run co wait fp
eq "case 3: a merged unit that works again stays live" "$(cellof fp u1 state)" live
worker fp u1 report done "the checks after the merge pass $url" >/dev/null
run co wait fp
eq "case 3: and ends with its report" "$(cellof fp u1 state)" merged
case_done

reset
runrun
workerok
rm -rf "$FLOW_HOME/fronts"
printf '#!/usr/bin/env bash\nprintf "cloud %%s\\n" "$*" >> "$CALLS"\n[ "$1" != place ] || cat "$FAKE/place"\n' > "$scratch/stub/sin-flow-cloud"
printf 'local\tthe cloud is off\n' > "$FAKE/place"
mkdir -p "$scratch/wt"
mk fn
ORCA_TERMINAL_HANDLE=term_coord f add fn u1 demo gh-1 plan "$scratch/wt" auto - - >/dev/null
sets fn u1 state live handle term_u1 dispatch ctx_u1 task t1
live_tab
worker fn u1 want sin-flow:exec /p/plan.md - high "$scratch/wt" exec-x >/dev/null
run co next fn 1
eq "case 4: no report yet" "$rc" 3
has "case 4: the reason" "$out" "waits: the report of u1"
worker fn u1 report done "plan ready" >/dev/null
eq "case 4: the state stays with an open next row" "$(cellof fn u1 state)" live
rm -f "$FAKE/terminal-list.json"
clear
run co next fn 1
eq "case 4: next opens: $out" "$rc" 0
has "case 4: opened" "$out" "opened: u1"
eq "case 4: the row" "$(cellof fn u1 stage) $(cellof fn u1 level) $(cellof fn u1 state) $(cellof fn u1 handle)" "sin-flow:exec high live term_new1"
eq "case 4: both mail rows" "$(mailcell fn 1 state) $(mailcell fn 2 state)" "answered answered"
eq "case 4: the place of the new stage is asked" "$(count 'cloud place demo sin-flow:exec')" 1
close_line=$(line_of "orca terminal close --terminal term_u1 --tab")
[ -n "$close_line" ] && [ "$close_line" -lt "$(line_of 'handoff --front fn')" ] || fail "case 4: the old tab must close before the next one opens"
run co next fn 1
eq "case 4: the same row a second time" "$rc" 1
case_done

worker fn u1 report done "ready https://github.com/a/b/pull/7" >/dev/null
eq "case 5: a ready PR" "$(cellof fn u1 state) $(cellof fn u1 pr)" "pr https://github.com/a/b/pull/7"
sets fn u1 state live
worker fn u1 report blocked "ui https://github.com/a/b/pull/7" >/dev/null
eq "case 5: a blocked report with a PR" "$(cellof fn u1 state)" pr
worker fn u1 report done "the two comments have an answer" >/dev/null
eq "case 5: a later report with no link keeps the PR in sight" "$(cellof fn u1 state)" pr
sets fn u1 state live
worker fn u1 report done "the two comments have an answer" >/dev/null
eq "case 5: the same after a new tab" "$(cellof fn u1 state) $(cellof fn u1 pr)" "pr https://github.com/a/b/pull/7"
worker fn u1 report done "merged abcdef1234 https://github.com/a/b/pull/7" >/dev/null
eq "case 5: merged" "$(cellof fn u1 state)" merged
worker fn u1 report done "one more line" >/dev/null
eq "case 5: a late report changes nothing" "$(cellof fn u1 state)" merged
addu fn q -
sets fn q stage sin-flow:qa state live
worker fn q report done "PR https://github.com/a/b/pull/7: 5 checks pass" >/dev/null
eq "case 5: a QA report ends its unit and names no PR" "$(cellof fn q state) $(cellof fn q pr)" "done -"
case_done

git init -q "$scratch/main" && git -C "$scratch/main" -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
git -C "$scratch/main" worktree add -q "$scratch/linked" -b w
addu fn m -
sets fn m state live handle - cwd "$scratch/linked"
clear
worker fn m want sin-flow:qa demo - - "$scratch/main" qa-x >/dev/null
row=$(awk 'END { print NR - 1 }' "$(mail fn)")
run co next fn "$row"
eq "case 6: a next row of a unit with no tab needs no report: $out" "$rc" 0
eq "case 6: the main checkout does not replace the worktree" "$(count "--cwd $scratch/linked")" 1
case_done

reset
runrun
rm -rf "$FLOW_HOME/fronts"
printf '#!/usr/bin/env bash\nprintf "cloud %%s\\n" "$*" >> "$CALLS"\nexit 1\n' > "$scratch/stub/sin-flow-cloud"
mk fk
addu fk l -
sets fk l state live handle term_u1
live_tab
clear
run co wait fk
eq "case 7: a front with local units starts nothing: $out" "$rc $(count 'cloud list')" "0 0"
addu fk c - - cloud
clear
run co wait fk
eq "case 7: a planned cloud unit has no watcher" "$(count 'cloud list')" 0
sets fk c state live
clear
FLOW_FRONT_WAIT_MAX=0 run co wait fk
eq "case 7: a cloud unit: the watcher is asked for one time in a full pass: $out" "$rc $(count 'cloud list')" "0 1"
printf '#!/usr/bin/env bash\nprintf "nap %%s\\n" "$*" >> "$CALLS"\nexec /bin/sleep "$1"\n' > "$scratch/stub/sleep"
chmod +x "$scratch/stub/sleep"
clear
FLOW_FRONT_WAIT_SLEEP=0.05 FLOW_FRONT_WAIT_MAX=6 run co wait fk
passes=$(($(count 'nap 0.05') + 1))
[ "$passes" -gt 5 ] || fail "case 7: only $passes passes"
eq "case 7: one call in each five of $passes passes" "$(count 'cloud list')" $(((passes + 4) / 5))
rm "$scratch/stub/sleep"
case_done

echo "front-wait: $cases cases ok"

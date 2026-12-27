#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export APP="$scratch/app"
sweep_home="$FLOW_HOME/sweep"
url=https://github.com/o/r/pull/7

mv "$scratch/stub/orca" "$scratch/stub/orca.base"
cat > "$scratch/stub/orca" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "worktree rm")
    printf 'orca %s\n' "$*" >> "$CALLS"
    git -C "$APP" worktree remove "${4#path:}"
    echo '{"ok":true,"result":{}}'; exit 0 ;;
  "terminal close")
    printf 'orca %s\n' "$*" >> "$CALLS"
    jq --arg h "$4" '.result.terminals |= map(select(.handle != $h))' "$FAKE/terminal-list.json" > "$FAKE/t" && mv "$FAKE/t" "$FAKE/terminal-list.json"
    echo '{"ok":true,"result":{}}'; exit 0 ;;
  "terminal send")
    jq --arg h "$4" '.result.terminals |= map(if .handle == $h then .agentIdentity = null else . end)' "$FAKE/terminal-list.json" > "$FAKE/t" && mv "$FAKE/t" "$FAKE/terminal-list.json"
    echo '{"ok":true,"result":{}}'; exit 0 ;;
  "terminal show")
    jq --arg h "$4" '{ok: true, result: {terminal: (.result.terminals[] | select(.handle == $h))}}' "$FAKE/${SHOW:-terminal-list}.json"; exit 0 ;;
esac
exec "$(dirname "$0")/orca.base" "$@"
STUB
cat > "$scratch/stub/gh" <<'STUB'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >> "$CALLS"
case "$1 $2" in
  "pr list") case "$*" in *--base*) echo '[]' ;; *) [ ! -f "$FAKE/pr.json" ] && echo '[]' || jq -c '[.]' "$FAKE/pr.json" ;; esac ;;
  "pr view") case "$*" in *".author.login"*) echo me ;; *) cat "$FAKE/pr.json" ;; esac ;;
  "api --paginate") case "$*" in *pulls*) cat "$FAKE/threads.json" 2>/dev/null || echo '[]' ;; *) echo '[]' ;; esac ;;
esac
STUB
cat > "$scratch/stub/sin-flow-qa" <<'STUB'
#!/usr/bin/env bash
printf 'qa %s\n' "$*" >> "$CALLS"
case "$1" in waiting) cat "$FAKE/qa.tsv" 2>/dev/null || true ;; wait) cat "$FAKE/qa-wait.out" 2>/dev/null || true ;; esac
STUB
cat > "$scratch/stub/ps" <<'STUB'
#!/usr/bin/env bash
cat "$FAKE/ps.out" 2>/dev/null || true
STUB
chmod +x "$scratch/stub/"*

git init -q -b main "$APP"
echo a > "$APP/a"
git -C "$APP" add a
git -C "$APP" commit -qm a
origin="$scratch/github.com/o/r.git"
git init -q --bare -b main "$origin"
git -C "$APP" remote add origin "$origin"
git -C "$APP" push -q origin main

on='{"coordinator":"on","workspace":"orca","close_finished":"on"}'
off='{"coordinator":"on","workspace":"orca"}'
work="$FLOW_HOME/work/demo/gh-1"
mkdir -p "$FLOW_HOME/profiles/demo"
profile() { printf -- '---\nkey: demo\nrepo.slug: o/r\nrepo.path: %s\nrepo.base: main\n%s\n---\n' "$APP" "${1:-}" > "$FLOW_HOME/profiles/demo/profile.md"; }

ago() { jq -rn --argjson m "$1" 'now - $m * 60 | floor | todate'; }
ms() { echo $((($(date +%s) - $1 * 60) * 1000)); }
rows() { printf 'ts\thandle\tcwd\tstage\tid\tfront\taccount\tname\n' > "$FLOW_HOME/tabs.tsv"; }
tabrow() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(ago 120)" "$1" "$2" "$3" "$4" "${5:--}" "$CLAUDE_CONFIG_DIR" "$6" >> "$FLOW_HOME/tabs.tsv"; }
tab() {
  jq -cn --arg h "$1" --arg p "$2" --arg a "$3" --argjson o "$(ms "$4")" --arg v "${5:-}" \
    '{handle: $h, worktreePath: $p, agentIdentity: (if $a == "" then null else $a end), verdict: "live", lastOutputAt: $o, preview: $v}'
}
tabs() { printf '%s\n' "$@" | jq -s '{ok: true, result: {truncated: false, terminals: .}}' > "$FAKE/terminal-list.json"; }
agent() {
  jq -cn --arg h "$1" --arg s "$2" --argjson t "$(ms "${3:-60}")" '{address: $h, mainAgent: {state: "done", stateStartedAt: $t}, stateStartedAt: $t}
    + (if $s == "watch" then {state: "working", workingMode: "monitoring", programStatus: {message: "1 shell still running"}} else {state: $s} end)'
}
agents() { printf '%s\n' "$@" | jq -s '{ok: true, result: {truncated: false, worktrees: [{agents: .}]}}' > "$FAKE/worktree-ps.json"; }
pr() {
  jq -n --arg u "$url" --arg h "$(git -C "$wt" rev-parse HEAD)" --arg b "$br" --arg s "$1" --argjson o "${2:-"{}"}" '
    {number: 7, url: $u, state: $s, isDraft: false, headRefOid: $h, headRefName: $b, baseRefName: "main", mergeCommit: (if $s == "MERGED" then {oid: "feedface00112233"} else null end),
     mergeStateStatus: "CLEAN", reviewDecision: "APPROVED", reviewRequests: [], latestReviews: [], reviews: [], comments: [], author: {login: "me"},
     statusCheckRollup: [{name: "ci", status: "COMPLETED", conclusion: "SUCCESS"}]} + $o' > "$FAKE/pr.json"
}
said() { jq -cn --arg t "$(ago "$1")" '{comments: [{author: {login: "mate"}, createdAt: $t, body: "x"}]}'; }
transcript() {
  local dir="$HOME/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$wt")"
  mkdir -p "$dir"
  jq -cn --arg t "$(ago "$1")" --arg c "$2" '{type: "user", origin: {kind: "human"}, timestamp: $t, message: {content: $c}}' > "$dir/s.jsonl"
}

n=0
fresh() {
  n=$((n + 1))
  reset
  runrun
  rm -rf "$FLOW_HOME/fronts" "$sweep_home" "$FLOW_HOME/work" "$FLOW_HOME/qa.tsv" "$HOME/.claude/projects"
  options "${1:-$on}"
  profile "team: yes"
  wt="$scratch/wt/w$n"
  br="w$n"
  git -C "$APP" worktree add -q "$wt" -b "$br" main
  echo "$n" > "$wt/new$n"
  git -C "$wt" add .
  git -C "$wt" commit -qm "$n"
  git -C "$wt" push -q origin "$br"
  mkdir -p "$work"
  printf '# x\n\nstatus: shipped\nbranch: %s (new)\n\n## Files\n' "$br" > "$work/plan.md"
  printf '# ledger\nPlan gh-1: shipped %s\n' "$url" > "$work/progress.md"
  rows
  tabrow term_e "$wt" exec gh-1 - exec-gh-1
  tabs "$(tab term_e "$wt" claude 20)"
  agents "$(agent term_e done)"
  transcript 90 "go on"
  pr OPEN
  printf 'opened: orca tab "x" in y\n' > "$FAKE/handoff.out"
  clear
}
sweep() { run env -u ORCA_TERMINAL_HANDLE sin-flow-front sweep "$@"; }
closed() { count "orca terminal close --terminal ${1:-term_e} --tab"; }
shuts() { sweep; eq "$1: exit 0" "$rc" 0; has "$1" "$out" "closed: exec-gh-1 · $2"; eq "$1: the tab" "$(closed)" 1; case_done; }
stays() {
  sweep
  eq "$1: exit 0" "$rc" 0
  eq "$1: silent" "$out" ""
  eq "$1: the tab" "$(closed)" 0
  has "$1: the cause" "$(cat "$sweep_home/kept--")" "kept: exec-gh-1 · $2"
  case_done
}

fresh; shuts "a ready PR" "PR open: $url"
[ -d "$wt" ] || fail "a ready PR: the folder must stay until the merge"
fresh; pr OPEN '{"reviewDecision":""}'; shuts "a PR that needs no review" "PR open: $url"
fresh; pr OPEN '{"mergeStateStatus":"BEHIND"}'; shuts "a PR behind its base" "PR open: $url"
fresh "$off"; run sin-flow-front sweep
eq "option off: only a coordinator" "$rc" 1
eq "option off: no tab closes" "$(closed)" 0
case_done
fresh; sweep --dry
has "dry: the line" "$out" "would be closed: exec-gh-1 · PR open: $url"
eq "dry: nothing closes" "$(closed)" 0
[ ! -e "$sweep_home" ] || fail "dry: a state folder"
case_done

fresh; pr OPEN '{"reviewDecision":"REVIEW_REQUIRED"}'; stays "no review yet" "the PR waits for a review"
fresh; pr OPEN '{"reviewDecision":"","reviewRequests":[{"login":"mate"}]}'; stays "a requested review" "the PR waits for a review"
fresh; pr OPEN '{"isDraft":true}'; stays "a draft" "the PR is a draft"
fresh; pr OPEN '{"statusCheckRollup":[{"name":"ci","status":"COMPLETED","conclusion":"FAILURE"}]}'; stays "a red check" "a red check: ci"
fresh; pr OPEN '{"statusCheckRollup":[{"name":"ci","status":"IN_PROGRESS","conclusion":""}]}'; stays "running checks" "the checks run"
fresh; profile $'team: yes\nmerge.after_approval: boss'; stays "the approval of the reviewer" "the PR waits for the approval of its reviewer"
word="the PR waits for the word of the user"
fresh; profile "team: solo"; stays "a solo repo" "$word"
fresh; profile "team: no"; stays "a repo where the user merges" "$word"
fresh; profile; stays "a repo with no team line" "$word"
fresh; profile $'team: yes\nmerge.auto: on'; printf 'd\tdemo\t%s\tx\ton\thuman\tui\n' "$url" > "$FLOW_HOME/automerge.tsv"; stays "sin-flow-automerge said human" "$word"
rm "$FLOW_HOME/automerge.tsv"
fresh; profile; printf '\n## Inferred 2026-01-01\nteam: solo — 1 author\n' >> "$FLOW_HOME/profiles/demo/profile.md"; stays "an inferred solo repo" "$word"
fresh; profile; printf '\n## Inferred 2026-01-01\nteam: yes — 3 authors\n' >> "$FLOW_HOME/profiles/demo/profile.md"; shuts "an inferred team repo" "PR open: $url"
fresh; profile "repo.fork: me/r"; shuts "a fork, the maintainers merge" "PR open: $url"
fresh; profile "team: solo"; pr MERGED; shuts "a solo PR after the merge" "PR merged: $url"
fresh; pr CLOSED; stays "a closed PR" "the PR is closed with no merge"
fresh; rm "$FAKE/pr.json"; stays "no PR" "no PR yet"
fresh; echo x > "$wt/dirty"; stays "a change" "an uncommitted change"
fresh; git -C "$wt" commit -q --allow-empty -m more; stays "a new commit" "a commit that the PR does not have"
fresh; tabs "$(tab term_e "$wt" claude 2)"; stays "2 minutes" "quiet for 2 min"
fresh; agents "$(agent term_e working)"; stays "a working agent" "it works"
fresh; agents; stays "no state" "Orca gives no state for it"
fresh; tabs "$(tab term_e "$wt" claude 20 $'x\n❯ not sent yet')"; stays "text in the input line" "text waits in its input line"
fresh; transcript 10 "look at this"; stays "the owner typed" "the owner typed in the last 30 min"
fresh; transcript 10 $'\nYou have 1 orchestration message. Run it.'; shuts "Orca mail is not the owner" "PR open: $url"
fresh; rm -r "$HOME/.claude/projects"; stays "no transcript" "no transcript shows when the owner typed"
fresh; echo '[{"id":1,"user":{"login":"mate"},"path":"a","line":1,"body":"why","created_at":"2026-01-01T00:00:00Z"}]' > "$FAKE/threads.json"
stays "an open thread that the session knows" "a comment has no answer: thread 1 mate"
fresh; jq '.result.terminals[0].lastOutputAt = (now * 1000)' "$FAKE/terminal-list.json" > "$FAKE/late.json"; SHOW=late stays "a turn that starts during the sweep" "it works again"

fresh; agents "$(agent term_e watch)"; stays "a background task" "a background task runs"
fresh; agents "$(agent term_e watch)"
printf '50 1 claude -n exec-gh-1 --model opus\n51 50 /bin/zsh -c x\n52 51 bash /p/sin-flow-watch %s\n' "$url" > "$FAKE/ps.out"
shuts "the watcher of the PR is no work" "PR open: $url"
fresh; agents "$(agent term_e watch)"
printf '50 1 claude -n exec-gh-1 --model opus\n60 1 claude -n other\n52 60 bash /p/sin-flow-watch %s\n' "$url" > "$FAKE/ps.out"
stays "the watcher of another tab" "a background task runs"
fresh; agents "$(agent term_e watch)"; pr OPEN "$(said 5)"
printf '50 1 claude -n exec-gh-1 --model opus\n52 50 bash /p/sin-flow-watch %s\n' "$url" > "$FAKE/ps.out"
stays "a new comment with a live watcher" "a new comment, its own watcher wakes it"

fresh; tabrow term_c "$wt" coordinator - - coordinator-x; tabs "$(tab term_e "$wt" claude 20)" "$(tab term_c "$wt" claude 90)" "$(tab term_o "$wt" claude 90)"
agents "$(agent term_e done)" "$(agent term_c done)" "$(agent term_o done)"; pr MERGED; sweep
eq "a coordinator tab stays" "$(closed term_c)" 0
eq "a tab that is not registered stays" "$(closed term_o)" 0
[ -d "$wt" ] || fail "a folder with a live agent is gone"
case_done
fresh; rows; pr MERGED; sweep
eq "nothing registered: no output" "$out" ""
[ -d "$wt" ] || fail "a folder that is not registered is gone"
case_done

merged() {
  eq "$1: exit 0" "$rc" 0
  has "$1: the folder" "$out" "removed: exec-gh-1 · $wt"
  [ ! -e "$wt" ] || fail "$1: the folder is there"
  case_done
}
fresh; pr MERGED; tabs "$(tab term_e "$wt" claude 20)" "$(tab term_s "$wt" '' 300)"; sweep
has "merged: the tab" "$out" "closed: exec-gh-1 · PR merged: $url"
has "merged: the ledger" "$(cat "$work/progress.md")" "Plan gh-1: merged feedface00112233"
has "merged: the header" "$(cat "$work/plan.md")" "status: merged"
eq "merged: the branch on the server" "$(git -C "$origin" branch --list "$br")" ""
eq "merged: no QA without the key" "$(count 'qa wait ')" 0
merged "merged"
clear; sweep
eq "merged: the second pass is silent" "$out" ""
case_done
fresh; pr MERGED; tabs "$(tab term_s "$wt" '' 10)"; sweep
has "a shell in use" "$(cat "$sweep_home/kept--")" "a shell in it was in use 1"
[ -d "$wt" ] || fail "a shell in use: the folder is gone"
case_done
fresh; pr MERGED; echo '*.local.md' >> "$APP/.git/info/exclude"; echo x > "$wt/n.local.md"; sweep
has "a local note" "$out" "kept: exec-gh-1 · a local note that the main checkout does not have: n.local.md"
case_done
fresh; pr MERGED; profile "qa.check: on"; sweep
eq "QA: one row" "$(count "qa wait demo gh-1 feedface00112233 $url")" 1
eq "QA: one tab" "$(count "handoff --cwd $APP --name qa-demo --prompt /sin-flow:qa demo")" 1
merged "QA"
fresh; pr MERGED; profile "qa.check: on"; echo 'JOINED: a QA session runs' > "$FAKE/qa-wait.out"; sweep
eq "QA joined: no tab" "$(count 'handoff ')" 0
case_done
fresh; pr MERGED; profile "qa.check: on"; printf 'd\tdemo\tgh-1\t%s\tx\n' "$url" > "$FLOW_HOME/qa.tsv"; sweep
eq "QA done before: no row" "$(count 'qa wait ')" 0
case_done
fresh; pr MERGED; profile "ci.after_merge: on"; sweep
eq "checks after the merge with no QA stage" "$(count "handoff --cwd $APP --name exec-gh-1 sin-flow:exec $work/plan.md continue: the checks after the merge PR: $url")" 1
case_done
fresh; pr MERGED; echo "Plan gh-1: merged feedfac" >> "$work/progress.md"; profile "qa.check: on"; sweep
eq "exec did the steps itself" "$(count 'qa wait ')" 0
merged "exec did the steps itself"

again() { eq "$1" "$(count "handoff --cwd $wt --name exec-gh-1 sin-flow:exec $work/plan.md continue: $2 PR: $url")" "$3"; }
fresh; sweep; clear; pr OPEN "$(said 1)"; sweep
again "a comment after the close opens exec" "a new review comment" 1
has "a comment after the close: the line" "$out" "opened: exec-gh-1 · a new review comment: $url"
clear; sweep; again "the same comment opens no second tab" "a new review comment" 0
case_done
fresh; pr OPEN "$(said 15)"; sweep
eq "a comment between the last turn and the close: the tab closes" "$(closed)" 1
again "a comment between the last turn and the close" "a new review comment" 1
case_done
fresh; sweep; clear; pr OPEN '{"reviews":[{"author":{"login":"mate"},"state":"APPROVED","body":"","submittedAt":"2099-01-01T00:00:00Z"}]}'; sweep
again "an approval with no text is no comment" "a new review comment" 0
echo '[{"id":1,"user":{"login":"mate"},"path":"a","line":1,"body":"why","created_at":"2026-01-01T00:00:00Z"}]' > "$FAKE/threads.json"; sweep
again "an approval with a thread is one" "a new review comment" 1
case_done
fresh; sweep; clear; pr OPEN '{"mergeStateStatus":"DIRTY"}'; sweep; sweep
again "a conflict opens exec one time" "the PR conflicts with its base" 1
case_done
fresh; sweep; clear; pr OPEN "$(said 1)"; echo 3 > "$FAKE/handoff.rc"; sweep; rm "$FAKE/handoff.rc"; sweep
again "a failed start is tried again" "a new review comment" 2
case_done
fresh; tabs; agents; pr OPEN "$(said -1)"; sweep
again "a tab that was closed by hand" "a new review comment" 1
case_done

unit() { mk "$1"; ORCA_TERMINAL_HANDLE=term_coord f add "$1" u demo gh-1 sin-flow:exec "$wt" local - - "$work/plan.md"; sets "$1" u handle term_e state "$2" pr "$url" title exec-gh-1; rows; tabrow term_e "$wt" exec gh-1 "$1" exec-gh-1; clear; }
with_coord() { tabs "$(tab term_e "$wt" claude 20)" "$(tab term_coord "$APP" claude 20)"; }
as() { run env ORCA_TERMINAL_HANDLE=term_coord sin-flow-front sweep; }
fresh; unit front-a pr; profile "team: solo"; with_coord; as
eq "the coordinator closes the tab of its unit" "$(closed)" 1
clear; pr OPEN "$(said 1)"; as
eq "a comment goes to the inbox of the front" "$(mailcell front-a 1 kind)" next
has "the inbox row holds the six values" "$(mailcell front-a 1 text)" "sin-flow:exec\\t$work/plan.md\\tcontinue: a new review comment PR: $url\\t-\\t$wt\\texec-gh-1"
eq "the sweep opens no tab in a front" "$(count 'handoff ')" 0
case_done
fresh; unit front-a merged; with_coord; pr MERGED; as
has "the folder of a merged unit goes" "$out" "removed: exec-gh-1 · $wt"
[ ! -e "$wt" ] || fail "the folder of a merged unit is there"
eq "the coordinator closes the unit" "$(cellof front-a u state)" merged
case_done
fresh; unit front-a merged; with_coord; pr MERGED; ORCA_TERMINAL_HANDLE=term_coord f add front-a v demo gh-2 sin-flow:exec "$wt" local - - x; as
has "a second unit on the folder keeps it" "$out" "kept: exec-gh-1 · the unit v of the front front-a uses it"
case_done
fresh; unit front-a live; with_coord; as
has "a live unit stays" "$(cat "$sweep_home/kept-front-a")" "kept: exec-gh-1 · the unit is live"
case_done
fresh; unit front-a pr; with_coord; sweep
eq "another session leaves a front alone" "$(closed)" 0
eq "another session prints nothing about it" "$out$(cat "$sweep_home/kept--")" ""
case_done
fresh; unit front-a pr; sweep
eq "a coordinator that is gone for less than a day keeps its front" "$(closed)" 0
touch -t "$(date -v-2d +%Y%m%d%H%M 2>/dev/null || date -d '2 days ago' +%Y%m%d%H%M)" "$sweep_home/gone-front-a"; sweep
eq "gone for more than a day: no front" "$(closed)" 1
case_done
fresh; unit front-a live; mkdir -p "$sweep_home"; touch -t 202601010000 "$sweep_home/gone-front-a"; sweep
eq "the state live of a dead front says nothing" "$(closed)" 1
case_done

fresh; mkdir -p "$sweep_home/lock"; sweep
eq "a second sweep at the same time" "$rc" 3
eq "a second sweep closes nothing" "$(closed)" 0
case_done
fresh; echo 1 > "$FAKE/terminal-list.rc"; sweep
eq "no answer from Orca: silent" "$rc:$out" "0:"
eq "no answer from Orca: nothing closes" "$(closed)" 0
case_done

echo "front-sweep: $cases cases ok"

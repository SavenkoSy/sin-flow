#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export APP="$scratch/app"

mv "$scratch/stub/orca" "$scratch/stub/orca.base"
cat > "$scratch/stub/orca" <<'EOF'
#!/usr/bin/env bash
if [ "$1 $2" = "worktree rm" ] && [ ! -f "$FAKE/worktree-rm.rc" ]; then
  printf 'orca %s\n' "$*" >> "$CALLS"
  git -C "$APP" worktree remove "${4#path:}"
  echo '{"ok":true,"result":{}}'
  exit 0
fi
exec "$(dirname "$0")/orca.base" "$@"
EOF
cat > "$scratch/stub/gh" <<'EOF'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >> "$CALLS"
[ ! -f "$FAKE/gh-$2.rc" ] || { echo "error connecting to api.github.com" >&2; exit 1; }
cat "$FAKE/gh-$2.json" 2>/dev/null || echo '[]'
EOF
cat > "$scratch/stub/sin-flow-qa" <<'EOF'
#!/usr/bin/env bash
printf 'qa %s\n' "$*" >> "$CALLS"
[ ! -f "$FAKE/qa.rc" ] || exit 1
[ "$1" != wait ] || { cat "$FAKE/qa-wait.out" 2>/dev/null || true; exit 0; }
cat "$FAKE/qa.tsv" 2>/dev/null || true
EOF
chmod +x "$scratch/stub/"*

git init -q -b main "$APP"
echo a > "$APP/a"
git -C "$APP" add a
git -C "$APP" commit -qm a
git init -q --bare -b main "$scratch/origin.git"
git -C "$APP" remote add origin "$scratch/origin.git"
git -C "$APP" push -q origin main

url=https://github.com/o/r/pull/7
other=https://github.com/o/r/pull/8
git_mode='{"coordinator":"on"}'
orca_mode='{"coordinator":"on","workspace":"orca"}'
tabs() { jq -n --argjson t "${1:-[]}" '{ok: true, result: {terminals: $t, truncated: false}}' > "$FAKE/terminal-list.json"; }
tab() { jq -cn --arg p "$1" --arg a "${2:-}" --arg v "${3:-live}" '{handle: "term_x", lastOutputAt: ((now - 2400) * 1000), worktreePath: $p, agentIdentity: (if $a == "" then null else $a end), verdict: $v}'; }
prjson() { jq -cn --arg u "$1" --arg s "$2" --arg h "${3:-0000000000000000000000000000000000000000}" '{url: $u, state: $s, headRefOid: $h}'; }
viewed() { prjson "$@" > "$FAKE/gh-view.json"; }
listed() { printf '[%s]' "$(prjson "$@")" > "$FAKE/gh-list.json"; }
commit() { echo "$1" >> "$wt/a"; git -C "$wt" commit -qam "$1"; }

n=0
fresh() {
  n=$((n + 1))
  reset
  rm -rf "$FLOW_HOME/fronts"
  options "${1:-$git_mode}"
  runrun
  tabs
  wt="$scratch/wt/w$n"
  br="w$n"
  git -C "$APP" worktree add -q "$wt" -b "$br" main
  mk front-w
  addu front-w u -
  sets front-w u cwd "$wt" state merged
  clear
}
close_u() { run co close front-w u "$@"; }
removed() {
  eq "$1: exit 0" "$rc" 0
  has "$1: the line" "$out" "removed: u · $wt"
  [ ! -e "$wt" ] || fail "$1: the folder is there"
  eq "$1: the branch is gone" "$(git -C "$APP" branch --list "$br")" ""
  case_done
}
kept_for() {
  eq "$1: exit 0" "$rc" 0
  has "$1: the line" "$out" "kept: u · $2"
  lacks "$1: nothing removed" "$out" "removed: u ·"
  [ -d "$wt" ] || fail "$1: the folder is gone"
  case_done
}
silent() {
  eq "$1: exit 0" "$rc" 0
  eq "$1: no other line" "$out" "closed: u"
  [ -d "$wt" ] || fail "$1: the folder is gone"
  case_done
}

fresh; close_u; removed "a merged unit with no PR and no new commit"
fresh; sets front-w u state done; close_u; removed "a done unit"
fresh; sets front-w u state tab-only; close_u; silent "a tab-only unit"
fresh; sets front-w u state pr; close_u; silent "a pr unit"
fresh; close_u --stop; silent "a merged unit with --stop"
fresh; sets front-w u state live; close_u --stop; silent "a live unit with --stop"

fresh; sets front-w u place cloud; close_u; kept_for "condition 1: a cloud unit" "a cloud unit"
fresh; sets front-w u cwd "$APP"; close_u; kept_for "condition 1: the main checkout" "not a linked git worktree"
[ -f "$APP/a" ] || fail "condition 1: the main checkout is gone"
fresh; mkdir -p "$scratch/plain"; sets front-w u cwd "$scratch/plain"; close_u; kept_for "condition 1: a folder with no git" "not a linked git worktree"
fresh; sets front-w u cwd "$scratch/no-such-folder"; close_u; silent "a folder that is gone"
fresh; sets front-w u cwd -; close_u; silent "a unit with no folder"
fresh; mkdir "$wt/sub"; sets front-w u cwd "$wt/sub"; close_u; removed "a folder below the worktree root"

fresh; mk front-o; addu front-o v -; sets front-o v cwd "$wt" state live; close_u
kept_for "condition 2: a live unit of another front" "the unit v of the front front-o uses it"
fresh; mkdir "$wt/sub"; addu front-w v -; sets front-w v cwd "$wt/sub" state planned; close_u
kept_for "condition 2: a planned unit below the worktree" "the unit v of the front front-w uses it"
fresh; mk front-o; addu front-o v -; sets front-o v cwd "$wt" state closed; close_u; removed "a closed unit on the same folder"

fresh; echo x > "$wt/new"; close_u; kept_for "condition 3: an untracked file" "an uncommitted change"
eq "condition 3: no gh call before the local checks pass" "$(count 'gh ')" 0
fresh; echo x > "$wt/new"; git -C "$APP" config status.showUntrackedFiles no; close_u; kept_for "condition 3: hidden untracked files" "an uncommitted change"
git -C "$APP" config --unset status.showUntrackedFiles
fresh; echo x >> "$wt/a"; close_u; kept_for "condition 3: a changed file" "an uncommitted change"

fresh; commit one; close_u; kept_for "condition 4: no PR, a commit that is not pushed" "a commit that is not pushed"
fresh; commit two; git -C "$wt" push -q origin "$br"; close_u; removed "no PR, each commit pushed"
fresh; sets front-w u pr "$url"; viewed "$url" OPEN; close_u; kept_for "condition 4: an open PR" "an open PR: $url"
fresh; listed "$url" OPEN; close_u; kept_for "condition 4: an open PR that no column names" "an open PR: $url"
fresh; sets front-w u pr "$url"; viewed "$url" MERGED; listed "$other" OPEN; close_u; kept_for "condition 4: a second PR that is open" "an open PR: $other"
fresh; sets front-w u pr "$url"; viewed "$url" CLOSED; close_u; kept_for "condition 4: a closed PR" "a PR closed with no merge"
fresh; listed "$url" CLOSED; close_u; kept_for "condition 4: a closed PR that no column names" "a PR closed with no merge"
fresh; commit three; sets front-w u pr "$url"; viewed "$url" MERGED "$(git -C "$wt" rev-parse HEAD)"; close_u; removed "merged, HEAD is the PR head"
fresh; commit four; first=$(git -C "$wt" rev-parse HEAD); commit five; viewed "$url" MERGED "$(git -C "$wt" rev-parse HEAD)"
git -C "$wt" reset -q --hard "$first"; sets front-w u pr "$url"; close_u; removed "merged, HEAD is an ancestor of the PR head"
fresh; commit six; head=$(git -C "$wt" rev-parse HEAD); commit seven; sets front-w u pr "$url"; viewed "$url" MERGED "$head"; close_u
kept_for "condition 4: merged, then a new commit" "a commit that is not pushed"
fresh; : > "$FAKE/gh-list.rc"; close_u; kept_for "gh pr list fails" "gh failed: error connecting"
fresh; sets front-w u pr "$url"; : > "$FAKE/gh-view.rc"; close_u; kept_for "gh pr view fails" "gh failed: error connecting"
fresh; : > "$FAKE/gh-list.json"; close_u; kept_for "gh gives no list" "gh gave no PR list"

fresh; git -C "$wt" checkout -q --detach; close_u; kept_for "condition 4: no branch and no PR in the row" "no branch and no PR in the row"
fresh; git -C "$wt" checkout -q --detach; sets front-w u pr "$url"; viewed "$url" MERGED; close_u
eq "no branch, a merged PR in the row" "$rc:$([ -e "$wt" ] && echo there || echo gone)" "0:gone"
case_done
fresh; commit eight; git clone -q "$wt" "$scratch/up$n"; echo up > "$scratch/up$n/up"; git -C "$scratch/up$n" add up; git -C "$scratch/up$n" commit -qm up
head=$(git -C "$scratch/up$n" rev-parse HEAD); git -C "$scratch/up$n" push -q "$scratch/origin.git" HEAD:refs/pull/7/head
git -C "$APP" cat-file -e "$head" 2>/dev/null && fail "the PR head is in the checkout before the close"
sets front-w u pr "$url"; viewed "$url" MERGED "$head"; close_u; removed "merged, the PR head is absent from the checkout"

printf '*.local.md\nbuild/\n' >> "$APP/.git/info/exclude"
fresh; echo x > "$wt/plan.local.md"; close_u; kept_for "a local note" "a local note that the main checkout does not have: plan.local.md"
fresh; mkdir "$wt/doc"; echo x > "$wt/doc/a b.local.md"; close_u; kept_for "a local note in a folder" "a local note that the main checkout does not have: doc/a b.local.md"
fresh; echo x > "$wt/same.local.md"; echo x > "$APP/same.local.md"; close_u; removed "a local note that the main checkout has too"
fresh; mkdir "$wt/build"; echo x > "$wt/build/x"; close_u; removed "an ignored build folder"

waiting() { printf '12-3\tabc\t%s\t2026-01-01\n' "$1" > "$FAKE/qa.tsv"; }
fresh; sets front-w u pr "$url"; viewed "$url" MERGED; waiting "$url"; close_u; kept_for "condition 5: a waiting QA row" "a waiting QA row: $url"
eq "condition 5: the key of the unit" "$(count 'qa waiting demo')" 1
fresh; listed "$url" MERGED; waiting "$url"; close_u; kept_for "condition 5: a row for a PR that no column names" "a waiting QA row: $url"
fresh; sets front-w u pr "$url"; viewed "$url" MERGED; waiting "${url}0"; close_u; removed "a QA row of another PR"
fresh; sets front-w u pr "$url"; viewed "$url" MERGED; : > "$FAKE/qa.rc"; close_u; kept_for "sin-flow-qa fails" "sin-flow-qa failed"

fresh "$orca_mode"; tabs "[$(tab "$wt" claude)]"; close_u; kept_for "condition 6: an agent in the worktree" "an agent runs in it"
fresh "$orca_mode"; mkdir "$wt/sub"; tabs "[$(tab "$wt/sub" codex)]"; close_u; kept_for "condition 6: an agent below the worktree" "an agent runs in it"
fresh "$orca_mode"; tabs "[$(tab "$wt" '' unverifiable)]"; close_u; kept_for "condition 6: a tab that Orca cannot verify" "an agent runs in it"
fresh "$orca_mode"; tabs '[{"handle":"term_x","agentIdentity":"claude"}]'; close_u; kept_for "condition 6: an agent with no folder" "an agent runs in it"
fresh "$orca_mode"; echo 1 > "$FAKE/terminal-list.rc"; close_u; kept_for "condition 6: the list fails" "no full tab list from Orca"
fresh "$orca_mode"; echo '{"ok":true,"result":{"terminals":[],"truncated":true}}' > "$FAKE/terminal-list.json"; close_u
kept_for "condition 6: a cut list" "no full tab list from Orca"
fresh "$orca_mode"; tabs "[$(tab "$wt"), $(tab "$APP" claude)]"; close_u; removed "an empty shell, and an agent in the main checkout"
eq "orca mode: removed through orca" "$(count "orca worktree rm --worktree path:$wt --json")" 1
fresh; tabs "[$(tab "$wt" claude)]"; close_u; kept_for "condition 6: an agent, workspace git" "an agent runs in it"

fresh; git -C "$APP" worktree lock "$wt"; close_u; kept_for "a failed removal" "the removal failed: fatal:"
git -C "$APP" worktree unlock "$wt"
fresh "$orca_mode"; echo 1 > "$FAKE/worktree-rm.rc"; echo '{"ok":false,"error":{"message":"busy"}}' > "$FAKE/worktree-rm.json"; close_u
kept_for "a failed removal in orca" "the removal failed: not removed: $wt · busy"

aged() {
  local file ts
  file=$(units "$1")
  ts=$(jq -rn --argjson m "$3" 'now - $m * 60 | floor | todate')
  awk -F'\t' -v OFS='\t' -v u="$2" -v ts="$ts" '$1 == u { $20 = ts } 1' "$file" > "$file.new"
  mv "$file.new" "$file"
}
shut() { sets front-w u state closed; aged front-w u "${1:-31}"; clear; }
sweep() { run co sweep "$@"; }
quiet() {
  eq "$1: exit 0" "$rc" 0
  eq "$1: no line" "$out" ""
  [ -d "$wt" ] || fail "$1: the folder is gone"
  case_done
}

fresh; shut; sweep
eq "sweep: exit 0" "$rc" 0
eq "sweep: one line" "$out" "removed: u · $wt"
[ ! -e "$wt" ] || fail "sweep: the folder is there"
case_done
fresh; shut 29; sweep; quiet "sweep: closed 29 minutes ago"
fresh; shut; addu front-w v -; sets front-w v cwd "$wt" state closed; sweep; quiet "sweep: a second unit closed now on the same folder"
fresh; aged front-w u 90; sweep; quiet "sweep: a unit that is not closed"
fresh; echo x > "$wt/new"; shut; addu front-w v -; sets front-w v cwd "$wt" state closed; aged front-w v 45; clear; sweep
eq "sweep: silent when it did nothing" "$rc:$out" "0:"
eq "sweep: one line for one kept workspace" "$(cat "$FLOW_HOME/sweep/kept-front-w")" "kept: u · an uncommitted change"
eq "sweep: no gh call for a dirty tree" "$(count 'gh ')" 0
case_done
fresh; shut; addu front-w v -; sets front-w v cwd "$wt" pr "$url" state closed; aged front-w v 45; viewed "$url" OPEN; clear; sweep
eq "sweep: the PR of each unit on the folder counts" "$(cat "$FLOW_HOME/sweep/kept-front-w")" "kept: u · an open PR: $url"
case_done
fresh; workerok; tabs "[$(tab "$wt" claude)]"; run co adopt front-w a term_x
eq "adopt: the folder of the tab" "$(cellof front-w a cwd)" "$wt"
case_done
fresh; workerok; tabs "[$(tab "$APP" claude)]"; run co adopt front-w a term_x
eq "adopt: a tab in the main checkout has no folder" "$(cellof front-w a cwd)" -
case_done
for gone in "$APP" "$scratch/plain" "$scratch/no-such-folder" -; do
  fresh; sets front-w u cwd "$gone"; shut; sweep; quiet "sweep: $gone"
  eq "sweep: $gone: no gh call" "$(count 'gh ')" 0
done
rm -rf "$FLOW_HOME/fronts"; reset; runrun; mk front-none; sweep
eq "sweep: no unit, no line" "$rc:$out" "0:"
case_done
fresh; shut; run env ORCA_TERMINAL_HANDLE=term_other sin-flow-front sweep
eq "sweep: only a coordinator" "$rc" 1
has "sweep: the refusal" "$out" "only a coordinator does this"
[ -d "$wt" ] || fail "sweep: a tab that is no coordinator removed a folder"
case_done

plan_of() { mkdir -p "$FLOW_HOME/work/$1/$2"; printf '# x\n\nstatus: shipped\nbranch: %s (new)\n\n## Files\nbranch: other\n' "$br" > "$FLOW_HOME/work/$1/$2/plan.md"; }
fresh; sets front-w u cwd "$APP" key demo id gh-1; plan_of demo gh-1; close_u; removed "a unit in the main checkout, the plan names its branch"
[ -f "$APP/a" ] || fail "the main checkout is gone"
fresh; sets front-w u cwd "$APP" pr "$url"; jq -n --arg b "$br" --arg u "$url" --arg h "$(git -C "$wt" rev-parse HEAD)" '{url: $u, state: "MERGED", headRefOid: $h, headRefName: $b}' > "$FAKE/gh-view.json"
close_u; removed "a unit in the main checkout, its PR names the branch"
fresh; mk front-o; addu front-o v -; sets front-o v cwd "$APP" key demo id gh-1 state live; plan_of demo gh-1; close_u
kept_for "a live unit whose plan names the branch" "the unit v of the front front-o uses it"

mkdir -p "$FLOW_HOME/profiles/demo"
merged_exec() {
  fresh
  printf -- '---\nkey: demo\nrepo.slug: o/r\n%s\n---\n' "$1" > "$FLOW_HOME/profiles/demo/profile.md"
  sets front-w u key demo stage "${2:-exec}" target "$FLOW_HOME/work/demo/gh-1/plan.md" pr "$url"
  prjson "$url" MERGED "$(git -C "$wt" rev-parse HEAD)" | jq '. + {mergeCommit: {oid: "feedface"}}' > "$FAKE/gh-view.json"
  clear
}
merged_exec "qa.check: on"; close_u
has "QA: the line" "$out" "QA: gh-1 waits"
eq "QA: one row" "$(count "qa wait demo gh-1 feedface $url")" 1
case_done
merged_exec "qa.check: on"; echo "JOINED: the set qa-set-1 takes it" > "$FAKE/qa-wait.out"; close_u
has "QA joined: the line" "$out" "QA: JOINED: the set qa-set-1 takes it"
case_done
merged_exec "qa.check: on"; printf 'gh-1\tfeedface\t%s\t2026-01-01\n' "$url" > "$FAKE/qa.tsv"; close_u
eq "QA: a row that waits gets no second one" "$(count 'qa wait demo')" 0
case_done
merged_exec "qa.check: on"; printf 'd\tdemo\tgh-1\t%s\tx\n' "$url" > "$FLOW_HOME/qa.tsv"; close_u; rm "$FLOW_HOME/qa.tsv"
eq "QA: a PR that QA checked gets no row" "$(count 'qa wait demo')" 0
case_done
merged_exec "qa.check: on"; viewed "$url" MERGED "$(git -C "$wt" rev-parse HEAD)"; close_u
has "QA: no merge commit" "$out" "QA: no row for $url"
eq "QA: no merge commit, the unit closes" "$(cellof front-w u state)" closed
case_done
merged_exec ""; close_u; eq "no qa.check: no row" "$(count 'qa wait demo')" 0; case_done
merged_exec "qa.check: on" qa; close_u; eq "a QA unit gets no row" "$(count 'qa wait demo')" 0; case_done

ps_is() { jq -n --arg s "$1" --arg m "$2" '{ok: true, result: {worktrees: [{agents: [{address: "term_x", state: $s, workingMode: $m, mainAgent: {state: "done"}, programStatus: {message: "1 shell still running"}}]}]}}' > "$FAKE/worktree-ps.json"; }
stays_open() {
  eq "$1: exit 3" "$rc" 3
  eq "$1: one line" "$out" "kept: u · $2, close it later or with --stop"
  eq "$1: the state" "$(cellof front-w u state)" merged
  eq "$1: no stop, no close" "$(count 'orca terminal send')$(count 'orca terminal close')" 00
  [ -d "$wt" ] || fail "$1: the folder is gone"
  case_done
}
own_tab() { fresh; sets front-w u handle term_x title exec-u pr "$url"; viewed "$url" MERGED "$(git -C "$wt" rev-parse HEAD)"; tabs "[$(tab "$wt" claude)]"; clear; }
own_tab; ps_is working -; close_u; stays_open "close: an agent that works" "its agent works"
own_tab; ps_is working monitoring; close_u; stays_open "close: a background task" "its background task runs"
own_tab; close_u; stays_open "close: no state from Orca" "Orca gives no state for its agent"
own_tab; echo '{"ok":true,"result":{}}' > "$FAKE/worktree-ps.json"; close_u; stays_open "close: no list from Orca" "no full tab list from Orca"
own_tab; ps_is working -; close_u --stop
eq "close --stop: an agent that works" "$rc:$(cellof front-w u state)" 0:closed
[ -d "$wt" ] || fail "close --stop: the folder is gone"
case_done
fresh; tabs "[$(tab "$wt" | jq -c '.lastOutputAt = (now - 600) * 1000')]"; close_u; kept_for "a shell in use" "a shell in it was in use 10 min ago"
fresh; tabs "[$(tab "$wt" | jq -c '.lastOutputAt = null')]"; close_u; removed "a shell with no time and no process"
fresh; tabs "[$(tab "$wt" | jq -c '.lastOutputAt = (now - 2400) * 1000')]"; close_u; removed "a shell that rests for 40 minutes"

echo "front-workspace: $cases cases ok"

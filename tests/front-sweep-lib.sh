#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export APP="$scratch/app" REAL_QA="$root/bin/sin-flow-qa"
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
  "pr list") case "$*" in *--base*) cat "$FAKE/based.json" 2>/dev/null || echo '[]' ;; *) [ ! -f "$FAKE/pr.json" ] && echo '[]' || jq -c '[.]' "$FAKE/pr.json" ;; esac ;;
  "pr view") case "$*" in *".author.login"*) echo me ;; *) cat "$FAKE/pr.json" ;; esac ;;
  "api --paginate") case "$*" in *pulls*) cat "$FAKE/threads.json" 2>/dev/null || echo '[]' ;; *) echo '[]' ;; esac ;;
esac
STUB
cat > "$scratch/stub/sin-flow-qa" <<'STUB'
#!/usr/bin/env bash
printf 'qa %s\n' "$*" >> "$CALLS"
case "$1" in surface) exec "$REAL_QA" "$@" ;; waiting) cat "$FAKE/qa.tsv" 2>/dev/null || true ;; wait) cat "$FAKE/qa-wait.out" 2>/dev/null || true ;; esac
STUB
cat > "$scratch/stub/ps" <<'STUB'
#!/usr/bin/env bash
case "$*" in *ppid*) cat "$FAKE/ps.out" 2>/dev/null || true ;; *) cat "$FAKE/procs.out" 2>/dev/null || echo "1 /sbin/launchd" ;; esac
STUB
cat > "$scratch/stub/lsof" <<'STUB'
#!/usr/bin/env bash
cat "$FAKE/lsof.out" 2>/dev/null || printf 'p1\nfcwd\nn/\n'
STUB
chmod +x "$scratch/stub/"*

git init -q -b main "$APP"
echo a > "$APP/a"
git -C "$APP" add a
GIT_COMMITTER_DATE=2026-01-01T00:00:00Z git -C "$APP" commit -qm a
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
    '{handle: $h, title: $h, worktreePath: $p, agentIdentity: (if $a == "" then null else $a end), verdict: "live", lastOutputAt: $o, preview: $v}'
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
runs() { printf '1 /sbin/launchd\n77 %s\n' "$2" > "$FAKE/procs.out"; printf 'p1\nfcwd\nn/\np77\nfcwd\nn%s\n' "$1" > "$FAKE/lsof.out"; }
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

merged() {
  eq "$1: exit 0" "$rc" 0
  has "$1: the folder" "$out" "removed: exec-gh-1 · $wt"
  [ ! -e "$wt" ] || fail "$1: the folder is there"
  case_done
}

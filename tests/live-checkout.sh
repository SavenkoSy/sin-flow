#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
unset FLOW_FRONT FLOW_UNIT FLOW_HOME CLAUDE_CODE_REMOTE
scratch=$(mktemp -d)
scratch=$(cd "$scratch" && pwd -P)
trap 'chmod -R u+w "$scratch" 2>/dev/null; rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { cases=$((cases + 1)); }

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

home="$scratch/home"
live="$scratch/live"
origin="$scratch/o"
other="$scratch/other"
link="$home/.claude/skills/sin-flow"
log="$home/.claude/sin-flow/hook-log.tsv"
mkdir -p "$home/.claude/skills"
export HOME="$home"
git init -q -b main "$origin"
mkdir -p "$origin/hooks/scripts"
cp "$root/hooks/scripts/live-checkout.sh" "$root/hooks/scripts/segments.sh" "$root/hooks/scripts/stage.sh" "$origin/hooks/scripts/"
printf 'node_modules/\n*.local.md\n' > "$origin/.gitignore"
echo a > "$origin/a.md"
git -C "$origin" add -A
git -C "$origin" commit -qm i
git -C "$origin" branch feat
git clone -q "$origin" "$live"
ln -s "$live" "$link"
git -C "$live" branch old
git -C "$live" worktree add -q "$live/.claude/worktrees/w" -b w
git init -q -b main "$other"

plugin_root=$link

call() {
  jq -cn --arg e "$1" --arg t "$2" --arg v "$3" --arg c "$4" --arg a "${agent:-}" \
    '{hook_event_name: $e, session_id: "s1", tool_name: $t, cwd: $c, tool_input: (if $t == "Bash" then {command: $v} elif $t == "NotebookEdit" then {notebook_path: $v} else {file_path: $v} end)}
      + (if $a == "" then {} else {agent_type: $a} end)' |
    env CLAUDE_PLUGIN_ROOT="$plugin_root" bash "$plugin_root/hooks/scripts/live-checkout.sh"
}

t() {
  local want=$1 tool=$2 arg=$3 cwd=${4:-$other} out got=pass
  out=$(call PreToolUse "$tool" "$arg" "$cwd")
  if [ -n "$out" ]; then
    jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$out" >/dev/null || fail "not a deny: $out"
    got=deny
  fi
  [ "$got" = "$want" ] || fail "want $want got $got: $tool $arg (cwd $cwd, root $plugin_root)"
  pass
}

for c in "cd $live && git switch -c x origin/main" "git -C $live commit -m x" "L=$live; git -C \"\$L\" commit -m x" \
  "cd $live && git checkout -b x" "cd $live && git checkout old" "cd $live && git checkout feat" "git -C $live switch old" \
  "cd $live && gh pr checkout 5" "cd $live && git merge old" "git -C $link commit -am 'a b'" "(cd $live && git commit -m x)" \
  "cd $live && git add a.md && git commit -m \"\$(cat <<'E'
x
E
)\"" "git -C $live switch --detach" "cd $live && git rebase origin/main" "cd $live && B=old; git checkout \$B" \
  "cd $live && git checkout -q old 2>&1 | tail -1" 'git -C $HOME/.claude/skills/sin-flow commit -m x' \
  'cd ${HOME}/.claude/skills/sin-flow && git switch -c y'; do
  t deny Bash "$c"
done
for c in "cd $live && git status && git log -3" "git -C $live fetch origin" \
  "git -C $live switch main && git -C $live pull --ff-only 2>&1 | tail -1" \
  "cd $live && git checkout main > /dev/null && git merge --ff-only origin/main" "git -C $live checkout -- a.md" \
  "git -C $live checkout a.md" "git -C $live checkout ." "git -C $live pull --ff-only origin main" \
  "git -C $live fetch origin main:main" "sin-flow-worktree --repo $live --name n --branch b --base main" \
  "(cd $live && git status); git commit -m x" "cd $live/.claude/worktrees/w && git commit -m x" \
  "git commit -m 'cd $live && git commit'" "git -C $live worktree add /x -b y" "git -C $live stash" \
  "git -C $live merge --abort" "git -C $live diff main old" "git -C $live branch -D old"; do
  t pass Bash "$c"
done
for c in 'cd "$(git rev-parse --show-toplevel)" && git commit -m x' 'cd "$PWD" && git commit -m x' \
  'git -C "$(pwd)" commit -m x' 'git checkout -' 'git checkout feat --' "cd -- $live && git commit -m x" \
  '{ git commit -m x; }' 'time git commit -m x'; do
  t deny Bash "$c" "$live"
done
for c in 'git commit --dry-run' 'git rebase --show-current-patch' 'git merge --ff-only origin/HEAD' \
  'git checkout main -- a.md' "cd $other && git -C \"\$PWD\" commit -m x"; do
  t pass Bash "$c" "$live"
done

for c in 'git cherry-pick feat' 'git revert HEAD' 'git am x.patch' 'git switch -C main' 'git checkout -B main' \
  'git switch -c main' 'git checkout -b main' 'git switch -d main' 'git switch -t main' 'git switch --create main' \
  'git switch --force-create main' 'git switch --orphan main' 'git switch --detach main' 'git checkout --track main'; do
  t deny Bash "$c" "$live"
done
for c in 'git rebase --quit' 'git cherry-pick --quit'; do
  t pass Bash "$c" "$live"
done

LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 t deny Bash "git -C $live commit -m 'виправлення помилки'"

heredoc=$'cat <<\xff\nbody\n\xff\ngit status'
out=$(export LANG=en_US.UTF-8 LC_ALL=; source "$root/hooks/scripts/segments.sh"; heredoc_free <<<"$heredoc" 2>&1) ||
  fail "heredoc_free fails on a byte that is not UTF-8"
[ "$out" = $'cat <<\xff\ngit status' ] || fail "heredoc_free: wrong text for a byte that is not UTF-8"
pass

t deny Edit "$live/a.md"
t deny Write "$link/skills/new/x/SKILL.md"
t deny Edit a.md "$live"
t pass Write "$live/x.local.md"
t pass Write "$link/node_modules/q"
t pass Edit "$live/.claude/worktrees/w/a.md"
t pass Edit "$other/a"
t pass Write /nope/x
t deny MultiEdit "$live/a.md"
t deny NotebookEdit "$live/n.ipynb"
t pass NotebookEdit "$other/n.ipynb"

for pair in "git|Bash|git -C $live commit -m x" "branch|Bash|cd $live && gh pr checkout 5" "edit|Edit|$live/a.md"; do
  IFS='|' read -r rule tool arg <<<"$pair"
  rm -f "$log"
  out=$(call PreToolUse "$tool" "$arg" "$other")
  [ "$(awk -F'\t' -v r="live:$rule" 'NR > 1 && $4 == r' "$log" | grep -c .)" = 1 ] || fail "no one live:$rule row"
  [ "$(grep -c . "$log")" = 2 ] || fail "hook log has not one header and one row for live:$rule"
  pass
done

row() {
  local file=$1 stage=$2 at=$3 tool=$4 detail=$5 rule=$6
  [ "$(head -1 "$file")" = $'time\tsid\tstage\trule\tmode\tagent_type\ttool\tdetail' ] || fail "hook log header: $(head -1 "$file")"
  [[ $(tail -1 "$file" | cut -f1) =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || fail "hook log time: $(tail -1 "$file")"
  [ "$(tail -1 "$file" | cut -f2-)" = "$(printf 's1\t%s\t%s\tblock\t%s\t%s\t%s' "$stage" "$rule" "$at" "$tool" "$detail")" ] ||
    fail "hook log row: $(tail -1 "$file")"
  pass
}

rm -f "$log"
call PreToolUse Bash "git -C $live commit -m x" "$other" >/dev/null
row "$log" - - Bash "git -C $live commit -m x" live:git

mkdir -p "$home/.claude/state/sessions"
echo "exec 7 sin-flow:exec" > "$home/.claude/state/sessions/s1.flow-stage"
rm -f "$log"
long="git -C $live commit -m $(printf 'x%.0s' {1..250})"
agent=sin-flow:implementer call PreToolUse Bash "$long" "$other" >/dev/null
row "$log" exec sin-flow:implementer Bash "${long:0:200}" live:git
rm -f "$home/.claude/state/sessions/s1.flow-stage" "$log"

FLOW_HOME="$scratch/flow" call PreToolUse Edit "$live/a.md" "$other" >/dev/null
[ ! -e "$log" ] || fail "FLOW_HOME: the row went to the default hook log"
row "$scratch/flow/hook-log.tsv" - - Edit "$live/a.md" live:edit

reason=$(call PreToolUse Bash "git -C $live commit -m x" "$other" | jq -r .hookSpecificOutput.permissionDecisionReason)
for word in sin-flow-worktree 'git switch'; do
  grep -qF "$word" <<<"$reason" || fail "deny text does not name $word"
done
if grep -Eiqw 'stop|report|wait|owner' <<<"$reason"; then fail "forbidden word in the deny text"; fi
pass

git -C "$live" switch -q old
t pass Bash "cd $live && git switch main && git pull --ff-only"
t deny Bash "cd $live && git pull"
t deny Bash "cd $live && git merge origin/main"

warning() {
  local event=$1 want=$2 out expected=""
  out=$(call "$event" "" "" "$other")
  if [ -n "$want" ]; then
    expected="The live sin-flow checkout $live $want. Each session on this machine runs the hooks and skills of that state."
    jq -e --arg m "$expected" --arg e "$event" \
      '.systemMessage == $m and .hookSpecificOutput.hookEventName == $e and .hookSpecificOutput.additionalContext == $m + " A hook that behaves in a strange way can come from this. Another session can be at work there, so change that checkout only when the user asks for it."' \
      <<<"$out" >/dev/null || fail "$event: want warning '$want', got: $out"
  else
    [ -z "$out" ] || fail "$event: want no warning, got: $out"
  fi
  pass
}

on_old='is on `old`, not on `main`'
warning SessionStart "$on_old"
warning UserPromptSubmit ""
echo x >> "$live/a.md"
warning UserPromptSubmit "$on_old, and has local changes"
warning UserPromptSubmit ""
warning SessionStart "$on_old, and has local changes"
git -C "$live" checkout -q a.md
git -C "$live" switch -q main
warning UserPromptSubmit ""
echo x >> "$live/a.md"
warning UserPromptSubmit "has local changes"
warning UserPromptSubmit ""
git -C "$live" checkout -q a.md
touch "$live/untracked"
warning SessionStart ""
git -C "$live" switch -q --detach
warning SessionStart 'is on `a detached HEAD`, not on `main`'
git -C "$live" switch -q main

git -C "$live" switch -q old
warning UserPromptSubmit "$on_old"
git -C "$live" switch -q main
warning UserPromptSubmit ""
git -C "$live" switch -q old
warning UserPromptSubmit "$on_old"
git -C "$live" switch -q main

git -C "$live" remote set-head origin feat
warning SessionStart 'is on `main`, not on `feat`'
t pass Bash "git -C $live switch feat"
t deny Bash "git -C $live merge main"
git -C "$live" remote set-head origin -d
warning SessionStart ""
git -C "$live" remote set-head origin main

if [ "$(id -u)" != 0 ]; then
  git -C "$live" switch -q old
  chmod u-w "$live/.git"
  t pass Edit "$live/a.md"
  t pass Bash "git -C $live commit -m x"
  warning SessionStart ""
  chmod u+w "$live/.git"
  git -C "$live" switch -q main
fi

plugin_root="$live/.claude/worktrees/w"
t pass Edit "$plugin_root/a.md"
t pass Bash "git -C $plugin_root commit -m x"
warning SessionStart ""

plugin_root="$scratch/plugins/cache/p"
git clone -q "$origin" "$plugin_root"
git -C "$plugin_root" switch -q -c stray
[ -d "$plugin_root/.git" ] || fail "the cache fixture has no .git folder"
t pass Edit "$plugin_root/a.md"
t pass Bash "git -C $plugin_root commit -m x"
warning SessionStart ""

command='bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/live-checkout.sh"'
jq -e --arg c "$command" '
  .hooks as $h
  | ($h.PreToolUse | map(.hooks[0].command | test("stage-guard\\.sh")) | index(true)) as $i
  | $h.PreToolUse[$i + 1] == {matcher: "Bash|Edit|Write|MultiEdit|NotebookEdit", hooks: [{type: "command", command: $c, timeout: 15}]}
' "$root/hooks/hooks.json" >/dev/null || fail "hooks.json: no PreToolUse entry after stage-guard.sh"
pass
jq -e --arg c "$command" '
  .hooks.SessionStart[] | .hooks
  | (map(.command | test("front-replay\\.sh")) | index(true)) as $i
  | $i != null and .[$i + 1] == {type: "command", command: $c, timeout: 10}
' "$root/hooks/hooks.json" >/dev/null || fail "hooks.json: no SessionStart entry after front-replay.sh"
pass
jq -e --arg c "$command" '.hooks.UserPromptSubmit == [{hooks: [{type: "command", command: $c, timeout: 10}]}]' \
  "$root/hooks/hooks.json" >/dev/null || fail "hooks.json: no UserPromptSubmit entry"
pass

echo "live-checkout: $cases cases passed"

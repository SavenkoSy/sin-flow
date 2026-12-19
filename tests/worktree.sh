#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$root/bin:$PATH"
unset FLOW_CONFIG_DIR CLAUDE_CODE_ENTRYPOINT $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

FLOW_HOME="$scratch/home"
CLAUDE_CONFIG_DIR=$FLOW_HOME
export FLOW_HOME CLAUDE_CONFIG_DIR
mkdir -p "$FLOW_HOME"
jq -n '{pluginConfigs: {"sin-flow@test": {options: {workspace: "git"}}}}' > "$CLAUDE_CONFIG_DIR/settings.json"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

git init -q --bare -b main "$scratch/origin.git"
git clone -q "$scratch/origin.git" "$scratch/repo" 2>/dev/null
repo="$scratch/repo"
git -C "$repo" commit -q --allow-empty -m base
git -C "$repo" push -q origin main

git -C "$repo" switch -q -c epic-1
git -C "$repo" commit -q --allow-empty -m story
git -C "$repo" push -q origin epic-1
git -C "$repo" switch -q main
git -C "$scratch/origin.git" branch -q -D epic-1

out=$(sin-flow-worktree --repo "$repo" --name 1-2-x --branch epic-1 --base origin/main 2>"$scratch/err") || fail "case 1: pushed and gone branch refused: $(cat "$scratch/err")"
grep -q '^state: new$' <<<"$out" || fail "case 1: pushed and gone branch, want state new, got [$out]"
grep -q '^deleted stale branch epic-1' "$scratch/err" || fail "case 1: want the deleted line on stderr"
[ "$(git -C "$repo" rev-parse epic-1)" = "$(git -C "$repo" rev-parse origin/main)" ] || fail "case 1: new branch is not on the base"
git -C "$repo" worktree remove "$repo/.claude/worktrees/1-2-x"
git -C "$repo" branch -q -D epic-1

git -C "$repo" switch -q -c epic-2
git -C "$repo" commit -q --allow-empty -m story
git -C "$repo" push -q origin epic-2
git -C "$repo" commit -q --allow-empty -m unpushed
git -C "$repo" switch -q main
git -C "$scratch/origin.git" branch -q -D epic-2
rc=0
sin-flow-worktree --repo "$repo" --name 2-1-x --branch epic-2 --base origin/main >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] || fail "case 2: unpushed commit, want exit 1, got $rc"
git -C "$repo" rev-parse -q --verify refs/heads/epic-2 >/dev/null || fail "case 2: branch with unpushed work was deleted"

git -C "$repo" switch -q -c epic-3
git -C "$repo" commit -q --allow-empty -m story
git -C "$repo" push -q origin epic-3
git -C "$repo" switch -q main
rc=0
sin-flow-worktree --repo "$repo" --name 3-1-x --branch epic-3 --base origin/main >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] || fail "case 3: branch still on origin, want exit 1, got $rc"

git -C "$repo" switch -q -c local-only
git -C "$repo" switch -q main
rc=0
sin-flow-worktree --repo "$repo" --name 4-1-x --branch local-only --base origin/main >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] || fail "case 4: never pushed, want exit 1, got $rc"

fake="$scratch/fake"
mkdir -p "$fake"
printf '#!/bin/sh\n[ -f "$FAKE_PR" ] || exit 1\ncat "$FAKE_PR"\n' > "$fake/gh"
printf '#!/bin/sh\necho "$*" >> "$FAKE_ORCA"\n' > "$fake/orca"
chmod +x "$fake/gh" "$fake/orca"
export FAKE_PR="$scratch/pr.txt" FAKE_ORCA="$scratch/orca.log"
git -C "$repo" worktree add -q "$scratch/wt" -b feat
wt=$(cd "$scratch/wt" && pwd -P)
board() { PATH="$fake:$PATH" sin-flow-worktree --board "$1"; }
calls() { [ -f "$FAKE_ORCA" ] && wc -l < "$FAKE_ORCA" | tr -d ' ' || echo 0; }

echo OPEN > "$FAKE_PR"
[ -z "$(board "$wt")" ] && [ "$(calls)" = 0 ] || fail "case 5: the git workspace mode sets no board status"

jq -n '{pluginConfigs: {"sin-flow@test": {options: {workspace: "orca"}}}}' > "$CLAUDE_CONFIG_DIR/settings.json"
[ "$(board "$wt")" = "board: in-review" ] || fail "case 6: an open PR gives in-review"
[ "$(tail -1 "$FAKE_ORCA")" = "worktree set --worktree path:$wt --workspace-status in-review --json" ] || fail "case 6: the orca call: $(tail -1 "$FAKE_ORCA")"

echo MERGED > "$FAKE_PR"
[ "$(board "$wt")" = "board: completed" ] || fail "case 7: a merged PR gives completed"

before=$(calls)
echo CLOSED > "$FAKE_PR"
[ -z "$(board "$wt")" ] && [ "$(calls)" = "$before" ] || fail "case 8: a closed PR sets no status"
echo OPEN > "$FAKE_PR"
[ -z "$(board "$repo")" ] && [ "$(calls)" = "$before" ] || fail "case 9: the main checkout sets no status"
rm "$FAKE_PR"
rc=0
out=$(board "$wt") || rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && [ "$(calls)" = "$before" ] || fail "case 10: a branch with no PR sets no status and exits 0"

echo OPEN > "$FAKE_PR"
hook() { jq -n --arg c "$1" --arg d "$wt" '{tool_input: {command: $c}, cwd: $d}' | PATH="$fake:$PATH" CLAUDE_PLUGIN_ROOT="$root" bash "$root/hooks/scripts/board-status.sh"; }
hook "ls -la"
[ "$(calls)" = "$before" ] || fail "case 11: a command that is not about a PR calls nothing"
hook "gh pr create --title x --body y"
[ "$(calls)" = "$((before + 1))" ] || fail "case 12: gh pr create sets the board status"

refuse="$scratch/refuse"
mkdir -p "$refuse"
printf '#!/bin/sh\necho %s\nexit 1\n' "'{\"ok\": false, \"error\": {\"code\": \"busy\", \"message\": \"would stop the terminal running it\"}}'" > "$refuse/orca"
chmod +x "$refuse/orca"
rc=0
out=$(PATH="$refuse:$PATH" sin-flow-worktree --remove "$wt") || rc=$?
[ "$rc" = 1 ] && grep -q "^not removed: $wt · would stop the terminal running it$" <<<"$out" || fail "case 13: a refused orca removal says so: rc $rc, out: $out"
[ -d "$wt" ] && git -C "$repo" show-ref --verify --quiet refs/heads/feat || fail "case 14: a refused removal keeps the worktree and the branch"

printf '#!/bin/sh\necho "worktree is busy"\necho "second line"\nexit 1\n' > "$refuse/orca"
rc=0
out=$(PATH="$refuse:$PATH" sin-flow-worktree --remove "$wt") || rc=$?
[ "$rc" = 1 ] && grep -q "^not removed: $wt · worktree is busy$" <<<"$out" || fail "case 15: a plain-text refusal gives its first line as the reason: rc $rc, out: $out"

accept="$scratch/accept"
mkdir -p "$accept"
printf '#!/bin/sh\ngit -C "$FAKE_MAIN" worktree remove "${4#path:}"\necho "{\\"ok\\": true}"\n' > "$accept/orca"
chmod +x "$accept/orca"
rc=0
out=$(PATH="$accept:$PATH" FAKE_MAIN="$repo" sin-flow-worktree --remove "$wt") || rc=$?
[ "$rc" = 0 ] && [ "$out" = "$(printf 'removed: %s\nbranch: feat' "$wt")" ] || fail "case 16: an orca removal that succeeds: rc $rc, out: $out"
[ ! -d "$wt" ] && ! git -C "$repo" show-ref --verify --quiet refs/heads/feat || fail "case 17: a removal through orca deletes the worktree and the branch"

echo "worktree: 17 cases ok"

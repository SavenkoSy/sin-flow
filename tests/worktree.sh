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

full="$scratch/full"
mkdir -p "$full"
cat > "$full/orca" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE_ORCA"
case "$1 $2" in
  "repo list") [ "$FAKE_SHOWN" != broken ] || exit 1
    printf '{"result": {"repos": [{"path": "/other", "externalWorktreeVisibility": "show"}, {"path": "%s", "externalWorktreeVisibility": %s}]}}\n' "$FAKE_MAIN" "$FAKE_SHOWN" ;;
  "repo set") [ -z "${FAKE_REFUSES:-}" ] || exit 1 ;;
  "worktree create") git -C "$FAKE_MAIN" worktree add -q "$FAKE_NEW" -b "$(basename "$FAKE_NEW")" >/dev/null
    printf '{"result": {"worktree": {"path": "%s"}}}\n' "$FAKE_NEW" ;;
  "terminal list") echo '{}' ;;
esac
EOF
chmod +x "$full/orca"
main=$(cd "$repo" && pwd -P)
sets() { grep -c '^repo set' "$FAKE_ORCA" || true; }
open_unit() { : > "$FAKE_ORCA"; PATH="$full:$PATH" FAKE_MAIN="$main" FAKE_SHOWN="$1" FAKE_NEW="$scratch/new-$2" sin-flow-worktree --repo "$repo" --name "$2" --branch "unit-$2" --base main 2>"$scratch/err"; }
out=$(open_unit '"show"' a)
grep -q '^state: new$' <<<"$out" && grep -qxF "repo set --repo path:$main --external-worktree-visibility hide --json" "$FAKE_ORCA" || fail "case 18: a repo that shows plain worktrees is set to hide: $out, $(cat "$FAKE_ORCA")"
out=$(open_unit '"show"' a)
grep -q '^state: resume$' <<<"$out" && [ "$(sets)" = 1 ] || fail "case 19: a resumed unit also sets hide: $out"
open_unit '"hide"' b >/dev/null
[ "$(sets)" = 0 ] || fail "case 20: a repo that hides them stays as it is"
open_unit null c >/dev/null
[ "$(sets)" = 0 ] || fail "case 21: a repo with no override stays as it is"
out=$(open_unit broken d)
grep -q '^state: new$' <<<"$out" && [ "$(sets)" = 0 ] || fail "case 22: an orca with no repo list stops nothing: $out"
out=$(FAKE_REFUSES=1 open_unit '"show"' e)
grep -q '^state: new$' <<<"$out" && [ ! -s "$scratch/err" ] || fail "case 23: an orca that refuses the setting stops nothing: $out"

mkdir -p "$FLOW_HOME/profiles/demo"
printf -- '---\nkey: demo\nrepo.slug: %s\nrepo.path: %s\nrepo.local_files: [".env.key", "conf/local.yml", ".env.kept"]\n---\n' "$scratch/origin" "$main" > "$FLOW_HOME/profiles/demo/profile.md"
[ "$(sin-flow-profile key "$repo")" = demo ] || fail "case 24: the fixture has no profile key"
mkdir -p "$repo/conf"
echo key > "$repo/.env.key"; echo yml > "$repo/conf/local.yml"; echo main > "$repo/.env.kept"
echo mine > "$scratch/new-a/.env.kept"
out=$(open_unit '"hide"' a)
grep -q '^state: resume$' <<<"$out" && [ "$(cat "$scratch/new-a/.env.key" "$scratch/new-a/conf/local.yml")" = "$(printf 'key\nyml')" ] || fail "case 24: a resumed unit gets the local files: $out"
[ "$(grep '^copied: ' <<<"$out" | paste -sd ' ' -)" = "copied: .env.key copied: conf/local.yml" ] && [ "$(cat "$scratch/new-a/.env.kept")" = mine ] || fail "case 25: a file that exists stays: $out"
[ -z "$(open_unit '"hide"' a | grep '^copied: ')" ] || fail "case 26: a second resume copies nothing"

moved="$scratch/moved"
mkdir -p "$moved"
cat > "$moved/orca" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE_ORCA"
case "$1 $2 $4" in
  "worktree create path:"*) echo '{"ok": false, "error": {"code": "repo_not_found", "message": "no repo at this path"}}'; exit 1 ;;
  "repo add "*) [ "$FAKE_STEP" != add ] || { echo '{"ok": false, "error": {"message": "the folder is locked"}}'; exit 1; }
    [ "$FAKE_STEP" != noid ] || { echo '{"ok": true, "result": {}}'; exit 0; }
    echo '{"ok": true, "result": {"repo": {"id": "r-7", "path": "/old/name"}}}' ;;
  "worktree create id:r-7") [ "$FAKE_STEP" != create ] || { echo '{"ok": false, "error": {"message": "the disk is full"}}'; exit 1; }
    git -C "$FAKE_MAIN" worktree add -q "$FAKE_NEW" -b "$(basename "$FAKE_NEW")" >/dev/null
    printf '{"result": {"worktree": {"path": "%s"}}}\n' "$FAKE_NEW" ;;
  "terminal list "*) [ "$FAKE_STEP" != shell ] || exit 1; echo '{}' ;;
esac
EOF
chmod +x "$moved/orca"
moved_unit() { : > "$FAKE_ORCA"; rc=0; out=$(PATH="$moved:$PATH" FAKE_STEP="$1" FAKE_MAIN="$main" FAKE_NEW="$scratch/moved-$2" sin-flow-worktree --repo "$repo" --name "$2" --branch "unit-$2" --base main 2>"$scratch/err") || rc=$?; }
moved_unit ok m1
[ "$rc" = 0 ] && grep -q '^state: new$' <<<"$out" && grep -q '^worktree create --repo id:r-7 --name m1 ' "$FAKE_ORCA" || fail "case 27: a repo that Orca knows by an old path is used by its id: rc $rc, $out, $(cat "$FAKE_ORCA" "$scratch/err")"
n=28
while IFS='|' read -r step words; do
  moved_unit "$step" "m$n"
  [ "$rc" = 1 ] && [ -z "$out" ] && grep -qF "$words" "$scratch/err" || fail "case $n: the failure of $step prints its cause: rc $rc, out [$out], err [$(cat "$scratch/err")]"
  n=$((n + 1))
done <<'EOF'
add|orca repo add: the folder is locked
noid|orca repo add gave no id of the repo
create|orca worktree create: the disk is full
EOF
moved_unit shell m31
[ "$rc" = 0 ] && grep -q '^shell: $' <<<"$out" && grep -qF "orca terminal list" "$scratch/err" || fail "case 31: no list of the shells stops nothing and is told: rc $rc, $out, $(cat "$scratch/err")"

echo "worktree: 31 cases ok"

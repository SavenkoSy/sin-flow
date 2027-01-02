#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$root/examples/merge.sh.example"
scratch=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export FAKE="$scratch/fake" ORIGIN="$scratch/origin.git"
app="$scratch/app"
cases=0
mkdir -p "$FAKE" "$scratch/stub"
fail() { echo "FAIL: $*" >&2; exit 1; }
cat > "$scratch/stub/gh" <<'STUB'
#!/usr/bin/env bash
q=""
for ((i = 1; i <= $#; i++)); do [ "${!i}" != -q ] || { i=$((i + 1)); q=${!i}; }; done
case "$1 $2" in
  "pr view") jq -r "$q" "$FAKE/pr.json" ;;
  "pr list") jq -r "$q" "$FAKE/based.json" ;;
  "pr checks") [ ! -f "$FAKE/late" ] || jq '.headRefOid = "1111111111111111111111111111111111111111"' "$FAKE/pr.json" > "$FAKE/t" && [ ! -f "$FAKE/t" ] || mv "$FAKE/t" "$FAKE/pr.json" ;;
  "pr merge")
    case "$*" in *"--match-head-commit $(jq -r .headRefOid "$FAKE/pr.json")"*) ;; *) echo "head branch was modified" >&2; exit 1 ;; esac
    jq '.state = "MERGED"' "$FAKE/pr.json" > "$FAKE/t" && mv "$FAKE/t" "$FAKE/pr.json" ;;
esac
STUB
chmod +x "$scratch/stub/gh"
export PATH="$scratch/stub:$PATH"

fresh() {
  rm -rf "$app" "$ORIGIN" "$FAKE" "$scratch/wt" "$scratch/mate"
  mkdir -p "$FAKE"
  git init -q --bare -b main "$ORIGIN"
  git init -q -b main "$app"
  git -C "$app" commit -q --allow-empty -m a
  git -C "$app" remote add origin "$ORIGIN"
  git -C "$app" branch feat
  git -C "$app" worktree add -q "$scratch/wt" feat
  git -C "$scratch/wt" commit -q --allow-empty -m b
  git -C "$app" push -q origin main feat 2>/dev/null
  echo '[]' > "$FAKE/based.json"
  jq -n --arg h "$(git -C "$app" rev-parse feat)" '{state: "OPEN", mergeStateStatus: "CLEAN", headRefOid: $h, headRefName: "feat", baseRefName: "main", isCrossRepository: false, mergeCommit: {oid: "feedface0011"}}' > "$FAKE/pr.json"
}
field() { jq "$1" "$FAKE/pr.json" > "$FAKE/t" && mv "$FAKE/t" "$FAKE/pr.json"; }
go() { rc=0; out=$(cd "$app" && bash "$script" 7 2>&1) || rc=$?; }
remote() { git -C "$ORIGIN" branch --list feat; }
local_one() { git -C "$app" branch --list feat; }
says() { case "$out" in *"$2"*) ;; *) fail "$1: want [$2] in [$out]" ;; esac; }
all_kept() { [ "$rc" = 0 ] || fail "$1: exit $rc [$out]"; says "$1" "$2"; [ -n "$(remote)" ] || fail "$1: the remote branch is gone"; [ -n "$(local_one)" ] && [ -d "$scratch/wt" ] || fail "$1: the local branch or its folder is gone"; cases=$((cases + 1)); }

fresh; go
[ "$rc" = 0 ] && [ -z "$(remote)$(local_one)" ] && [ ! -d "$scratch/wt" ] || fail "a merge: exit $rc [$out]"
says "a merge" feedfac
cases=$((cases + 1))

fresh; touch "$FAKE/late"; go
[ "$rc" = 1 ] && [ "$(jq -r .state "$FAKE/pr.json")" = OPEN ] || fail "a push during the checks was merged: $rc [$out]"
[ -n "$(remote)" ] && [ -d "$scratch/wt" ] || fail "a push during the checks: something is deleted"
cases=$((cases + 1))

fresh; field '.isCrossRepository = true'; go; all_kept "a fork" "branch kept: feat is in a fork"
fresh; echo '[{"number":3}]' > "$FAKE/based.json"; go; all_kept "a base of another PR" "branch kept: feat is the base of another PR"
fresh; echo 'not json' > "$FAKE/based.json"; go; all_kept "no answer about other PRs" "branch kept"

fresh; git clone -q "$ORIGIN" "$scratch/mate"; git -C "$scratch/mate" checkout -q feat; git -C "$scratch/mate" commit -q --allow-empty -m mate; git -C "$scratch/mate" push -q origin feat; go
says "a commit of a colleague" "remote branch kept: feat"
[ -n "$(remote)" ] || fail "the commit of a colleague is gone"
cases=$((cases + 1))

fresh; git -C "$scratch/wt" commit -q --allow-empty -m mine; go
says "a local commit" "local branch kept: feat has a commit that PR 7 does not have"
[ -n "$(local_one)" ] && [ -d "$scratch/wt" ] || fail "a local commit is gone"
cases=$((cases + 1))

ahead() {
  git -C "$app" reset -q --hard HEAD
  printf 'one\n' > "$app/$1"
  printf 'one\n' > "$app/other"
  git -C "$app" add -A
  git -C "$app" commit -q -m files
  git -C "$app" push -q origin main 2>/dev/null
  git clone -q "$ORIGIN" "$scratch/mate"
  printf 'two\n' > "$scratch/mate/$1"
  git -C "$scratch/mate" commit -q -am upstream
  git -C "$scratch/mate" push -q origin main 2>/dev/null
}
fresh; ahead notes; printf 'mine\n' > "$app/other"; go
[ "$rc" = 0 ] && [ "$(cat "$app/notes" "$app/other" | paste -sd ' ' -)" = "two mine" ] || fail "a local change in another file: exit $rc [$out]"
case "$out" in *"main not updated"*) fail "a local change in another file stops the update: [$out]" ;; esac
cases=$((cases + 1))

fresh; ahead notes; printf 'mine\n' > "$app/notes"; go
says "a local change in the same file" "main not updated: fast-forward to origin/main failed"
[ "$rc" = 0 ] && [ "$(cat "$app/notes")" = mine ] && [ -z "$(remote)" ] || fail "a local change in the same file: exit $rc [$out]"
cases=$((cases + 1))

echo "merge-example: $cases cases ok"

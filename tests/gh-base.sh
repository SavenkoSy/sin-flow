#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export FLOW_HOME="$scratch/flow" CALLS="$scratch/calls"
unset SIN_FLOW_GH_MODE SIN_FLOW_GH_REAL CLAUDE_CODE_REMOTE GH_REPO
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir -p "$scratch/bin" "$FLOW_HOME/profiles/demo"
cat > "$scratch/bin/gh" <<'STUB'
#!/usr/bin/env bash
[ "$1" = api ] || { printf '<%s>' "$@" > "$CALLS"; exit 0; }
printf '<%s>' "$@" > "$CALLS"
cat > /dev/null
echo '{"number":9,"html_url":"https://github.com/acme/demo/pull/9","user":{"login":"me"}}'
STUB
chmod +x "$scratch/bin/gh"
export PATH="$scratch/bin:$PATH"

profile() { printf -- '---\nkey: demo\nrepo.slug: acme/demo\n%s---\n%s' "$1" "${2:-}" > "$FLOW_HOME/profiles/demo/profile.md"; }

g() { git -C "$scratch/repo" "$@"; }
commit() { echo "$2" >> "$scratch/repo/$1"; g add "$1"; g commit -q -m "$1 $2"; }
publish() { g push -q origin "$1"; }

origin="$scratch/github.com/acme/demo.git"
git init -q --bare "$origin"
git init -q -b master "$scratch/repo"
g remote add origin "$origin"
commit app one
publish master
g remote set-head origin master
g checkout -q -b stage
commit feature a
commit feature b
picked=$(g rev-parse HEAD)
commit other c
publish stage
profile $'repo.base: stage\n'

pr() {
  rc=0
  rm -f "$CALLS"
  out=$(cd "$scratch/repo" && "$root/bin/sin-flow-gh" pr create "$@" 2>&1) || rc=$?
}
passes() {
  local name=$1
  shift
  pr "$@"
  cases=$((cases + 1))
  [ "$rc" -eq 0 ] && [ -s "$CALLS" ] || fail "$name: refused ($rc, $out)"
}
refuses() {
  local name=$1
  shift
  pr "$@"
  cases=$((cases + 1))
  [ "$rc" -eq 4 ] && [ ! -e "$CALLS" ] || fail "$name: not refused ($rc, $out)"
  case "$out" in *"merge it into stage first"*'--word "'*) ;; *) fail "$name: the text is [$out]" ;; esac
}
called() {
  cases=$((cases + 1))
  [ "$(cat "$CALLS")" = "$2" ] || fail "$1: want [$2], got [$(cat "$CALLS")]"
}

g checkout -q -b fix origin/master
commit fix x
refuses "a fix that is not on stage" --base master --title "Fix it"
refuses "the base in one word" --base=master --title "Fix it"
refuses "the short flag" -B master --title "Fix it"
refuses "the short flag in one word" -Bmaster --title "Fix it"
refuses "no base and the default branch is master" --title "Fix it"
refuses "the same repo by name" --repo acme/demo --base master --title "Fix it"
git clone -q "$origin" "$scratch/else" 2>/dev/null
refuses "another branch by name" --base master --head fix --title "Fix it"
g checkout -q stage
refuses "a head that is not checked out" --base master --head fix --title "Fix it"
refuses "a head with its owner" --base master -H acme:fix --title "Fix it"
g checkout -q fix
passes "his words" --base master --word "straight to production" --title "Fix it" --body "a b"
called "his words do not reach gh" "<pr><create><--base><master><--title><Fix it><--body><a b>"
passes "his words in one argument" --word="straight to production" --base master --title "Fix it"
called "the one argument does not reach gh" "<pr><create><--base><master><--title><Fix it>"
refuses "empty words" --base master --word "" --title "Fix it"
passes "a body that names the flag" --base stage --title "Fix it" --body "--base master"
passes "the base is stage" --base stage --title "Fix it"
called "the call is as it was" "<pr><create><--base><stage><--title><Fix it>"
passes "another base" --base release/1 --title "Fix it"
passes "another repo" --repo acme/other --base master --title "Fix it"

g checkout -q -b picks origin/master
g cherry-pick -x "$picked" >/dev/null 2>&1 || { echo resolved > "$scratch/repo/feature"; g add feature; g -c core.editor=true cherry-pick --continue >/dev/null; }
g log -1 --format=%B | grep -q "cherry picked from commit $picked" || fail "the fixture has no cherry-pick line"
passes "a pick after a conflict, by its line" --base master --title "Release"

g checkout -q -b picks-far origin/master
g commit -q --allow-empty -m "Fix

(cherry picked from commit $(g rev-parse fix))"
refuses "a pick of a commit that is not on stage" --base master --title "Release"
g commit -q --allow-empty -m "Fix

(cherry picked from commit 1111111111111111111111111111111111111111)"
refuses "a pick of an unknown commit" --base master --title "Release"

g checkout -q -b same-patch origin/master
g cherry-pick stage >/dev/null
passes "a pick with the same patch and no line" --base master --title "Release"

g checkout -q -b release origin/stage
passes "a branch from stage" --base master --title "Release"
commit own new
refuses "a branch from stage with a new commit of its own" --base master --title "Release"
case "$out" in *'"own new" is not on origin/stage'*) ;; *) fail "the refusal does not name the commit: $out" ;; esac

g checkout -q -b picks-two origin/master
g cherry-pick stage~2 >/dev/null
g cherry-pick stage >/dev/null
passes "a release branch with two picks" --base master --title "Release"
commit hot fix
refuses "two picks and a commit that is not on stage" --base master --title "Release"
g checkout -q -b picks-and-more picks
commit hot fix
refuses "a pick by its line and a commit that is not on stage" --base master --title "Release"
g checkout -q -b pick-chain picks
g commit -q --amend -m "Feature

(cherry picked from commit $(g rev-parse fix))
(cherry picked from commit $picked)"
passes "a pick of a pick" --base master --title "Release"
passes "stage itself" --base master --head stage --title "Release"

g checkout -q -b squashed origin/master
g merge -q --squash stage >/dev/null
g commit -q -m "Release"
passes "one commit with the tree of stage" --base master --title "Release"

git -C "$scratch/else" checkout -q stage
echo late >> "$scratch/else/late"
git -C "$scratch/else" add late
git -C "$scratch/else" commit -q -m late
git -C "$scratch/else" push -q origin stage
g checkout -q -b late-pick origin/master
g fetch -q "$scratch/else" stage
g cherry-pick FETCH_HEAD >/dev/null
passes "stage moved on GitHub after the last fetch" --base master --title "Release"

g push -q origin stage:master
passes "an old local stage" --base master --head stage --title "Release"
g checkout -q stage
commit feature local
g checkout -q fix
passes "a local stage with a commit that GitHub does not have" --base master --head stage --title "Release"

g checkout -q fix
profile "" $'\n## Inferred\nbase: stage (gh repo view); last 20 merged PRs by base: stage 20.\n'
refuses "the base of the Inferred section" --base master --title "Fix it"
profile $'repo.base: develop\n'
passes "a profile with another base" --base master --title "Fix it"
profile $'repo.base: master\n' $'\n## Inferred\nbase: stage\n'
passes "a profile with the base master" --base master --title "Fix it"
rm -rf "$FLOW_HOME/profiles/demo"
passes "no profile" --base master --title "Fix it"
called "no profile: the call is as it was" "<pr><create><--base><master><--title><Fix it>"

mkdir -p "$FLOW_HOME/profiles/demo"
profile $'repo.base: stage\n'
export CLAUDE_CODE_REMOTE=true
refuses "a cloud session" --base master --title "Fix it" --body b
passes "his words in a cloud session" --base master --word "straight to production" --title "Fix it" --body b
unset CLAUDE_CODE_REMOTE
g remote set-url origin "$scratch/gone/github.com/acme/demo.git"
g update-ref -d refs/remotes/origin/stage
refuses "a stage that cannot be read" --base master --title "Fix it"

echo "ok: $cases cases"

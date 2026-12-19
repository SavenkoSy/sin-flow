#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$root/bin:$PATH"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

fail() { echo "FAIL: $*" >&2; exit 1; }

repo="$scratch/repo"
work="$scratch/work"
mkdir -p "$work"
git init -q -b main "$repo"
cd "$repo"
mkdir -p docs/api
printf 'one\ntwo\n' > docs/api/spec.json
printf 'code\n' > app.rb
git add -A
git commit -qm base

: > docs/api/spec.json
printf 'code\nmine\n' > app.rb
out=$(sin-flow-restore "$work" docs/api/spec.json)
[ "$out" = "restored docs/api/spec.json · copy $work/restored/docs__api__spec.json.1" ] || fail "case 1: the line of a restore: $out"
[ "$(cat docs/api/spec.json)" = $'one\ntwo' ] || fail "case 2: the file has the HEAD text"
[ -e "$work/restored/docs__api__spec.json.1" ] && [ ! -s "$work/restored/docs__api__spec.json.1" ] || fail "case 3: the copy holds the text before the restore"
[ "$(cat app.rb)" = $'code\nmine' ] || fail "case 4: a file that the call did not name stays"

out=$(sin-flow-restore "$work" docs/api/spec.json)
[ "$out" = "same docs/api/spec.json" ] || fail "case 5: a file with no change: $out"
[ ! -e "$work/restored/docs__api__spec.json.2" ] || fail "case 6: no copy for a file with no change"

printf 'x\n' > docs/api/spec.json
sin-flow-restore "$work" docs/api/spec.json >/dev/null
[ "$(cat "$work/restored/docs__api__spec.json.2")" = x ] || fail "case 7: a second restore keeps a second copy"

rm docs/api/spec.json
out=$(sin-flow-restore "$work" docs/api/spec.json)
[ "$out" = "restored docs/api/spec.json · copy -" ] || fail "case 8: a deleted file: $out"
[ -f docs/api/spec.json ] || fail "case 9: the deleted file is back"

printf 'new\n' > new.rb
printf 'y\n' > docs/api/spec.json
got=0
sin-flow-restore "$work" docs/api/spec.json new.rb >/dev/null 2>&1 || got=$?
[ "$got" = 2 ] || fail "case 10: a file that HEAD does not have: exit $got"
[ "$(cat docs/api/spec.json)" = y ] || fail "case 11: no file changes when one path is wrong"

for bad in /etc/hosts ../x a/../../x; do
  got=0
  sin-flow-restore "$work" "$bad" >/dev/null 2>&1 || got=$?
  [ "$got" = 2 ] || fail "case 12: a path outside the checkout: $bad exit $got"
done

got=0
sin-flow-restore "$scratch/none" app.rb >/dev/null 2>&1 || got=$?
[ "$got" = 2 ] || fail "case 13: no work folder: exit $got"
[ "$(cat app.rb)" = $'code\nmine' ] || fail "case 14: the file stays without a work folder"

got=0
printf 'z\n' > app.rb
sin-flow-restore "$repo" app.rb >/dev/null 2>&1 || got=$?
[ "$got" = 2 ] || fail "case 15: the checkout as the work folder: exit $got"
[ ! -e "$repo/restored" ] && [ "$(cat app.rb)" = z ] || fail "case 16: no restored folder and no change in the checkout"

mkdir -p "$repo/tmp/work"
got=0
sin-flow-restore "$repo/tmp/work" app.rb >/dev/null 2>&1 || got=$?
[ "$got" = 2 ] || fail "case 17: a folder below the checkout as the work folder: exit $got"
[ ! -e "$repo/tmp/work/restored" ] && [ "$(cat app.rb)" = z ] || fail "case 18: no restored folder and no change below the checkout"

echo "ok: 18 cases"

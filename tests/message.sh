#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

check() {
  local name=$1 want=$2 text=$3 out rc=0
  cases=$((cases + 1))
  printf '%b' "$text" > "$scratch/m.md"
  out=$(bash "$root/bin/sin-flow-message" "$scratch/m.md") || rc=$?
  if [ -z "$want" ]; then
    [ "$rc" = 0 ] || fail "$name: want ok, got [$out]"
  else
    [ "$rc" = 1 ] && grep -qF -- "$want" <<<"$out" || fail "$name: want [$want], got $rc [$out]"
  fi
}

check "plain words pass" "" 'GH-12 · https://github.com/o/r/pull/34\n\nThe list now shows each home one time.\n'
check "a screenshot path passes" "" 'GH-12\n/Users/a/work/list_page_390.png the list\n'
check "a hash inside a link passes" "" 'See https://github.com/o/r/commit/ab12cd34ef56\n'
check "a markdown name passes" "" 'CLAUDE.md is shorter.\n'
check "a file and a line" "file and line: app/a.rb:12" 'Fixed app/a.rb:12.\n'
check "a code file" "code file: src/list.tsx" 'Changed src/list.tsx.\n'
check "a commit" "commit: ab12cd34e" 'Merged as ab12cd34e.\n'
check "a finding code" "finding code: K3" 'K3 stays open.\n'
check "a column name" "code name: list_price" 'The list_price is right now.\n'
check "sixteen lines" "lines: 16 of 15" "$(printf 'line\\n%.0s' $(seq 1 16))"

rc=0
bash "$root/bin/sin-flow-message" "$scratch/none.md" 2>/dev/null || rc=$?
[ "$rc" = 2 ] || fail "no file: want 2, got $rc"

echo "ok: $((cases + 1)) cases"

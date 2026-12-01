#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

printf '%s\n' '| # | date | flow | idea | source | status |' '|---|---|---|---|---|---|' \
  '| 2190 | 2026-11-30 | exec | open | a | b |' '| 2026-11-30 | review | open | c | d | e |' \
  '' '| 2026-12-01 | exec | open | f | g | h |' > "$dir/inbox.md"
printf '%s\n' '| 2195 | 2026-11-29 | ingest | applied | i | j |' > "$dir/inbox-archive.md"

out=$(bash "$root/skills/learning/scripts/inbox-number.sh" "$dir")
[ "$out" = $'2196\tinbox.md:4\n2197\tinbox.md:6' ] || fail "printed [$out]"
[ "$(sed -n 4p "$dir/inbox.md")" = '| 2196 | 2026-11-30 | review | open | c | d | e |' ] || fail "row 4: $(sed -n 4p "$dir/inbox.md")"
[ "$(sed -n 6p "$dir/inbox.md")" = '| 2197 | 2026-12-01 | exec | open | f | g | h |' ] || fail "row 6"
[ "$(sed -n 3p "$dir/inbox.md")" = '| 2190 | 2026-11-30 | exec | open | a | b |' ] || fail "numbered row changed"
[ -z "$(bash "$root/skills/learning/scripts/inbox-number.sh" "$dir")" ] || fail "second run numbered again"
empty=$(mktemp -d)
printf '%s\n' '| # | date | flow | idea | source | status |' '| 2026-12-01 | exec | open | k | l | m |' > "$empty/inbox.md"
out=$(bash "$root/skills/learning/scripts/inbox-number.sh" "$empty")
rm -rf "$empty"
[ "$out" = $'1\tinbox.md:2' ] || fail "no archive, no number: printed [$out]"
echo "ok: 6 cases"

#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

export FLOW_LEARNING_DIR="$scratch/learning"
mkdir -p "$FLOW_LEARNING_DIR"
inbox="$FLOW_LEARNING_DIR/inbox.md"
cat > "$inbox" <<'EOF'
| # | date | stage | idea | source | status |
|---|---|---|---|---|---|
| 7 | 2026-01-01 | exec | open | gate failed | profile |
| 8 | 2026-01-01 | open | plan | probe denied | rule |
| 9 | 2026-01-01 | ingest | seed fence | exits.md | open |
| 10 | 2026-01-01 | review | done twice | x | declined 2026-01-02 |
EOF
printf '| 12 | 2025-12-01 | exec | old | x | applied |\n' > "$FLOW_LEARNING_DIR/inbox-archive.md"

out=$("$root/bin/sin-flow-inbox" add qa $'gh failed | exit 1\nretried' 'bin/x:3')
[ "$out" = "inbox #13" ] || fail "case 1: the number follows the highest in inbox and archive: $out"
[ "$(tail -1 "$inbox")" = "| 13 | $(date +%F) | qa | gh failed / exit 1 retried | bin/x:3 | open |" ] || fail "case 2: one row in the header order: $(tail -1 "$inbox")"
"$root/bin/sin-flow-inbox" add exec 'no source' >/dev/null
[ "$(tail -1 "$inbox" | cut -d'|' -f6)" = " - " ] || fail "case 3: no source gives -"

open=$("$root/bin/sin-flow-inbox" open)
[ "$(cut -f1,2 <<<"$open" | tr '\t\n' ': ')" = "7:exec 8:plan 9:ingest 13:qa 14:exec " ] || fail "case 4: each open row with its stage, in every legacy order: $open"
[ "$(awk -F'\t' '$1 == 8 { print $3 }' <<<"$open")" = "probe denied | rule" ] || fail "case 5: the text holds no stage and no status"
[ "$("$root/bin/sin-flow-inbox" open exec | cut -f1 | tr '\n' ' ')" = "7 14 " ] || fail "case 6: open <stage> filters"

for i in 1 2 3 4 5; do "$root/bin/sin-flow-inbox" add sync "row $i" >/dev/null & done
wait
[ "$(grep -cE '^\| (15|16|17|18|19) \|' "$inbox")" = 5 ] || fail "case 7: five writers at once get five numbers"
[ ! -d "$FLOW_LEARNING_DIR/.inbox.lock" ] || fail "case 8: the lock is gone"

rc=0; "$root/bin/sin-flow-inbox" add exec >/dev/null 2>&1 || rc=$?
[ "$rc" = 2 ] || fail "case 9: a row with no text is refused"

echo "ok: 9 cases"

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

export FLOW_LEARNING_DIR="$dir/own" FLOW_RUNS_LOG="$dir/runs.tsv" HOME="$dir/home"
mkdir -p "$FLOW_LEARNING_DIR" "$HOME"
own="$FLOW_LEARNING_DIR/owner-inbox.md"
row() { printf '| %s | %s | complaint | 2026-01-01 | %s | %s | - | - | %s |\n' "$1" "$2" "$3" "$4" "$5"; }
state() { "$root/bin/sin-flow-inbox" pains | awk -F'\t' -v id="$1" '$1 == id { print $5 }'; }
long_ago=2026-01-05
today=$(date -u +%F)
{
  printf '| # | pain | kind | date | stage | words | context | done | status |\n|---|---|---|---|---|---|---|---|---|\n'
  row O-1 tabs-stay coordinator '[bbbbbbbb 2026-01-01 09:00:00] "tabs stay"' "tried $long_ago, returned 1"
  row O-2 slow-gate exec '"why is the gate slow … it takes the whole long evening"' "tried $long_ago"
  row O-3 new-one coordinator '"x"' "tried $today"
  row O-4 still-open coordinator '"y"' open
} > "$own"
printf 'date\tstage\tsession_id\n' > "$FLOW_RUNS_LOG"
for i in 1 2 3 4 5; do printf '2026-01-1%s\tcoordinator\ts%s\n' "$i" "$i"; done >> "$FLOW_RUNS_LOG"
for i in 1 2 3 4; do printf '2026-01-1%s\texec\te%s\n' "$i" "$i"; done >> "$FLOW_RUNS_LOG"
printf '2026-01-14\texec\te4\n2026-01-01\texec\te0\n' >> "$FLOW_RUNS_LOG"

run="$FLOW_LEARNING_DIR/2026-01-10/run"
mkdir -p "$run"
log="$dir/bbbbbbbb.jsonl"
said() { jq -nc --arg t "$1" --arg x "$2" '{type: "user", timestamp: $t, uuid: $t, origin: {kind: "human"}, promptSource: "typed", message: {role: "user", content: $x}}'; }
{ said 2026-01-01T09:00:00.000Z 'tabs stay'; said 2026-01-02T09:00:00.000Z 'look, it takes the whole long evening!'; said 2026-01-03T09:00:00.000Z 'nobody wrote this down'; } > "$log"
printf 'stage\trepo\tn\tsid8\tuser_turns\ttranscript\ncoordinator\tacme\t1\tbbbbbbbb\t3\t%s\nexec\tacme\t2\tcccccccc\t2\tno\n' "$log" > "$run/sessions.tsv"
out=$("$root/bin/sin-flow-inbox" lines "$run")
[ "$out" = $'coordinator\t3 lines\t1 with no row' ] || fail "lines: $out"
[ "$(cut -f5 "$run/owner-lines.tsv" | tr '\n' ' ')" = "row O-1 O-2 - " ] || fail "a line is matched by its time or by its words: $(cat "$run/owner-lines.tsv")"
turns=$(bash "$root/skills/learning/scripts/turns.sh" "$run" coordinator)
grep -q '^01-01 09:00 USER \[O-1\]: tabs stay$' <<<"$turns" || fail "turns name the row: $turns"
grep -q '^01-03 09:00 USER \[no row\]: nobody wrote this down$' <<<"$turns" || fail "turns name a line with no row: $turns"

"$root/bin/sin-flow-inbox" settle >/dev/null
[ "$(state O-1)" = "tried $long_ago, returned 1" ] || fail "one learning run closes nothing: $(state O-1)"
mkdir -p "$FLOW_LEARNING_DIR/2026-01-20-2/run"
cp "$run/sessions.tsv" "$FLOW_LEARNING_DIR/2026-01-20-2/run/"
out=$("$root/bin/sin-flow-inbox" settle)
[ "$(state O-1)" = "closed $today, returned 1" ] || fail "2 runs, 14 days and 5 sessions close the row: $out"
[ "$(state O-2)" = "tried $long_ago" ] || fail "4 sessions of the stage close nothing: $out"
[ "$(state O-3)/$(state O-4)" = "tried $today/open" ] || fail "a new repair and an open row stay: $out"
grep -q '^came back after a repair: 0 of 3 pains (0 %)$' <<<"$out" || fail "the share: $out"
sed -i.bak 's/| - | closed/| came back 2026-02-02 10:00:00 | closed/' "$own"
"$root/bin/sin-flow-inbox" settle | grep -q '^came back after a repair: 1 of 3 pains (33 %)$' || fail "a return counts"
echo "ok: 16 cases"

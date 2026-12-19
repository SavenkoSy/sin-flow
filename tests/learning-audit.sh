#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$root/skills/learning/scripts/audit-due.sh"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export FLOW_HOME="$scratch/home" FLOW_LEARNING_DIR="$scratch/ld"
unset $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

mkdir -p "$scratch/run"
{
  printf 'date\trepo\tstage\tn\tsession_id\taccount\tmodel\tstart\n'
  printf '2026-12-18\tr\tplan\t1\ts1\ta\tclaude-opus-5-5\tx\n'
  printf '2026-12-18\tr\texec\t1\ts2\ta\tclaude-sonnet-5-5\tx\n'
  printf '2026-12-18\tr\tingest\t1\ts3\ta\t?\tx\n'
  printf '2026-12-18\tr\texec\t2\ts4\ta\tclaude-opus-5-5\tx\n'
} > "$scratch/run/rows.tsv"

expect_eq "every new model is due once" "claude-opus-5-5 claude-sonnet-5-5" "$(bash "$script" "$scratch/run" | tr '\n' ' ' | sed 's/ $//')"

bash "$script" done claude-opus-5-5
expect_eq "done writes the ledger" "$(printf 'date\tmodel\n%s\tclaude-opus-5-5' "$(date +%F)")" "$(cat "$scratch/ld/prompt-audit.tsv")"
expect_eq "an audited model is not due" "claude-sonnet-5-5" "$(bash "$script" "$scratch/run")"

bash "$script" done claude-sonnet-5-5
expect_eq "nothing is due after both" "" "$(bash "$script" "$scratch/run")"

rc=0
bash "$script" 2>/dev/null || rc=$?
expect_eq "no argument is a usage error" 2 "$rc"
rc=0
bash "$script" "$scratch/none" 2>/dev/null || rc=$?
expect_eq "a run dir with no rows is a usage error" 2 "$rc"

echo "learning-audit: $cases cases ok"

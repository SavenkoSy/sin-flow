#!/usr/bin/env bash
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
ledger="$("$here/learning-dir.sh")/prompt-audit.tsv"

usage() {
  echo "usage: audit-due.sh <run dir> | audit-due.sh done <model>" >&2
  exit 2
}

case "${1:-}" in
  '') usage ;;
  done)
    [ $# -eq 2 ] || usage
    mkdir -p "$(dirname "$ledger")"
    [ -f "$ledger" ] || printf 'date\tmodel\n' > "$ledger"
    printf '%s\t%s\n' "$(date +%F)" "$2" >> "$ledger"
    ;;
  *)
    [ $# -eq 1 ] && [ -f "$1/rows.tsv" ] || usage
    known=/dev/null
    [ -f "$ledger" ] && known=$ledger
    awk -F'\t' '
      FILENAME == ARGV[1] { if (FNR > 1) seen[$2] = 1; next }
      FNR == 1 { for (i = 1; i <= NF; i++) col[$i] = i; next }
      { m = $col["model"] }
      m ~ /^claude-/ && !seen[m]++ { print m }
    ' "$known" "$1/rows.tsv"
    ;;
esac

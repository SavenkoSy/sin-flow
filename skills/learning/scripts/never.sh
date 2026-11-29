#!/usr/bin/env bash
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
PATH="$here/../../../bin:$PATH"
[ $# -eq 1 ] || { echo "usage: never.sh <key>" >&2; exit 2; }
dir=$(sin-flow-profile "$1" dir) || exit 2
sin-flow-profile "$1" section Never | awk -v checks="$dir/checks.tsv" '
  function flush() { if (line != "") print line "\tenforced: " (line in rule ? rule[line] : "none"); line = "" }
  BEGIN { while ((getline row < checks) > 0) { split(row, cell, "\t"); rule[cell[1]] = cell[2] } }
  /^## / || /^[[:space:]]*$/ { flush(); next }
  /^- / { flush(); line = substr($0, 3); next }
  { sub(/^[[:space:]]+/, ""); line = (line == "" ? $0 : line " " $0) }
  END { flush() }'

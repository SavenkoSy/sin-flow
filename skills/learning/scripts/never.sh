#!/usr/bin/env bash
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
PATH="$here/../../../bin:$PATH"
[ $# -eq 1 ] || { echo "usage: never.sh <key>" >&2; exit 2; }
dir=$(sin-flow-profile "$1" dir) || exit 2
sin-flow-profile "$1" section Never | awk -v checks="$dir/checks.tsv" -v guards=<(sin-flow-profile "$1" guards) '
  function flush(   ids, i, by) {
    if (line == "") return
    for (i = 1; i <= count; i++) if (index(line, prefix[i]) == 1) ids = ids (ids == "" ? "guard:" : ",") id[i]
    by = (line in rule ? rule[line] : "")
    if (ids != "") by = by (by == "" ? "" : ",") ids
    print line "\tenforced: " (by == "" ? "none" : by)
    line = ""
  }
  BEGIN {
    while ((getline row < checks) > 0) { split(row, cell, "\t"); rule[cell[1]] = cell[2] }
    while ((getline row < guards) > 0) { split(row, cell, "\t"); if (cell[5] != "-" && cell[5] != "") { id[++count] = cell[1]; prefix[count] = cell[5] } }
  }
  /^## / || /^[[:space:]]*$/ { flush(); next }
  /^- / { flush(); line = substr($0, 3); next }
  { sub(/^[[:space:]]+/, ""); line = (line == "" ? $0 : line " " $0) }
  END { flush() }'

#!/usr/bin/env bash
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
PATH="$here/../../../bin:$PATH"
[ $# -eq 1 ] && [ -d "$1" ] || { echo "usage: findings.sh <out dir of scorecard.sh>" >&2; exit 2; }
out=$(cd "$1" && pwd)
home="${FLOW_HOME:-$HOME/.claude/sin-flow}"
repeat=$(sin-flow-profile user check_repeat 2>/dev/null)
case "$repeat" in ''|*[!0-9]*) repeat=0 ;; esac
reviews=$(sin-flow-profile user reviews_dir 2>/dev/null)
case "$reviews" in "~"/*) reviews="$HOME/${reviews#\~/}" ;; esac

printf 'repo\treview\tsha8\tk\tseverity\tkind\tfile\tline\tclaim\n' > "$out/findings.tsv"
for verdict in "$reviews"/*.findings/verdict.md; do
  [ -f "$verdict" ] || continue
  dir=$(dirname "$verdict")
  name=$(basename "$dir" .findings)
  repo='?'; review=$name; prefix=$name
  while [ "$prefix" != "${prefix%-*}" ]; do
    prefix=${prefix%-*}
    if [ -d "$home/profiles/$prefix" ]; then repo=$prefix; review=${name#"$prefix"-}; break; fi
  done
  sha8=-
  case "$review" in
    *-[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) sha8=${review##*-}; review=${review%-*} ;;
  esac
  awk -F' [|] ' -v OFS='\t' -v dir="$dir" -v lead="$repo	$review	$sha8" '
    function kind_of(ref,   part, f, row, cell, n, tag) {
      tag = "-"
      if (split(ref, part, "/") != 2) return tag
      f = dir "/" part[1] ".md"
      while ((getline row < f) > 0) {
        if (index(row, part[2] " | ") != 1) continue
        n = split(row, cell, / [|] /)
        if (n >= 3 && match(cell[3], /^\[[^]]+\]/)) tag = substr(cell[3], 2, RLENGTH - 2)
        break
      }
      close(f)
      return tag
    }
    function flush(   file, line) {
      if (!keep) return
      file = loc; line = "-"
      if (match(loc, /:[0-9]+$/)) { file = substr(loc, 1, RSTART - 1); line = substr(loc, RSTART + 1) }
      print lead, k, severity, kind, file, line, claim
      keep = 0
    }
    /^K[0-9]+ [|] / {
      flush()
      if ($3 != "reproduces") next
      keep = 1; k = $1; severity = $2; loc = $4; kind = "-"; claim = $5
      for (i = 6; i <= NF; i++) claim = claim " | " $i
      gsub(/\t/, " ", claim)
      next
    }
    /^(R[0-9]+ [|] |BLOCKING:)/ { flush() }
    keep && /^  from: / { ref = $0; sub(/^  from: */, "", ref); sub(/[ ,].*$/, "", ref); kind = kind_of(ref); flush() }
    END { flush() }
  ' "$verdict" >> "$out/findings.tsv"
done

awk -F'\t' -v OFS='\t' '
  NR == 1 { next }
  { g = $1 OFS $6; if (!(g in rows)) order[++n] = g; rows[g]++; if (!seen[g, $2]++) prs[g]++ }
  END { print "repo", "kind", "prs", "rows"; for (i = 1; i <= n; i++) print order[i], prs[order[i]], rows[order[i]] }
' "$out/findings.tsv" > "$out/kinds.tsv"
awk -F'\t' -v repeat="$repeat" 'NR > 1 && repeat > 0 && $2 != "-" && $3 >= repeat' "$out/kinds.tsv"

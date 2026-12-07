#!/usr/bin/env bash
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
PATH="$here/../../../bin:$PATH"

usage() {
  echo "usage: findings.sh <out dir of scorecard.sh> | findings.sh ingest <out dir> <repo> <reply file> | findings.sh patterns | findings.sh proposed <repo> <slug> | findings.sh import <rows.tsv> <patterns.tsv>" >&2
  exit 2
}

home="${FLOW_HOME:-$HOME/.claude/sin-flow}"
repeat=$(sin-flow-profile user check_repeat 2>/dev/null)
case "$repeat" in ''|*[!0-9]*) repeat=0 ;; esac
memory=$("$here/learning-dir.sh")
rows="$memory/pattern-rows.tsv"
slugs="$memory/patterns.tsv"
day=$(date +%F)

open_memory() {
  mkdir -p "$memory"
  [ -f "$rows" ] || printf 'repo\tslug\tticket\treview_file\tk\tkind\tfile_line\tclaim\n' > "$rows"
  [ -f "$slugs" ] || printf 'repo\tslug\tdescription\tcheck_kind\tfirst_seen\tproposed\n' > "$slugs"
}

ingest() {
  [ -f "$1/patterns/$2.new.tsv" ] && [ -f "$3" ] || usage
  open_memory
  awk -F'\t' -v OFS='\t' -v repo="$2" -v day="$day" -v rows="$rows" -v slugs="$slugs" '
    FNR == 1 { file++ }
    file == 1 { if ($1 == repo) known[$2] = 1; next }
    file == 2 { held[$4, $5] = 1; next }
    file == 3 { if (FNR > 1 && !held[$1, $2]) { work[$1, $2] = $3 OFS $1 OFS $2 OFS $4 OFS $5 OFS $6; open++ } next }
    { n = split($0, cell, / *[|] */) }
    file == 4 && cell[1] == "SLUG" && !(cell[2] in known) {
      if (cell[2] !~ /^[a-z0-9][a-z0-9-]*$/ || cell[3] !~ /^(lint|script|structure|judgement)$/ || n < 4) { print "not a slug row: " $0 > "/dev/stderr"; bad = 1; next }
      text = cell[4]; for (i = 5; i <= n; i++) text = text " | " cell[i]
      print repo, cell[2], text, cell[3], day, "-" >> slugs
      known[cell[2]] = 1
    }
    file == 5 && cell[1] == "ROW" && ((cell[2], cell[3]) in work) {
      if (cell[4] != "-" && !(cell[4] in known)) { print "no such slug: " $0 > "/dev/stderr"; next }
      print repo, cell[4], work[cell[2], cell[3]] >> rows
      delete work[cell[2], cell[3]]
      open--
    }
    END { if (open > 0) { print open " findings of " repo " have no row in the reply" > "/dev/stderr"; bad = 1 } exit bad }
  ' "$slugs" "$rows" "$1/patterns/$2.new.tsv" "$3" "$3"
}

patterns() {
  [ "$repeat" -gt 0 ] && [ -f "$rows" ] && [ -f "$slugs" ] || return 0
  awk -F'\t' -v OFS='\t' -v repeat="$repeat" '
    FILENAME == ARGV[1] { if (FNR > 1) { g = $1 OFS $2; if (!(g in kind)) order[++n] = g; kind[g] = $4; text[g] = $3; proposed[g] = $6 } next }
    FNR > 1 && $2 != "-" { g = $1 OFS $2; found[g]++; if (!seen[g, $3]++) tickets[g]++ }
    END { for (i = 1; i <= n; i++) { g = order[i]; if (tickets[g] >= repeat && proposed[g] == "-") print g, tickets[g], found[g], kind[g], text[g] } }
  ' "$slugs" "$rows" | while IFS=$'\t' read -r repo slug rest; do
    checks="$(sin-flow-profile "$repo" dir 2>/dev/null < /dev/null)/checks.tsv"
    [ -f "$checks" ] && awk -F'\t' -v slug="$slug" '$2 == slug || $2 == "script:" slug || $2 == "structure:" slug { found = 1 } END { exit !found }' "$checks" && continue
    printf '%s\t%s\t%s\n' "$repo" "$slug" "$rest"
  done
}

proposed() {
  [ -f "$slugs" ] || usage
  awk -F'\t' -v OFS='\t' -v repo="$1" -v slug="$2" -v day="$day" '$1 == repo && $2 == slug { $6 = day } { print }' "$slugs" > "$slugs.new" && mv "$slugs.new" "$slugs"
}

import() {
  [ -f "$1" ] && [ -f "$2" ] || usage
  open_memory
  awk -F'\t' -v OFS='\t' -v day="$day" -v rows="$rows" -v slugs="$slugs" '
    FNR == 1 { file++ }
    file == 1 { held[$4, $5] = 1; next }
    file == 2 { known[$1, $2] = 1; next }
    FNR == 1 { next }
    file == 3 { if (!held[$4, $5]++) { if ($2 == "one-off") $2 = "-"; print >> rows } next }
    $2 == "one-off" || known[$1, $2]++ { next }
    {
      kind = "judgement"
      if ($6 ~ /rule|cop|lint/) kind = "lint"
      if ($6 ~ /grep|script/) kind = "script"
      if ($6 ~ /type|structure/) kind = "structure"
      print $1, $2, $8, kind, day, "-" >> slugs
    }
  ' "$rows" "$slugs" "$1" "$2"
}

case "${1:-}" in
  ingest) [ $# -eq 4 ] || usage; ingest "$2" "$3" "$4"; exit ;;
  patterns) patterns; exit ;;
  proposed) [ $# -eq 3 ] || usage; proposed "$2" "$3"; exit ;;
  import) [ $# -eq 3 ] || usage; import "$2" "$3"; exit ;;
esac

[ $# -eq 1 ] && [ -d "$1" ] || usage
out=$(cd "$1" && pwd)
reviews=$(sin-flow-profile user reviews_dir 2>/dev/null)
case "$reviews" in "~"/*) reviews="$HOME/${reviews#\~/}" ;; esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
: > "$tmp/all"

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
  ticket=$review
  [[ $ticket =~ ^(.+)-final-review(-[0-9]+)?$ ]] && ticket=${BASH_REMATCH[1]}
  issue=$({ printf '%s\n' "$ticket"; head -1 "$reviews/$name.md" 2>/dev/null; } | grep -oiE '(^|[^a-z0-9])gh-[0-9]+' | head -1 | grep -oiE 'gh-[0-9]+' | tr 'GH' 'gh')
  [ -n "$issue" ] && ticket=$issue
  case "$ticket" in *[!0-9]*) ;; *) ticket="pr-$ticket" ;; esac
  awk -F' [|] ' -v OFS='\t' -v dir="$dir" -v lead="$repo	$review	$sha8" -v all="$tmp/all" -v memory="$repo	$ticket	$name" '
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
      print memory, k, kind, loc, claim >> all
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

[ "$repeat" -gt 0 ] || exit 0
open_memory
rm -rf "$out/patterns"
mkdir -p "$out/patterns"
awk -F'\t' -v OFS='\t' -v dir="$out/patterns" '
  FILENAME == ARGV[1] { held[$4, $5] = 1; next }
  FILENAME == ARGV[2] { if (FNR > 1) known[$1] = known[$1] $2 OFS $4 OFS $3 "\n"; next }
  held[$3, $4] { next }
  !($1 in new) { order[++n] = $1; print "review_file", "k", "ticket", "kind", "file_line", "claim" > (dir "/" $1 ".new.tsv") }
  { new[$1]++; print $3, $4, $2, $5, $6, $7 > (dir "/" $1 ".new.tsv") }
  END {
    for (i = 1; i <= n; i++) {
      printf "slug\tcheck_kind\tdescription\n%s", known[order[i]] > (dir "/" order[i] ".slugs.tsv")
      print order[i], new[order[i]]
    }
  }
' "$rows" "$slugs" "$tmp/all"

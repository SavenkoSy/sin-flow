#!/usr/bin/env bash
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
PATH="$here/../../../bin:$PATH"
misses=""
[ "${1:-}" != --misses ] || { misses=1; shift; }
[ $# -eq 1 ] && [ -f "$1/sessions.tsv" ] || { echo "usage: outcome.sh [--misses] <out dir of scorecard.sh>" >&2; exit 2; }
out=$(cd "$1" && pwd)
days=$(sin-flow-profile user outcome_days 2>/dev/null)
case "$days" in ''|*[!0-9]*) days=0 ;; esac
if [ -n "$misses" ]; then
  [ "$days" -gt 0 ] && [ -f "$out/outcome-new.tsv" ] || exit 0
  while IFS=$'\t' read -r pr repo commits; do
    slug=${pr#*://*/}
    slug=${slug%/pull/*}
    for sha in ${commits//,/ }; do
      files=$(gh api "repos/$slug/commits/$sha" 2>/dev/null </dev/null | jq -r '[.files[]?.filename] | join(",")')
      printf '%s\t%s\t%s\t%s\n' "$repo" "${pr##*/}" "$sha" "${files:--}"
    done
  done < <(awk -F'\t' -v OFS='\t' 'NR > 1 && $5 == "yes" && $7 == "no" { print $1, $2, $6 }' "$out/outcome-new.tsv")
  exit 0
fi
[ "$days" -gt 0 ] || { echo "outcome off"; exit 0; }
home="${FLOW_HOME:-$HOME/.claude/sin-flow}"
ld=$("$here/learning-dir.sh")
mkdir -p "$ld"
prs="$ld/prs.tsv"
card="$ld/outcome.tsv"
new="$out/outcome-new.tsv"
header='pr	repo	merged_at	days	corrected	commits	qa_found'
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
[ -f "$prs" ] || printf 'pr\trepo\tfirst_seen\n' > "$prs"
[ -f "$card" ] || printf '%s\n' "$header" > "$card"

awk -F'\t' -v OFS='\t' -v day="$(date +%F)" '
  FILENAME == ARGV[1] { seen[$1] = 1; next }
  FNR == 1 { for (i = 1; i <= NF; i++) col[$i] = i; next }
  $col["pr"] != "none" && !seen[$col["pr"]]++ { print $col["pr"], $col["repo"], day }
' "$prs" "$out/sessions.tsv" > "$tmp/seen"
cat "$tmp/seen" >> "$prs"

blame='query($owner: String!, $name: String!, $oid: GitObjectID!, $path: String!) { repository(owner: $owner, name: $name) { object(oid: $oid) { ... on Commit { blame(path: $path) { ranges { startingLine endingLine commit { oid } } } } } } }'
now=$(date -u +%s)
awk -F'\t' 'FILENAME == ARGV[1] { done[$1] = 1; next } FNR > 1 && !($1 in done)' "$card" "$prs" > "$tmp/open"

while IFS=$'\t' read -r pr repo first_seen; do
  view=$(gh pr view "$pr" --json state,mergedAt,mergeCommit,commits,files,baseRefName 2>/dev/null </dev/null) || continue
  IFS=$'\t' read -r state merged base close_s close_at < <(jq -r --argjson d "$days" '
    ((.mergedAt // "1970-01-01T00:00:00Z" | fromdateiso8601) + $d * 86400) as $end
    | [.state, (.mergedAt // "-"), .baseRefName, $end, ($end | todateiso8601)] | @tsv' <<<"$view")
  [ "$state" = MERGED ] || continue
  [ "$close_s" -le "$now" ] || continue
  slug=${pr#*://*/}
  slug=${slug%/pull/*}
  jq -r '.mergeCommit.oid // empty, .commits[].oid' <<<"$view" > "$tmp/own"
  : > "$tmp/fix"
  jq -r '.files[].path' <<<"$view" > "$tmp/files"
  while IFS= read -r path; do
    gh api -X GET "repos/$slug/commits" -f path="$path" -f sha="$base" -f since="$merged" -f until="$close_at" -f per_page=100 2>/dev/null </dev/null |
      jq -r '.[] | [.sha, (.parents[0].sha // "-")] | @tsv' |
      awk -F'\t' 'FILENAME == ARGV[1] { own[$1] = 1; next } !($1 in own)' "$tmp/own" - > "$tmp/later"
    while IFS=$'\t' read -r sha parent; do
      [ "$parent" != - ] || continue
      gh api "repos/$slug/commits/$sha" 2>/dev/null </dev/null |
        jq -r --arg p "$path" '.files[]? | select(.filename == $p) | .patch // empty' |
        awk '
          /^@@ / { split($2, range, ","); old = substr(range[1], 2) + 0; next }
          /^-/ { print old; old++; next }
          /^[+\\]/ { next }
          { old++ }' > "$tmp/removed"
      [ -s "$tmp/removed" ] || continue
      gh api graphql -f query="$blame" -f owner="${slug%%/*}" -f name="${slug#*/}" -f oid="$parent" -f path="$path" 2>/dev/null </dev/null |
        jq -r '.data.repository.object.blame.ranges[]? | [.startingLine, .endingLine, .commit.oid] | @tsv' > "$tmp/blame"
      awk -F'\t' '
        FILENAME == ARGV[1] { own[$1] = 1; next }
        FILENAME == ARGV[2] { if ($3 in own) { n++; lo[n] = $1 + 0; hi[n] = $2 + 0 } next }
        { for (i = 1; i <= n; i++) if ($1 + 0 >= lo[i] && $1 + 0 <= hi[i]) hit = 1 }
        END { exit !hit }' "$tmp/own" "$tmp/blame" "$tmp/removed" && printf '%.8s\n' "$sha" >> "$tmp/fix"
    done < "$tmp/later"
  done < "$tmp/files"
  fixes=$(sort -u "$tmp/fix" | paste -sd, -)
  qa=no
  [ -f "$home/qa.tsv" ] && qa=$(awk -F'\t' -v pr="$pr" -v key="$repo" -v n="${pr##*/}" '
    ($4 == pr || ($2 == key && ($4 == n || $4 == "#" n))) && $6 == 1 && $7 == "FAIL" { found = 1 }
    END { print (found ? "yes" : "no") }' "$home/qa.tsv")
  [ -f "$new" ] || printf '%s\n' "$header" > "$new"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$pr" "$repo" "$merged" "$days" "$([ -n "$fixes" ] && echo yes || echo no)" "${fixes:--}" "$qa" | tee -a "$card" >> "$new"
  : > "$tmp/added"
done < "$tmp/open"
[ ! -e "$tmp/added" ] || echo "$new"

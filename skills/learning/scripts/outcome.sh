#!/usr/bin/env bash
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
PATH="$here/../../../bin:$PATH"
blame='query($owner: String!, $name: String!, $oid: GitObjectID!, $path: String!) { repository(owner: $owner, name: $name) { object(oid: $oid) { ... on Commit { blame(path: $path) { ranges { startingLine endingLine commit { oid } } } } } } }'

commit_json() {
  local f="$cache/${slug//\//_}-$1.json"
  if [ ! -s "$f" ]; then
    gh api "repos/$slug/commits/$1" 2>/dev/null </dev/null > "$f.$$" && mv "$f.$$" "$f"
    rm -f "$f.$$"
  fi
  cat "$f" 2>/dev/null
}

later_commits() {
  local out try
  for try in 1 2 3; do
    out=$(gh api -X GET "repos/$slug/commits" -f path="$1" -f sha="$2" -f since="$merged" -f until="$close_at" -f per_page=100 2>/dev/null </dev/null)
    jq -e . >/dev/null 2>&1 <<<"$out" && break
  done
  printf '%s\n' "$out"
}

tickets_of() { grep -oiE '(gh-|#|\[)[0-9]+|(^|[^0-9.-])[0-9]{1,3}-[0-9]{1,3}' <<<"$1" | grep -oE '[0-9]+(-[0-9]+)?' | sort -u; }

same_ticket() {
  local subject
  subject=$(commit_json "$1" | jq -r '.commit.message // "" | split("\n")[0]' 2>/dev/null)
  [ -n "$(comm -12 <(tickets_of "$title #$number") <(tickets_of "$subject"))" ]
}

one_pr() {
  local pr=$1 repo=$2 view state base close_s branch path sha parent fixes qa w title number=${1##*/} corrected=no
  view=$(gh pr view "$pr" --json state,title,mergedAt,mergeCommit,commits,files,baseRefName 2>/dev/null </dev/null) || return 0
  IFS=$'\t' read -r state merged base close_s close_at < <(jq -r --argjson d "$days" '
    ((.mergedAt // "1970-01-01T00:00:00Z" | fromdateiso8601) + $d * 86400) as $end
    | [.state, (.mergedAt // "-"), .baseRefName, $end, ($end | todateiso8601)] | @tsv' <<<"$view")
  [ "$state" = MERGED ] || return 0
  [ "$close_s" -le "$now" ] || return 0
  slug=${pr#*://*/}
  slug=${slug%/pull/*}
  w=$(mktemp -d "$tmp/pr.XXXXXX")
  jq -r '.mergeCommit.oid // empty, .commits[].oid' <<<"$view" > "$w/own"
  jq -r '.files[].path' <<<"$view" > "$w/files"
  : > "$w/fix"
  branch=""
  for try in "$base" "$(sin-flow-profile "$repo" get repo.base 2>/dev/null)" "$(gh api "repos/$slug" --jq .default_branch 2>/dev/null </dev/null)"; do
    [ -n "$try" ] || continue
    if later_commits "$(head -1 "$w/files")" "$try" | jq -e 'type == "array"' >/dev/null 2>&1; then branch=$try; break; fi
  done
  if [ -z "$branch" ]; then
    echo "outcome: $pr: no branch $base on $slug, the PR stays open" >&2
    return 0
  fi
  while IFS= read -r path; do
    later_commits "$path" "$branch" |
      jq -r 'if type == "array" then .[] | [.sha, (.parents[0].sha // "-")] | @tsv else empty end' |
      awk -F'\t' 'FILENAME == ARGV[1] { own[$1] = 1; next } !($1 in own)' "$w/own" - > "$w/later"
    while IFS=$'\t' read -r sha parent; do
      [ "$parent" != - ] || continue
      commit_json "$sha" |
        jq -r --arg p "$path" '.files[]? | select(.filename == $p) | .patch // empty' |
        awk '
          /^@@ / { split($2, range, ","); old = substr(range[1], 2) + 0; next }
          /^-/ { print old; old++; next }
          /^[+\\]/ { next }
          { old++ }' > "$w/removed"
      [ -s "$w/removed" ] || continue
      gh api graphql -f query="$blame" -f owner="${slug%%/*}" -f name="${slug#*/}" -f oid="$parent" -f path="$path" 2>/dev/null </dev/null |
        jq -r '.data.repository.object.blame.ranges[]? | [.startingLine, .endingLine, .commit.oid] | @tsv' > "$w/blame"
      awk -F'\t' '
        FILENAME == ARGV[1] { own[$1] = 1; next }
        FILENAME == ARGV[2] { if ($3 in own) { n++; lo[n] = $1 + 0; hi[n] = $2 + 0 } next }
        { for (i = 1; i <= n; i++) if ($1 + 0 >= lo[i] && $1 + 0 <= hi[i]) hit = 1 }
        END { exit !hit }' "$w/own" "$w/blame" "$w/removed" && printf '%s\n' "$sha" >> "$w/fix"
    done < "$w/later"
  done < "$w/files"
  title=$(jq -r '.title // ""' <<<"$view")
  : > "$w/same"
  while IFS= read -r sha; do
    same_ticket "$sha" && printf '%.8s\n' "$sha" >> "$w/same"
  done < <(sort -u "$w/fix")
  fixes=$(sort -u "$w/same" | paste -sd, -)
  if [ -n "$fixes" ]; then corrected=yes
  elif [ -s "$w/fix" ]; then corrected=touched; fixes=$(cut -c1-8 "$w/fix" | sort -u | paste -sd, -)
  fi
  qa=no
  [ -f "$home/qa.tsv" ] && qa=$(awk -F'\t' -v pr="$pr" -v key="$repo" -v n="${pr##*/}" '
    ($4 == pr || ($2 == key && ($4 == n || $4 == "#" n))) && $7 == "FAIL" { found = 1 }
    END { print (found ? "yes" : "no") }' "$home/qa.tsv")
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$pr" "$repo" "$merged" "$days" "$corrected" "${fixes:--}" "$qa"
}

if [ "${1:-}" = --one ]; then
  shift
  days=$1 now=$2 tmp=$3 cache=$4 home=$5
  one_pr "$6" "$7"
  exit 0
fi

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
mkdir -p "$tmp/cache"
[ -f "$prs" ] || printf 'pr\trepo\tfirst_seen\n' > "$prs"
[ -f "$card" ] || printf '%s\n' "$header" > "$card"

awk -F'\t' -v OFS='\t' -v day="$(date +%F)" '
  FILENAME == ARGV[1] { seen[$1] = 1; next }
  FNR == 1 { for (i = 1; i <= NF; i++) col[$i] = i; next }
  $col["pr"] != "none" && !seen[$col["pr"]]++ { print $col["pr"], $col["repo"], day }
' "$prs" "$out/sessions.tsv" > "$tmp/seen"
cat "$tmp/seen" >> "$prs"

awk -F'\t' 'FILENAME == ARGV[1] { done[$1] = 1; next } FNR > 1 && !($1 in done) { print $1 "\t" $2 }' "$card" "$prs" > "$tmp/open"
tr '\t' '\n' < "$tmp/open" |
  xargs -n 2 -P "${OUTCOME_JOBS:-8}" bash "$0" --one "$days" "$(date -u +%s)" "$tmp" "$tmp/cache" "$home" |
  sort > "$tmp/rows"
[ -s "$tmp/rows" ] || exit 0
[ -f "$new" ] || printf '%s\n' "$header" > "$new"
tee -a "$card" < "$tmp/rows" >> "$new"
echo "$new"

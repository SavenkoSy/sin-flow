#!/usr/bin/env bash
set -uo pipefail
[ $# -eq 1 ] && [ -f "$1/sessions.tsv" ] || { echo "usage: owner.sh <out dir of scorecard.sh>" >&2; exit 2; }
out=$(cd "$1" && pwd)
printf 'pr\trepo\tstate\twait_h\tlate_commits\n' > "$out/owner.tsv"
awk -F'\t' -v OFS='\t' '
  NR == 1 { for (i = 1; i <= NF; i++) col[$i] = i; next }
  $col["pr"] != "none" && !seen[$col["pr"]]++ { print $col["pr"], $col["repo"] }
' "$out/sessions.tsv" | while IFS=$'\t' read -r pr repo; do
  gh pr view "$pr" --json state,createdAt,mergedAt,commits 2>/dev/null </dev/null |
    jq -r --arg pr "$pr" --arg repo "$repo" '
      (.createdAt | fromdateiso8601) as $open
      | [$pr, $repo, .state,
         (if .mergedAt then ((((.mergedAt | fromdateiso8601) - $open) / 360 | floor) / 10) else "-" end),
         ([.commits[] | select((.authoredDate | fromdateiso8601) > $open)] | length)]
      | @tsv'
done >> "$out/owner.tsv"

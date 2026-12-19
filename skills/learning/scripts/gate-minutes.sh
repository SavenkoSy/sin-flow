#!/usr/bin/env bash
set -uo pipefail

since=${1:?usage: gate-minutes.sh <YYYY-MM-DD> [budget_min]}
budget=${2:-5}
work="$HOME/.claude/sin-flow/work"
from=$(date -j -f %Y-%m-%d "$since" +%s 2>/dev/null || date -d "$since" +%s)

for log in "$work"/*/*/gate-*.log; do
  [ -f "$log" ] || continue
  born=$(stat -f %B "$log" 2>/dev/null || stat -c %W "$log")
  [ "$born" -ge "$from" ] || continue
  grep -aqE '^=== exit [0-9]+ · tests [0-9]+ ===' "$log" || continue
  ended=$(stat -f %m "$log" 2>/dev/null || stat -c %Y "$log")
  key=${log#"$work"/}
  printf '%s\t%s\n' "${key%%/*}" "$(( (ended - born) / 60 ))"
done | sort -k1,1 -k2,2n | awk -F'\t' -v budget="$budget" '
  { v[$1, ++n[$1]] = $2; sum[$1] += $2 }
  END {
    print "repo\tfull_gates\tmedian_min\tp90_min\thours\tover_budget"
    for (r in n) {
      m = v[r, int((n[r] + 1) / 2)]
      p = v[r, int(0.9 * (n[r] - 1)) + 1]
      printf "%s\t%d\t%d\t%d\t%.1f\t%s\n", r, n[r], m, p, sum[r] / 60, (m > budget ? "yes" : "no")
    }
  }'

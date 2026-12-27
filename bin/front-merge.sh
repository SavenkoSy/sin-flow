merge_dir=""
merge_front=""
need_qa=0

order_set() {
  local key=$1 dir=$2 prs=$3 unit url size kind
  : > "$dir/owners"
  awk -F'\t' -v k="$key" '$2 == "ready" && $4 == k { print $1 "\t" $5 "\t" $8 "\t" $6 }' "$prs" > "$dir/ready"
  while IFS=$'\t' read -r unit url size _; do sed "s#^#${url##*/}	#" "$dir/$unit.files" >> "$dir/owners"; done < "$dir/ready"
  while IFS=$'\t' read -r unit url size head; do
    if grep -qE "$migration_re" "$dir/$unit.files"; then kind=3
    elif grep -qE "$ci_re" "$dir/$unit.files"; then kind=0
    else kind=1; fi
    awk -F'\t' -v OFS='\t' -v me="${url##*/}" -v kind="$kind" -v unit="$unit" -v url="$url" -v size="$size" -v head="$head" '
      NR == FNR { if ($1 == me) mine[$2] = 1; next }
      $1 != me && ($2 in mine) { if (!first) first = $2; if (!($1 in other)) { other[$1] = 1; who = who (who ? " " : "") "#" $1 } n[$2] = 1 }
      END {
        for (f in n) shared++
        if (kind == 1 && shared) kind = 2
        note = kind == 3 ? "a migration, alone and last" : kind == 0 ? "a CI change, first" : "no shared file"
        if (shared) note = (kind == 2 ? "" : note ", ") "shares " first (shared > 1 ? " and " shared - 1 " more" : "") " with " who
        print kind, size, me, unit, url, head, note
      }' "$dir/owners" "$dir/owners"
  done < "$dir/ready" | sort -t $'\t' -k1,1n -k2,2n -k3,3n | awk -F'\t' -v OFS='\t' -v cap="${FLOW_FRONT_SET_MAX:-8}" '
    { if ($1 == 3 || NR == 1 || last == 3 || n == cap) { set++; n = 0 } n++; last = $1; print set, $0 }'
}

trial_set() {
  local dir=$1 plan=$2 repo=$3 base=$4 set kind size n unit url head note at tree refs=() sig=(-c user.name=trial -c user.email=trial@localhost)
  repo=${repo/#\~/$HOME}
  [ -d "$repo" ] || { echo "trial: no checkout $repo, so no trial merge" >&2; cat "$plan"; return 0; }
  while IFS=$'\t' read -r set kind size n _; do refs+=("+refs/pull/$n/head:refs/sin-flow/trial/$n"); done < "$plan"
  git -C "$repo" fetch -q origin "+refs/heads/$base:refs/sin-flow/trial/base" "${refs[@]}" 2>"$dir/fetch.err" </dev/null || { echo "trial: the fetch failed: $(head -1 "$dir/fetch.err")" >&2; return 1; }
  at=$(git -C "$repo" rev-parse refs/sin-flow/trial/base)
  while IFS=$'\t' read -r set kind size n unit url head note; do
    if [ "$(git -C "$repo" rev-parse "refs/sin-flow/trial/$n")" != "$head" ]; then echo "out: #$n $unit: a newer commit came in" >&2; continue; fi
    if tree=$(git -C "$repo" merge-tree --write-tree --name-only --no-messages "$at" "$head" 2>/dev/null); then
      at=$(git -C "$repo" "${sig[@]}" commit-tree "${tree%%$'\n'*}" -p "$at" -p "$head" -m "trial $n")
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$set" "$kind" "$size" "$n" "$unit" "$url" "$head" "$note"
    else
      echo "out: #$n $unit: a conflict with the set in $(sed -n '2,4p' <<<"$tree" | paste -sd ' ' -)" >&2
    fi
  done < "$plan"
  git -C "$repo" for-each-ref --format='delete %(refname)' refs/sin-flow/trial | git -C "$repo" update-ref --stdin
}

merge_one() {
  local url=$1 head=$2 try got at="" slug n=${1##*/} err
  slug=$(slug_of "$url")
  err=$(mktemp)
  for try in 1 2 3 4 5 6 7 8; do
    got=$(fgh pr view "$url" --json state,isDraft,mergeStateStatus,headRefOid --jq '"\(.state) \(.isDraft) \(.mergeStateStatus) \(.headRefOid)"' 2>"$err") || got=""
    case "$got" in "" | *" UNKNOWN "*) sleep "${FLOW_FRONT_MERGE_SLEEP:-8}" ;; *) break ;; esac
  done
  case "$got" in
    "OPEN "*" CLEAN $head" | "OPEN "*" HAS_HOOKS $head" | "OPEN "*" UNSTABLE $head" | "OPEN true "*" $head") ;;
    *) rm -f "$err"; echo "not merged: ${got:-gh gave no answer}"; return 1 ;;
  esac
  case "$got" in "OPEN true "*) fgh pr ready "$n" -R "$slug" >/dev/null 2>"$err" || true ;; esac
  if ! fgh pr merge "$n" -R "$slug" "--$(merge_method)" --match-head-commit "$head" >/dev/null 2>"$err"; then echo "refused: $(head -1 "$err")"; rm -f "$err"; return 1; fi
  rm -f "$err"
  for try in 1 2 3 4 5 6; do
    at=$(fgh pr view "$url" --json mergeCommit --jq '.mergeCommit.oid // empty' 2>/dev/null) || at=""
    [ -z "$at" ] || break
    sleep "${FLOW_FRONT_MERGE_SLEEP:-8}"
  done
  echo "${at:-no merge commit yet}"
}

runs_jq='[.[] | select(.headBranch == $base)] | group_by(.workflowName) | map(max_by(.databaseId))'
base_result() {
  local slug=$1 base=$2 sha=$3 runs marks got newer retried=0 quiet=0 i
  for i in $(seq 1 "${FLOW_FRONT_STAGE_TRIES:-120}"); do
    [ "$i" = 1 ] || sleep "${FLOW_FRONT_STAGE_SLEEP:-20}"
    runs=$(fgh run list -R "$slug" --commit "$sha" --limit 50 --json databaseId,status,conclusion,workflowName,headBranch 2>/dev/null | jq -c --arg base "$base" "$runs_jq" 2>/dev/null) || runs=""
    marks=$(fgh api "repos/$slug/commits/$sha/status" --jq '[.statuses[] | {name: .context, state: .state}]' 2>/dev/null) || marks=""
    [ -n "$runs" ] && [ -n "$marks" ] || continue
    got=$(jq -r --argjson m "$marks" '
      if any(.[]; .status != "completed") or any($m[]; .state == "pending") then "wait"
      elif any(.[]; .conclusion | IN("failure", "timed_out", "startup_failure")) or any($m[]; .state | IN("failure", "error")) then "red"
      elif any(.[]; .conclusion == "cancelled") then "cancelled"
      elif length + ($m | length) == 0 then "none" else "green" end' <<<"$runs")
    case "$got" in
      wait) quiet=0; continue ;;
      none) quiet=$((quiet + 1)); [ "$quiet" -ge "${FLOW_FRONT_STAGE_NONE:-6}" ] || continue; echo "green: $base runs no check on ${sha:0:9}"; return 0 ;;
      green) echo "green: $base at ${sha:0:9}"; return 0 ;;
    esac
    if [ "$got" = cancelled ]; then
      newer=$(fgh api "repos/$slug/commits/$base" --jq .sha 2>/dev/null) || newer=""
      if [ -n "$newer" ] && [ "$newer" != "$sha" ] && [ "$(fgh api "repos/$slug/compare/$sha...$newer" --jq .status 2>/dev/null)" = ahead ]; then
        echo "a newer merge ${newer:0:9} holds ${sha:0:9} and has the run now"
        sha=$newer
        continue
      fi
    fi
    if [ "$retried" = 0 ] && again=$(jq -r '.[] | select(.conclusion | IN("failure", "timed_out", "startup_failure", "cancelled")) | .databaseId' <<<"$runs") && [ -n "$again" ]; then
      retried=1
      for newer in $again; do fgh run rerun "$newer" -R "$slug" --failed >/dev/null 2>&1 || true; done
      echo "red one time: the failed jobs run again"
      continue
    fi
    [ -z "$merge_dir" ] || jq -r '.[] | select(.conclusion | IN("success", "skipped", "neutral") | not) | .databaseId' <<<"$runs" > "$merge_dir/red"
    echo "red: $(jq -rn --argjson r "$runs" --argjson m "$marks" '[$r[] | select(.conclusion | IN("success", "skipped", "neutral") | not) | .workflowName] + [$m[] | select(.state != "success") | .name] | join(", ")') at ${sha:0:9}"
    return 1
  done
  echo "no result for ${sha:0:9} after $i reads"
  return 2
}

find_bad() {
  local dir=$1 merged=$2 slug=$3 before=$4 last=$5 id n unit hit hits="" stems="" stem f
  : > "$dir/log"
  for id in $(cat "$dir/red" 2>/dev/null); do fgh run view "$id" -R "$slug" --log-failed 2>/dev/null | tail -5000 >> "$dir/log" || true; done
  while IFS=$'\t' read -r n unit _; do
    hit=$(grep -oF -f "$dir/$unit.files" "$dir/log" | sort | uniq -c | sort -rn | awk 'NR == 1 { print $2 }' || true)
    [ -z "$hit" ] || hits+="$n $unit $hit"$'\n'
    while IFS= read -r f; do
      stem=${f##*/}; stem=${stem%%.*}
      [ ${#stem} -ge 5 ] && grep -qwF -- "$stem" "$dir/log" || continue
      stems+="$n $unit $f"$'\n'
      break
    done < "$dir/$unit.files"
  done < "$merged"
  [ -n "$hits" ] || hits=$stems
  if [ "$(sed '/^$/d' <<<"$hits" | wc -l | tr -d ' ')" = 1 ]; then
    read -r n unit f <<<"$hits"
    echo "the bad PR: #$n $unit, the failed log names $f. Open a PR that reverts it, the others stay"
  else
    [ -z "$hits" ] || echo "the failed log names files of: $(awk 'NF { printf "%s#%s", (n++ ? ", " : ""), $1 }' <<<"$hits")"
    echo "find it with the failed test only: git bisect start $last $before, then git bisect run <the failed test>"
  fi
}

qa_unit() {
  local front=$1 key=$2 unit cwd made name
  unit="qa-$(printf '%s' "$key" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9' '-')"
  if [ -n "$(uget "$front" "$unit" unit)" ]; then
    case "$(uget "$front" "$unit" state)" in closed | done | planned) ;; *) echo "qa: $unit runs and takes the new rows next"; return 0 ;; esac
  fi
  cwd=$(field_of "$key" repo.path)
  cwd=${cwd/#\~/$HOME}
  name="$front-$unit-$(date +%m%d%H%M%S)"
  if [ -d "$cwd" ] && made=$("$bin/sin-flow-worktree" --repo "$cwd" --name "$name" --branch "qa/$name" --base "$(base_of "$key")" 2>/dev/null) && [ -d "$(sed -n 's/^path: //p' <<<"$made")" ]; then
    cwd=$(sed -n 's/^path: //p' <<<"$made")
  fi
  if [ -n "$(uget "$front" "$unit" unit)" ]; then uset "$front" "$unit" cwd "$cwd" state planned
  else cmd_add "$front" "$unit" "$key" - sin-flow:qa "$cwd" auto - - "$key"; fi
  echo "next: sin-flow-front open $front $unit"
}

after_merge() {
  local front=$1 key=$2 unit=$3 url=$4 sha=$5 id target check out
  uset "$front" "$unit" state merged
  check=$(field_of "$key" qa.check)
  case "$check" in on | manual) ;; *) return 0 ;; esac
  target=$(uget "$front" "$unit" target)
  case "$target" in */plan.md) id=$(basename "$(dirname "$target")") ;; *) id=$(uget "$front" "$unit" id) ;; esac
  [ "$id" != - ] || id=$unit
  if grep -qF -- "$url"$'\t' "$FLOW_HOME/qa.tsv" 2>/dev/null; then return 0; fi
  out=$(sin-flow-qa wait "$key" "$id" "$sha" "$url" 2>&1) || { echo "  qa: no waiting row for $unit: $out"; return 0; }
  case "$out" in JOINED:*) echo "  qa: $unit joins the QA session that runs" ;; *) [ "$check" != on ] || need_qa=1 ;; esac
}

print_plan() {
  awk -F'\t' '{ if ($1 != set) { set = $1; print "  set " set ":" } printf "  %d. #%s %s · %s · %s lines\n", ++n, $4, $5, $8, $3 }' "$1"
}

merge_repo() {
  local front=$1 key=$2 dry=$3 dir=$4 base slug path set sets before last n unit url head note got sha rc=0 rc2
  need_qa=0
  base=$(awk -F'\t' -v k="$key" '$2 == "ready" && $4 == k { print $7; exit }' "$dir/prs")
  slug=$(slug_of "$(awk -F'\t' -v k="$key" '$2 == "ready" && $4 == k { print $5; exit }' "$dir/prs")")
  path=$(field_of "$key" repo.path)
  order_set "$key" "$dir" "$dir/prs" > "$dir/order"
  trial_set "$dir" "$dir/order" "$path" "$base" > "$dir/plan" 2>"$dir/out" || { echo "$key → $base"; sed 's/^/  /' "$dir/out"; return 4; }
  echo "$key → $base"
  sed 's/^/  /' "$dir/out"
  print_plan "$dir/plan"
  [ -s "$dir/plan" ] || return 3
  [ "$dry" = 0 ] || return 0
  sets=$(cut -f1 "$dir/plan" | sort -un)
  for set in $sets; do
    before=$(fgh api "repos/$slug/commits/$base" --jq .sha 2>/dev/null) || before="<the commit before the set>"
    last=""
    : > "$dir/merged"
    while IFS=$'\t' read -r _ _ _ n unit url head note; do
      if got=$(merge_one "$url" "$head"); then
        sha=$(grep -oE '^[0-9a-f]{40}$' <<<"$got" || true)
        [ -z "$sha" ] || last=$sha
        echo "  merged #$n $unit ${got:0:9}"
        printf '%s\t%s\t%s\n' "$n" "$unit" "$url" >> "$dir/merged"
        after_merge "$front" "$key" "$unit" "$url" "${sha:-$head}"
      else
        rc=4
        echo "  #$n $unit $got"
      fi
    done < <(awk -F'\t' -v s="$set" '$1 == s' "$dir/plan")
    [ -n "$last" ] || continue
    got=$(base_result "$slug" "$base" "$last") && rc2=0 || rc2=$?
    sed 's/^/  /' <<<"$got"
    if [ "$rc2" -ne 0 ]; then
      [ "$rc2" -ne 1 ] || find_bad "$dir" "$dir/merged" "$slug" "$before" "$last" | sed 's/^/  /'
      return 5
    fi
  done
  [ "$need_qa" = 0 ] || qa_unit "$front" "$key" | sed 's/^/  /'
  return "$rc"
}

cmd_merge() {
  local front=${1:-} dry=0 dir key rc=0 one lock pid
  [ $# -eq 1 ] || [ "$#:${2:-}" = 2:--dry ] || usage
  [ $# -eq 1 ] || dry=1
  need_front "$front"
  only_coord "$front"
  lock="$fronts/$front/.merge.pid"
  if [ "$dry" = 0 ]; then
    pid=$(cat "$lock" 2>/dev/null || true)
    [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null || { echo "merge: one runs already"; return 0; }
    echo $$ > "$lock"
  fi
  dir=$(mktemp -d)
  merge_dir=$dir merge_front=$front
  read_prs "$front" "$dir"
  cp "$fronts/$front/prs.tsv" "$dir/prs"
  for key in $(awk -F'\t' 'NR > 1 && $2 == "ready" { print $4 }' "$dir/prs" | sort -u); do
    one=0
    merge_repo "$front" "$key" "$dry" "$dir" || one=$?
    [ "$one" -le "$rc" ] || rc=$one
  done
  awk -F'\t' 'NR > 1 && $2 != "ready" && $2 != "merged" { n = $5; sub(/.*\//, "", n); w = $2 == "his" ? "the owner" : $2 == "work" ? "you" : "wait"; print "not in a set: #" n " " $1 " · " w ": " $3 }' "$dir/prs"
  grep -q $'\tready\t' "$dir/prs" || echo "nothing is ready to merge"
  return "$rc"
}

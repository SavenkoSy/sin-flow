our_commit() { awk -F'\t' -v t="merge commit $1" '$3 == t { f = 1 } END { exit !f }' "$fronts/$merge_front/log.tsv"; }
run_deploys() {
  local slug=$1 sha=$2 id=$3 got one
  got=$(fgh run view "$id" -R "$slug" --json workflowName,jobs --jq '[.workflowName, (.jobs[] | .name, (.steps[]?.name))] | join("\n")' 2>/dev/null) || return 0
  ! grep -qiE 'deploy|release|publish|rollout' <<<"$got" || return 0
  got=$(fgh api "repos/$slug/deployments?sha=$sha&per_page=100" --jq '.[].id' 2>/dev/null) || return 0
  for one in $got; do
    got=$(fgh api "repos/$slug/deployments/$one/statuses" --jq '.[] | .log_url // .target_url // empty' 2>/dev/null) || return 0
    ! grep -qE "/runs/$id(/|\$)" <<<"$got" || return 0
  done
  return 1
}
no_rerun() {
  local slug=$1 sha=$2 id
  our_commit "$sha" || { echo "this front did not merge ${sha:0:9}"; return 0; }
  for id in $3; do ! run_deploys "$slug" "$sha" "$id" || { echo "the run $id can deploy"; return 0; }; done
}
held_runs() {
  local slug=$1 runs=$2 id got
  for id in $(jq -r '.[] | select(.status == "waiting") | .databaseId' <<<"$runs"); do
    got=$(fgh run view "$id" -R "$slug" --json jobs --jq '
      [.jobs[] | select(.status != "waiting")] as $j
      | if any($j[]; .conclusion | IN("failure", "timed_out", "startup_failure")) then "failure"
        elif any($j[]; .status == "in_progress") then "runs" else "held" end' 2>/dev/null) || return 1
    [ "$got" != runs ] || continue
    runs=$(jq -c --argjson id "$id" --arg to "$got" 'map(if .databaseId == $id then .status = "completed" | .conclusion = $to else . end)' <<<"$runs")
  done
  printf '%s' "$runs"
}

runs_jq='[.[] | select(.headBranch == $base)] | group_by(.workflowName) | map(max_by(.databaseId))'
base_result() {
  local slug=$1 base=$2 sha=$3 none=${4:-${FLOW_FRONT_STAGE_NONE:-6}} runs marks got newer again held retried=0 quiet=0 i
  for i in $(seq 1 "${FLOW_FRONT_STAGE_TRIES:-120}"); do
    [ "$i" = 1 ] || sleep "${FLOW_FRONT_STAGE_SLEEP:-20}"
    runs=$(fgh run list -R "$slug" --commit "$sha" --limit 50 --json databaseId,status,conclusion,workflowName,headBranch,attempt 2>/dev/null | jq -c --arg base "$base" "$runs_jq" 2>/dev/null) || runs=""
    marks=$(fgh api "repos/$slug/commits/$sha/status" --jq '[.statuses[] | {name: .context, state: .state}]' 2>/dev/null) || marks=""
    [ -n "$runs" ] && [ -n "$marks" ] && runs=$(held_runs "$slug" "$runs") || continue
    held=$(jq -r 'map(select(.conclusion | IN("held", "action_required")) | .workflowName) | join(", ")' <<<"$runs")
    got=$(jq -r --argjson m "$marks" '
      if any(.[]; .status != "completed") or any($m[]; .state == "pending") then "wait"
      elif any(.[]; .conclusion | IN("failure", "timed_out", "startup_failure")) or any($m[]; .state | IN("failure", "error")) then "red"
      elif any(.[]; .conclusion == "cancelled") then "cancelled"
      elif length + ($m | length) == 0 then "none" else "green" end' <<<"$runs")
    case "$got" in
      wait) quiet=0; continue ;;
      none) quiet=$((quiet + 1)); [ "$quiet" -ge "$none" ] || continue; echo "green: $base runs no check on ${sha:0:9}"; return 0 ;;
      green) echo "green: $base at ${sha:0:9}${held:+. Not a check: $held waits for an approval}"; return 0 ;;
    esac
    if [ "$got" = cancelled ]; then
      newer=$(fgh api "repos/$slug/commits/$base" --jq .sha 2>/dev/null) || newer=""
      if [ -n "$newer" ] && [ "$newer" != "$sha" ] && [ "$(fgh api "repos/$slug/compare/$sha...$newer" --jq .status 2>/dev/null)" = ahead ]; then
        echo "a newer merge ${newer:0:9} holds ${sha:0:9} and has the run now"
        sha=$newer
        continue
      fi
    fi
    if [ "$retried" = 0 ] && again=$(jq -r '.[] | select(.conclusion | IN("failure", "timed_out", "startup_failure", "cancelled")) | select((.attempt // 1) == 1) | .databaseId' <<<"$runs") && [ -n "$again" ]; then
      retried=1
      newer=$(no_rerun "$slug" "$sha" "$again")
      if [ -z "$newer" ]; then
        for newer in $again; do fgh run rerun "$newer" -R "$slug" --failed >/dev/null 2>&1 || true; done
        echo "red one time: the failed jobs run again"
        continue
      fi
      echo "the failed jobs do not run again by themselves: $newer. Look, then run them again yourself or repair the base"
    fi
    [ -z "$merge_dir" ] || jq -r '.[] | select(.conclusion | IN("success", "skipped", "neutral", "held", "action_required") | not) | .databaseId' <<<"$runs" > "$merge_dir/red"
    echo "red: $(jq -rn --argjson r "$runs" --argjson m "$marks" '[$r[] | select(.conclusion | IN("success", "skipped", "neutral", "held", "action_required") | not) | .workflowName] + [$m[] | select(.state != "success") | .name] | join(", ")') at ${sha:0:9}"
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

base_head() {
  fgh api "repos/$1/commits/$2" --jq '"\(.sha) \(now - ((.commit.committer.date // "1970-01-01T00:00:00Z") | fromdateiso8601) > 600)"' 2>/dev/null
}
base_is_green() {
  local front=$1 slug=$2 base=$3 sha=$4 old=$5 repair=$6 got rc=0
  [ -n "$sha" ] || { echo "  GitHub does not show $base, so nothing merges"; return 5; }
  got=$(base_result "$slug" "$base" "$sha" "$([ "$old" != true ] || echo 1)") || rc=$?
  if [ "$rc" = 0 ] && [ -z "$repair" ]; then return 0; fi
  sed 's/^/  /' <<<"$got"
  case "$rc" in
    0) echo "  $base is not red, so nothing goes in as a repair. Run it with no --repair: sin-flow-front merge $front"; return 3 ;;
    2) echo "  nothing merges into $base before its checks end. Run merge again then"; return 5 ;;
  esac
  [ -z "$repair" ] || { echo "  $repair goes in as the repair of $base"; return 0; }
  echo "  nothing merges into $base. Only the PR that repairs it: sin-flow-front merge $front --repair <unit>"
  return 5
}

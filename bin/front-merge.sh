merge_dir=""
merge_front=""
need_qa=0

order_set() {
  local key=$1 base=$2 dir=$3 prs=$4 unit url size kind
  : > "$dir/owners"
  awk -F'\t' -v k="$key" -v b="$base" '$2 == "ready" && $4 == k && $7 == b { print $1 "\t" $5 "\t" $8 "\t" $6 }' "$prs" > "$dir/ready"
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
  local dir=$1 plan=$2 repo=$3 base=$4 set kind size n unit url head note at tree mine="refs/sin-flow/trial/$$" refs=() sig=(-c user.name=trial -c user.email=trial@localhost)
  repo=${repo/#\~/$HOME}
  [ -d "$repo" ] || { echo "trial: no checkout $repo, so no trial merge" >&2; cat "$plan"; return 0; }
  while IFS=$'\t' read -r set kind size n _; do refs+=("+refs/pull/$n/head:$mine/$n"); done < "$plan"
  git -C "$repo" fetch -q origin "+refs/heads/$base:$mine/base" "${refs[@]}" 2>"$dir/fetch.err" </dev/null || { echo "trial: the fetch failed: $(head -1 "$dir/fetch.err")" >&2; return 1; }
  at=$(git -C "$repo" rev-parse "$mine/base")
  while IFS=$'\t' read -r set kind size n unit url head note; do
    if [ "$(git -C "$repo" rev-parse "$mine/$n")" != "$head" ]; then echo "out: #$n $unit: a newer commit came in" >&2; continue; fi
    if tree=$(git -C "$repo" merge-tree --write-tree --name-only --no-messages "$at" "$head" 2>/dev/null); then
      at=$(git -C "$repo" "${sig[@]}" commit-tree "${tree%%$'\n'*}" -p "$at" -p "$head" -m "trial $n")
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$set" "$kind" "$size" "$n" "$unit" "$url" "$head" "$note"
    else
      echo "out: #$n $unit: a conflict with the set in $(sed -n '2,4p' <<<"$tree" | paste -sd ' ' -)" >&2
    fi
  done < "$plan"
  git -C "$repo" for-each-ref --format='delete %(refname)' "$mine" | git -C "$repo" update-ref --stdin
}

fresh() {
  local front=$1 unit=$2 key=$3 url=$4 head=$5 base=$6 try pr="" v why now_state now_draft now_head now_base
  for try in 1 2 3 4 5 6 7 8; do
    pr=$(read_pr "$url") || pr=""
    IFS=$'\t' read -r v now_state now_draft now_head now_base < <(jq -r '[.state, .mergeStateStatus, .isDraft, .headRefOid, .baseRefName] | map(tostring) | @tsv' <<<"${pr:-null}" 2>/dev/null) || v=null
    case "$v $now_state" in null* | "OPEN UNKNOWN") sleep "${FLOW_FRONT_MERGE_SLEEP:-8}" ;; *) break ;; esac
  done
  [ -n "$pr" ] || { echo "gh gave no answer"; return 1; }
  [ "$v" = OPEN ] || { echo "it is $v already"; return 1; }
  [ "$now_head" = "$head" ] || { echo "a newer commit came in"; return 1; }
  [ "$now_base" = "$base" ] || { echo "its base is $now_base now, not $base"; return 1; }
  IFS=$'\t' read -r v why < <(verdict "$front" "$unit" "$key" "$url" "$(uget "$front" "$unit" state)" "$pr") || true
  [ "$v" = ready ] || { echo "$why"; return 1; }
  [ "$now_draft" != true ] || { echo draft; return 0; }
  case "$now_state" in CLEAN | HAS_HOOKS | UNSTABLE) echo open ;; *) echo "the merge state is $now_state"; return 1 ;; esac
}

merge_one() {
  local url=$4 head=$5 try got at="" state="" slug n=${4##*/} err
  slug=$(slug_of "$url")
  got=$(fresh "$@") || { echo "not merged: $got"; return 1; }
  err=$(mktemp)
  if [ "$got" = draft ]; then
    fgh pr ready "$n" -R "$slug" >/dev/null 2>"$err" || true
    got=$(fresh "$@") || { rm -f "$err"; echo "not merged: $got"; return 1; }
    [ "$got" = open ] || { echo "not merged: it stays a draft: $(head -1 "$err")"; rm -f "$err"; return 1; }
  fi
  if ! fgh pr merge "$n" -R "$slug" "--$(merge_method)" --match-head-commit "$head" >/dev/null 2>"$err"; then echo "refused: $(head -1 "$err")"; rm -f "$err"; return 1; fi
  rm -f "$err"
  for try in 1 2 3 4 5 6; do
    read -r state at < <(fgh pr view "$url" --json state,mergeCommit --jq '"\(.state) \(.mergeCommit.oid // "")"' 2>/dev/null) || state=""
    [ -z "$at" ] || break
    sleep "${FLOW_FRONT_MERGE_SLEEP:-8}"
  done
  [ "$state" != OPEN ] || { echo "GitHub took the merge and the PR is still open"; return 1; }
  echo "${at:-no merge commit yet}"
}

qa_unit() {
  local front=$1 key=$2 unit cwd made name
  unit="qa-$(printf '%s' "$key" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9' '-')"
  if [ -n "$(uget "$front" "$unit" unit)" ]; then
    if [ "$(uget "$front" "$unit" state)" = planned ] && [ -d "$(uget "$front" "$unit" cwd)" ]; then echo "next: sin-flow-front open $front $unit"; return 0; fi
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
  merged_here "$front" "$unit" "$url" || add_log "$front" coordinator "merged $unit $url"
  check=$(field_of "$key" qa.check)
  case "$check" in on | manual) ;; *) return 0 ;; esac
  target=$(uget "$front" "$unit" target)
  case "$target" in */plan.md) id=$(basename "$(dirname "$target")") ;; *) id=$(uget "$front" "$unit" id) ;; esac
  [ "$id" != - ] || id=$unit
  if grep -qF -- "$url"$'\t' "$FLOW_HOME/qa.tsv" 2>/dev/null; then return 0; fi
  out=$(sin-flow-qa wait "$key" "$id" "$sha" "$url" 2>&1 9>&-) || { echo "  qa: no waiting row for $unit: $out"; return 0; }
  case "$out" in JOINED:*) echo "  qa: $unit joins the QA session that runs" ;; *) [ "$check" != on ] || need_qa=1 ;; esac
}

print_plan() {
  awk -F'\t' '{ if ($1 != set) { set = $1; print "  set " set ":" } printf "  %d. #%s %s · %s · %s lines\n", ++n, $4, $5, $8, $3 }' "$1"
}

merge_sets() {
  local front=$1 key=$2 base=$3 dry=$4 dir=$5 repair=$6 slug set before="" old="" last n unit url head got sha rc=0 rc2
  slug=$(slug_of "$(awk -F'\t' -v k="$key" '$2 == "ready" && $4 == k { print $5; exit }' "$dir/prs")")
  echo "$key → $base"
  order_set "$key" "$base" "$dir" "$dir/prs" > "$dir/order"
  if [ "$dry" = 0 ]; then
    read -r before old < <(base_head "$slug" "$base") || true
    base_is_green "$front" "$slug" "$base" "$before" "$old" "$repair" || return $?
  fi
  (trial_set "$dir" "$dir/order" "$(field_of "$key" repo.path)" "$base") > "$dir/plan" 2>"$dir/out" 9>&- || { sed 's/^/  /' "$dir/out"; return 4; }
  sed 's/^/  /' "$dir/out"
  print_plan "$dir/plan"
  [ -s "$dir/plan" ] || return 3
  [ "$dry" = 0 ] || return 0
  for set in $(cut -f1 "$dir/plan" | sort -un); do
    last=""
    : > "$dir/merged"
    while IFS=$'\t' read -r _ _ _ n unit url head _; do
      if got=$(merge_one "$front" "$unit" "$key" "$url" "$head" "$base"); then
        sha=$(grep -oE '^[0-9a-f]{40}$' <<<"$got" || true)
        last=$sha
        [ -z "$sha" ] || add_log "$front" coordinator "merge commit $sha"
        echo "  merged #$n $unit ${got:0:9}"
        printf '%s\t%s\t%s\n' "$n" "$unit" "$url" >> "$dir/merged"
        after_merge "$front" "$key" "$unit" "$url" "${sha:-$head}"
      else
        rc=4
        echo "  #$n $unit $got"
      fi
    done < <(awk -F'\t' -v s="$set" '$1 == s' "$dir/plan")
    [ -s "$dir/merged" ] || continue
    [ -n "$last" ] || read -r last _ < <(base_head "$slug" "$base") || true
    [ -n "$last" ] && [ "$last" != "$before" ] || { echo "  no result: GitHub does not show the merge commit on $base yet"; return 5; }
    got=$(base_result "$slug" "$base" "$last") && rc2=0 || rc2=$?
    sed 's/^/  /' <<<"$got"
    if [ "$rc2" -ne 0 ]; then
      [ "$rc2" -ne 1 ] || [ -n "$repair" ] || find_bad "$dir" "$dir/merged" "$slug" "${before:-<the commit before the set>}" "$last" | sed 's/^/  /'
      return 5
    fi
    before=$last
  done
  return "$rc"
}

merge_repo() {
  local rc=0
  need_qa=0
  merge_sets "$@" || rc=$?
  [ "$need_qa" = 0 ] || (qa_unit "$1" "$2") 9>&- | sed 's/^/  /'
  return "$rc"
}

repo_lock() {
  local slug i rc
  slug=$(tr 'A-Z/' 'a-z-' <<<"$1")
  mkdir -p "$FLOW_HOME/merge-locks"
  exec 9>>"$FLOW_HOME/merge-locks/$slug"
  for i in $(seq 1 "${FLOW_FRONT_LOCK_TRIES:-180}"); do
    rc=0
    perl -e 'use Fcntl ":flock"; open(my $f, ">&=", 9) or exit 2; exit(flock($f, LOCK_EX | LOCK_NB) ? 0 : 1)' || rc=$?
    [ "$rc" -ne 0 ] || return 0
    [ "$rc" = 1 ] || die 4 "no lock for the merges in $1"
    [ "$i" -gt 1 ] || echo "$1: another front merges there now, this run waits for it"
    sleep "${FLOW_FRONT_STAGE_SLEEP:-20}"
  done
  echo "$1: the other front still merges there. Run merge again later"
  return 3
}

cmd_merge() {
  local front=${1:-} dry=0 repair="" dir group key rc=0 one pidf
  [ $# -ge 1 ] || usage
  shift
  while [ $# -gt 0 ]; do
    case "$1" in --dry) dry=1; shift ;; --repair) repair=${2:-}; [ -n "$repair" ] || usage; shift 2 ;; *) usage ;; esac
  done
  need_front "$front"
  only_coord "$front"
  [ -z "$repair" ] || [ "$dry" = 0 ] || usage
  [ -z "$repair" ] || need_unit "$front" "$repair"
  pidf="$fronts/$front/.merge.pid"
  if [ "$dry" = 0 ]; then
    ! pid_runs "$pidf" || { echo "merge: one runs already"; return 0; }
    pid_mark "$pidf"
  fi
  dir=$(mktemp -d)
  merge_dir=$dir merge_front=$front
  read_prs "$front" "$dir"
  awk -F'\t' -v u="$repair" 'NR == 1 || u == "" || $1 == u' "$fronts/$front/prs.tsv" > "$dir/prs"
  for group in $(awk -F'\t' 'NR > 1 && $2 == "ready" { print $4 ":" $7 }' "$dir/prs" | sort -u); do
    one=0 key=${group%%:*}
    if [ "$dry" = 1 ] || repo_lock "$(slug_of "$(awk -F'\t' -v k="$key" '$2 == "ready" && $4 == k { print $5; exit }' "$dir/prs")")"; then
      merge_repo "$front" "$key" "${group#*:}" "$dry" "$dir" "$repair" || one=$?
      exec 9>&-
    else one=3; fi
    [ "$one" -le "$rc" ] || rc=$one
  done
  awk -F'\t' 'NR > 1 && $2 != "ready" && $2 != "merged" { n = $5; sub(/.*\//, "", n); w = $2 == "his" ? "the owner" : $2 == "work" ? "you" : "wait"; print "not in a set: #" n " " $1 " · " w ": " $3 }' "$dir/prs"
  grep -q $'\tready\t' "$dir/prs" || echo "nothing is ready to merge"
  return "$rc"
}

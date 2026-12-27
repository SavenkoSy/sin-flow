why=""
skip_qa=""
own_unit=""
. "$bin/front-sweep.sh"
. "$bin/front-after.sh"

tab_gone() { case "$(orca_field .error.code) $(orca_field .error.message)" in *not_found* | *stale*) return 0 ;; esac; return 1; }

stop_agent() {
  local i rc
  for i in $(seq 1 "${FLOW_FRONT_STOP_TRIES:-20}"); do
    rc=0; agent_seen "$1" || rc=$?
    [ "$rc" -ne 1 ] || return 0
    [ "$rc" -ne 0 ] || run_orca terminal send --terminal "$1" --text $'\x03' || true
    sleep "${FLOW_FRONT_STOP_SLEEP:-0.4}"
  done
  rc=0; agent_seen "$1" || rc=$?
  [ "$rc" -eq 1 ] || echo "stop: could not confirm that the agent of $1 stopped, closing its tab" >&2
}

unit_worktree() {
  local dirs top
  [ "$1" != - ] && [ -d "$1" ] || return 1
  dirs=$(git -C "$1" rev-parse --path-format=absolute --git-dir --git-common-dir 2>/dev/null) || return 1
  [ "${dirs%%$'\n'*}" != "${dirs#*$'\n'}" ] || return 1
  top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || return 1
  (cd "$top" && pwd -P)
}

within() {
  local d
  [ "$1" != - ] && d=$(cd "$1" 2>/dev/null && pwd -P) || return 1
  case "$d/" in "$2"/*) return 0 ;; esac
  return 1
}

branch_prs() {
  (cd "$1" && shift && "$bin/sin-flow-gh" pr "$@" --json url,state,headRefOid,headRefName 2>"$errf" </dev/null)
}

local_file() {
  local key list one record hash
  record="$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)/local-files"
  key=$("$prof" key "$1" 2>/dev/null) || return 0
  list=$("$prof" "$key" get repo.local_files 2>/dev/null) || return 0
  [ -n "$list" ] || return 0
  list=$(jq -r '.[]' <<<"$list" 2>/dev/null) || { echo "repo.local_files is no list"; return 0; }
  while IFS= read -r one; do
    [ -n "$one" ] && [ -e "$1/$one" ] || continue
    ! diff -rq "$1/$one" "$2/$one" >/dev/null 2>&1 || continue
    if [ -f "$record" ]; then
      hash=$(git hash-object --no-filters "$1/$one" 2>/dev/null) || hash=none
      ! grep -qxF -- "$hash"$'\t'"$one" "$record" || continue
    elif [ -z "$(find "$1/$one" -newer "$1/.git" 2>&1 | head -1)" ]; then
      continue
    fi
    echo "$one"
    return 0
  done <<<"$list"
}

local_note() {
  local main file
  main=$(git -C "$1" worktree list --porcelain 2>"$errf" | awk 'NR == 1 { print substr($0, 10) }')
  while IFS= read -r -d '' file; do
    cmp -s "$1/$file" "$main/$file" || { echo "$file"; return 0; }
  done < <(git -C "$1" ls-files -z --others --ignored --exclude-standard -- ':(glob)**/*.local.md' ':(exclude,glob)**/node_modules/**' 2>"$errf")
}

merged_with() {
  git -C "$1" cat-file -e "$2^{commit}" 2>/dev/null || git -C "$1" fetch -q origin "$2" 2>/dev/null </dev/null || return 1
  git -C "$1" merge-base --is-ancestor HEAD "$2" 2>/dev/null
}

workspace_free() {
  local top=$1 f u c state key url id keys="" urls="" own="[]" list="[]" all one branch dirty ahead oid pushed rows
  branch=$(git -C "$top" branch --show-current 2>"$errf") || { why="git branch failed"; return 1; }
  for f in $(all_fronts); do
    [ -f "$fronts/$f/units.tsv" ] || continue
    while IFS=$'\t' read -r u c state key url id; do
      within "$c" "$top" || { [ "$state" != closed ] && [ -n "$branch" ] && [ "$(plan_branch "$key" "$id")" = "$branch" ]; } || continue
      [ "$state" = closed ] || [ "$f $u" = "$own_unit" ] || { why="the unit $u of the front $f uses it"; return 1; }
      keys+="$key"$'\n'
      [ "$url" = - ] || urls+="$url"$'\n'
    done < <(awk -F'\t' 'NR > 1 { print $1 "\t" $8 "\t" $12 "\t" $2 "\t" $18 "\t" $3 }' "$fronts/$f/units.tsv")
  done

  dirty=$(git -C "$top" status --porcelain --untracked-files=normal --ignore-submodules=none 2>"$errf") || { why="git status failed"; return 1; }
  [ -z "$dirty" ] || { why="an uncommitted change"; return 1; }
  one=$(local_note "$top")
  [ -z "$one" ] || { why="a local note that the main checkout does not have: $one"; return 1; }
  one=$(local_file "$top" "$(git -C "$top" worktree list --porcelain 2>"$errf" | awk 'NR == 1 { print substr($0, 10) }')")
  [ -z "$one" ] || { why="a local file that changed in it: $one"; return 1; }

  [ -n "$branch$urls" ] || { why="no branch and no PR in the row"; return 1; }
  if [ -n "$branch" ]; then
    list=$(branch_prs "$top" list --head "$branch" --state all) || { why="gh failed: $(head -1 "$errf")"; return 1; }
  fi
  for url in $(sort -u <<<"$urls"); do
    one=$(branch_prs "$top" view "$url") || { why="gh failed: $(head -1 "$errf")"; return 1; }
    own=$(jq -c --argjson one "$one" '. + [$one]' <<<"$own" 2>"$errf") || { why="gh gave no PR for $url"; return 1; }
  done
  all=$(jq -ce --argjson own "$own" 'if type == "array" then $own + . else empty end' <<<"$list" 2>"$errf") || { why="gh gave no PR list"; return 1; }
  why=$(jq -r --argjson own "$own" '
    ([.[] | select(.state == "OPEN")][0].url) as $open
    | if $open then "an open PR: \($open)"
      elif any($own[]; .state != "MERGED") or (length > 0 and (any(.[]; .state == "MERGED") | not)) then "a PR closed with no merge"
      else "" end' <<<"$all" 2>"$errf") || { why="gh gave no PR list"; return 1; }
  [ -z "$why" ] || return 1

  ahead=$(git -C "$top" rev-list -n 1 HEAD --not --remotes 2>"$errf") || { why="git rev-list failed"; return 1; }
  if [ -n "$ahead" ]; then
    pushed=0
    for oid in $(jq -r '.[] | select(.state == "MERGED") | .headRefOid // empty' <<<"$all"); do
      ! merged_with "$top" "$oid" || pushed=1
    done
    [ "$pushed" = 1 ] || { why="a commit that is not pushed"; return 1; }
  fi

  urls=$(printf '%s%s\n' "$urls" "$(jq -r '.[].url // empty' <<<"$all")" | sed '/^$/d')
  if [ -n "$urls" ] && [ -z "$skip_qa" ]; then
    for key in $(sort -u <<<"$keys"); do
      rows=$(sin-flow-qa waiting "$key" 2>"$errf") || { why="sin-flow-qa failed: $(head -1 "$errf")"; return 1; }
      one=$(cut -f3 <<<"$rows" | grep -xF -- "$urls" | head -1) || true
      [ -z "$one" ] || { why="a waiting QA row: $one"; return 1; }
    done
  fi

  read_tabs || { why=$(no_list); return 1; }
  ! somebody_in "$top" "$branch" shells "$dry"
}

no_list() {
  local cause
  cause=$(orca_field .error.message)
  echo "no full tab list from Orca${cause:+: ${cause%%$'\n'*}}"
}

tab_free() {
  local work rc=0 state name=$2 url=$3
  work=$(mktemp -d) || { why="mktemp failed"; return 1; }
  read_tabs || rc=1
  state=$([ "$rc" = 1 ] || tab_col "$1" 5)
  rm -rf "$work"
  [ "$rc" = 0 ] || { why=$(no_list); return 1; }
  case "$state" in
    "" | idle | shell) return 0 ;;
    one-shell) only_watches "$name" "$url" || { why="its background task runs"; return 1; } ;;
    works) why="its agent works"; return 1 ;;
    *) why="Orca gives no state for its agent"; return 1 ;;
  esac
}

kept() { echo "kept: $unit · $1"; }

unit_folder() {
  local front=$1 unit=$2 cwd=$3 url branch
  [ "$cwd" != - ] && [ -d "$cwd" ] || return 1
  ! unit_worktree "$cwd" || return 0
  ! folder_of_branch "$cwd" "$(plan_branch "$(uget "$front" "$unit" key)" "$(uget "$front" "$unit" id)")" || return 0
  url=$(uget "$front" "$unit" pr)
  [ "$url" != - ] && [ "${4:-}" != local ] || return 1
  branch=$(branch_prs "$cwd" view "$url" | jq -r '.headRefName? // empty' 2>/dev/null) || return 1
  folder_of_branch "$cwd" "$branch"
}

drop_workspace() {
  local front=$1 unit=$2 handle=$3 cwd top out rc=0 work
  cwd=$(uget "$front" "$unit" cwd)
  [ "$cwd" != - ] && [ -d "$cwd" ] || return 0
  [ "$(uget "$front" "$unit" place)" = local ] || { kept "a cloud unit"; return 0; }
  [ -n "$errf" ] || errf=$(mktemp) || { kept "mktemp failed"; return 0; }
  top=$(unit_folder "$front" "$unit" "$cwd") || { kept "not a linked git worktree"; return 0; }
  work=$(mktemp -d) || { kept "mktemp failed"; return 0; }
  printf '%s\n' "$handle" > "$work/closed"
  : > "$work/shut_names"
  workspace_free "$top" || rc=1
  rm -rf "$work"
  [ "$rc" = 0 ] || { kept "$why"; return 0; }
  if out=$("$bin/sin-flow-worktree" --remove "$top" 2>&1) || [ ! -d "$top" ]; then
    echo "removed: $unit · $top"
  else
    kept "the removal failed: ${out%%$'\n'*}"
  fi
}

qa_row() {
  local front=$1 unit=$2 key id url cwd rows sha
  key=$(uget "$front" "$unit" key)
  url=$(uget "$front" "$unit" pr)
  cwd=$(uget "$front" "$unit" cwd)
  [[ $(uget "$front" "$unit" stage) =~ ^(sin-flow:)?exec$ ]] && [ "$url" != - ] || return 0
  case "$("$prof" "$key" get qa.check 2>/dev/null || true)" in on | manual) ;; *) return 0 ;; esac
  rows=$(sin-flow-qa waiting "$key" 2>/dev/null) || { echo "QA: sin-flow-qa failed, no row for $url"; return 0; }
  ! grep -qF -- "$url"$'\t' <<<"$rows"$'\n'"$(cat "$FLOW_HOME/qa.tsv" 2>/dev/null)" || return 0
  id=$(uget "$front" "$unit" target | sed -n 's#.*/work/[^/]*/\([^/]*\)/.*#\1#p')
  [ -n "$id" ] || id=$(uget "$front" "$unit" id)
  [ -d "$cwd" ] || cwd=$PWD
  sha=$(cd "$cwd" && "$bin/sin-flow-gh" pr view "$url" --json mergeCommit 2>/dev/null </dev/null | jq -r '.mergeCommit.oid? // empty' 2>/dev/null) || sha=""
  if [ -z "$sha" ] || ! rows=$(sin-flow-qa wait "$key" "$id" "$sha" "$url"); then echo "QA: no row for $url"; return 0; fi
  echo "QA: ${rows:-$id waits}"
}

cmd_close() {
  [ $# -ge 2 ] || usage
  local front=$1 unit=$2 stop=${3:-} state place dispatch handle=-
  need_front "$front"
  only_coord "$front"
  need_unit "$front" "$unit"
  state=$(uget "$front" "$unit" state)
  [ "$state" != live ] || [ "$stop" = --stop ] || die 1 "$unit is live: pass --stop to close it"
  place=$(uget "$front" "$unit" place)
  if [ "$place" = local ]; then
    dispatch=$(uget "$front" "$unit" dispatch)
    handle=$(uget "$front" "$unit" handle)
    [ -n "$errf" ] || errf=$(mktemp)
    case "$stop:$state" in
      :pr | :merged | :done)
        [ "$handle" = - ] || tab_free "$handle" "$(uget "$front" "$unit" title)" "$(uget "$front" "$unit" pr)" ||
          { kept "$why, close it later or with --stop"; exit 3; } ;;
    esac
    [ "$handle" = - ] || stop_agent "$handle"
    if [ "$dispatch" != - ]; then
      run_orca orchestration worker-release --dispatch "$dispatch" || echo "release: $(orca_msg)" >&2
    fi
    if [ "$handle" != - ] && ! run_orca terminal close --terminal "$handle" --tab; then
      tab_gone || { echo "close: $(orca_msg)"; exit 4; }
    fi
  fi
  uset "$front" "$unit" state closed
  echo "closed: $unit"
  [ "$state" != merged ] || qa_row "$front" "$unit"
  case "$stop:$state" in :merged | :done) drop_workspace "$front" "$unit" "$handle" ;; esac
}

cmd_sweep() {
  local who
  case "$*" in "" | --dry) ;; *) usage ;; esac
  who=$(cmd_whoami)
  case "$who" in
    "coordinator "* | "worker "*) who=$(cut -d' ' -f2 <<<"$who") ;;
    *)
      [ -n "${1:-}" ] || [ "$(pref close_finished)" = on ] || die 1 "only a coordinator does this"
      who=- ;;
  esac
  sweep "$who" "${1:+1}"
}

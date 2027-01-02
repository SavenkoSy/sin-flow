pr_fields=number,url,state,isDraft,headRefOid,headRefName,baseRefName,mergeCommit,mergeStateStatus,reviewDecision,reviewRequests,latestReviews,reviews,comments,author,statusCheckRollup
sweeps="$FLOW_HOME/sweep"
work=""
dry=""
mine=""
acted=""
tabs_read=""
qa_ids=""
opened=0

did() { acted=1; printf '%s\n' "$1"; [ -n "$dry" ] || printf '%s\t%s\n' "$(now)" "$1" >> "$sweeps/log"; }
keeps() { grep -qxF -- "kept: $1 · $2" "$work/kept" 2>/dev/null || printf 'kept: %s · %s\n' "$1" "$2" >> "$work/kept"; }
notes() { [ -z "$dry" ] || grep -qF -- "kept: $1 · " "$work/kept" || keeps "$1" "$2"; }

no_front() {
  local handle marker="$sweeps/gone-$1"
  [ "$1" != - ] || return 0
  [ -n "$tabs_read" ] || return 1
  handle=$(cut -f2 "$fronts/$1/coordinator" 2>/dev/null || true)
  if [ -n "$handle" ] && [ -n "$(tab_col "$handle" 1)" ]; then
    [ -n "$dry" ] || rm -f "$marker"
    return 1
  fi
  [ -n "$dry" ] || [ -e "$marker" ] || touch "$marker"
  [ -n "$(find "$marker" -mmin +1440 2>/dev/null)" ]
}

in_scope() { [ "$1" = "$mine" ] || no_front "$1"; }

registry_rows() {
  local f
  {
    for f in $(all_fronts); do
      awk -F'\t' -v OFS='\t' -v f="$f" 'NR > 1 && $9 == "local" && $13 != "-" {
        print ($12 == "closed" ? 2 : 1), $13, $8, $4, $3, $2, $18, f, $1, $12, ($19 == "" || $19 == "-" ? f "-" $1 : $19), $20 }' "$fronts/$f/units.tsv"
    done
    [ ! -f "$FLOW_HOME/tabs.tsv" ] || awk -F'\t' -v OFS='\t' '$1 ~ /^[0-9]/ && NF >= 8 {
      print 3, $2, $3, $4, $5, "-", "-", $6, "-", "-", $8, $1 }' "$FLOW_HOME/tabs.tsv"
  } | awk -F'\t' -v OFS='\t' '{ for (i = 2; i <= NF; i++) if ($i == "") $i = "-"; sub(/^sin-flow:/, "", $4); print }'
}
registry() { registry_rows | sort -s -n -k1,1 | awk -F'\t' '!seen[$2]++' | cut -f2-; }

read_tabs() {
  local list
  run_orca terminal list --limit 500 && jq -e '.result.truncated != true and (.result.terminals | type) == "array"' <<<"$raw" >/dev/null 2>&1 || return 1
  list=$raw
  run_orca worktree ps --limit 500 && jq -e '.result.truncated != true and (.result.worktrees | type) == "array"' <<<"$raw" >/dev/null 2>&1 || return 1
  printf '%s\n%s\n' "$list" "$raw" | jq -rs --argjson now "$(date +%s)" '
    (.[1].result.worktrees | map(.agents[]? | select(.address != null) | {key: .address, value: .}) | from_entries) as $agents
    | .[0].result.terminals[] | $agents[.handle] as $a
    | [.handle, .worktreePath // "-", .agentIdentity // "-",
       (if .lastOutputAt then $now - (.lastOutputAt / 1000 | floor) else "-" end),
       (if (.verdict // "live") != "live" then "unknown"
        elif .agentIdentity == null then "shell"
        elif $a == null then "unknown"
        elif $a.state == "done" then "idle"
        elif $a.state == "working" and $a.workingMode == "monitoring" and $a.mainAgent.state == "done"
          and ($a.subagents // [] | length) == 0 and $a.programStatus.message == "1 shell still running" then "one-shell"
        else "works" end),
       (($a.mainAgent.stateStartedAt // $a.stateStartedAt // 0) / 1000 | floor),
       (.preview // "" | split("\n") | map(select(startswith("❯")) | ltrimstr("❯") | gsub("[\\s\u00a0]"; "")) | last // "" | if . == "" then "-" else "text" end)]
    | @tsv' > "$work/tabs.new" 2>/dev/null && mv "$work/tabs.new" "$work/tabs"
}

tab_col() { awk -F'\t' -v h="$1" -v c="$2" '$1 == h { print $c; exit }' "$work/tabs"; }

plan_branch() { sed -n -e '/^## /q' -e 's/^branch:[[:space:]]*\([^[:space:]]*\).*/\1/p' "$FLOW_HOME/work/$1/$2/plan.md" 2>/dev/null | head -1 || true; }

folder_of_branch() {
  local path
  [ -n "$2" ] || return 1
  path=$(git -C "$1" worktree list --porcelain 2>/dev/null | awk -v b="branch refs/heads/$2" '/^worktree / { p = substr($0, 10) } $0 == b { print p; exit }') || return 1
  unit_worktree "${path:--}"
}

uses_folder() {
  local key=$2
  ! within "$1" "$4" || return 0
  [ -n "$5" ] && [ "$3" != - ] || return 1
  [ "$key" != - ] || key=$("$prof" key "$1" 2>/dev/null) || return 1
  [ "$(plan_branch "$key" "$3")" = "$5" ]
}

read_procs() {
  local list="$work/procs"
  (cd / && PATH="$PATH:/usr/sbin" lsof -a -d cwd -u "$(id -u)" -Fpn > "$list.cwd"; ps -axo pid=,command= > "$list.ps") 2>/dev/null || true
  awk '
    FILENAME == ARGV[1] { if (/^p/) pid = substr($0, 2); else if (/^n/) at[pid] = substr($0, 2); next }
    { pid = $1; sub(/^ *[0-9]+ +/, ""); if (pid in at) print at[pid] "\t" $0 " " }' "$list.cwd" "$list.ps" > "$list"
  [ -s "$list" ]
}

proc_in() {
  awk -F'\t' -v top="$1" -v agents="$2" -v name="${3:-}" -v dry="$dry" '
    FILENAME == ARGV[1] { shut[$0]; next }
    $1 != top && index($1, top "/") != 1 { next }
    { split($2, w, " "); cmd = w[1]; sub(/.*\//, "", cmd); sub(/^-/, "", cmd)
      own = match($2, / -n [^ ]+/) ? substr($2, RSTART + 4, RLENGTH - 4) : "" }
    (dry && own in shut) || (name != "" && own != name) { next }
    agents ? cmd ~ /^(claude|codex)$/ : cmd !~ /^(sh|bash|zsh|fish|dash)$/ { print cmd; exit }' "$work/shut_names" "$work/procs"
}

somebody_in() {
  local top=$1 branch=$2 shells=$3 skip_closed=$4 handle cwd stage id key rest quiet state proc
  read_procs || { why="no list of the running processes"; return 0; }
  registry_rows | cut -f2- | awk -F'\t' 'NR == FNR { live[$1]; next } $1 in live' "$work/tabs" - > "$work/known"
  : > "$work/in"
  while IFS=$'\t' read -r handle cwd stage id key rest; do
    ! uses_folder "$cwd" "$key" "$id" "$top" "$branch" </dev/null || printf '%s\n' "$handle" >> "$work/in"
  done < "$work/known"
  while IFS=$'\t' read -r handle cwd _ quiet state rest; do
    [ -z "$skip_closed" ] || ! grep -qxF -- "$handle" "$work/closed" || continue
    [ "$state" != shell ] || [ -n "$shells" ] || continue
    [ "$cwd" = - ] || grep -qxF -- "$handle" "$work/in" || within "$cwd" "$top" || continue
    [ "$state" = shell ] || { why="an agent runs in it"; return 0; }
    if [ "$quiet" = - ]; then
      proc=$(proc_in "$top" "")
      [ -z "$proc" ] || { why="a shell in it runs $proc"; return 0; }
    elif [ "$quiet" -lt 1800 ]; then
      why="a shell in it was in use $((quiet / 60)) min ago"
      return 0
    fi
  done < "$work/tabs"
  [ -n "$(proc_in "$top" 1)" ] || return 1
  why="an agent runs in it"
}

pr_json() {
  local dir=$1 branch=$2 url=$3 file json=""
  file="$work/pr-$(printf '%s\t%s\t%s' "$dir" "$branch" "$url" | cksum | tr ' ' '-')"
  if [ ! -f "$file" ]; then
    if [ -n "$branch" ]; then
      json=$(cd "$dir" && "$bin/sin-flow-gh" pr list --head "$branch" --state all --limit 5 --json "$pr_fields" 2>/dev/null </dev/null) || return 1
      json=$(jq -c '[.[] | select(.state == "OPEN")][0] // (sort_by(.number) | last) // empty' <<<"$json" 2>/dev/null) || return 1
    fi
    if [ -z "$json" ] && [ "$url" != - ]; then
      json=$(cd "$dir" && "$bin/sin-flow-gh" pr view "$url" --json "$pr_fields" 2>/dev/null </dev/null) || return 1
    fi
    printf '%s' "$json" > "$file"
  fi
  cat "$file"
}

pr_not_ready() {
  jq -r --arg who "${2:-}" '
    (.reviewDecision // "") as $d
    | ([.statusCheckRollup[]? | select((.conclusion // .state // "") | IN("FAILURE", "ERROR", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED", "STARTUP_FAILURE")) | .name // .context]) as $red
    | ([.statusCheckRollup[]? | select(((.status // "COMPLETED") != "COMPLETED") or ((.state // "") | IN("PENDING", "EXPECTED")))] | length) as $runs
    | if .isDraft then "the PR is a draft"
      elif $d == "CHANGES_REQUESTED" or any(.latestReviews[]?; .state == "CHANGES_REQUESTED") then "a review asks for changes"
      elif $d == "REVIEW_REQUIRED" or ($d != "APPROVED" and (.reviewRequests // [] | length) > 0) then "the PR waits for a review"
      elif $who != "" and (any(.latestReviews[]?; .state == "APPROVED" and .author.login == $who) | not) then "the PR waits for the approval of its reviewer"
      elif ($red | length) > 0 then "a red check: \($red[0])"
      elif $runs > 0 then "the checks run"
      elif (.mergeStateStatus | IN("CLEAN", "HAS_HOOKS", "BEHIND")) | not then "the merge state is \(.mergeStateStatus)"
      else "" end' <<<"$1"
}

pr_news() {
  local json=$1 since=$2 dir=$3 key=$4 bots counts ignored
  bots=$("$prof" "$key" get review.deploy_bots 2>/dev/null | tr ',' ' ' || true)
  ignored=$("$prof" "$key" get review.ignored_approvers 2>/dev/null | tr ',' ' ' || true)
  counts=$(jq -r --argjson since "$since" --arg bots "$bots" --arg ignored "$ignored" '
    .author.login as $me
    | ($bots | split(" ") | map(select(. != "") | sub("\\[bot\\]$"; ""))) as $skip
    | ($ignored | split(" ") | map(select(. != "") | sub("\\[bot\\]$"; ""))) as $no_yes
    | [(.reviews[]? | select(.state != "APPROVED" or ((.author.login // "") | sub("\\[bot\\]$"; "") | IN($no_yes[]) | not)) | {who: .author.login, at: .submittedAt, plain: (.state == "APPROVED" and (.body // "") == "")}),
       (.comments[]? | {who: .author.login, at: .createdAt, plain: false})]
    | map(select(.who != $me and (((.who // "") | sub("\\[bot\\]$"; "") | IN($skip[])) | not) and .at != null and (.at | fromdateiso8601) > $since))
    | "\(map(select(.plain | not)) | length) \(length)"' <<<"$json") || return 1
  [ "${counts% *}" = 0 ] || return 0
  [ "${counts#* }" != 0 ] || return 1
  [ -n "$(cd "$dir" && "$bin/sin-flow-unanswered" "$(jq -r .url <<<"$json")" 2>/dev/null </dev/null)" ]
}

owner_typed() {
  local slug dir file typed seen="" found=2
  slug=$(printf '%s' "$1" | sed 's/[^A-Za-z0-9]/-/g')
  for dir in "$HOME"/.claude*/projects "$2"/projects; do
    [ -d "$dir/$slug" ] || continue
    dir=$(cd "$dir/$slug" && pwd -P)
    case "$seen" in *"|$dir|"*) continue ;; esac
    seen+="|$dir|"
    found=1
    while IFS= read -r file; do
      typed=$(grep -F '"human"' "$file" | jq -rR --argjson from "$(($(date +%s) - 1800))" '
        fromjson? | select(.type == "user" and .origin.kind? == "human" and (((.timestamp | sub("\\.[0-9]+"; "") | fromdateiso8601)? // $from) >= $from))
        | .message.content | (if type == "array" then map(.text? // "") | join(" ") else tostring end) | gsub("^\\s+"; "")
        | select(test("^(You have [0-9]+ orchestration message|You are working inside Orca|Please carry out this task from my Orca)") | not) | "typed"' 2>/dev/null) || [ -z "$(grep -F '"human"' "$file")" ] || return 2
      [ -z "$typed" ] || return 0
    done < <(find "$dir" -maxdepth 1 -name '*.jsonl' -mmin -31 2>/dev/null)
  done
  return "$found"
}

only_watches() {
  ps -axo pid=,ppid=,command= | awk -v name="$1" -v url="$2" '
    { pid = $1; up[pid] = $2; $1 = ""; $2 = ""; cmd[pid] = $0 " " }
    index(cmd[pid], "sin-flow-watch " url " ") { hit[pid] = 1 }
    END {
      for (p in hit) for (q = up[p]; q > 1; q = up[q]) if (cmd[q] ~ /claude/ && index(cmd[q], " -n " name " ")) found = 1
      exit !found
    }'
}

never_swept() {
  [ "$stage" = coordinator ] || cut -f2 "$fronts"/*/coordinator 2>/dev/null | grep -qxF -- "$handle" ||
    { [ -n "$coord_folder" ] && within "$cwd" "$coord_folder"; }
}

locate() {
  [ "$cwd" != - ] && [ -d "$cwd" ] || return 1
  [ "$key" != - ] || key=$("$prof" key "$cwd" 2>/dev/null) || key=-
  branch=$(plan_branch "$key" "$id")
  if folder=$(unit_worktree "$cwd") || folder=$(folder_of_branch "$cwd" "$branch"); then
    dir=$folder
    branch=$(git -C "$folder" branch --show-current 2>/dev/null)
  else
    folder=""
    dir=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || return 1
  fi
}

has_all() {
  git -C "$1" cat-file -e "$3^{commit}" 2>/dev/null || git -C "$1" fetch -q origin "$3" 2>/dev/null </dev/null || return 1
  git -C "$1" merge-base --is-ancestor "$2" "$3" 2>/dev/null
}

qa_ended() {
  local ids one words
  ids=$(sin-flow-qa waiting "$key" 2>/dev/null) || { why="sin-flow-qa failed"; return 1; }
  ids=$(cut -f1 <<<"$ids")
  IFS=, read -ra words <<<"$id"
  for one in "${words[@]}"; do
    case "$one" in - | all) [ -z "$ids" ] ;; *) ! grep -qxF -- "$one" <<<"$ids" ;; esac || { why="a QA row waits"; return 1; }
  done
  because="the QA check ended"
}

user_merges() {
  local team
  ! has_coordinator || return 1
  [ -z "$("$prof" "$key" get repo.fork 2>/dev/null)" ] || return 1
  case "$("$prof" "$key" get merge.auto 2>/dev/null)" in on | shadow) return 0 ;; esac
  team=$("$prof" "$key" get team 2>/dev/null) || team=""
  [ -n "$team" ] || team=$("$prof" "$key" section Inferred 2>/dev/null | sed -n 's/^team: *//p' | head -1) || team=""
  case "$team" in yes* | true | upstream*) return 1 ;; esac
}

pr_lets_go() {
  local json link pr_state news="" left
  json=$(pr_json "$dir" "$branch" "$url") || { why="GitHub did not answer"; return 1; }
  [ -n "$json" ] || { why="no PR yet"; return 1; }
  link=$(jq -r .url <<<"$json")
  pr_state=$(jq -r .state <<<"$json")
  [ "$agent" = idle ] || only_watches "$name" "$link" || { why="a background task runs"; return 1; }
  because="PR $(tr '[:upper:]' '[:lower:]' <<<"$pr_state"): $link"
  case "$pr_state" in
    MERGED) ;;
    OPEN) why=$(pr_not_ready "$json" "$("$prof" "$key" get merge.after_approval 2>/dev/null || true)"); [ -z "$why" ] || return 1
      ! user_merges || { why="the PR waits for the word of the user"; return 1; } ;;
    *) why="the PR is closed with no merge"; return 1 ;;
  esac
  if [ -n "$branch" ] && git -C "$dir" rev-parse -q --verify "refs/heads/$branch" >/dev/null; then
    has_all "$dir" "refs/heads/$branch" "$(jq -r .headRefOid <<<"$json")" || { why="a commit that the PR does not have"; return 1; }
  fi
  [ -z "$folder" ] || [ -z "$(git -C "$folder" status --porcelain 2>/dev/null)" ] || { why="an uncommitted change"; return 1; }
  [ "$pr_state" = OPEN ] || return 0
  [ "$(tab_col "$handle" 6)" != 0 ] || { why="Orca gives no time of its last turn"; return 1; }
  left=$(cd "$dir" && "$bin/sin-flow-unanswered" "$link" 2>/dev/null </dev/null) || { why="GitHub did not answer"; return 1; }
  ! pr_news "$json" "$(tab_col "$handle" 6)" "$dir" "$key" || news=1
  if [ -n "$news" ] && [ "$agent" = one-shell ]; then why="a new comment, its own watcher wakes it"; return 1; fi
  if [ -n "$left" ] && [ -z "$news" ]; then why="a comment has no answer: ${left:0:80}"; return 1; fi
}

may_close() {
  local need=300 quiet agent rc=0
  why="" because=""
  quiet=$(tab_col "$handle" 4)
  agent=$(tab_col "$handle" 5)
  case "$state" in - | pr | merged | done | closed) ;; *) why="the unit is $state"; return 1 ;; esac
  [ "$stage" != qa ] || [ "$front" != - ] || need=1800
  case "$agent" in idle | one-shell) ;; works) why="it works"; return 1 ;; *) why="Orca gives no state for it"; return 1 ;; esac
  [ "$quiet" != - ] || { why="Orca gives no time of its last output"; return 1; }
  [ "$quiet" -ge "$need" ] || { why="quiet for $((quiet / 60)) min only"; return 1; }
  [ "$(tab_col "$handle" 7)" = - ] || { why="text waits in its input line"; return 1; }
  locate || { why="its folder is no git checkout"; return 1; }
  if [ "$agent" = idle ] && [ "$stage" = qa ]; then qa_ended || return 1; else pr_lets_go || return 1; fi
  owner_typed "$cwd" "$account" || rc=$?
  case "$rc" in 0) why="the owner typed in the last 30 min"; return 1 ;; 2) why="no transcript shows when the owner typed"; return 1 ;; esac
}

close_tab() {
  if [ -z "$dry" ]; then
    run_orca terminal show --terminal "$handle" && [ "$(jq -r '.result.terminal.lastOutputAt | . != null and now - . / 1000 >= 300' <<<"$raw" 2>/dev/null)" = true ] ||
      { keeps "$name" "it works again"; return 1; }
    stop_agent "$handle"
    run_orca terminal close --terminal "$handle" --tab || tab_gone || { keeps "$name" "the close failed: $(orca_msg | head -1)"; return 1; }
  fi
  printf '%s\n' "$handle" >> "$work/closed"
  printf '%s\n' "$name" >> "$work/shut_names"
  did "${dry:+would be }closed: $name · $because"
}

sweep_tabs() {
  local handle cwd stage id key url front unit state name ts folder dir branch account because
  while IFS=$'\t' read -r handle cwd stage id key url front unit state name ts; do
    [ -n "$(tab_col "$handle" 1)" ] && [ "$(tab_col "$handle" 3)" != - ] || continue
    [ "$cwd" != - ] || cwd=$(tab_col "$handle" 2)
    case "$stage" in ingest | plan | exec | qa | -) ;; *) continue ;; esac
    ! never_swept || continue
    account=$(awk -F'\t' -v h="$handle" '$2 == h { a = $7 } END { print a }' "$FLOW_HOME/tabs.tsv" 2>/dev/null)
    may_close </dev/null || { keeps "$name" "$why"; continue; }
    close_tab </dev/null || continue
    [ "$stage" != exec ] || [[ $because != "PR open: "* ]] || watch_set "${because#PR open: }" "$(tab_col "$handle" 6)"
  done < "$work/rows"
}

forget_rows() {
  local file="$FLOW_HOME/tabs.tsv" size ts handle cwd rest old
  [ -z "$dry" ] && [ -f "$file" ] || return 0
  size=$(wc -c < "$file")
  old=$(jq -rn 'now - 86400 | floor | todate')
  while IFS=$'\t' read -r ts handle cwd rest; do
    [[ $ts < $old ]] && [ -z "$(tab_col "$handle" 1)" ] && [ ! -d "$cwd" ] || printf '%s\t%s\t%s\t%s\n' "$ts" "$handle" "$cwd" "$rest"
  done < "$file" > "$file.tmp.$$"
  if [ "$(wc -c < "$file")" = "$size" ] && ! cmp -s "$file" "$file.tmp.$$"; then mv "$file.tmp.$$" "$file"; else rm -f "$file.tmp.$$"; fi
}

sweep_body() {
  local coord_folder f open=""
  for f in closed shut_names seen kept tops tried tabs scope; do : > "$work/$f"; done
  coord_folder=$(pref coordinator_home)
  [ -z "$coord_folder" ] || coord_folder=$(cd "${coord_folder/#\~\//$HOME/}" 2>/dev/null && pwd -P) || coord_folder=""
  [ -z "$dry" ] && [ "$(pref close_finished)" != on ] || open=1
  if read_tabs; then tabs_read=1; elif [ -n "$open" ]; then keeps "each tab" "no full tab list from Orca"; fi
  if [ -n "$open" ] && [ -n "$tabs_read" ]; then
    skip_qa=1
    registry > "$work/all"
    for f in $(cut -f7 "$work/all" | sort -u); do ! in_scope "$f" || printf '%s\n' "$f"; done > "$work/scope"
    awk -F'\t' -v OFS='\t' -v mine="$mine" 'FILENAME == ARGV[1] { own[$1]; next } $7 in own { if ($7 != mine && $9 !~ /^(closed|planned)$/) $9 = "-"; print }' "$work/scope" "$work/all" > "$work/rows"
    sweep_tabs
    sweep_folders
    [ -z "$qa_ids" ] || start_qa
    forget_rows
  fi
  skip_qa=""
  sweep_closed
  [ -z "$dry$acted" ] || cat "$work/kept"
  [ -n "$dry" ] || cp "$work/kept" "$sweeps/kept-$mine"
}

sweep() {
  mine=$1 dry=$2
  [ -n "$errf" ] || errf=$(mktemp)
  [ -n "$dry" ] || mkdir -p "$sweeps"
  (
    work=$(mktemp -d) || exit 1
    trap 'rm -rf "$work"' EXIT
    if [ -z "$dry" ]; then
      [ -z "$(find "$sweeps/lock" -maxdepth 0 -mmin +30 2>/dev/null)" ] || rmdir "$sweeps/lock" 2>/dev/null
      mkdir "$sweeps/lock" 2>/dev/null || { echo "sweep: another sweep runs" >&2; exit 3; }
      trap 'rm -rf "$work"; rmdir "$sweeps/lock" 2>/dev/null' EXIT
    fi
    sweep_body
    exit 0
  ) || return $?
}

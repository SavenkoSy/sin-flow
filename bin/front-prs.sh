prs_header=$'unit\tverdict\twhy\tkey\tpr\thead\tbase\tsize\ttalk'
migration_re='(^|/)(migrations?|migrate|drizzle)/|(^|/)db/(structure\.sql|schema\.rb)$'
ci_re='^\.github/(workflows|actions)/|^\.circleci/|^\.gitlab-ci|^\.?azure-pipelines|(^|/)Jenkinsfile$'
gh_me=""

fgh() { "$bin/sin-flow-gh" "$@" </dev/null; }
field_of() { "$prof" "$1" get "$2" 2>/dev/null || true; }
base_of() {
  local base
  base=$(field_of "$1" repo.base)
  [ -n "$base" ] || base=$("$prof" "$1" section Inferred 2>/dev/null | sed -n 's/^base: \([^ ;]*\).*/\1/p' | head -1)
  printf '%s' "$base"
}
slug_of() { local u=${1#https://*/}; printf '%s' "${u%%/pull/*}"; }

repo_word() {
  local line
  line=$(section_of "$1" Decisions | sed -n "s/^.*merge: $2 into \([^ ]*\)/\1/p; s/^.*merge: $2 \(none\).*/\1/p" | tail -1)
  if [ -n "$line" ]; then printf '%s\tfront.md\n' "$line"; return 0; fi
  line=$(field_of "$2" coordinator.merge)
  [ -z "$line" ] || printf '%s\tthe profile %s\n' "$line" "$2"
}
word_base() { local w; w=$(repo_word "$1" "$2"); w=${w%%[[:space:]]*}; [ "$w" = none ] || printf '%s' "$w"; }
word_human() { case "$(repo_word "$1" "$2")" in *" with human-path"*) return 0 ;; esac; return 1; }
pr_word() { section_of "$1" Decisions | grep -qF "merge: $2 at ${3:0:9} "; }

cmd_word() {
  [ $# -ge 4 ] || usage
  local front=$1 kind=$2 name=$3 what head quote
  need_front "$front"
  only_coord "$front"
  what="merge: $name"
  case "$kind" in
    repo)
      [ $# -eq 5 ] || [ "$#:${6:-}" = 6:human-path ] || usage
      "$prof" "$name" file >/dev/null 2>&1 || die 1 "no profile $name"
      if [ "$4" = none ]; then what+=" none"; else what+=" into $4"; fi
      [ $# -eq 5 ] || what+=" with human-path"
      quote=$5 ;;
    pr)
      [ $# -eq 4 ] || usage
      need_unit "$front" "$name"
      head=$(fgh pr view "$(uget "$front" "$name" pr)" --json headRefOid --jq .headRefOid 2>/dev/null) || head=""
      [ -n "$head" ] || die 4 "cannot read the head of the PR of $name"
      what+=" at ${head:0:9}"
      quote=$4 ;;
    *) usage ;;
  esac
  quote=$(one_line "$quote")
  [ -n "$quote" ] || die 2 "the words of the owner are empty"
  section_add "$front" Decisions "- $(date -u '+%Y-%m-%d %H:%M') UTC. $what · \"$quote\""
  echo "$what"
}

cmd_settle() {
  [ $# -eq 4 ] || usage
  local front=$1 unit=$2 reason=$3 head
  need_front "$front"
  only_coord "$front"
  need_unit "$front" "$unit"
  case "$reason" in gate | review) ;; *) die 2 "only gate and review are yours to settle, not $reason" ;; esac
  head=$(fgh pr view "$(uget "$front" "$unit" pr)" --json headRefOid --jq .headRefOid 2>/dev/null) || head=""
  [ -n "$head" ] || die 4 "cannot read the head of the PR of $unit"
  add_log "$front" coordinator "settle $unit $reason ${head:0:9} $4"
  echo "settled: $unit $reason at ${head:0:9}"
}
settled() { grep -qF $'\t'"settle $2 $3 ${4:0:9} " "$fronts/$1/log.tsv"; }

rights_of() {
  local front=$1 key=$2 base slug word source got rule branch quote
  base=$(base_of "$key")
  slug=$(field_of "$key" repo.slug)
  IFS=$'\t' read -r word source < <(repo_word "$front" "$key") || true
  branch=${word%%[[:space:]]*}
  case "$branch" in "" | none) echo "$key: the owner merges, base ${base:-unknown}. No standing word. ASK him before he goes"; return 0 ;; esac
  quote=$(sed -n 's/^[^"]*\("[^"]*"\).*/\1/p' <<<"$word")
  printf '%s: this coordinator merges into %s%s, by his word in %s%s' "$key" "$branch" "$([ "$branch" = "$base" ] || echo " (NOT the base ${base:-unknown})")" "$source" "${quote:+: $quote}"
  if word_human "$front" "$key"; then printf ' · his: a visible change, the PR of another person'; else printf ' · his: a visible change, CI files, the PR of another person'; fi
  got=$(fgh repo view "$slug" --json viewerPermission,squashMergeAllowed,mergeCommitAllowed,rebaseMergeAllowed 2>/dev/null \
    | jq -r --arg m "$(merge_method)" '
        ({squash: .squashMergeAllowed, merge: .mergeCommitAllowed, rebase: .rebaseMergeAllowed}[$m]) as $ok
        | if (.viewerPermission | IN("WRITE", "MAINTAIN", "ADMIN")) and $ok then "GitHub allows \($m)" else "GAP: GitHub gives \(.viewerPermission), \($m) allowed: \($ok)" end' 2>/dev/null) || got=""
  printf ' · %s' "${got:-GAP: GitHub gave no answer}"
  if [ -n "$auto_rules" ]; then
    rule=$(jq -r --arg s "$slug" '([.allow[]? | select(contains($s) and contains("sin-flow-front merge"))][0] // empty) | split(":")[0] | .[:40]' <<<"$auto_rules" 2>/dev/null) || rule=""
    if [ -n "$rule" ]; then printf ' · the auto mode rule "%s" names it' "$rule"; else printf ' · GAP: no auto mode rule names `sin-flow-front merge` for %s' "$slug"; fi
  fi
  echo
}
auto_rules=""
merge_method() { local m; m=$(pref merge); printf '%s' "${m:-squash}"; }
rights() {
  local front=$1 key keys
  shift
  keys=$({ [ $# -eq 0 ] || printf '%s\n' "$@"; awk -F'\t' 'NR > 1 && $2 != "-" && $12 !~ /^(merged|done|closed)$/ { print $2 }' "$fronts/$front/units.tsv"; } | awk 'NF && !seen[$0]++')
  [ -n "$keys" ] || return 0
  ! command -v claude >/dev/null 2>&1 || auto_rules=$(claude auto-mode config </dev/null 2>/dev/null) || auto_rules=""
  for key in $keys; do rights_of "$front" "$key"; done
  [ -z "$auto_rules" ] || echo "The permission check has no dry run. Test it now: run \`sin-flow-front merge $front\` in this session."
}
cmd_rights() { [ $# -ge 1 ] || usage; need_front "$1"; rights "$@"; }

cloud_pr() {
  local front=$1 unit=$2 key id url
  key=$(uget "$front" "$unit" key) id=$(uget "$front" "$unit" id)
  url=$(sed -n "s#^Plan $id: shipped .*\(https://[^ ]*/pull/[0-9]*\).*#\1#p" "$FLOW_HOME/work/$key/$id/progress.md" 2>/dev/null | tail -1) || url=""
  [ -z "$url" ] || uset "$front" "$unit" pr "$url" state pr
}
pr_units() {
  local unit
  for unit in $(awk -F'\t' 'NR > 1 && $9 == "cloud" && $18 == "-" && $12 == "live" { print $1 }' "$fronts/$1/units.tsv"); do cloud_pr "$1" "$unit"; done
  awk -F'\t' 'NR > 1 && $18 ~ /^http/ && $12 !~ /^(merged|done|closed|planned)$/ { print $1 "\t" $2 "\t" $18 "\t" $12 }' "$fronts/$1/units.tsv"
}

read_pr() { fgh pr view "$1" --json number,title,author,state,isDraft,baseRefName,headRefOid,mergeStateStatus,reviewDecision,additions,deletions,changedFiles,files,reviews,comments,statusCheckRollup,mergeCommit 2>/dev/null; }
checks_jq='
  [.statusCheckRollup[]? | {name: (.name // .context), at: (.startedAt // .completedAt // ""), end: ((.conclusion // "") | if . == "" then null else . end), state: .state}]
  | group_by(.name) | map(max_by(.at) | {name, end: (.end // .state // "PENDING")})
  | {red: map(select(.end | IN("FAILURE", "ERROR", "TIMED_OUT", "CANCELLED", "STARTUP_FAILURE", "ACTION_REQUIRED")) | .name), run: map(select(.end | IN("PENDING", "EXPECTED", "QUEUED", "IN_PROGRESS")) | .name)}'

verdict() {
  local front=$1 unit=$2 key=$3 url=$4 state=$5 pr=$6 base head author red run decision reasons r mine
  IFS=$'\t' read -r r base head author red run < <(jq -r "($checks_jq) as \$c | [.state, .baseRefName, .headRefOid, .author.login, (\$c.red[:3] | join(\", \")), (\$c.run | length)] | map(tostring | if . == \"\" then \"-\" else . end) | @tsv" <<<"$pr") || { printf 'unread\tgh gave no PR\n'; return 0; }
  case "$r" in MERGED) printf 'merged\t%s\n' "$(jq -r '.mergeCommit.oid // "-"' <<<"$pr")"; return 0 ;; CLOSED) printf 'closed\tclosed with no merge\n'; return 0 ;; esac
  [ "$(jq -r .mergeStateStatus <<<"$pr")" != DIRTY ] || { printf 'work\ta conflict with %s\n' "$base"; return 0; }
  [ "$red" = - ] || { printf 'work\tred: %s\n' "$red"; return 0; }
  [ "$run" = 0 ] || { printf 'runs\tthe checks run\n'; return 0; }
  case "$(jq -r '.reviewDecision // ""' <<<"$pr")" in
    APPROVED) ;;
    CHANGES_REQUESTED) printf 'work\tthe reviewer asks for changes\n'; return 0 ;;
    REVIEW_REQUIRED) printf 'runs\tno review yet\n'; return 0 ;;
    *) [ -z "$(field_of "$key" review.request)" ] || pr_word "$front" "$unit" "$head" || { printf 'runs\tno review yet\n'; return 0; } ;;
  esac
  [ "$state" = pr ] || { printf 'runs\tthe worker did not report it as ready\n'; return 0; }
  mine=0
  ! pr_word "$front" "$unit" "$head" || mine=1
  if [ "$mine" = 0 ]; then
    [ "$(word_base "$front" "$key")" = "$base" ] || { printf 'his\tno standing word for a merge into %s\n' "$base"; return 0; }
    [ "$author" = "$gh_me" ] || { printf 'his\ta PR of %s\n' "$author"; return 0; }
  fi
  IFS=$'\t' read -r decision reasons < <(awk -F'\t' -v u="$url" -v h="$head" '$3 == u && $4 == h { r = $6 "\t" $7 } END { if (r != "") print r }' "$FLOW_HOME/automerge.tsv" 2>/dev/null) || true
  if [ -z "${decision:-}" ]; then
    if [ "$mine" = 1 ]; then printf 'ready\this word for this head\n'; else printf 'work\trun sin-flow-automerge on %s: it has no line for this head\n' "$url"; fi
    return 0
  fi
  [ "$decision" != merge ] || { printf 'ready\tgreen\n'; return 0; }
  local his="" own=""
  for r in $(tr ',' ' ' <<<"$reasons"); do
    case "$r" in
      state) ;;
      human-path) [ "$mine" = 1 ] || word_human "$front" "$key" || his+=" $r" ;;
      gate | review) settled "$front" "$unit" "$r" "$head" || own+=" $r" ;;
      *) [ "$mine" = 1 ] || his+=" $r" ;;
    esac
  done
  if [ -n "$own" ]; then printf 'work\tsettle:%s\n' "$own"
  elif [ -n "$his" ]; then printf 'his\t%s\n' "${his# }"
  else printf 'ready\tgreen\n'; fi
}

read_prs() {
  local front=$1 dir=${2:-} unit key url state pr v why out="$fronts/$1/prs.tsv"
  printf '%s\n' "$prs_header" > "$out.tmp.$$"
  [ -n "$gh_me" ] || gh_me=$(fgh api user --jq .login 2>/dev/null) || gh_me=""
  while IFS=$'\t' read -r unit key url state; do
    [ -n "$unit" ] || continue
    v="" why=""
    if pr=$(read_pr "$url") && [ -n "$pr" ]; then IFS=$'\t' read -r v why < <(verdict "$front" "$unit" "$key" "$url" "$state" "$pr"); else v=unread why="gh gave no answer"; fi
    if [ "$v" = unread ] && grep "^$unit"$'\t' "$out" >> "$out.tmp.$$" 2>/dev/null; then continue; fi
    row "$unit" "$v" "$why" "$key" "$url" "$(jq -r '.headRefOid // "-"' <<<"$pr" 2>/dev/null)" "$(jq -r '.baseRefName // "-"' <<<"$pr" 2>/dev/null)" \
      "$(jq -r '(.additions // 0) + (.deletions // 0)' <<<"$pr" 2>/dev/null)" \
      "$(jq -r '.author.login as $me | [.reviews[]?, .comments[]? | select(.author.login != $me)] | length' <<<"$pr" 2>/dev/null)" >> "$out.tmp.$$"
    if [ "$v" = merged ]; then
      after_merge "$front" "$key" "$unit" "$url" "$why" > /dev/null
      [ "$need_qa" = 0 ] || : > "$fronts/$front/.qa-$key"
      need_qa=0
    fi
    [ -z "$dir" ] || [ "$v" != ready ] || pr_files "$url" "$pr" > "$dir/$unit.files"
  done < <(pr_units "$front")
  mv "$out.tmp.$$" "$out"
  touched=$front
}
pr_files() {
  if [ "$(jq -r '.changedFiles // 0' <<<"$2")" -gt 100 ]; then
    fgh api --paginate "repos/$(slug_of "$1")/pulls/${1##*/}/files?per_page=100" --jq '.[].filename'
  else jq -r '.files[]?.path' <<<"$2"; fi
}

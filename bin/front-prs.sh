prs_header=$'unit\tverdict\twhy\tkey\tpr\thead\tbase\tsize\ttalk\ttitle'
migration_re='(^|/)(migrations?|migrate|drizzle)/|(^|/)db/(structure\.sql|schema\.rb)$'
ci_re='^\.github/(workflows|actions)/|^\.circleci/|^\.gitlab-ci|^\.?azure-pipelines|(^|/)Jenkinsfile$'
gh_me=""
words_off="$FLOW_HOME/merge-off.tsv"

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
  local line at
  line=$(section_of "$1" Decisions | sed -n "s/^.*merge: $2 into \([^ ]*\)/\1/p; s/^- \([0-9-]* [0-9:]* UTC\)\. merge: $2 none .*/none \1/p; s/^.*merge: $2 none.*/none/p; s/^.*merge: $2 as the profile says .*/profile/p" | tail -1)
  case "$line" in "" | profile) ;; none*) printf 'none\t%s\n' "${line#none}"; return 0 ;; *) printf '%s\tfront.md\n' "$line"; return 0 ;; esac
  line=$(field_of "$2" coordinator.merge)
  at=$(word_off "$2" "$line")
  if [ -n "$at" ]; then printf 'none\t %s\n' "$at"; return 0; fi
  [ -z "$line" ] || printf '%s\tthe profile %s\n' "$line" "$2"
}
word_base() { local w; w=$(repo_word "$1" "$2"); w=${w%%[[:space:]]*}; [ "$w" = none ] || printf '%s' "$w"; }
word_human() { case "$(repo_word "$1" "$2")" in *" with human-path"*) return 0 ;; esac; return 1; }
pr_word() {
  section_of "$1" Decisions | awk -v yes="merge: $2 at ${3:0:9} into $4${5:-} " -v stop="merge: $(uget "$1" "$2" key) none " '
    { sub(/ · ".*/, " ") }
    index($0, yes) { f = 1 }
    index($0, stop) { f = 0 }
    END { exit !f }'
}
word_off() {
  [ -n "$2" ] && [ -f "$words_off" ] || return 0
  awk -F'\t' -v k="$1" 'BEGIN { w = ARGV[2]; ARGV[2] = "" } $2 == k && $3 == w { at = $4 == "off" ? $1 : "" } END { print at }' "$words_off" "$(cell "$2")"
}
turn_profile() {
  local key=$1 to=$2 line
  line=$(field_of "$key" coordinator.merge)
  [ -z "$line" ] || row "$(date -u '+%Y-%m-%d %H:%M') UTC" "$key" "$line" "$to" "$3" >> "$words_off"
}
stopped_in() { case "$(repo_word "$1" "$2")" in none*) return 0 ;; esac; return 1; }
other_fronts() {
  local front=$1 key=$2 what=$3 quote=$4 one
  for one in $(all_fronts); do
    [ "$one" != "$front" ] || continue
    if [ "$what" = none ]; then [ -n "$(word_base "$one" "$key")" ] || awk -F'\t' -v k="$key" 'NR > 1 && $2 == k { f = 1 } END { exit !f }' "$fronts/$one/units.tsv" || continue
    else stopped_in "$one" "$key" || continue; fi
    section_add "$one" Decisions "- $(date -u '+%Y-%m-%d %H:%M') UTC. merge: $key $what · \"$quote\", said in the front $front"
    echo "the front $one too: $what"
  done
}
auto_gap() { case "$(field_of "$1" merge.auto)" in on | shadow) ;; *) printf 'GAP: the profile %s has no `merge.auto: shadow`, so nothing judges its PRs and each one needs his own yes. ASK him for the key' "$1" ;; esac; }

cmd_word() {
  [ $# -ge 4 ] || usage
  local front=$1 kind=$2 name=$3 what head base draft quote
  need_front "$front"
  only_coord "$front"
  what="merge: $name"
  case "$kind" in
    repo)
      [ $# -eq 5 ] || [ "$#:${6:-}" = 6:human-path ] || usage
      "$prof" "$name" file >/dev/null 2>&1 || die 1 "no profile $name"
      case "$4" in
        none) what+=" none" ;;
        profile) [ -n "$(field_of "$name" coordinator.merge)" ] || die 1 "the profile $name has no coordinator.merge"; what+=" as the profile says" ;;
        *) what+=" into $4" ;;
      esac
      [ $# -eq 5 ] || what+=" with human-path"
      quote=$5 ;;
    pr)
      [ $# -eq 4 ] || usage
      need_unit "$front" "$name"
      read -r head base draft < <(fgh pr view "$(uget "$front" "$name" pr)" --json headRefOid,baseRefName,isDraft --jq '"\(.headRefOid) \(.baseRefName) \(.isDraft)"' 2>/dev/null) || head=""
      [ -n "$head" ] || die 4 "cannot read the head of the PR of $name"
      what+=" at ${head:0:9} into $base"
      [ "$draft" != true ] || what+=" as a draft"
      quote=$4 ;;
    *) usage ;;
  esac
  quote=$(one_line "$quote")
  [ -n "$quote" ] || die 2 "the words of the owner are empty"
  section_add "$front" Decisions "- $(date -u '+%Y-%m-%d %H:%M') UTC. $what · \"$quote\""
  echo "$what"
  case "$kind:$4" in
    repo:none) other_fronts "$front" "$name" none "$quote"; turn_profile "$name" off "$quote" ;;
    repo:profile) other_fronts "$front" "$name" "as the profile says" "$quote"; turn_profile "$name" on "$quote"; auto_gap "$name" ;;
    repo:*) auto_gap "$name" ;;
  esac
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
  case "$branch" in
    "")
      if [ -n "$(field_of "$key" merge.by)" ] && read_me && quote=$(merger_of "$key") && [ -n "$quote" ]; then echo "$key: $quote merges, base ${base:-unknown}, as the profile says. A reminder to that person needs the yes of the owner"; return 0; fi
      echo "$key: the owner merges, base ${base:-unknown}. No standing word. ASK him before he goes"; return 0 ;;
    none)
      printf '%s: the owner merges, base %s. STOPPED: he took his word back%s. A newer word of his starts it: sin-flow-front word %s repo %s %s "<his words>"\n' "$key" "${base:-unknown}" "${source:+ at ${source# }}" "$front" "$key" "${base:-<branch>}"
      [ -z "$(field_of "$key" coordinator.merge)" ] || echo "$key: \`profile\` in place of the branch starts the word of the profile again, in each front"
      return 0 ;;
  esac
  quote=$(sed -n 's/^[^"]*\("[^"]*"\).*/\1/p' <<<"$word")
  printf '%s: this coordinator merges into %s%s, by his word in %s%s' "$key" "$branch" "$([ "$branch" = "$base" ] || echo " (NOT the base ${base:-unknown})")" "$source" "${quote:+: $quote}"
  if word_human "$front" "$key"; then printf ' · his: a visible change, the PR of another person'; else printf ' · his: a visible change, CI files, the PR of another person'; fi
  got=$(fgh repo view "$slug" --json viewerPermission,squashMergeAllowed,mergeCommitAllowed,rebaseMergeAllowed 2>/dev/null \
    | jq -r --arg m "$(merge_method)" '
        ({squash: .squashMergeAllowed, merge: .mergeCommitAllowed, rebase: .rebaseMergeAllowed}[$m]) as $ok
        | if (.viewerPermission | IN("WRITE", "MAINTAIN", "ADMIN")) and $ok then "GitHub allows \($m)" else "GAP: GitHub gives \(.viewerPermission), \($m) allowed: \($ok)" end' 2>/dev/null) || got=""
  printf ' · %s' "${got:-GAP: GitHub gave no answer}"
  got=$(auto_gap "$key")
  [ -z "$got" ] || printf ' · %s' "$got"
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

read_pr() { fgh pr view "$1" --json number,title,author,state,isDraft,baseRefName,headRefOid,mergeStateStatus,reviewDecision,additions,deletions,changedFiles,files,reviews,comments,statusCheckRollup,mergeCommit,latestReviews 2>/dev/null; }
checks_jq='
  [.statusCheckRollup[]? | {name: (.name // .context), at: (.startedAt // .completedAt // ""), end: ((.conclusion // "") | if . == "" then null else . end), state: .state}]
  | group_by(.name) | map(max_by(.at) | {name, end: (.end // .state // "PENDING")})
  | {red: map(select(.end | IN("FAILURE", "ERROR", "TIMED_OUT", "CANCELLED", "STARTUP_FAILURE", "ACTION_REQUIRED")) | .name), run: map(select(.end | IN("PENDING", "EXPECTED", "QUEUED", "IN_PROGRESS")) | .name)}'

opinions_jq='
  ([.reviews[]? | select(.state | IN("APPROVED", "CHANGES_REQUESTED", "DISMISSED"))] | group_by(.author.login) | map(max_by(.submittedAt // ""))) + [.latestReviews[]?]'
facts_of() {
  jq -r "($checks_jq) as \$c | ($opinions_jq) as \$o
    | [.state, .baseRefName, .headRefOid, .author.login, (\$c.red[:3] | join(\", \")), (\$c.run | length), .isDraft, .reviewDecision,
       ([\$o[] | select(.state == \"CHANGES_REQUESTED\") | .author.login] | unique | join(\", \")),
       ([\$o[] | select(.state == \"APPROVED\") | .author.login] | unique | join(\",\"))]
    | map(tostring | if . == \"\" or . == \"null\" then \"-\" else . end) | @tsv" <<<"$1"
}

talk_left() {
  local key=$1 url=$2 pr=$3 path left
  path=$(field_of "$key" repo.path)
  path=${path/#\~/$HOME}
  [ -d "$path" ] || path=$PWD
  left=$(cd "$path" && "$bin/sin-flow-unanswered" "$url" 2>/dev/null </dev/null) || return 1
  left=$(awk -v me="$gh_me" '$3 != me && $3 !~ /\[bot\]$/ { print; exit }' <<<"$left")
  if [ -z "$left" ] && jq -e 'any(.reviews[]?; .state == "COMMENTED" and (.body // "") != "")' <<<"$pr" >/dev/null; then
    left=$(jq -r --arg me "$gh_me" '[.author.login, $me] as $us | [.comments[]?, .reviews[]? | select(.author.login | IN($us[])) | .createdAt // .submittedAt // ""] | max // ""' <<<"$pr")
    left=$(fgh api --paginate "repos/$(slug_of "$url")/pulls/${url##*/}/reviews" 2>/dev/null | jq -rs --arg at "$left" --arg me "$gh_me" --arg author "$(jq -r .author.login <<<"$pr")" '
      [add // [] | .[] | select(.state == "COMMENTED" and (.body // "") != "" and .user.type != "Bot" and (.user.login | IN($me, $author) | not) and .submitted_at > $at)][0]
      | if . then "review \(.id) \(.user.login) \(.body | gsub("\\s+"; " ") | .[0:100])" else empty end') || return 1
  fi
  printf '%s' "${left#* }"
}

fit() {
  local key=$1 url=$2 pr=$3 left
  left=$(talk_left "$key" "$url" "$pr") || { printf 'unread\tgh gave no comments\n'; return 0; }
  if [ -n "$left" ]; then printf 'work\ta comment has no answer: %s\n' "${left#* }"; else printf 'ready\t%s\n' "$4"; fi
}

no_review() {
  local key=$1 decision=$2 yes=$3 who
  [ "$decision" != REVIEW_REQUIRED ] || { echo "no review yet"; return 0; }
  who=$(field_of "$key" merge.after_approval)
  if [ -n "$who" ]; then case ",$yes," in *",$who,"*) return 0 ;; *) echo "no approval of $who yet"; return 0 ;; esac; fi
  [ "$decision" = APPROVED ] || [ "$yes" != - ] || [ -z "$(field_of "$key" review.request)" ] || echo "no review yet"
}

read_me() { [ -n "$gh_me" ] || gh_me=$(fgh api user --jq .login 2>/dev/null) || gh_me=""; }
merger_of() {
  local who
  who=$(field_of "$1" merge.by)
  [ "$(tr 'A-Z' 'a-z' <<<"$who")" = "$(tr 'A-Z' 'a-z' <<<"$gh_me")" ] || printf '%s' "$who"
}
merger_waits() {
  local who=$1 at got
  [ "$5" != true ] || { printf 'work\tit is a draft, so %s cannot merge it\n' "$who"; return 0; }
  at=$(jq -r --arg who "$who" "($opinions_jq) as \$o | [\$o[] | select(.state == \"APPROVED\" and .submittedAt != null)] as \$yes
    | ([\$yes[] | select((.author.login | ascii_downcase) == (\$who | ascii_downcase)) | .submittedAt] | max)
      // (if .reviewDecision == \"APPROVED\" then [\$yes[].submittedAt] | max else null end) // \"\"" <<<"$4")
  [ -n "$at" ] || { printf 'waits\t%s merges here and has not approved it yet\n' "$who"; return 0; }
  got=$(fit "$2" "$3" "$4" "$who merges, approved $at")
  case "$got" in ready*) printf 'waits%s\n' "${got#ready}" ;; *) printf '%s\n' "$got" ;; esac
}

verdict() {
  local front=$1 unit=$2 key=$3 url=$4 state=$5 pr=$6 r base head author red run draft review no yes decision reasons mine=0 drafted=0 his="" own="" IFS=$' \t\n'
  IFS=$'\t' read -r r base head author red run draft review no yes < <(facts_of "$pr") || { printf 'unread\tgh gave no PR\n'; return 0; }
  case "$r" in MERGED) printf 'merged\t%s\n' "$(jq -r '.mergeCommit.oid // "-"' <<<"$pr")"; return 0 ;; CLOSED) printf 'closed\tclosed with no merge\n'; return 0 ;; esac
  [ "$(jq -r .mergeStateStatus <<<"$pr")" != DIRTY ] || { printf 'work\ta conflict with %s\n' "$base"; return 0; }
  [ "$red" = - ] || { printf 'work\tred: %s\n' "$red"; return 0; }
  [ "$run" = 0 ] || { printf 'runs\tthe checks run\n'; return 0; }
  [ "$no" = - ] && [ "$review" != CHANGES_REQUESTED ] || { printf 'work\tthe reviewer asks for changes%s\n' "$([ "$no" = - ] || echo ": $no")"; return 0; }
  [ -n "$gh_me" ] || { printf 'unread\tgh does not say who is signed in\n'; return 0; }
  ! pr_word "$front" "$unit" "$head" "$base" || mine=1
  r=$(no_review "$key" "$review" "$yes")
  [ -z "$r" ] || [ "$mine:$review" = 1:- ] || { printf 'runs\t%s\n' "$r"; return 0; }
  [ "$state" = pr ] || [ "$mine" = 1 ] || { printf 'runs\tthe worker did not report it as ready\n'; return 0; }
  if [ "$mine" = 0 ]; then
    if [ "$(word_base "$front" "$key")" != "$base" ]; then
      r=$(merger_of "$key")
      if [ -n "$r" ] && [ "$author" = "$gh_me" ]; then merger_waits "$r" "$key" "$url" "$pr" "$draft"; else printf 'his\tno standing word for a merge into %s\n' "$base"; fi
      return 0
    fi
    [ "$author" = "$gh_me" ] || { printf 'his\ta PR of %s\n' "$author"; return 0; }
  fi
  IFS=$'\t' read -r decision reasons < <(awk -F'\t' -v u="$url" -v h="$head" '$3 == u && $4 == h { r = $6 "\t" $7 } END { if (r != "") print r }' "$FLOW_HOME/automerge.tsv" 2>/dev/null) || true
  if [ "$mine" = 1 ]; then ! pr_word "$front" "$unit" "$head" "$base" " as a draft" || drafted=1
  else case ",${reasons:-}," in *,state,*) drafted=1 ;; esac; fi
  if [ -z "${decision:-}" ]; then
    if [ "$mine" = 0 ] && [ -n "$(auto_gap "$key")" ]; then printf 'his\tno merge.auto in the profile %s, so it needs his yes\n' "$key"; return 0; fi
    [ "$mine" = 1 ] || { printf 'work\trun sin-flow-automerge on %s: it has no line for this head\n' "$url"; return 0; }
  fi
  [ "$draft" != true ] || [ "$drafted" = 1 ] || { printf 'his\ta person turned it into a draft after the report\n'; return 0; }
  [ -n "${decision:-}" ] || { fit "$key" "$url" "$pr" "his word for this head"; return 0; }
  [ "$decision" != merge ] || { fit "$key" "$url" "$pr" green; return 0; }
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
  else fit "$key" "$url" "$pr" green; fi
}

read_prs() {
  local front=$1 dir=${2:-} unit key url state pr v why out="$fronts/$1/prs.tsv"
  printf '%s\n' "$prs_header" > "$out.tmp.$$"
  read_me
  while IFS=$'\t' read -r unit key url state; do
    [ -n "$unit" ] || continue
    v="" why=""
    if pr=$(read_pr "$url") && [ -n "$pr" ]; then IFS=$'\t' read -r v why < <(verdict "$front" "$unit" "$key" "$url" "$state" "$pr"); else v=unread why="gh gave no answer" pr=""; fi
    if [ "$v" = merged ] && [ "$state" != pr ] && merged_here "$front" "$unit" "$url"; then continue; fi
    if [ -n "$dir" ] && [ "$v" = ready ] && ! pr_files "$url" "$pr" > "$dir/$unit.files"; then v=unread why="gh gave no list of its files"; fi
    row "$unit" "$v" "$why" "$key" "$url" "$(jq -r '.headRefOid // "-"' <<<"$pr" 2>/dev/null)" "$(jq -r '.baseRefName // "-"' <<<"$pr" 2>/dev/null)" \
      "$(jq -r '(.additions // 0) + (.deletions // 0)' <<<"$pr" 2>/dev/null)" \
      "$(jq -r '.author.login as $me | [.reviews[]?, .comments[]? | select(.author.login != $me)] | length' <<<"$pr" 2>/dev/null)" "$(jq -r '.title // "-"' <<<"$pr" 2>/dev/null)" >> "$out.tmp.$$"
    if [ "$v" = merged ]; then
      after_merge "$front" "$key" "$unit" "$url" "$why" > /dev/null
      [ "$need_qa" = 0 ] || : > "$fronts/$front/.qa-$key"
      need_qa=0
    fi
  done < <(pr_units "$front")
  mv "$out.tmp.$$" "$out"
  touched=$front
}
merged_here() { awk -F'\t' -v t="merged $2 $3" '$3 == t { f = 1 } END { exit !f }' "$fronts/$1/log.tsv"; }
pr_files() {
  if [ "$(jq -r '.changedFiles // 0' <<<"$2")" -gt 100 ]; then
    fgh api --paginate "repos/$(slug_of "$1")/pulls/${1##*/}/files?per_page=100" --jq '.[].filename' 2>/dev/null
  else jq -r '.files[]?.path' <<<"$2"; fi
}

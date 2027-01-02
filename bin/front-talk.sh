late=""

late_answers() {
  awk -F'\t' -v u="$2" 'NR > 1 && $3 == u && $4 != "next" && $9 == "answered-unsent" {
    gsub(/\\[nt]/, " ", $5); gsub(/\\[nt]/, " ", $7)
    print $1 "\tAn answer that came after the hand-off. It replaces the default in the file: " $5 " → " $7 }' "$fronts/$1/mail.tsv"
}
write_brief() {
  local front=$1 unit=$2 stage=$3 target=$4 extra=$5 args
  args=$(printf '%s %s' "$(words "$target" | tr '\n' ' ')" "$(words "$extra" | tr '\n' ' ')" | sed 's/^ *//; s/ *$//')
  brief="$fronts/$front/briefs/$unit-$stage.txt"
  late=$(late_answers "$front" "$unit")
  {
    printf 'Start the skill `sin-flow:%s` with the Skill tool. Arguments: `%s`. You work under the coordinator of the front `%s` as the unit `%s`. Read `%s/skills/coordinator/reference/worker.md` first and follow it.\n' \
      "$stage" "${args:-none}" "$front" "$unit" "$plugin"
    user_words "$front" "$unit"
  } > "$brief"
}
user_words() {
  pick_brief "$1" "$(uget "$1" "$2" after)"
  [ -z "$late" ] || cut -f2- <<<"$late"
}
cloud_words() {
  local more
  late=$(late_answers "$front" "$unit")
  more=$(one_line "$(user_words "$front" "$unit")")
  [ -z "$more" ] || hargs+=("$more")
}
cloud_opened() {
  printf '%s\n' "$out"
  uset "$front" "$unit" state live title "$name"
  case "$out" in "already: "* | *$'\n'"already: "*) ;; *) late_given "$front" ;; esac
  claim_cards "$front" "$unit" || true
}
late_given() {
  local n
  for n in $(cut -f1 <<<"$late"); do tsv_set "$1" mail.tsv "$n" state answered; done
}

cmd_inbox() {
  [ $# -eq 1 ] || usage
  need_front "$1"
  local d="$fronts/$1" rows
  rows=$(awk -F'\t' -v OFS='\t' '
    NR == FNR { state[$1] = $12; next }
    FNR == 1 { h = $0; next }
    $9 == "open" || ($9 == "answered-unsent" && state[$3] != "closed") { if (h != "") { print h; h = "" } gsub(/\\t/, " | ", $5); print }' "$d/units.tsv" "$d/mail.tsv")
  [ -z "$rows" ] || printf '%s\n' "$rows"
  awk -F'\t' -v f="$1" '
    FNR == 1 || $9 != "open" { next }
    NR == FNR { if ($4 == "ask") asked[$3]; next }
    $4 == "next" { print "run now: sin-flow-front next " f " " $1 ($3 in asked ? ", an open question of " $3 " does not hold it" : "") }' "$d/mail.tsv" "$d/mail.tsv"
  open_questions "$1" coordinator
  [ -z "$rows" ] || [ -z "${CLAUDE_CODE_SESSION_ID:-}" ] || awk -F'\t' 'NR > 1 && $9 == "open" { print $1 }' <<<"$rows" > "$d/.seen-$CLAUDE_CODE_SESSION_ID"
}

send_unit() {
  local front=$1 unit=$2 dispatch
  dispatch=$(uget "$front" "$unit" dispatch)
  if [ "${dispatch:--}" = - ]; then send_error="no dispatch for $unit"; return 1; fi
  run_orca orchestration send --to "dispatch:$dispatch" --subject "$3" --body "$4" || { send_error=$(orca_msg); return 1; }
  dispatch=$(orca_field .result.dispatchId)
  [ -z "$dispatch" ] || uset "$front" "$unit" dispatch "$dispatch" task "$(orca_field .result.taskId)"
}

cmd_answer() {
  [ $# -ge 4 ] || usage
  local front=$1 n=$2 who=$3 text="" unit oid q="" short ok=0 send_error="" took="" later
  shift 3
  while [ $# -gt 0 ]; do
    if [ "$1" = --took ]; then took=${2:-}; [ -n "$took" ] || usage; shift 2; else text+="${text:+ }$1"; shift; fi
  done
  [ -n "$text" ] || usage
  need_front "$front"
  only_coord "$front"
  case "$who" in ledger | owner) ;; *) die 2 "answered_by is ledger or owner, not $who" ;; esac
  if [[ $n =~ ^q[0-9]+$ ]]; then
    q=$n
    n=$([ ! -f "$fronts/$front/questions.tsv" ] || tget "$front" questions.tsv "$q" mail)
    [ -n "$n" ] || die 1 "no question $q"
  fi
  [ -n "$q" ] || q=$([ ! -f "$fronts/$front/questions.tsv" ] || awk -F'\t' -v n="$n" 'NR > 1 && $4 == n && $7 == "open" { print $1; exit }' "$fronts/$front/questions.tsv")
  short=""
  [ -z "$q" ] || short=$(tget "$front" questions.tsv "$q" short)
  case "$([ -z "$q" ] || tget "$front" questions.tsv "$q" unit)" in
    pick:*) answer_pick "$front" "$q" "$who" "$took" "$text"; return 0 ;;
    *) [ -z "$took" ] || die 2 "--took is for a pick, and $n is a plain question" ;;
  esac
  if [ "$n" = - ]; then
    [ "$who" != owner ] || decide "$front" "$short" "$text"
    close_question "$front" "$q" "$text"
    echo "answered $q"
    return 0
  fi
  unit=$(tget "$front" mail.tsv "$n" unit)
  [ -n "$unit" ] || die 1 "no mail row $n"
  oid=$(tget "$front" mail.tsv "$n" orca)
  tsv_set "$front" mail.tsv "$n" answer "$text" answered_by "$who" state answered-unsent
  [ "$who" != owner ] || decide "$front" "${short:-$unit $n}" "$text"
  [ -z "$q" ] || close_question "$front" "$q" "$text"
  later=$(awk -F'\t' -v u="$unit" -v n="$n" 'NR > 1 && $3 == u && $4 == "next" && $1 + 0 > n + 0 { s = $9 } END { print s }' "$fronts/$front/mail.tsv")
  if [ "$later" = open ]; then echo "answered $n: the next stage of $unit gets it"; return 0; fi
  if [ -z "$later" ] && [ "$oid" != unsent ] && [ "$oid" != - ]; then
    if run_orca orchestration reply --id "$oid" --body "$text"; then ok=1; else send_error=$(orca_msg); fi
  fi
  [ "$ok" = 1 ] || ! send_unit "$front" "$unit" "answer $n" "$text" || ok=1
  if [ "$ok" = 1 ]; then
    tsv_set "$front" mail.tsv "$n" state answered
    echo "answered $n"
  else
    echo "answered-unsent $n: $send_error"
  fi
}

cmd_steer() {
  [ $# -ge 3 ] || usage
  local front=$1 unit=$2 session handle send_error="" seen=0
  shift 2
  need_front "$front"
  only_coord "$front"
  need_unit "$front" "$unit"
  if [ "$(uget "$front" "$unit" place)" = cloud ]; then
    need_cloud "$front" "$unit"
    sin-flow-cloud steer "$session" "$*"
  else
    handle=$(uget "$front" "$unit" handle)
    [ "$handle" = - ] && seen=1 || agent_seen "$handle" || seen=$?
    if [ "$seen" = 1 ]; then
      uset "$front" "$unit" state planned extra "continue: $*" handle - dispatch - task -
      echo "$unit has no tab now, its next tab gets this text. next: sin-flow-front open $front $unit"
    else
      send_unit "$front" "$unit" "from the coordinator" "$*" || { echo "not sent: $send_error"; exit 4; }
      echo "sent: $unit"
    fi
  fi
  add_log "$front" coordinator "steer $unit: $*"
}

cmd_tell() {
  [ $# -ge 3 ] || usage
  local front=$1 to=$2 run
  shift 2
  need_front "$front"
  need_front "$to"
  only_coord "$front"
  run=$(cut -f1 "$fronts/$to/coordinator" 2>/dev/null || true)
  [ -n "$run" ] || die 1 "no coordinator runs $to"
  run_orca orchestration send --to "run:$run" --subject "from the coordinator of $front" --body "$*" || die 4 "not sent: $(orca_msg)"
  add_log "$front" coordinator "tell $to: $*"
  echo "told: $to"
}

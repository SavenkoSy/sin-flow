questions_header=$'q\tts\tunit\tmail\tshort\ttext\tstate\tanswer'
places_header=$'unit\tplace\twhy\taccount\taccount_why\tts'
front_words='Now|running|From you|Next|Done|nothing|Goal|First|Then|Not now|What can break it|Changed from your words|merge|Decide|My pick|Checked|Not checked|one number, or none and what to change|is approved and green. Please merge it'
words_read=""

label() {
  if [ -z "$words_read" ]; then words_own=$(pref front_words); words_read=1; fi
  awk -v n="$1" -v own="$words_own" -v base="$front_words" 'BEGIN { split(own, o, "|"); split(base, b, "|"); w = o[n]; gsub(/^ +| +$/, "", w); print (w != "" ? w : b[n]) }'
}
one_line() { printf '%s' "$1" | tr '\n\t' '  ' | sed 's/  */ /g; s/^ //; s/ $//'; }

section_set() {
  local f="$fronts/$1/front.md" head="## $2"
  [ -f "$f" ] || return 0
  lock "$1"
  BODY=$3 HEAD=$head awk '
    function put() { print ENVIRON["HEAD"] "\n\n" ENVIRON["BODY"] "\n"; done = 1 }
    BEGIN { while ((getline line < ARGV[1]) > 0) if (line == ENVIRON["HEAD"]) known = 1; close(ARGV[1]) }
    $0 == ENVIRON["HEAD"] && !done { put(); skip = 1; next }
    /^## / { skip = 0; if (!known && !done) put() }
    !skip { print }
    END { if (!done) { print ""; put() } }' "$f" > "$f.tmp.$$"
  mv "$f.tmp.$$" "$f"
  unlock
}
section_add() {
  local f="$fronts/$1/front.md"
  [ -f "$f" ] || return 0
  lock "$1"
  LINE=$3 HEAD="## $2" awk '
    function flush() { for (i = 1; i <= blank; i++) print ""; blank = 0 }
    function put() { if (last == ENVIRON["HEAD"]) print ""; print ENVIRON["LINE"]; done = 1 }
    /^## / { if (inside && !done) put(); inside = 0 }
    inside && $0 == "" { blank++; next }
    { flush(); print; last = $0 }
    $0 == ENVIRON["HEAD"] { inside = 1; seen = 1 }
    END { if (inside && !done) put(); else if (!seen) print "\n" ENVIRON["HEAD"] "\n\n" ENVIRON["LINE"]; flush() }' "$f" > "$f.tmp.$$"
  mv "$f.tmp.$$" "$f"
  unlock
}
section_of() { awk -v h="## $2" '$0 == h { f = 1; next } /^## / { f = 0 } f' "$fronts/$1/front.md" 2>/dev/null || true; }

need_table() { [ -f "$fronts/$1/$2" ] || printf '%s\n' "$3" > "$fronts/$1/$2"; }

place_note() {
  local front=$1 unit=$2
  shift 2
  need_table "$front" places.tsv "$places_header"
  [ -n "$(tget "$front" places.tsv "$unit" unit)" ] || append "$front" places.tsv "$(row "$unit" - - - - "$(now)")"
  tsv_set "$front" places.tsv "$unit" "$@" ts "$(now)"
}
place_of() { [ ! -f "$fronts/$1/places.tsv" ] || tget "$1" places.tsv "$2" "$3"; }

place_unit() {
  local front=$1 unit=$2 key=$3 stage=$4 plan=$5 where why
  [ -f "$plan" ] || plan=""
  case "$(uget "$front" "$unit" after)" in
    pick:*) where=local why="the look that the user picks can be a file on this machine" ;;
    *) IFS=$'\t' read -r where why < <(sin-flow-cloud place "$key" "$stage" ${plan:+"$plan"} 2>/dev/null || true) || true ;;
  esac
  case "$where" in local | cloud) ;; *) where=local why="sin-flow-cloud gave no place" ;; esac
  uset "$front" "$unit" place "$where"
  place_note "$front" "$unit" place "$where" why "$why"
}
account_unit() {
  local front=$1 unit=$2 key=$3 stage=$4 dir why
  [ "$key" != - ] || key=""
  IFS=$'\t' read -r dir why < <(pin_account "$front"; sin-flow-account pick --stage "$stage" ${key:+--key "$key"} 2>/dev/null || true) || true
  [ -z "${dir:-}" ] || place_note "$front" "$unit" account "$(account_name "$dir")" account_why "${why:--}"
}

split_table() {
  local front=$1 f="$fronts/$1/places.tsv"
  [ -f "$f" ] || f=/dev/null
  awk -F'\t' '
    function pick(v) { gsub(/\|/, "/", v); return v == "" ? "-" : v }
    function because(v, w) { return pick(v) (w == "" || w == "-" ? "" : ": " pick(w)) }
    BEGIN { print "| unit | repo | first stage | files | after | place | account |\n|---|---|---|---|---|---|---|" }
    FILENAME == ARGV[1] && FNR > 1 { why[$1] = $3; acct[$1] = $4; awhy[$1] = $5; next }
    FILENAME == ARGV[2] && FNR > 1 && $12 !~ /^(merged|done|closed)$/ {
      stage = $4; sub(/^sin-flow:/, "", stage)
      print "| " $1 " | " pick($2) " | " stage " | " pick($11) " | " pick($10) " | " because($9, why[$1]) " | " because(acct[$1], awhy[$1]) " |"
    }' "$f" "$fronts/$front/units.tsv"
}

cmd_card() {
  local front=${1:-} i=1 v body="" max=${FLOW_FRONT_CARD_MAX:-170} table
  [ $# -eq 1 ] || [ $# -eq 7 ] || usage
  need_front "$front"
  if [ $# -eq 7 ]; then
    only_coord "$front"
    shift
    for v in "$@"; do
      v=$(one_line "$v")
      [ -n "$v" ] || die 2 "the field '$(label $((i + 6)))' is empty: write - for nothing"
      [ "$v" != - ] || v=$(label 6)
      [ ${#v} -le "$max" ] || { echo "cut to $max characters: $(label $((i + 6)))" >&2; v="${v:0:$((max - 1))}…"; }
      body+="- **$(label $((i + 6)))**: $v"$'\n'
      i=$((i + 1))
    done
    section_set "$front" Card "${body%$'\n'}"
  fi
  table=$(split_table "$front")
  [ $# -ne 6 ] || section_set "$front" Split "$table"
  section_of "$front" Card | sed '/^$/d'
  printf '\n%s\n\n' "$table"
  rights "$front"
}

open_questions() {
  [ ! -f "$fronts/$1/questions.tsv" ] || awk -F'\t' -v to="$2" '
    NR > 1 && $7 == "open" {
      gsub(/\\n/, "\n", $6); gsub(/\\t/, "\t", $6)
      unit = $3 == "-" ? "" : ($3 ~ /^pick:/ ? "" : "unit ") "`" $3 "`, "
      if (to == "file") { sub(/^u/, "U", unit); printf "\n## %s · %s\n\n%sasked %s\n\n%s\n", $1, $5, unit, $2, $6 }
      else if (to == "coordinator") printf "\nopen question %s: %sasked %s\n\n**%s**\n\n%s\n", $1, unit, $2, $5, $6
      else printf "\n**%s**\n\n%s\n", $5, $6
    }' "$fronts/$1/questions.tsv"
}
render_questions() {
  local d="$fronts/$1"
  need_table "$1" questions.tsv "$questions_header"
  { echo "# Open questions of $1: $(asked "$1" | wc -l | tr -d ' ')"; open_questions "$1" file; } > "$d/questions.md.tmp.$$"
  mv "$d/questions.md.tmp.$$" "$d/questions.md"
}

question_block() {
  local front=$1 part value about="" decide="" pick="" checked="" options="" open="" count=0 faults
  shift
  faults=$(
    while [ $# -gt 1 ]; do printf '%s\t%s\n' "${1#--}" "$(one_line "$2")"; shift 2; done |
      jq -rRn -L "$bin" --arg units "$(awk 'NR > 1 { print $1 }' FS='\t' "$fronts/$front/units.tsv")" \
        'include "front-say"; [inputs | split("\t") | {part: .[0], text: (.[1] // "")}] | question_faults($units | split("\n"))'
  ) || die 1 "the parts of the question are not readable"
  [ -z "$faults" ] || { printf 'not asked, repair these parts:\n%s\n' "$faults" >&2; exit 2; }
  while [ $# -gt 1 ]; do
    part=$1 value=$(one_line "$2")
    shift 2
    case "$part" in
      --option) count=$((count + 1)); options+="$count. $value"$'\n' ;;
      --open) open+="- **$(label 17)**: $value"$'\n' ;;
      *) printf -v "${part#--}" '%s' "$value" ;;
    esac
  done
  text=$(printf '%s\n\n**%s**: %s\n\n%s\n- **%s**: %s\n- **%s**: %s\n%s' "$about" "$(label 14)" "$decide" "$options" "$(label 15)" "$pick" "$(label 16)" "$checked" "$open")
}

in_quotes() { printf '"%s"' "$(one_line "$1" | sed 's/[\\"$`]/\\&/g')"; }
needs_parts() {
  local front=$1 unit=$2 n=""
  shift 2
  if [ $# -eq 3 ] || [[ $1 =~ ^[0-9]+$ ]]; then n="$1 "; shift; fi
  die 2 "not asked, a question has parts now. Fill each <...>: sin-flow-front question $front $unit $n$(in_quotes "$1") --about $(in_quotes "${2:-<what the user of the product sees, and why it matters now>}")" \
    '--decide "<what he decides, in one sentence>" --option "<one way: what it changes>" --option "<the other way: what it changes>" --pick "<your option, and why>" --checked "<the read that can prove your pick wrong, its scope and its result>"'
}

cmd_question() {
  local words=() front unit n=- short text="" q i
  while [ $# -gt 0 ]; do
    case "$1" in --about | --decide | --option | --pick | --checked | --open) break ;; *) words+=("$1"); shift ;; esac
  done
  case "$#:${#words[@]}" in 0:[45] | [1-9]*:[34]) ;; *) usage ;; esac
  front=${words[0]} unit=${words[1]} i=2
  need_front "$front"
  only_coord "$front"
  [ $# -gt 0 ] || needs_parts "${words[@]}"
  if [ "${#words[@]}" -eq 4 ]; then n=${words[2]}; i=3; fi
  short=$(one_line "${words[$i]}")
  for ((i = 1; i <= $#; i += 2)); do
    case "${!i}" in --about | --decide | --option | --pick | --checked | --open) ;; *) usage ;; esac
    [ "$i" -lt $# ] || usage
  done
  [ "$unit" = - ] || need_unit "$front" "$unit"
  [ "$n" = - ] || [ -n "$(tget "$front" mail.tsv "$n" n)" ] || die 1 "no mail row $n"
  [ -n "$short" ] && [ ${#short} -le 40 ] || die 2 "the short name of a question has 1 to 40 characters: '$short'"
  question_block "$front" "$@"
  need_table "$front" questions.tsv "$questions_header"
  lock "$front"
  q=$(next_question "$front")
  append "$front" questions.tsv "$(row "$q" "$(now)" "$unit" "$n" "$short" "$text" open -)"
  render_questions "$front"
  unlock
  echo "$q: $short · $fronts/$front/questions.md"
  printf 'Send the owner this block as it is:\n\n**%s**\n\n%s\n' "$short" "$text"
}

next_question() { awk 'END { print "q" NR }' "$fronts/$1/questions.tsv"; }
close_question() {
  tsv_set "$1" questions.tsv "$2" state answered answer "$3"
  render_questions "$1"
}
decide() { section_add "$1" Decisions "- $(date -u '+%Y-%m-%d %H:%M') UTC. The owner, on $2: \"$(one_line "$3")\""; }

open_prs() { awk -F'\t' -v want="${2:-ready}" 'NR == FNR { state[$1] = $12; next } $2 == want && state[$1] !~ /^(merged|done|closed|planned)$/ { print $1 }' "$fronts/$1/units.tsv" "$fronts/$1/prs.tsv" 2>/dev/null || true; }
next_units() {
  awk -F'\t' -v got=" $(picked_names "$1" | tr '\n' ' ')" '
    NR == FNR { state[$1] = $12; next }
    FNR > 1 && $12 == "planned" && ($10 == "-" || state[$10] ~ /^(merged|done|closed)$/ || index(got, " " $10 " ")) { print $1 }' "$fronts/$1/units.tsv" "$fronts/$1/units.tsv"
}
names() { awk -v max="$1" 'NF { n++; if (n <= max) s = s (n > 1 ? ", " : "") $0 } END { if (n) printf "%s%s", s, (n > max ? " +" n - max : "") }'; }
running() { awk -F'\t' 'NR > 1 && $12 ~ /^(live|starting)$/ { s = $4; sub(/^sin-flow:/, "", s); print $1 " " s }' "$fronts/$1/units.tsv"; }
at_work() { awk -F'\t' 'NR > 1 && $12 !~ /^(planned|merged|done|closed)$/ { s = $12; if (s ~ /^(live|starting)$/) s = $4; sub(/^sin-flow:/, "", s); print $1 " " s }' "$fronts/$1/units.tsv"; }
asked() { [ ! -f "$fronts/$1/questions.tsv" ] || awk -F'\t' 'NR > 1 && $7 == "open" { print $5 }' "$fronts/$1/questions.tsv"; }
counted() {
  local n
  n=$(sed '/^$/d' <<<"$1" | wc -l | tr -d ' ')
  if [ "$n" = 0 ]; then label 6; else printf '%s%s (%s)' "$n" "${3:+ $3}" "$(names "$2" <<<"$1")"; fi
}
what_next() {
  local ready first
  ready=$(open_prs "$1" ready | wc -l | tr -d ' ')
  first=$(next_units "$1" | names "$2")
  if [ "$ready" = 0 ]; then printf '%s' "${first:-$(label 6)}"; else printf '%s %s PR%s' "$(label 13)" "$ready" "${first:+, $first}"; fi
}

write_line() {
  local d="$fronts/$1" n
  [ -f "$d/units.tsv" ] && [ -f "$d/coordinator" ] || return 0
  n=$(running "$1" | wc -l | tr -d ' ')
  printf '%s: %s · %s: %s · %s: %s%s\n' "$(label 1)" "$([ "$n" = 0 ] && label 6 || echo "$n $(label 2)")" \
    "$(label 3)" "$(counted "$(asked "$1")" 2)" "$(label 4)" "$(what_next "$1" 1)" "$([ -z "$(asked "$1")" ] || echo " · $d/questions.md")" > "$d/line.tmp.$$"
  mv "$d/line.tmp.$$" "$d/line"
}

status_short() {
  local front=$1 d="$fronts/$1" ended total
  ended=$(awk -F'\t' 'NR > 1 && $12 ~ /^(merged|done|closed)$/ { print $20 "\t" $1 }' "$d/units.tsv" | sort -r | cut -f2)
  total=$(awk 'END { print NR - 1 }' "$d/units.tsv")
  printf '%s: %s / %s%s\n' "$(label 5)" "$(sed '/^$/d' <<<"$ended" | wc -l | tr -d ' ')" "$total" "$([ -z "$ended" ] || printf ' (%s)' "$(names 4 <<<"$ended")")"
  printf '%s: %s\n' "$(label 1)" "$(counted "$(at_work "$front")" 6)"
  printf '%s: %s\n' "$(label 4)" "$(what_next "$front" 3)"
  printf '%s: %s%s\n' "$(label 3)" "$(counted "$(asked "$front")" 6)" "$([ -z "$(asked "$front")" ] || echo " · $d/questions.md")"
  open_questions "$front" owner
}

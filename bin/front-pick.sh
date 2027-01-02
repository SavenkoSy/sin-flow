pick_row() { [ ! -f "$fronts/$1/questions.tsv" ] || awk -F'\t' -v OFS='\t' -v p="pick:$2" 'NR > 1 && $3 == p { r = $0 } END { if (r != "") print r }' "$fronts/$1/questions.tsv"; }
picked_names() { [ ! -f "$fronts/$1/questions.tsv" ] || awk -F'\t' 'NR > 1 && $3 ~ /^pick:/ { got[$3] = ($8 ~ /^took [0-9]/) } END { for (p in got) if (got[p]) print p }' "$fronts/$1/questions.tsv"; }
picked() { picked_names "$1" | grep -xF -- "pick:$2" >/dev/null; }
pick_file() { cut -f6 <<<"$1" | awk '{ gsub(/\\n/, "\n") } 1' | sed -n "s/^$2\. //p" | head -1; }

waits_for() {
  case "$2" in
    - | "") ;;
    pick:*) picked "$1" "${2#pick:}" || echo "his pick of ${2#pick:}" ;;
    *) case "$(uget "$1" "$2" state)" in merged | done | closed) ;; *) echo "$2" ;; esac ;;
  esac
}

cmd_pick() {
  [ $# -ge 4 ] || usage
  local front=$1 name=$2 text one n=0 files="" faults short q old
  text=$(one_line "$3")
  shift 3
  need_front "$front"
  only_coord "$front"
  valid "$name"
  short=${name//-/ }
  [ ${#short} -le 40 ] || die 2 "the name of a pick has 1 to 40 characters: '$name'"
  [ -n "$text" ] || die 2 "the question of a pick is empty"
  for one in "$@"; do
    case "$one" in
      http://?* | https://?*) ;;
      *)
        [ -f "$one" ] && [ -s "$one" ] || die 2 "no file $one: he picks with his eyes, so give what you drew, or its URL"
        one="$(cd "$(dirname "$one")" && pwd)/$(basename "$one")" ;;
    esac
    n=$((n + 1))
    files+="$n. $one"$'\n'
  done
  faults=$(jq -rn -L "$bin" --arg text "$text" --arg units "$(awk -F'\t' 'NR > 1 { print $1 }' "$fronts/$front/units.tsv")" \
    'include "front-say"; $text | pick_faults($units | split("\n"))') || die 1 "the question is not readable"
  [ -z "$faults" ] || { printf 'not asked, repair the question:\n%s\n' "$faults" >&2; exit 2; }
  text=$(printf '%s\n\n%s\n**%s**: %s' "$text" "$files" "$(label 14)" "$(label 18)")
  need_table "$front" questions.tsv "$questions_header"
  lock "$front"
  old=$(pick_row "$front" "$name")
  q=$(next_question "$front")
  append "$front" questions.tsv "$(row "$q" "$(now)" "pick:$name" - "$short" "$text" open -)"
  [ "$(cut -f7 <<<"$old")" != open ] || close_question "$front" "$(cut -f1 <<<"$old")" "replaced by $q"
  render_questions "$front"
  unlock
  echo "$q: pick:$name · $fronts/$front/questions.md"
  printf 'Send the owner this block as it is:\n\n**%s**\n\n%s\n\n' "$short" "$text"
  echo "Until he picks, only the facts, the data and the technical trials go on. Start no build, film, post, issue or PR that shows the look. A film or a post about a page waits for his yes to that page. An answer about one part is not a pick."
}

answer_pick() {
  local front=$1 q=$2 who=$3 took=$4 text=$5 line name newest file=""
  line=$(awk -F'\t' -v q="$q" '$1 == q' "$fronts/$front/questions.tsv")
  name=$(cut -f3 <<<"$line")
  name=${name#pick:}
  newest=$(pick_row "$front" "$name" | cut -f1)
  [ "$q" = "$newest" ] || die 1 "$q is an old question of pick:$name, the newest is $newest"
  case "$took" in
    none) ;;
    "" | 0* | *[!0-9]*) die 2 "$q is a pick: add --took <number> for the one that he took, or --took none" ;;
    *)
      file=$(pick_file "$line" "$took")
      [ -n "$file" ] || die 2 "$q has no number $took"
      [ "$who" = owner ] || die 2 "only the owner picks: answer $q with his words" ;;
  esac
  [ "$who" != owner ] || decide "$front" "$(cut -f5 <<<"$line"), he took $took${file:+ ($file)}" "$text"
  close_question "$front" "$q" "took $took · $(one_line "$text")"
  if [ -n "$file" ]; then echo "picked $q: $took, $file"
  else echo "$q: he took none, so pick:$name still waits. Draw again, then run sin-flow-front pick $front $name"; fi
}

pick_brief() {
  local line took
  case "$2" in pick:*) ;; *) return 0 ;; esac
  line=$(pick_row "$1" "${2#pick:}")
  took=$(cut -f8 <<<"$line" | sed -n 's/^took \([0-9]*\) .*/\1/p')
  [ -z "$took" ] || printf 'The user picked this look: %s. The words of the user: "%s".\n' "$(pick_file "$line" "$took")" "$(cut -f8 <<<"$line" | sed 's/^took [0-9]* · //')"
}

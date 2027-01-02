names_re='^([A-Za-z0-9_./:-]+([ ,]+|$))*$'

validate_key() {
  local key="$1" here="${2:-}" f="$PROFILES/$1/profile.md" errs=() notes=() slug doc src env_file main var v owner
  if [ ! -f "$f" ]; then
    printf 'FAIL %s: no profile at %s\n' "$key" "$f"
    return 1
  fi
  [ "$(field_in "$f" key)" = "$key" ] || errs+=("key field does not match the folder name")
  slug=$(field_in "$f" repo.slug) || true
  [ -n "$slug" ] || extended "$key" || errs+=("repo.slug missing")
  v=$(field_in "$f" extends) || true
  if [ -n "$v" ]; then
    if [ "$v" = "$key" ]; then
      errs+=("extends $v: a profile cannot extend itself")
    elif [ ! -f "$PROFILES/$v/profile.md" ]; then
      errs+=("extends $v: no profile at $PROFILES/$v/profile.md")
    elif [ -n "$(field_in "$PROFILES/$v/profile.md" extends)" ]; then
      errs+=("extends $v: $v has its own extends, and only one level is read")
    fi
  fi
  doc=$(profile_field "$key" measure.doc) || true
  if [ -z "$doc" ]; then
    errs+=("measure.doc missing (a path or none)")
  elif [ "$doc" != "none" ]; then
    case "$doc" in
      /*|"~"/*) [ -f "$(expand_home "$doc")" ] || errs+=("measure.doc $doc does not exist") ;;
      *)
        if [ -n "$here" ]; then
          [ -f "$here/$doc" ] || errs+=("measure.doc $doc not in $here")
        else
          notes+=("measure.doc relative, checked inside the checkout")
        fi ;;
    esac
  fi
  local sw
  for sw in light assign status; do
    v=$(field_in "$f" "tracker.write.$sw") || true
    case "$sw:$v" in
      *:|*:on|*:off|assign:own) ;;
      assign:*) errs+=("tracker.write.$sw '$v' is not on, off or own") ;;
      *) errs+=("tracker.write.$sw '$v' is not on or off") ;;
    esac
  done
  v=$(field_in "$f" tracker.stale_days) || true
  case "$v" in ""|[1-9]|[1-9][0-9]) ;; *) errs+=("tracker.stale_days '$v' is not a number from 1 to 99") ;; esac
  v=$(field_in "$f" qa.check) || true
  case "$v" in ""|on|off|manual) ;; *) errs+=("qa.check '$v' is not on, off or manual") ;; esac
  v=$(field_in "$f" qa.gap) || true
  case "$v" in ""|on|off) ;; *) errs+=("qa.gap '$v' is not on or off") ;; esac
  v=$(field_in "$f" merge.auto) || true
  case "$v" in ""|off|shadow|on) ;; *) errs+=("merge.auto '$v' is not off, shadow or on") ;; esac
  v=$(field_in "$f" merge.by) || true
  [ -z "$v" ] || { [ ${#v} -le 39 ] && [[ $v =~ ^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$ ]]; } || errs+=("merge.by '$v' is not a GitHub login")
  v=$(field_in "$f" merge.zone) || true
  [ -z "$v" ] || { [[ $v =~ ^[A-Za-z]+(/[A-Za-z0-9_+-]+)*$ ]] && [ -f "/usr/share/zoneinfo/$v" ]; } || errs+=("merge.zone '$v' is not a name of a time zone")
  [ -z "$(field_in "$f" review.preship_agent)" ] || notes+=("review.preship_agent is not read any more: name the reviewer in the option extra_reviewers")
  v=$(field_in "$f" gates.light) || true
  [[ $v =~ $names_re ]] || errs+=("gates.light '$v' is not a list of command names")
  v=$(field_in "$f" size.limit) || true
  case "$v" in "") ;; 0*|*[!0-9]*) errs+=("size.limit '$v' is not a number of bytes") ;; esac
  v=$(field_in "$f" qa.live_wait) || true
  case "$v" in ""|[1-9]|[1-9][0-9]|[1-9][0-9][0-9]) ;; *) errs+=("qa.live_wait '$v' is not a number from 1 to 999") ;; esac
  v=$(field_in "$f" qa.map) || true
  case "$v" in ""|on|/*|"~"/*) ;; *) errs+=("qa.map '$v' is not on, an absolute path or a ~ path") ;; esac
  v=$(field_in "$f" group_by) || true
  case "$v" in ""|epic|milestone|priority|label|rules|field:?*) ;; *) errs+=("group_by '$v' is not one of epic, milestone, priority, label, rules, field:<name>") ;; esac
  v=$(field_in "$f" tracker.adapter) || true
  case "$v" in ""|/*|"~"/*) ;; *) errs+=("tracker.adapter $v is not an absolute or ~ path") ;; esac
  if [ -n "$v" ] && { [ ! -f "$(expand_home "$v")" ] || [ ! -x "$(expand_home "$v")" ]; }; then errs+=("tracker.adapter $v is not an executable file"); fi
  v=$(field_in "$f" notes.mirror) || true
  [ -z "$v" ] || v=$(mirror_route "$key" 2>&1) || errs+=("$v")
  for src in $(fields_of "$key" | sed -n 's/^sources\.\([A-Za-z0-9_-]*\)\.env_file:.*/\1/p' | sort -u); do
    env_file=$(profile_field "$key" "sources.$src.env_file") || true
    var=$(profile_field "$key" "sources.$src.var") || true
    case "$env_file" in
      /*|"~"/*) env_file=$(expand_home "$env_file") ;;
      *)
        if [ -z "$here" ]; then
          notes+=("sources.$src.env_file relative, checked inside the checkout")
          continue
        fi
        main=$(main_checkout_of "$here")
        env_file="$main/$env_file" ;;
    esac
    if [ ! -f "$env_file" ]; then
      owner=$(field_file "$key" "sources.$src.env_file")
      errs+=("sources.$src: $env_file missing$([ "$owner" = "$f" ] || printf ' (set in %s)' "$owner")")
      continue
    fi
    [ "$(stat -c %a "$env_file" 2>/dev/null || stat -f %Lp "$env_file")" = "600" ] || errs+=("sources.$src: $env_file is not chmod 600")
    missing=()
    for one in $(printf '%s' "$var" | tr ',' ' '); do
      grep -qE "^(export[[:space:]]+)?$one=" "$env_file" || missing+=("$one")
    done
    if [ "${#missing[@]}" -gt 0 ]; then
      owner=$(field_file "$key" "sources.$src.var")
      errs+=("sources.$src: variable ${missing[*]} not in $env_file$([ "$owner" = "$f" ] || printf ' (set in %s)' "$owner")")
    fi
    if git -C "$(dirname "$env_file")" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      git -C "$(dirname "$env_file")" check-ignore -q "$env_file" || errs+=("sources.$src: $env_file is not git-ignored")
    fi
  done
  if [ -f "$PROFILES/$key/guards.tsv" ]; then
    local n cells guard_tool pattern message rc
    while IFS=$'\037' read -r n cells guard_tool pattern message; do
      if [ "$cells" != 5 ]; then errs+=("guards.tsv line $n: $cells cells, not 5"); continue; fi
      case "$guard_tool" in Bash|Edit) ;; *) errs+=("guards.tsv line $n: tool '$guard_tool' is not Bash or Edit") ;; esac
      rc=0
      grep -E -- "$pattern" </dev/null >/dev/null 2>&1 || rc=$?
      [ -n "$pattern" ] && [ "$rc" != 2 ] || errs+=("guards.tsv line $n: pattern '$pattern' is empty or does not compile")
      [ -n "$message" ] || errs+=("guards.tsv line $n: message missing")
    done < <(guard_rows "$PROFILES/$key/guards.tsv" | awk -F'\t' -v OFS='\037' '{ print $1, NF - 1, $3, $4, $5 }')
  fi
  if [ ${#errs[@]} -gt 0 ]; then
    printf 'FAIL %s: %s\n' "$key" "$(IFS=';'; echo "${errs[*]}")"
    return 1
  fi
  if [ ${#notes[@]} -gt 0 ]; then
    printf 'OK %s (%s)\n' "$key" "$(IFS=';'; echo "${notes[*]}")"
  else
    printf 'OK %s\n' "$key"
  fi
}

validate_here() {
  local key top problems=()
  command -v gh >/dev/null || problems+=("gh missing → brew install gh")
  command -v jq >/dev/null || problems+=("jq missing → brew install jq")
  gh auth status >/dev/null 2>&1 || problems+=("gh not logged in → gh auth login")
  [ -d "$FLOW_HOME/work" ] || problems+=("$FLOW_HOME/work missing → run /sin-flow:setup")
  top=$(toplevel_of "$PWD") || true
  if [ -n "$top" ]; then
    if key=$(key_for_dir "$top"); then
      local out
      out=$(validate_key "$key" "$top") || problems+=("$out")
    else
      problems+=("no profile for $(slug_of "$top" || basename "$top") → run /sin-flow:setup")
    fi
  fi
  if [ ${#problems[@]} -gt 0 ]; then
    printf '%s\n' "${problems[@]}"
    return 1
  fi
}

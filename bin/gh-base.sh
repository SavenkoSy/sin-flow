gh_args=()

release_base() {
  local here=$1 base="" head="" repo="" word="" arg key slug stage why
  shift
  while [ $# -gt 0 ]; do
    arg=$1
    shift
    case "$arg" in
      --word) word=${1:-}; [ $# -eq 0 ] || shift; continue ;;
      --word=*) word=${arg#*=}; continue ;;
    esac
    gh_args+=("$arg")
    case "$arg" in
      -B|--base) base=${1:-} ;;
      -H|--head) head=${1:-} ;;
      -R|--repo) repo=${1:-} ;;
      -t|--title|-b|--body|-F|--body-file) ;;
      --base=*) base=${arg#*=}; continue ;;
      --head=*) head=${arg#*=}; continue ;;
      --repo=*) repo=${arg#*=}; continue ;;
      -B*) base=${arg#-B}; base=${base#=}; continue ;;
      -H*) head=${arg#-H}; head=${head#=}; continue ;;
      -R*) repo=${arg#-R}; repo=${repo#=}; continue ;;
      *) continue ;;
    esac
    [ $# -eq 0 ] || { gh_args+=("$1"); shift; }
  done
  [ -n "$base" ] || base=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null) || return 0
  base=${base#origin/}
  case "$base" in main|master) ;; *) return 0 ;; esac
  key=$("$here/sin-flow-profile" key 2>/dev/null) || return 0
  stage=$("$here/sin-flow-profile" "$key" get repo.base 2>/dev/null) \
    || stage=$("$here/sin-flow-profile" "$key" section Inferred 2>/dev/null | sed -n 's/^base: \([^ ;]*\).*/\1/p' | head -1)
  [ "$stage" = stage ] || return 0
  slug=$("$here/sin-flow-profile" "$key" get repo.slug 2>/dev/null) || slug=""
  case "$repo" in ""|"$slug"|*/"$slug") ;; *) return 0 ;; esac
  [ -z "$word" ] || return 0
  ! on_stage "$base" "${head#*:}" "$stage" || return 0
  echo "sin-flow-gh: $why, so this PR into $base is refused: merge it into stage first. When the user said to skip stage, add --word \"<the words of the user>\" to this call." >&2
  exit 4
}

on_stage() {
  local main=refs/remotes/origin/$1 stage=refs/remotes/origin/$3 head=HEAD ref sha left from
  [ "$2" != "$3" ] || return 0
  GIT_TERMINAL_PROMPT=0 git fetch -q origin "+refs/heads/$3:$stage" "+refs/heads/$1:$main" >/dev/null 2>&1 || true
  why="origin/$3 and origin/$1 cannot be read in $PWD"
  git rev-parse -q --verify "$stage^{commit}" >/dev/null 2>&1 && git rev-parse -q --verify "$main^{commit}" >/dev/null 2>&1 || return 1
  if [ -n "$2" ]; then
    for ref in "refs/heads/$2" "refs/remotes/origin/$2" "$2"; do
      git rev-parse -q --verify "$ref^{commit}" >/dev/null || continue
      head=$ref
      break
    done
  fi
  ! git diff --quiet "$stage" "$head" 2>/dev/null || return 0
  left=$(git cherry "$stage" "$head" "$main" 2>/dev/null) || return 1
  for sha in $(sed -n 's/^+ //p' <<<"$left"); do
    from=$(git log -1 --format=%B "$sha" | sed -n 's/^(cherry picked from commit \([0-9a-f]*\))$/\1/p' | tail -1)
    [ -z "$from" ] || ! git merge-base --is-ancestor "$from" "$stage" 2>/dev/null || continue
    why="$(git log -1 --format='%h "%s"' "$sha") is not on origin/$3"
    return 1
  done
}

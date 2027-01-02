#!/bin/bash

default_skips='package-lock.json pnpm-lock.yaml *.lock *.generated.* *.min.js *.min.css *.snap db/schema.rb drizzle/meta/* */drizzle/meta/* vendor/* dist/* docs/* */docs/*'

size_keys() {
  local key extra
  top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || return 1
  key=$(cd "$top" && "$profile" key 2>/dev/null) && [ -n "$key" ] || return 1
  limit=$(cd "$top" && "$profile" "$key" get size.limit 2>/dev/null)
  [[ $limit =~ ^[1-9][0-9]*$ ]] || return 1
  extra=$(cd "$top" && "$profile" "$key" get size.skip 2>/dev/null)
  skips="$default_skips $(unquote "$extra")"
}

is_binary() {
  [ "$(head -c 8000 "$1" 2>/dev/null | wc -c)" != "$(head -c 8000 "$1" 2>/dev/null | LC_ALL=C tr -d '\000' | wc -c)" ]
}

skipped() {
  local path=$1 glob
  for glob in $skips; do
    case "$glob" in
      */*) [[ $path == $glob ]] && return 0 ;;
      *) [[ ${path##*/} == $glob ]] && return 0 ;;
    esac
  done
  return 1
}

above_limit() {
  local size
  size=$(git -C "$cdir" cat-file -s "$1" 2>/dev/null) && [ "$size" -gt "$limit" ]
}

renamed_from_large() {
  local mode=$1 path=$2 base status old new index="" found=1
  if [ "$mode" = new ]; then
    index=$(mktemp) || return 1
    cp "$(git -C "$cdir" rev-parse --absolute-git-dir)/index" "$index" 2>/dev/null
    GIT_INDEX_FILE=$index git -C "$top" --literal-pathspecs add -N -- "$path" 2>/dev/null
  fi
  for base in HEAD MERGE_HEAD; do
    while IFS= read -r -d '' status && IFS= read -r -d '' old && IFS= read -r -d '' new; do
      [ "$new" = "$path" ] || continue
      ! above_limit "$base:$old" || found=0
    done < <(
      [ -z "$index" ] || export GIT_INDEX_FILE=$index
      git -C "$top" diff -M --diff-filter=R --name-status -z "$base" 2>/dev/null
      git -C "$top" diff --cached -M --diff-filter=R --name-status -z "$base" 2>/dev/null
    )
  done
  [ -z "$index" ] || rm -f "$index"
  return $found
}

was_large() {
  above_limit "HEAD:$2" || above_limit "MERGE_HEAD:$2" || renamed_from_large "$1" "$2"
}

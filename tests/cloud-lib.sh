no_real_claude() {
  local dir kept="" tool
  mkdir -p "$1"
  for tool in jq git python3 node bash; do
    [ -z "$(command -v "$tool")" ] || ln -sf "$(command -v "$tool")" "$1/$tool"
  done
  while IFS= read -r dir; do
    [ -n "$dir" ] && [ ! -e "$dir/claude" ] || continue
    kept="$kept:$dir"
  done < <(tr ':' '\n' <<<"$PATH")
  PATH="$1$kept"
  hash -r
  ! command -v claude >/dev/null 2>&1 || { echo "FAIL: a real claude is on PATH" >&2; exit 1; }
}


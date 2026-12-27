#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
url=https://github.com/o/r/pull/7
cases=0
no_words='the ledger has no line "visible:"'

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir "$scratch/bin"
cat > "$scratch/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view")
    [ ! -s "$CASE/flakes" ] || { sed -i.bak 1d "$CASE/flakes"; exit 1; }
    cat "$CASE/pr.json" ;;
  "pr checks")
    if [ -f "$CASE/checks.json" ]; then cat "$CASE/checks.json"; else echo "no checks reported on the 'feat/x' branch" >&2; exit 1; fi ;;
  *) exit 1 ;;
esac
STUB
cat > "$scratch/bin/sin-flow-profile" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "key ") echo demo ;;
  "demo get")
    v=$(sed -n "s/^$3: //p" "$CASE/profile" | head -1)
    [ -n "$v" ] || exit 1
    printf '%s\n' "$v" ;;
  "user same_view_first") cat "$CASE/first" 2>/dev/null ;;
  *) exit 1 ;;
esac
STUB
cat > "$scratch/bin/sleep" <<'STUB'
#!/usr/bin/env bash
echo "$1" >> "$CASE/sleeps"
[ ! -f "$CASE/checks.next" ] || [ "$(wc -l < "$CASE/sleeps")" -lt 3 ] || mv "$CASE/checks.next" "$CASE/checks.json"
STUB
chmod +x "$scratch/bin/gh" "$scratch/bin/sin-flow-profile" "$scratch/bin/sleep"

review_pkg() {
  local pkg="$CASE/work/final-review$1"
  mkdir -p "$pkg"
  echo "SHA=$2" > "$pkg/manifest.env"
  {
    echo "VERIFY · 1 in · 0 kept · 1 rejected · blocking no"
    [ -z "$3" ] || echo "$3"
    echo "R1 | invented | lib/a.rb:2 | claim"
    echo "BLOCKING: ${4:-no} — reason"
  } > "$pkg/verdict.md"
}

new_case() {
  local mode=$1 f
  shift
  CASE=$(mktemp -d "$scratch/case.XXXXXX")
  export CASE FLOW_HOME="$CASE/flow"
  mkdir -p "$CASE/work" "$CASE/repo/.claude"
  printf 'repo.base: main\n' > "$CASE/profile"
  [ "$mode" = absent ] || printf 'merge.auto: %s\n' "$mode" >> "$CASE/profile"
  cd "$CASE/repo"
  git init -q -b main
  echo "config/vault/" > .claude/sensitive-paths.txt
  echo one > README.md
  git add -A
  git commit -qm base
  git checkout -qb feat/x
  for f in "$@"; do
    mkdir -p "$(dirname "$f")"
    echo change > "$f"
  done
  git add -A
  git commit -q --allow-empty -m change
  at_new_head
}

at_new_head() {
  head=$(git rev-parse HEAD)
  echo "tree $(git rev-parse 'HEAD^{tree}')" > "$CASE/work/gate-final.log.green"
  jq -n --arg h "$head" '{state: "OPEN", isDraft: false, baseRefName: "main", headRefName: "feat/x", headRefOid: $h}' > "$CASE/pr.json"
  echo '[{"bucket":"pass"},{"bucket":"skipping"}]' > "$CASE/checks.json"
  review_pkg "" "$head" ""
}

expect() {
  local name=$1 want_exit=$2 want_out=$3 want_log=$4 out got=0 row
  shift 4
  cases=$((cases + 1))
  out=$(PATH="$scratch/bin:$root/bin:$PATH" "$root/bin/sin-flow-automerge" "$url" "$CASE/work" "$@") || got=$?
  [ "$got" = "$want_exit" ] || fail "$name: want exit $want_exit, got $got ($out)"
  [ "$out" = "$want_out" ] || fail "$name: want [$want_out], got [$out]"
  if [ -z "$want_log" ]; then
    [ ! -e "$FLOW_HOME/automerge.tsv" ] || fail "$name: a log row with the mechanism off"
    return 0
  fi
  [ "$(wc -l < "$FLOW_HOME/automerge.tsv" | tr -d ' ')" = 2 ] || fail "$name: the log does not hold one header and one row"
  row=$(tail -1 "$FLOW_HOME/automerge.tsv" | cut -f2-)
  [ "$row" = "demo	$url	$head	$want_log" ] || fail "$name: log row [$row]"
}

one_reason() {
  expect "$1" 3 "AUTOMERGE on · human · $2" "on	human	$2" "${@:3}"
}

write_file() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }

no_ui() { expect "$1" 0 "AUTOMERGE on · merge" "on	merge	-" "${@:2}"; }

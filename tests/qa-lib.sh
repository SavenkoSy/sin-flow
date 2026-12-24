#!/usr/bin/env bash
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export FLOW_HOME="$scratch/flow"
export FLOW_QA_POLL=0
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

expect_has() {
  cases=$((cases + 1))
  case "$3" in *"$2"*) ;; *) fail "$1: want substring [$2], got [$3]" ;; esac
}

expect_not() {
  cases=$((cases + 1))
  case "$3" in *"$2"*) fail "$1: did not want [$2], got [$3]" ;; esac
}

mkdir -p "$scratch/bin" "$scratch/profile"
cat > "$scratch/bin/sin-flow-profile" <<'EOF'
#!/usr/bin/env bash
[ "$1" = demo ] || exit 2
case "$2" in
  dir) echo "$PROFILE_DIR" ;;
  get) v=$(grep "^$3=" "$PROFILE_KEYS" 2>/dev/null | head -1 | cut -d= -f2-); [ -n "$v" ] || exit 1; printf '%s\n' "$v" ;;
  fields) sed 's/=/: /' "$PROFILE_KEYS" 2>/dev/null ;;
  *) exit 1 ;;
esac
EOF
cat > "$scratch/bin/gh" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$scratch/bin/sin-flow-profile" "$scratch/bin/gh"
export PROFILE_DIR="$scratch/profile" PROFILE_KEYS="$scratch/keys"

run() {
  out=$(PATH="$scratch/bin:$PATH" "$root/bin/sin-flow-qa" "$@" 2>&1)
  rc=$?
}

keys() { printf '%s\n' "$@" > "$PROFILE_KEYS"; }

row() { local IFS=$'\t'; printf '%s\n' "$*"; }

old_header() { row id round source surface statement expected oracle L I rpn tier run; }

header() { row id round source surface statement expected oracle L I rpn tier run quote; }

new_qa() {
  qa=$(mktemp -d "$scratch/qa.XXXXXX")
  r="$qa/r1"
  mkdir -p "$r/evidence"
  bare_scope api
  echo "LIVE def5678 via qa.live_cmd" > "$qa/live.txt"
}

bare_scope() { printf 'merge: abc1234\nsurfaces: %s\nAC1: The list shows the paid orders only.\n' "$1" > "$qa/scope.md"; }

repo="$scratch/repo"
git init -q "$repo"
git -C "$repo" commit -q --allow-empty -m merge
merged=$(git -C "$repo" rev-parse HEAD)
git -C "$repo" commit -q --allow-empty -m later
later=$(git -C "$repo" rev-parse HEAD)

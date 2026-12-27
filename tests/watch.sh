#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir "$scratch/bin"
cat > "$scratch/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "repo view") echo main; exit 0 ;;
  "pr list") echo https://github.com/o/r/pull/9; exit 0 ;;
  "pr view") ;;
  *) exit 1 ;;
esac
n=$(( $(cat "$QUEUE/n" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$QUEUE/n"
[ -f "$QUEUE/$n.json" ] || n=last
[ -f "$QUEUE/$n.fail" ] && exit 1
cat "$QUEUE/$n.json"
EOF
printf '#!/usr/bin/env bash\ncase "$1" in fetch|rev-parse) exit 0 ;; rev-list) echo 3; exit 0 ;; esac\nexit 1\n' > "$scratch/bin/git"
cat > "$scratch/bin/sin-flow-profile" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  key) echo demo ;;
  demo) [ "$2 $3" = "get review.deploy_bots" ] && printf '%s\n' "${BOTS:-}" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$scratch/bin/gh" "$scratch/bin/git" "$scratch/bin/sin-flow-profile"

pr() {
  jq -n --arg base "$1" --arg merge "$2" --argjson logins "$3" --arg body "$4" --arg state "${5:-OPEN}" --arg head "${6:-aaaa1111}" \
    '{author: {login: "me"}, baseRefName: $base, mergeStateStatus: $merge, state: $state, headRefOid: $head, reviews: [],
      comments: [$logins[] | {author: {login: .}, body: $body}]}'
}

run_case() {
  QUEUE=$(mktemp -d "$scratch/q.XXXXXX")
  export QUEUE
  local i=0 row
  while IFS= read -r row; do
    i=$(( i + 1 ))
    case "$row" in
      FAIL) touch "$QUEUE/$i.fail"; echo '{}' > "$QUEUE/$i.json" ;;
      RAW:*) printf '%s' "${row#RAW:}" > "$QUEUE/$i.json" ;;
      *) eval "pr $row" > "$QUEUE/$i.json" ;;
    esac
  done
  pr main DIRTY '[]' x > "$QUEUE/last.json"
  PATH="$scratch/bin:$PATH" SIN_FLOW_WATCH_INTERVAL=0 SIN_FLOW_WATCH_HOURS=1 \
    "$root/bin/sin-flow-watch" ${WATCH_FLAGS:-} https://github.com/o/r/pull/1 ${FIRST:-}
}

out=$(BOTS="other, vercel" run_case <<'EOF'
FAIL
main CLEAN '[]' x
FAIL
RAW:
RAW:not json
main CLEAN '[]' 'line\nwith \\ escapes and "quotes"'
main CLEAN '["vercel[bot]"]' x
main CLEAN '["me"]' x
main CLEAN '["alice"]' 'a\nb'
EOF
)
[ "$out" = "WAKE activity: 1 new review or comment" ] || fail "case 1: got $out"

out=$(run_case <<'EOF'
main CLEAN '[]' x
FAIL
RAW:{"baseRefName": null}
main CLEAN '[]' x
main BEHIND '[]' x
EOF
)
[ "$out" = "WAKE DIRTY" ] || fail "case 2: got $out"

out=$(run_case <<'EOF'
main CLEAN '[]' x
stage CLEAN '[]' x
EOF
)
[ "$out" = "WAKE base: main -> stage" ] || fail "case 3: got $out"

out=$(run_case <<'EOF'
main CLEAN '[]' "$(printf 'tab\there')"
main DIRTY '[]' x
EOF
)
[ "$out" = "WAKE DIRTY" ] || fail "case 4: got $out"

out=$(run_case <<'EOF'
main CLEAN '[]' x
main CLEAN '["vercel[bot]"]' x
EOF
)
[ "$out" = "WAKE activity: 1 new review or comment" ] || fail "case 7: an empty review.deploy_bots skips no bot: got $out"

out=$(BOTS="vercel" run_case <<'EOF'
main CLEAN '[]' x
main CLEAN '["vercel[bot]", "vercel"]' x
main DIRTY '[]' x
EOF
)
[ "$out" = "WAKE DIRTY" ] || fail "case 8: review.deploy_bots skips the bot with and without [bot]: got $out"

out=$(run_case <<'EOF'
main CLEAN '[]' x
main CLEAN '[]' x OPEN
main UNKNOWN '[]' x MERGED
EOF
)
[ "$out" = "WAKE merged: https://github.com/o/r/pull/1" ] || fail "case 9: the merge of the PR itself wakes: got $out"

out=$(WATCH_FLAGS=--review run_case <<'CASE'
main CLEAN '[]' x
main CLEAN '["me"]' x
CASE
)
[ "$out" = "WAKE activity: 1 new review or comment" ] || fail "case 10: --review counts the author's reply: got $out"

out=$(WATCH_FLAGS=--review run_case <<'CASE'
main CLEAN '[]' x OPEN aaaa1111
main CLEAN '[]' x OPEN bbbb2222
CASE
)
[ "$out" = "WAKE head: aaaa1111 -> bbbb2222" ] || fail "case 11: --review wakes on a new head: got $out"

out=$(run_case <<'CASE'
main CLEAN '[]' x OPEN aaaa1111
main CLEAN '[]' x OPEN bbbb2222
main DIRTY '[]' x
CASE
)
[ "$out" = "WAKE DIRTY" ] || fail "case 12: without --review a new head is no wake: got $out"

out=$(FIRST="o/r feat-1" run_case <<'CASE'
feat-1 CLEAN '[]' x
feat-1 CLEAN '[]' x
CASE
)
[ "$out" = "WAKE first PR merged: https://github.com/o/r/pull/9" ] || fail "case 13: the merge of the first PR wins over new commits on the base: got $out"

[ "$(head -1 "$root/bin/sin-flow-watch")" = "#!/usr/bin/env bash" ] || fail "case 5: no bash shebang"
grep -q 'echo "\$s" | jq' "$root/bin/sin-flow-watch" && fail "case 6: parses JSON through echo"

echo "ok: 13 cases"

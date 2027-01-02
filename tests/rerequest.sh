#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir "$scratch/bin"
cat > "$scratch/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CASE/calls"
case "$1 $2" in
  "pr view") cat "$CASE/pr.json" ;;
  "api --paginate") jq -r "$5" "$CASE/reviews.json" ;;
  "repo view") [ -n "${DEFAULT:-}" ] || exit 1; printf '%s\n' "$DEFAULT" ;;
  "api -X") printf '%s\n' "$*" > "$CASE/posted" ;;
  *) exit 1 ;;
esac
EOF
cat > "$scratch/bin/sin-flow-profile" <<'EOF'
#!/usr/bin/env bash
case "$1 $2 $3" in
  "key  ") echo demo ;;
  "demo get review.request") [ -n "${REQUEST:-}" ] && printf '%s\n' "$REQUEST" ;;
  "demo get repo.base") [ -n "${BASE:-}" ] && printf '%s\n' "$BASE" ;;
  "demo get repo.slug") [ -n "${SLUG:-}" ] && printf '%s\n' "$SLUG" ;;
  "demo section Inferred") [ -z "${INFERRED:-}" ] || printf '## Inferred\nbase: %s (gh repo view); last 20\n' "$INFERRED" ;;
  "demo get review.ignored_approvers") [ -n "${IGNORED:-}" ] && printf '%s\n' "$IGNORED" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$scratch/bin/gh" "$scratch/bin/sin-flow-profile"

review() { jq -cn --arg l "$1" --arg t "$2" --arg s "$3" '{user: {login: $l, type: $t}, state: $s}'; }

new_case() {
  CASE=$(mktemp -d "$scratch/case.XXXXXX")
  export CASE
}

run_case() {
  jq -n --arg d "$1" --arg b "${PR_BASE:-}" --arg h "${PR_HEAD:-feat/x}" --arg o "${PR_OID:-}" '{author: {login: "me"}, state: "OPEN", reviewDecision: $d} + (if $b == "" then {} else {baseRefName: $b, headRefName: $h, headRefOid: $o} end)' > "$CASE/pr.json"
  shift
  printf '%s\n' "$@" | jq -s . > "$CASE/reviews.json"
  PATH="$scratch/bin:$PATH" "$root/bin/sin-flow-rerequest" https://github.com/o/r/pull/7
}

bot_approved=$(review "cursor[bot]" Bot APPROVED)
draft_case() {
  jq -n '{author: {login: "me"}, state: "OPEN", isDraft: true, reviewDecision: "REVIEW_REQUIRED"}' > "$CASE/pr.json"
  PATH="$scratch/bin:$PATH" "$root/bin/sin-flow-rerequest" https://github.com/o/r/pull/7
}
lead_commented=$(review lead User COMMENTED)

new_case
out=$(draft_case)
[ "$out" = "rerequest: none · draft" ] || fail "a draft asks nobody: got $out"
[ -e "$CASE/posted" ] && fail "a draft: a POST"

new_case
out=$(run_case APPROVED "$bot_approved" "$lead_commented")
[ "$out" = "rerequest: none · PR approved" ] || fail "case 1: no key keeps the approved PR: got $out"
grep -q reviews "$CASE/calls" && fail "case 1: no key reads the reviews of an approved PR"

new_case
out=$(IGNORED="cursor[bot]" run_case APPROVED "$bot_approved" "$lead_commented")
[ "$out" = "rerequest: lead" ] || fail "case 2: an ignored bot approval still counts: got $out"
grep -qF "reviewers[]=lead" "$CASE/posted" || fail "case 2: no POST for lead"

new_case
out=$(IGNORED="cursor" run_case APPROVED "$bot_approved" "$lead_commented")
[ "$out" = "rerequest: lead" ] || fail "case 3: a key without [bot] does not match the bot: got $out"

new_case
out=$(IGNORED="cursor[bot]" run_case APPROVED "$bot_approved" "$(review lead User APPROVED)")
[ "$out" = "rerequest: none · PR approved" ] || fail "case 4: a person's approval does not count: got $out"
[ -e "$CASE/posted" ] && fail "case 4: a POST on an approved PR"

new_case
out=$(IGNORED="cursor[bot]" run_case APPROVED "$(review lead User APPROVED)" "$(review lead User CHANGES_REQUESTED)" "$(review lead User COMMENTED)")
[ "$out" = "rerequest: lead" ] || fail "case 5: a later change request does not replace the approval: got $out"

new_case
out=$(IGNORED="cursor[bot]" REQUEST="boss, lead" run_case REVIEW_REQUIRED "$lead_commented")
[ "$out" = "rerequest: boss,lead" ] || fail "case 6: a PR that is not approved: got $out"

release() {
  local want=$1 name=$2
  shift 2
  new_case
  out=$(export "$@"; run_case REVIEW_REQUIRED "$lead_commented")
  [ "$out" = "$want" ] || fail "$name: want [$want], got [$out]"
  case "$want" in *none*) [ ! -e "$CASE/posted" ] || fail "$name: a POST" ;; *) [ -e "$CASE/posted" ] || fail "$name: no POST" ;; esac
}
none="rerequest: none · release PR"
asks="rerequest: lead"
release "$none" "case 7: a release PR" PR_BASE=main BASE=stage PR_HEAD=stage
release "$none" "case 8: the base of the Inferred section" PR_BASE=main INFERRED=stage PR_HEAD=stage
release "$none" "case 9: the default branch" PR_BASE=main DEFAULT=stage PR_HEAD=stage
release "$asks" "case 10: the base of the profile" PR_BASE=stage BASE=stage
release "$asks" "case 11: a stacked PR" PR_BASE=feat/one BASE=stage
release "$asks" "case 12: no base is known" PR_BASE=main

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git init -q --bare "$scratch/origin.git"
git init -q -b main "$scratch/repo"
cd "$scratch/repo"
git remote add origin "$scratch/origin.git"
commit() { echo "$1" >> "$1"; git add "$1"; git commit -q -m "$1"; }
commit app
git checkout -q -b stage
commit one
commit two
git checkout -q -b feat/one
commit three
git checkout -q -b feat/two
commit four
git checkout -q -b hotfix main
commit hot
git checkout -q -b release/1 main
git cherry-pick stage >/dev/null
git push -q origin main stage feat/one
git push -q origin release/1:refs/pull/7/head
of() { git rev-parse "$1"; }
release "$none" "case 13: a release branch with picks of stage" PR_BASE=main BASE=stage SLUG=o/r PR_HEAD=release/1 "PR_OID=$(of release/1)"
release "$asks" "case 14: a hotfix" PR_BASE=main BASE=stage SLUG=o/r PR_HEAD=hotfix "PR_OID=$(of hotfix)"
release "$asks" "case 15: a stacked PR after the merge of its parent" PR_BASE=feat/one BASE=stage SLUG=o/r PR_HEAD=feat/two "PR_OID=$(of feat/two)"
release "$asks" "case 16: the checkout of another repo" PR_BASE=main BASE=stage SLUG=o/else PR_HEAD=release/1 "PR_OID=$(of release/1)"
oid=$(of release/1)
git clone -q "$scratch/origin.git" "$scratch/clone" 2>/dev/null
cd "$scratch/clone"
release "$none" "case 17: a head that is not in the checkout" PR_BASE=main BASE=stage SLUG=o/r PR_HEAD=release/1 "PR_OID=$oid"
release "$asks" "case 18: a head that nobody can read" PR_BASE=main BASE=stage SLUG=o/r PR_HEAD=gone PR_OID=1111111111111111111111111111111111111111

echo "ok: 18 cases"

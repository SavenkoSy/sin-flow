#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

mkdir -p "$scratch/bin" "$scratch/api"
export API="$scratch/api" CALLS="$scratch/calls"
cat > "$scratch/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALLS"
[ "$1" = api ] || { echo "plain gh: $*"; exit 0; }
shift
method=GET path="" jq_expr="" input=""
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method=$2; shift 2 ;;
    --jq|-q) jq_expr=$2; shift 2 ;;
    --input) input=$(cat); shift 2 ;;
    -H|-f|-F) shift 2 ;;
    --paginate) shift ;;
    *) path=$1; shift ;;
  esac
done
[ -z "$input" ] || printf '%s %s %s\n' "$method" "$path" "$input" >> "$CALLS.body"
file="$API/$(printf '%s' "$method $path" | tr -c 'A-Za-z0-9' '_')"
[ -f "$file" ] || { echo "stub: no answer for $method $path" >&2; exit 1; }
if [ -n "$jq_expr" ]; then jq -r "$jq_expr" "$file"; else cat "$file"; fi
EOF
chmod +x "$scratch/bin/gh"
export PATH="$scratch/bin:$PATH"
unset SIN_FLOW_GH_MODE SIN_FLOW_GH_REAL SIN_FLOW_GH_DEFER CLAUDE_CODE_REMOTE GH_REPO
gh_w="$root/bin/sin-flow-gh"

answer() { cat > "$API/$(printf '%s' "$1" | tr -c 'A-Za-z0-9' '_')"; }

expect_eq "local: the call goes to gh as it is" "plain gh: pr view 7 --json state" "$("$gh_w" pr view 7 --json state)"
expect_eq "local mode" gh "$("$gh_w" --mode)"
expect_eq "cloud mode" rest "$(CLAUDE_CODE_REMOTE=true "$gh_w" --mode)"
expect_eq "the mode switch wins over the cloud" "plain gh: pr list" "$(CLAUDE_CODE_REMOTE=true SIN_FLOW_GH_MODE=gh "$gh_w" pr list)"

export CLAUDE_CODE_REMOTE=true
pull='{"number":7,"title":"T","body":"Fixes #3","html_url":"https://github.com/o/r/pull/7","state":"open","draft":false,"merged_at":null,"mergeable_state":"dirty","merge_commit_sha":null,"user":{"login":"me"},"base":{"ref":"main"},"head":{"ref":"feat","sha":"abc123"},"requested_reviewers":[],"labels":[],"assignees":[]}'
answer "GET repos/o/r/pulls/7" <<<"$pull"
answer "GET repos/o/r/pulls/7/reviews?per_page=100" <<<'[{"user":{"login":"amy"},"state":"APPROVED","body":"","submitted_at":"2026-01-01T00:00:00Z"}]'
answer "GET repos/o/r/issues/7/comments?per_page=100" <<<'[{"user":{"login":"amy"},"body":"hi","created_at":"2026-01-01T00:00:00Z","html_url":"u"}]'
answer "GET repos/o/r/commits/abc123/check-runs?per_page=100" <<<'{"check_runs":[{"name":"ci","status":"completed","conclusion":"failure","html_url":"c"}]}'
answer "GET repos/o/r/commits/abc123/status?per_page=100" <<<'{"statuses":[]}'

out=$("$gh_w" pr view https://github.com/o/r/pull/7 --json author,baseRefName,mergeStateStatus,reviews,comments,state,headRefOid,statusCheckRollup \
  -q '"\(.author.login) \(.baseRefName) \(.mergeStateStatus) \(.state) \(.headRefOid) \(.reviews[0].author.login) \(.comments[0].body) \(.statusCheckRollup[0].conclusion)"')
expect_eq "pr view maps the REST answer to the gh field names" "me main DIRTY OPEN abc123 amy hi FAILURE" "$out"
expect_eq "pr view: review decision and closing issue" "APPROVED 3" "$("$gh_w" pr view 7 -R o/r --json reviewDecision,closingIssuesReferences -q '"\(.reviewDecision) \(.closingIssuesReferences[0].number)"')"
rc=0
"$gh_w" pr view 7 -R o/r --json projectItems >/dev/null 2>"$scratch/err" || rc=$?
cases=$((cases + 1))
[ "$rc" -ne 0 ] && grep -q 'no REST mapping for the pr field: projectItems' "$scratch/err" || fail "an unknown field must fail, rc $rc: $(cat "$scratch/err")"
grep -q graphql "$CALLS" && fail "the wrapper called GraphQL"

answer "GET repos/o/r/pulls?state=closed&per_page=100&head=o:feat" <<<'[{"number":5,"html_url":"https://github.com/o/r/pull/5","state":"closed","merged_at":"2026-01-02T00:00:00Z","user":{"login":"me"},"base":{"ref":"main"},"head":{"ref":"feat","sha":"s"}},{"number":4,"html_url":"https://github.com/o/r/pull/4","state":"closed","merged_at":null,"user":{"login":"me"},"base":{"ref":"main"},"head":{"ref":"feat","sha":"s"}}]'
expect_eq "pr list --state merged keeps only merged" "https://github.com/o/r/pull/5" "$("$gh_w" pr list -R o/r --head feat --state merged --json url -q '.[].url')"

rc=0
out=$("$gh_w" pr checks 7 -R o/r 2>&1) || rc=$?
expect_eq "pr checks: a failed run exits 1" "1 ci	fail	c" "$rc $out"
expect_eq "pr checks --json bucket" '[{"bucket":"fail"}]' "$("$gh_w" pr checks 7 -R o/r --json bucket || true)"
answer "GET repos/o/r/commits/abc123/check-runs?per_page=100" <<<'{"check_runs":[]}'
rc=0
out=$("$gh_w" pr checks 7 -R o/r 2>&1) || rc=$?
expect_eq "pr checks: no check" "1 no checks reported on the 'feat' branch" "$rc $out"
answer "GET repos/o/r/commits/abc123/check-runs?per_page=100" <<<'{"check_runs":[{"name":"ci","status":"in_progress","conclusion":null,"html_url":"c"}]}'
rc=0
"$gh_w" pr checks 7 -R o/r >/dev/null 2>&1 || rc=$?
expect_eq "pr checks: a pending run exits 8" 8 "$rc"

answer "POST repos/o/r/pulls" <<<'{"number":9,"html_url":"https://github.com/o/r/pull/9","user":{"login":"me"}}'
answer "POST repos/o/r/issues/9/assignees" <<<'{}'
printf 'Why\n\nbody text\n' > "$scratch/body.md"
: > "$CALLS.body"
out=$("$gh_w" pr create -R o/r --base main --head feat --assignee @me --title 'A title' --body-file "$scratch/body.md" --draft --attach /x/a.png 2>"$scratch/err")
expect_eq "pr create prints the url" "https://github.com/o/r/pull/9" "$out"
expect_eq "pr create sends the payload" '{"title":"A title","head":"feat","base":"main","body":"Why\n\nbody text\n","draft":true}' "$(sed -n 's#^POST repos/o/r/pulls ##p' "$CALLS.body")"
expect_eq "pr create sets the assignee from the author" '{"assignees":["me"]}' "$(sed -n 's#^POST repos/o/r/issues/9/assignees ##p' "$CALLS.body")"
cases=$((cases + 1))
grep -q 'NOTE: screens: 0 of 1 attached' "$scratch/err" || fail "a dropped --attach must leave a NOTE"

answer "PATCH repos/o/r/pulls/7" <<<'{}'
: > "$CALLS.body"
"$gh_w" pr edit https://github.com/o/r/pull/7 --base stage >/dev/null
expect_eq "pr edit --base" '{"base":"stage"}' "$(sed -n 's#^PATCH repos/o/r/pulls/7 ##p' "$CALLS.body")"

answer "GET repos/o/r/pulls/7/files?per_page=100" <<<'[{"filename":"a.rb"},{"filename":"b.rb"}]'
expect_eq "pr diff --name-only" "a.rb b.rb" "$("$gh_w" pr diff 7 -R o/r --name-only | tr '\n' ' ' | sed 's/ $//')"

answer "POST repos/o/r/pulls/7/reviews" <<<'{"html_url":"https://github.com/o/r/pull/7#r1"}'
: > "$CALLS.body"
"$gh_w" pr review 7 --repo o/r --approve >/dev/null
expect_eq "pr review --approve" '{"event":"APPROVE"}' "$(sed -n 's#^POST repos/o/r/pulls/7/reviews ##p' "$CALLS.body")"

answer "GET repos/o/r/issues/3" <<<'{"number":3,"title":"Bug","body":"B","state":"open","html_url":"https://github.com/o/r/issues/3","user":{"login":"amy"},"labels":[{"name":"bug"}],"milestone":{"title":"M1","number":2},"assignees":[]}'
answer "GET repos/o/r/issues/3/comments?per_page=100" <<<'[{"user":{"login":"bob"},"body":"c1","created_at":"2026-01-01T00:00:00Z","html_url":"u"}]'
expect_eq "issue view --json" "3 Bug OPEN M1 bob c1" "$("$gh_w" issue view 3 --repo o/r --json number,title,state,milestone,comments -q '"\(.number) \(.title) \(.state) \(.milestone.title) \(.comments[0].author.login) \(.comments[0].body)"')"
cases=$((cases + 1))
"$gh_w" issue view https://github.com/o/r/issues/3 --comments | grep -q '^c1$' || fail "issue view --comments prints the comment"
answer "POST repos/o/r/issues/3/comments" <<<'{"html_url":"https://github.com/o/r/issues/3#c"}'
expect_eq "issue comment" "https://github.com/o/r/issues/3#c" "$("$gh_w" issue comment 3 --repo o/r --body-file "$scratch/body.md")"

answer "GET repos/o/r" <<<'{"name":"r","full_name":"o/r","default_branch":"main","html_url":"h","private":true,"visibility":"private","has_issues":true,"has_projects":false,"allow_squash_merge":true,"allow_merge_commit":false,"allow_rebase_merge":false,"owner":{"login":"o"},"permissions":{"admin":false,"push":true,"pull":true}}'
expect_eq "repo view" "o/r main WRITE" "$("$gh_w" repo view o/r --json nameWithOwner,defaultBranchRef,viewerPermission -q '"\(.nameWithOwner) \(.defaultBranchRef.name) \(.viewerPermission)"')"
git init -q "$scratch/clone"
git -C "$scratch/clone" remote add origin "http://proxy@127.0.0.1:9/git/o/r"
expect_eq "the repository comes from a proxy remote" "o/r" "$(cd "$scratch/clone" && "$gh_w" repo view --json nameWithOwner -q .nameWithOwner)"

rc=0
"$gh_w" pr merge 7 --squash >/dev/null 2>"$scratch/err" || rc=$?
expect_eq "pr merge is refused in the cloud" 4 "$rc"
rc=0
"$gh_w" project view 1 --owner o --format json >/dev/null 2>&1 || rc=$?
expect_eq "a board read has no route" 4 "$rc"
rc=0
"$gh_w" api graphql -f query=x >/dev/null 2>&1 || rc=$?
expect_eq "GraphQL has no route" 4 "$rc"
rc=0
"$gh_w" pr ready 7 >/dev/null 2>&1 || rc=$?
expect_eq "pr ready with no work folder fails" 4 "$rc"
export SIN_FLOW_GH_DEFER="$scratch/deferred.jsonl"
"$gh_w" pr ready https://github.com/o/r/pull/7 2>/dev/null
"$gh_w" project item-edit --id I --field-id F 2>/dev/null
expect_eq "pr ready and a board write are recorded for the local machine" 'pr ready https://github.com/o/r/pull/7|project item-edit --id I --field-id F' "$(jq -r '.argv | join(" ")' "$SIN_FLOW_GH_DEFER" | paste -sd'|' -)"
expect_eq "other gh calls pass in the cloud" "plain gh: run view 5" "$("$gh_w" run view 5)"

mkdir -p "$scratch/stub"
printf '#!/usr/bin/env bash\nexit 1\n' > "$scratch/stub/sin-flow-profile"
chmod +x "$scratch/stub/sin-flow-profile"
merged=$(jq -c '.merged_at = "2026-01-03T00:00:00Z" | .state = "closed" | .merge_commit_sha = "fff"' <<<"$pull")
answer "GET repos/o/r/pulls/7" <<<"$pull"
answer "GET repos/o/r/commits/abc123/check-runs?per_page=100" <<<'{"check_runs":[]}'
(sleep 2; answer "GET repos/o/r/pulls/7" <<<"$merged") &
out=$(cd "$scratch/clone" && PATH="$scratch/stub:$PATH" SIN_FLOW_WATCH_INTERVAL=3 SIN_FLOW_WATCH_HOURS=1 "$root/bin/sin-flow-watch" https://github.com/o/r/pull/7)
wait
expect_eq "sin-flow-watch reads the PR through REST in the cloud" "WAKE merged: https://github.com/o/r/pull/7" "$out"

echo "cloud-gh: $cases cases ok"

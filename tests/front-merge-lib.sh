#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export FLOW_FRONT_MERGE_SLEEP=0 FLOW_FRONT_STAGE_SLEEP=0 FLOW_FRONT_STAGE_TRIES=8 FLOW_FRONT_STAGE_NONE=2 CLAUDE_CODE_SESSION_ID=s1
export GH="$scratch/gh"
cat > "$scratch/stub/gh" <<'STUB'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >> "$CALLS"
expr=. n=${3##*/}
args=("$@")
for i in "${!args[@]}"; do case "${args[$i]}" in --jq | -q) expr=${args[$((i + 1))]} ;; esac; done
next() { local k; k=$(($(cat "$GH/$1.n" 2>/dev/null || echo 0) + 1)); echo "$k" > "$GH/$1.n"; if [ -f "$GH/$1.$k" ]; then cat "$GH/$1.$k"; else cat "$GH/$1"; fi; }
case "$1 $2" in
  "pr view")
    [ ! -f "$GH/down.$n" ] || exit 1
    if [[ " $* " == *" number,title,"* ]]; then
      k=$(($(cat "$GH/full.$n" 2>/dev/null || echo 0) + 1)); echo "$k" > "$GH/full.$n"
      if [ -f "$GH/pr.$n.$k" ]; then jq -s '.[0] * .[1]' "$GH/pr.$n" "$GH/pr.$n.$k" > "$GH/t" && mv "$GH/t" "$GH/pr.$n"; fi
    fi
    jq -r "$expr" "$GH/pr.$n" ;;
  "pr list") cat "$GH/based" 2>/dev/null || echo '[]' ;;
  "pr ready") jq '.isDraft = false | .mergeStateStatus = "CLEAN"' "$GH/pr.$n" > "$GH/t" && mv "$GH/t" "$GH/pr.$n" ;;
  "pr merge")
    [ ! -f "$GH/refuse.$n" ] || { echo "GraphQL: not mergeable" >&2; exit 1; }
    sha=$(printf '%040d' "$n")
    [ ! -f "$GH/probe" ] || perl -e 'use Fcntl ":flock"; open(my $f, ">>", $ARGV[0]); exit(flock($f, LOCK_EX | LOCK_NB) ? 0 : 1)' "$FLOW_HOME/merge-locks/acme-app" || : > "$GH/held"
    [ ! -f "$GH/queue.$n" ] || exit 0
    [ ! -f "$GH/moved" ] || cp "$GH/moved" "$GH/basehead"
    if [ -f "$GH/nosha.$n" ]; then jq '.state = "MERGED"' "$GH/pr.$n" > "$GH/t"; mv "$GH/t" "$GH/pr.$n"; exit 0; fi
    jq --arg s "$sha" '.state = "MERGED" | .mergeCommit = {oid: $s}' "$GH/pr.$n" > "$GH/t" && mv "$GH/t" "$GH/pr.$n" ;;
  "repo view") cat "$GH/repo" ;;
  "run list") next runs ;;
  "run view")
    if [[ " $* " != *" --json "* ]]; then cat "$GH/log"
    elif [ -f "$GH/jobs" ]; then jq -r "$expr" "$GH/jobs"
    else echo '{"workflowName":"CI","jobs":[{"name":"test","status":"completed","conclusion":"failure","steps":[]}]}' | jq -r "$expr"; fi ;;
  "run rerun") ;;
  "api user") [ ! -f "$GH/nouser" ] || exit 1; echo me ;;
  "api --paginate") f="$GH/talk.$(sed 's#^repos/acme/app/##; s#/#.#g' <<<"$3")"; if [ -f "$f" ]; then cat "$f"; else echo '[]'; fi ;;
  "api "*/deployments/*/statuses) jq -r "$expr" "$GH/deploys" ;;
  "api "*/deployments*) if [ -f "$GH/deploys" ]; then echo '[{"id":4}]'; else echo '[]'; fi | jq -r "$expr" ;;
  "api "*/status) next marks | jq -c "$expr" ;;
  "api "*/compare/*) echo '{"status":"ahead"}' | jq -r "$expr" ;;
  "api "*/commits/*) jq -r "$expr" "$GH/basehead" ;;
  *) exit 1 ;;
esac
STUB
cat > "$scratch/stub/claude" <<'STUB'
#!/usr/bin/env bash
[ "$1 $2" = "auto-mode config" ] && cat "$FAKE/auto.json" 2>/dev/null
STUB
cat > "$scratch/stub/sin-flow-qa" <<'STUB'
#!/usr/bin/env bash
printf 'qa %s\n' "$*" >> "$CALLS"
cat "$FAKE/qa.out" 2>/dev/null || true
STUB
cat > "$scratch/stub/sin-flow-cloud" <<'STUB'
#!/usr/bin/env bash
printf 'cloud %s\n' "$*" >> "$CALLS"
[ "$1" != place ] || printf 'local\tthe cloud is off\n'
STUB
chmod +x "$scratch/stub/"*

app="$scratch/app"
git init -q -b stage "$app"
echo .claude/ >> "$app/.git/info/exclude"
mkdir -p "$app/src" "$app/.github/workflows"
printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven\neight\nnine\n' > "$app/src/shared.ts"
echo a > "$app/src/alone.ts"
echo ci > "$app/.github/workflows/ci.yml"
git -C "$app" add . && git -C "$app" commit -qm base
git init -q --bare "$scratch/origin.git"
git -C "$app" remote add origin "$scratch/origin.git"
git -C "$app" push -q origin stage
mkdir -p "$FLOW_HOME/profiles/demo"
profile() { printf -- '---\nkey: demo\nrepo.slug: acme/app\nrepo.path: %s\nrepo.base: stage\n%s%s---\n' "$app" "${2-merge.auto: shadow
}" "${1:-}" > "$FLOW_HOME/profiles/demo/profile.md"; }

url() { echo "https://github.com/acme/app/pull/$1"; }
pr() {
  local n=$1 file=$2 cmd=$3 size=$4 head
  git -C "$app" checkout -q -B "b$n" stage
  mkdir -p "$app/$(dirname "$file")"
  (cd "$app" && eval "$cmd")
  git -C "$app" add . && git -C "$app" commit -qm "$n"
  head=$(git -C "$app" rev-parse HEAD)
  git -C "$app" push -qf origin "HEAD:refs/pull/$n/head"
  git -C "$app" checkout -q stage
  jq -n --argjson n "$n" --arg h "$head" --arg f "$file" --argjson s "$size" '{number: $n, title: "t", author: {login: "me"}, state: "OPEN", isDraft: false, baseRefName: "stage", headRefOid: $h, mergeStateStatus: "CLEAN", reviewDecision: "",
    additions: $s, deletions: 0, changedFiles: 1, files: [{path: $f}], reviews: [], comments: [], statusCheckRollup: [{name: "ci", conclusion: "SUCCESS", startedAt: "2026-01-01T00:00:00Z"}], mergeCommit: null}' > "$GH/pr.$n"
  decision "$n" merge -
}
edit() { jq "$2" "$GH/pr.$1" > "$GH/t" && mv "$GH/t" "$GH/pr.$1"; }
decision() { printf '2026-01-01\tdemo\t%s\t%s\ton\t%s\t%s\n' "$(url "$1")" "$(jq -r .headRefOid "$GH/pr.$1")" "$2" "$3" >> "$FLOW_HOME/automerge.tsv"; }
green() { echo '[{"databaseId":1,"status":"completed","conclusion":"success","workflowName":"CI","headBranch":"stage"}]'; }
red() { echo '[{"databaseId":9,"status":"completed","conclusion":"failure","workflowName":"CI","headBranch":"stage"}]'; }
fresh() {
  reset
  rm -rf "$FLOW_HOME/fronts" "$GH" "$FLOW_HOME/automerge.tsv"
  mkdir -p "$GH"
  profile "${1:-qa.check: on
}" ${2+"$2"}
  options '{"coordinator":"on","front_max_live":0}'
  runrun
  green > "$GH/runs"
  echo '{"statuses":[]}' > "$GH/marks"
  echo '{"sha":"feedfacefeedfacefeedfacefeedfacefeedface"}' > "$GH/basehead"
  echo '{"viewerPermission":"WRITE","squashMergeAllowed":true,"mergeCommitAllowed":true,"rebaseMergeAllowed":true}' > "$GH/repo"
  mk fm
}
unit() { addu fm "$1" -; sets fm "$1" pr "$(url "$2")" state pr id "gh-$2" target "/w/gh-$2/plan.md"; }
word() { co word fm repo demo stage "in stage without me" >/dev/null; }
order() { grep -E '^  +[0-9]+\. #' <<<"$out" | sed -E 's/^ *[0-9]+\. #([0-9]+).*/\1/' | tr '\n' ' '; }
front_md() { cat "$FLOW_HOME/fronts/fm/front.md"; }

one() {
  fresh "$@"
  word
  pr 61 src/alone.ts 'echo b > src/alone.ts' 5
  unit u61 61
}
late() { echo "$2" > "$GH/pr.$1.2"; }
nothing() { eq "$1: exit" "$rc" "${2:-4}"; eq "$1: no merge" "$(count 'gh pr merge')" 0; }

#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(cd "$(mktemp -d)" && pwd -P)
cases=0
failed=""
last_check="none"
last_err="none"

env_line() { printf '%s | %s' "$(bash --version | head -1 || true)" "$({ awk --version 2>/dev/null || awk -W version 2>&1; } | head -1 || true)"; }
finish() {
  local rc=$?
  [ "$rc" -eq 0 ] || [ -n "$failed" ] || echo "DIED: exit $rc after $cases cases ok, last check [$last_check], last failing command [$last_err] | sin-flow-front stderr: [$(front_err)] | $(env_line)" >&2
  rm -rf "$scratch"
}
front_err() { tr '\n' ' ' 2>/dev/null < "${SEEN:-/nonexistent}/front.err" || true; }
set -E
trap 'last_err="$BASH_COMMAND (exit $?, line $LINENO)"' ERR
trap finish EXIT

fail() { failed=1; echo "FAIL: $* | sin-flow-front stderr: [$(front_err)] | $(env_line)" >&2; exit 1; }
ok() { cases=$((cases + 1)); }
has() { last_check=$1; case "$2" in *"$3"*) ok ;; *) fail "$1: want [$3] in [$2]" ;; esac; }
lacks() { last_check=$1; case "$2" in *"$3"*) fail "$1: [$3] must not be in [$2]" ;; *) ok ;; esac; }
expect() { last_check=$1; [ "$2" = "$3" ] && ok || fail "$1: want [$2], got [$3]"; }

unset FLOW_FRONT FLOW_UNIT FLOW_FRONT_STAGE FLOW_FRONT_OPEN FLOW_CONFIG_DIR CLAUDE_CODE_REMOTE CLAUDE_CODE_ENTRYPOINT FLOW_CLOUD FLOW_RUNS_LOG XDG_CONFIG_HOME $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export HOME="$scratch/mac" SIN_FLOW_CLOUD_NO_WATCH=1 SIN_FLOW_CLOUD_LOCK_TRIES=2
export CLAUDE_CONFIG_DIR="$HOME/.claude" FLOW_HOME="$HOME/.claude/sin-flow"
export GH="$scratch/gh" SEEN="$scratch/seen"
mkdir -p "$GH" "$SEEN" "$scratch/stub" "$FLOW_HOME/profiles/demo" "$FLOW_HOME/work/demo" "$FLOW_HOME/cloud/home" "$HOME/.config/sin-flow/cloud" "$HOME/reviews"

plug="$scratch/plugin"
mkdir -p "$plug"
cp -R "$root/bin" "$root/examples" "$root/.claude-plugin" "$root/hooks" "$plug/"
cat > "$plug/bin/sin-flow-automerge" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$SEEN/automerge"
cat "$SEEN/automerge.line"
exit "$(cat "$SEEN/automerge.rc")"
EOF
printf '#!/usr/bin/env bash\necho "$*" >> "$SEEN/board"\n' > "$plug/bin/sin-flow-worktree"
printf '#!/usr/bin/env bash\necho "FLOW_CLOUD=${FLOW_CLOUD:-} $*" >> "$SEEN/handoff"\necho "front=${FLOW_FRONT:-} unit=${FLOW_UNIT:-}" >> "$SEEN/handoff.env"\n' > "$plug/bin/sin-flow-handoff"
cat > "$scratch/stub/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "pr checks") cat "$GH/pending" 2>/dev/null || echo 0 ;;
  "api "*) case "$2" in *commits*) cat "$GH/commits" 2>/dev/null || true ;; esac ;;
  *) echo "$*" >> "$GH/calls" ;;
esac
EOF
cat > "$scratch/stub/curl" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null
echo "curl" >> "$SEEN/curl"
echo '{"claude_code_session_id":"session_q1","claude_code_session_url":"https://claude.ai/code/session_q1"}'
EOF
cat > "$scratch/stub/claude" <<'EOF'
#!/usr/bin/env bash
case "$1" in --version) echo "9.9.9 (Claude Code)"; exit 0 ;; --help) echo "  --cloud [description]"; exit 0 ;; esac
echo "$*" >> "$SEEN/claude"
printf 'View: https://claude.ai/code/session_01AbC?from=cli\nResume with: claude --teleport session_01AbC\n'
EOF
mv "$plug/bin/sin-flow-front" "$plug/bin/sin-flow-front.real"
printf '#!/usr/bin/env bash\nexec "$(dirname "${BASH_SOURCE[0]}")/sin-flow-front.real" "$@" 2>>"$SEEN/front.err"\n' > "$plug/bin/sin-flow-front"
chmod +x "$plug/bin/"* "$scratch/stub/"*
. "$root/tests/cloud-lib.sh"
no_real_claude "$scratch/tools"
export PATH="$scratch/stub:$PATH"
cloud="$plug/bin/sin-flow-cloud"

jq -n --arg r "$HOME/reviews" '{pluginConfigs: {"sin-flow@test": {options: {handoff: "cloud", reviews_dir: $r}}}}' > "$CLAUDE_CONFIG_DIR/settings.json"
profile() { printf -- '---\nkey: demo\nrepo.slug: o/demo\n%s---\n' "$1" > "$FLOW_HOME/profiles/demo/profile.md"; }
profile ""
printf '/*\n!/.gitignore\n!/work/\n!/profiles/\n!/cloud/\ngate-*.log\n*.png\n' > "$FLOW_HOME/.gitignore"
echo '{"attribution":{"commit":"","pr":"","sessionUrl":false}}' > "$FLOW_HOME/cloud/home/settings.json"
echo boot > "$FLOW_HOME/cloud/bootstrap.sh"
printf '#!/usr/bin/env bash\necho "$*" >> "$SEEN/merge"\necho abc1234\n' > "$FLOW_HOME/merge.sh"
chmod +x "$FLOW_HOME/merge.sh"
git init -q --bare -b main "$scratch/notes.git"
git -C "$FLOW_HOME" init -q -b main
git -C "$FLOW_HOME" remote add origin "$scratch/notes.git"
git -C "$FLOW_HOME" add -A
git -C "$FLOW_HOME" commit -q -m first
git -C "$FLOW_HOME" push -q origin main

git init -q --bare -b main "$scratch/product.git"
product="$scratch/product"
git init -q -b feat "$product"
echo code > "$product/app.txt"
git -C "$product" add -A
git -C "$product" commit -q -m first
git -C "$product" remote add origin "$scratch/product.git"
git -C "$product" push -q origin feat
git clone -q -b feat "$scratch/product.git" "$scratch/vmproduct"
git clone -q "$scratch/notes.git" "$scratch/vmnotes"

table="$FLOW_HOME/cloud-sessions.tsv"
row() {
  [ -f "$table" ] || printf 'ts\tkey\tid\tstage\tsession\turl\taccount\troute\tbranch\tnotes_branch\tcwd\tprompt\tstate\n' > "$table"
  printf '%s\tdemo\t%s\t%s\t%s\thttps://claude.ai/code/s\t-\ttrigger\tfeat\tcloud/demo/%s/t1\t%s\tcloud/prompts/p.txt\t%s\n' \
    "$(date -u +%Y%m%dT%H%M%SZ)$1" "$1" "$2" "${4:-session_1}" "$1" "$product" "$3" >> "$table"
}
state_of() { awk -F'\t' -v id="$1" '$3 == id { s = $13 } END { print s }' "$table"; }
in_cloud() {
  local id=$1
  shift
  (
    cd "$scratch/vmnotes"
    git checkout -q -B "cloud/demo/$id/t1" origin/main
    mkdir -p "work/demo/$id/cloud"
    "$@" "work/demo/$id"
    git add -A
    git commit -q -m cloud
    git push -q origin HEAD
  )
}
shipped() { echo "Plan ${1##*/}: shipped https://github.com/o/demo/pull/5" > "$1/progress.md"; }
verdict() { echo "$2" > "$SEEN/automerge.line"; echo "$1" > "$SEEN/automerge.rc"; }
watch_once() { "$cloud" watch --once 2>&1; }
push_mark() { git -C "$scratch/vmnotes" push -q origin "HEAD:refs/heads/cloud/demo/$1/t1-boot"; }
mark_on_remote() { git -C "$scratch/notes.git" branch --list "cloud/demo/$1/t1-boot"; }

vm="$scratch/vm"
mkdir -p "$vm/.claude" "$scratch/vmnotes/work/demo/1-1/screens"
ln -s "$scratch/vmnotes" "$vm/.claude/sin-flow"
jq -n '{pluginConfigs: {"sin-flow@sin-flow": {options: {handoff: "cloud"}}}}' > "$vm/.claude/settings.json"
printf 'FLOW_CLOUD_KEY=demo\nFLOW_CLOUD_ID=1-1\nFLOW_CLOUD_STAGE=exec\nFLOW_CLOUD_WORK=%s\nFLOW_CLOUD_NOTES=%s\nFLOW_CLOUD_NOTES_BRANCH=cloud/demo/1-1/t1\n' \
  "$vm/.claude/sin-flow/work/demo/1-1" "$scratch/vmnotes" > "$vm/.claude/sin-flow-cloud.env"
shipped "$scratch/vmnotes/work/demo/1-1"
echo "tree x" > "$scratch/vmnotes/work/demo/1-1/gate-1.green"
echo log > "$scratch/vmnotes/work/demo/1-1/gate-1.log"
echo png > "$scratch/vmnotes/work/demo/1-1/screens/a.png"
mkdir -p "$scratch/vmnotes/work/demo/1-1/qa"
echo png > "$scratch/vmnotes/work/demo/1-1/qa/proof.png"
mkdir -p "$scratch/vmnotes/work/demo/1-1/cloud"
printf '%s\n%s\n' '{"argv":["pr","ready","https://github.com/o/demo/pull/5"]}' '{"argv":["pr","merge","5","--squash"]}' > "$scratch/vmnotes/work/demo/1-1/cloud/deferred.jsonl"
printf '%s\n' '{"type":"assistant","cwd":"/x","timestamp":"2026-01-01T00:00:00Z","message":{"model":"m-1","usage":{"input_tokens":1000}}}' > "$scratch/transcript.jsonl"
hook_input=$(jq -cn --arg t "$scratch/transcript.jsonl" '{session_id: "sid-cloud-1", transcript_path: $t}')
stop_hook() {
  env -u CLAUDE_CONFIG_DIR -u FLOW_HOME HOME="$vm" CLAUDE_CODE_REMOTE=true CLAUDE_CODE_REMOTE_SESSION_ID=session_1 CLAUDE_PLUGIN_ROOT="$plug" \
    bash "$plug/hooks/scripts/work-commit.sh" <<<"$hook_input"
}
stop_hook
[ -z "$(git -C "$scratch/notes.git" ls-tree -r --name-only cloud/demo/1-1/t1 2>/dev/null || true)" ] && ok || fail "the Stop hook pushed the notes"
git -C "$scratch/vmnotes" push -q origin HEAD:refs/heads/cloud/demo/1-1/t1-boot
env -u CLAUDE_CONFIG_DIR -u FLOW_HOME HOME="$vm" CLAUDE_CODE_REMOTE=true CLAUDE_CODE_REMOTE_SESSION_ID=session_1 "$plug/bin/sin-flow-cloud" stop done
[ -z "$(git -C "$scratch/notes.git" branch --list cloud/demo/1-1/t1-boot)" ] && ok || fail "stop done leaves the boot mark on the notes remote"
branch_files=$(git -C "$scratch/notes.git" ls-tree -r --name-only cloud/demo/1-1/t1 2>/dev/null || true)
has "stop done pushes the notes to the notes branch" "$branch_files" "work/demo/1-1/progress.md"
has "stop done pushes the screenshots" "$branch_files" "work/demo/1-1/screens/a.png"
has "stop done pushes a screenshot of each folder of the run" "$branch_files" "work/demo/1-1/qa/proof.png"
has "stop done pushes the transcript that the Stop hook kept" "$branch_files" "work/demo/1-1/cloud/sid-cloud-1.jsonl.gz"
expect "one push makes one commit on the notes branch" 2 "$(git -C "$scratch/notes.git" rev-list --count cloud/demo/1-1/t1)"
has "the Stop hook writes the run row" "$(git -C "$scratch/notes.git" show cloud/demo/1-1/t1:work/demo/1-1/cloud/run-row.tsv)" "	exec	1-1	sid-cloud-1	"
lacks "a gate log stays out of the notes" "$branch_files" "gate-1.log"
expect "the notes main branch is not touched" "first" "$(git -C "$scratch/notes.git" log -1 --format=%s main)"
echo "fix round after the final message" >> "$scratch/vmnotes/work/demo/1-1/progress.md"
stop_hook
has "after stop done the Stop hook pushes a fix round" "$(git -C "$scratch/notes.git" show cloud/demo/1-1/t1:work/demo/1-1/progress.md)" "fix round after the final message"
git -C "$scratch/vmnotes" push -q origin HEAD:refs/heads/cloud/demo/1-1/t1-boot
printf '#!/bin/sh\nwhile read old new ref; do case "$ref" in *-boot) ;; *) exit 1 ;; esac; done\n' > "$scratch/notes.git/hooks/pre-receive"
chmod +x "$scratch/notes.git/hooks/pre-receive"
echo "refused round" >> "$scratch/vmnotes/work/demo/1-1/progress.md"
refused=$(env -u CLAUDE_CONFIG_DIR -u FLOW_HOME HOME="$vm" CLAUDE_CODE_REMOTE=true CLAUDE_CODE_REMOTE_SESSION_ID=session_1 "$plug/bin/sin-flow-cloud" stop done 2>&1 || true)
rm "$scratch/notes.git/hooks/pre-receive"
has "a refused push of the notes warns" "$refused" "the notes were not pushed"
[ -n "$(git -C "$scratch/notes.git" branch --list cloud/demo/1-1/t1-boot)" ] && ok || fail "a refused push of the notes deletes the boot mark"
git -C "$scratch/notes.git" branch -D cloud/demo/1-1/t1-boot >/dev/null
jq -n '{pluginConfigs: {"sin-flow@sin-flow": {options: {handoff: "print"}}}}' > "$vm/.claude/settings.json"
echo more >> "$scratch/vmnotes/work/demo/1-1/progress.md"
stop_hook
expect "without the cloud option the Stop hook commits as before" "autosave $(date +%F)" "$(git -C "$scratch/vmnotes" log -1 --format=%s)"
git -C "$scratch/vmnotes" reset -q --hard origin/cloud/demo/1-1/t1 2>/dev/null || git -C "$scratch/vmnotes" reset -q --hard HEAD~1

echo "next commit" >> "$scratch/vmproduct/app.txt"
git -C "$scratch/vmproduct" commit -q -am "cloud work"
git -C "$scratch/vmproduct" push -q origin feat

row 1-1 exec open
verdict 3 "AUTOMERGE on · human · ui"
out=$(watch_once)
has "the notes of the cloud run are on the local machine" "$(cat "$FLOW_HOME/work/demo/1-1/progress.md")" "Plan 1-1: shipped https://github.com/o/demo/pull/5"
has "the run row is in the run log" "$(cat "$FLOW_HOME/runs.tsv")" "	1-1	sid-cloud-1	cloud	m-1	"
[ -f "$HOME/.claude/projects/$(printf '%s' "$product" | sed 's#[/.]#-#g')/sid-cloud-1.jsonl" ] && ok || fail "the transcript is not in the projects folder"
expect "a recorded call runs with gh, and only a recorded kind" "pr ready https://github.com/o/demo/pull/5" "$(cat "$GH/calls")"
expect "the checkout has the commits of the cloud run" "$(git -C "$scratch/vmproduct" rev-parse HEAD)" "$(git -C "$product" rev-parse HEAD)"
has "the merge decision runs on the local machine" "$(cat "$SEEN/automerge")" "https://github.com/o/demo/pull/5 $FLOW_HOME/work/demo/1-1"
has "the board card step runs" "$(cat "$SEEN/board")" "--board $product"
[ ! -f "$SEEN/merge" ] && ok || fail "a human verdict must not merge"
has "a UI verdict waits for the user" "$out" "AUTOMERGE on · human · ui · the user decides the merge"
has "the ledger gets the verdict line" "$(cat "$FLOW_HOME/work/demo/1-1/progress.md")" "AUTOMERGE on · human · ui"
expect "the row waits for the user" review "$(state_of 1-1)"
watch_once >/dev/null
expect "a recorded call runs one time" 1 "$(wc -l < "$GH/calls" | tr -d ' ')"

in_cloud 2-1 shipped
row 2-1 exec open
echo 2 > "$GH/pending"
watch_once >/dev/null
expect "pending checks: no decision yet" "open 1" "$(state_of 2-1) $(wc -l < "$SEEN/automerge" | tr -d ' ')"
rm "$GH/pending"
verdict 0 "AUTOMERGE on · merge"
out=$(watch_once)
has "a merge verdict runs merge.sh with the method of the user" "$(cat "$SEEN/merge")" "https://github.com/o/demo/pull/5 squash"
has "the ledger gets the merged line" "$(cat "$FLOW_HOME/work/demo/2-1/progress.md")" "Plan 2-1: merged abc1234"
expect "the row is merged" merged "$(state_of 2-1)"
[ ! -f "$SEEN/handoff" ] && ok || fail "no step after the merge: no local session"

in_cloud 3-1 shipped
mkdir -p "$FLOW_HOME/work/demo/3-1"
echo plan > "$FLOW_HOME/work/demo/3-1/plan.md"
row 3-1 exec open
profile $'ui.after_merge: https://example.test\n'
watch_once >/dev/null
has "the steps after the merge go to a local session" "$(cat "$SEEN/handoff")" "FLOW_CLOUD=off --cwd $product --name exec-3-1 sin-flow:exec $FLOW_HOME/work/demo/3-1/plan.md continue: the cloud run shipped"
profile ""

in_cloud 4-1 shipped
row 4-1 exec open
printf 'Story 4-1\n\nClaude-Session: https://claude.ai/code/s\n' > "$GH/commits"
before=$(wc -l < "$SEEN/automerge" | tr -d ' ')
out=$(watch_once)
has "an attribution trailer stops the merge decision" "$out" 'ATTRIBUTION "Claude-Session:"'
expect "no decision ran for it" "$before review" "$(wc -l < "$SEEN/automerge" | tr -d ' ') $(state_of 4-1)"
rm "$GH/commits"

blocked() { echo "Plan 5-1: blocked: the gate needs a local file" > "$1/progress.md"; }
in_cloud 5-1 blocked
push_mark 5-1
row 5-1 exec open
out=$(watch_once)
has "a blocked run is reported" "$out" "BLOCKED demo 5-1: Plan 5-1: blocked: the gate needs a local file"
expect "the row is blocked" blocked "$(state_of 5-1)"
expect "a blocked row loses its boot mark on the notes remote" "" "$(mark_on_remote 5-1)"

reviewed() { date > "$1/cloud/done"; mkdir -p work/demo/reviews; echo review > work/demo/reviews/demo-5-abcdef12.md; }
in_cloud review-5 reviewed
row review-5 review open
out=$(watch_once)
has "a finished review is reported" "$out" "DONE demo review-5 (review)"
[ -f "$HOME/reviews/demo-5-abcdef12.md" ] && ok || fail "the review file is not in the reviews folder"
expect "the row is closed" closed "$(state_of review-5)"
printf '%s\tdemo\treview-5\treview\tsession_2\thttps://claude.ai/code/s2\t-\ttrigger\tfeat\tcloud/demo/review-5/t2\t%s\tcloud/prompts/p.txt\topen\n' \
  "$(date -u +%Y%m%dT%H%M%SZ)r2" "$product" >> "$table"
out=$(watch_once)
lacks "a second run is not closed from the done marker of the first run" "$out" "DONE demo review-5"
expect "the second run stays open until its notes branch is pushed" open "$(awk -F'\t' '$5 == "session_2" { print $13 }' "$table")"

again() { printf 'sin-flow:exec\t%s\tcontinue: wave 3\thard\n' "/plans/6-1/plan.md" > "$1/cloud/next"; }
in_cloud 6-1 again
row 6-1 exec open
: > "$SEEN/handoff"
watch_once >/dev/null
has "a recorded next session starts through the hand-off" "$(cat "$SEEN/handoff")" "--cwd $product --name exec-6-1 --level hard sin-flow:exec /plans/6-1/plan.md continue: wave 3"
expect "the old row is closed" closed "$(state_of 6-1)"

front_option() { jq -n --arg r "$HOME/reviews" --arg c "$1" '{pluginConfigs: {"sin-flow@test": {options: ({handoff: "cloud", reviews_dir: $r} + (if $c == "" then {} else {coordinator: $c} end))}}}' > "$CLAUDE_CONFIG_DIR/settings.json"; }
mkdir -p "$FLOW_HOME/fronts/front-a"
printf 'unit\tkey\tid\tstage\ttarget\textra\tlevel\tcwd\tplace\tafter\tfiles\tstate\thandle\tdispatch\ttask\tsession\taccount\tpr\ttitle\tts\nu2\tdemo\t6-2\texec\t-\t-\t-\t-\tcloud\nu3\tdemo\t6-3\texec\t-\t-\t-\t-\tcloud\n' > "$FLOW_HOME/fronts/front-a/units.tsv"
in_cloud 6-2 again
row 6-2 exec open
front_option ""
: > "$SEEN/handoff.env"
watch_once >/dev/null
has "a cloud unit of a front with the option off starts the next stage as before" "$(grep -c . "$SEEN/handoff.env") $(sort -u "$SEEN/handoff.env")" "1 front= unit="
front_option on
for id in 6-3 6-4; do in_cloud "$id" again; row "$id" exec open; done
: > "$SEEN/handoff.env"
watch_once >/dev/null
expect "with the option on a cloud unit of a front gets the front variables" "front= unit= front=front-a unit=u3" "$(sort "$SEEN/handoff.env" | tr '\n' ' ' | sed 's/ $//')"
printf 'u4\tdemo\t3-2\texec\t-\t-\t-\t-\tcloud\n' >> "$FLOW_HOME/fronts/front-a/units.tsv"
in_cloud 3-2 shipped
mkdir -p "$FLOW_HOME/work/demo/3-2"
echo plan > "$FLOW_HOME/work/demo/3-2/plan.md"
row 3-2 exec open
profile $'ui.after_merge: https://example.test\n'
: > "$SEEN/handoff.env"
merges=$(wc -l < "$SEEN/merge" | tr -d ' ')
out=$(watch_once)
unit_cell() { awk -F'\t' -v u="$1" -v c="$2" '$1 == u { print $c }' "$FLOW_HOME/fronts/front-a/units.tsv"; }
has "a merge verdict of a unit of a front names the coordinator" "$out" "SHIPPED demo 3-2: https://github.com/o/demo/pull/5 · the coordinator of front-a merges"
expect "the watcher does not merge a unit of a front" "$merges" "$(wc -l < "$SEEN/merge" | tr -d ' ')"
expect "the row of a unit of a front waits" review "$(state_of 3-2)"
expect "the unit has its PR, the state pr and the place cloud" "https://github.com/o/demo/pull/5 pr cloud" "$(unit_cell u4 18) $(unit_cell u4 12) $(unit_cell u4 9)"
lacks "the ledger of the unit has no merged line" "$(cat "$FLOW_HOME/work/demo/3-2/progress.md")" "merged"
expect "no session starts for a unit that did not merge" "" "$(cat "$SEEN/handoff.env")"
expect "a cloud unit that did not merge keeps the place cloud" cloud "$(awk -F'\t' '$1 == "u3" { print $9 }' "$FLOW_HOME/fronts/front-a/units.tsv")"
printf 'u5\tdemo\t3-3\texec\t-\t-\t-\t-\tcloud\nu6\tdemo\t6-6\texec\t-\t-\t-\t-\tcloud\n' >> "$FLOW_HOME/fronts/front-a/units.tsv"
in_cloud 3-3 shipped
mkdir -p "$FLOW_HOME/work/demo/3-3"
echo plan > "$FLOW_HOME/work/demo/3-3/plan.md"
row 3-3 exec open
front_option ""
: > "$SEEN/handoff.env"
watch_once >/dev/null
expect "with the option off the steps after the merge of a cloud unit of a front get no front variables" "front= unit=" "$(cat "$SEEN/handoff.env")"
front_option on
in_cloud 3-4 shipped
mkdir -p "$FLOW_HOME/work/demo/3-4"
echo plan > "$FLOW_HOME/work/demo/3-4/plan.md"
row 3-4 exec open
in_cloud 6-5 again
row 6-5 exec open
in_cloud 6-6 again
row 6-6 exec open
: > "$SEEN/handoff.env"
FLOW_FRONT=front-b FLOW_UNIT=u9 FLOW_FRONT_STAGE=exec FLOW_FRONT_OPEN=1 watch_once >/dev/null
expect "an inherited front variable reaches no cloud unit that is in no front, and a unit of a front gets its own" "front= unit= front= unit= front=front-a unit=u6" "$(sort "$SEEN/handoff.env" | tr '\n' ' ' | sed 's/ $//')"
profile ""
front_option ""

printf 'FLOW_FIRE_URL=https://fire.test/x\nFLOW_FIRE_TOKEN=t\n' > "$HOME/.config/sin-flow/cloud/demo.env"
git -C "$scratch/notes.git" update-ref refs/heads/main "$(git -C "$FLOW_HOME" rev-parse HEAD)"
row 7-1 exec queued -
out=$(watch_once)
has "a queued start runs when a slot is free" "$out" "STARTED demo 7-1: session_q1"
expect "the queued row is open with its session" "open session_q1" "$(state_of 7-1) $(awk -F'\t' '$3 == "7-1" { print $5 }' "$table")"
cmp -s "$root/examples/cloud-bootstrap.sh" "$FLOW_HOME/cloud/bootstrap.sh" && ok || fail "a queued start refreshes the local bootstrap copy"
[ "$(git -C "$scratch/notes.git" show main:cloud/bootstrap.sh)" = "$(cat "$root/examples/cloud-bootstrap.sh")" ] && ok || fail "a queued start pushes the current bootstrap copy before it launches"

mkdir -p "$product/.claude"
printf -- '---\nkey: demo\n---\n' > "$product/.claude/flow.md"
FLOW_CWD="$product" FLOW_NAME=probe-d1 FLOW_STAGE="" FLOW_TARGET="" FLOW_EXTRA="" FLOW_GOAL="" FLOW_TASK="say hi" "$cloud" start >/dev/null
probe_notes_branch=$(awk -F'\t' '$3 == "probe-d1" { print $10 }' "$table")
expect "a start with no stage writes a row of 13 columns" 13 "$(awk -F'\t' '$3 == "probe-d1" { print NF }' "$table")"
expect "an empty stage is written as a dash" - "$(awk -F'\t' '$3 == "probe-d1" { print $4 }' "$table")"
(
  cd "$scratch/vmnotes"
  git fetch -q origin
  git checkout -q -B "$probe_notes_branch" origin/main
  mkdir -p work/demo/probe-d1/cloud
  date > work/demo/probe-d1/cloud/done
  git add -A
  git commit -q -m cloud
  git push -q origin HEAD
)
out=$(watch_once)
has "a row of a start with no stage is read with its columns in place" "$out" "DONE demo probe-d1"
expect "a row of a start with no stage is closed" closed "$(state_of probe-d1)"

in_cloud 10-1 reviewed
push_mark 10-1
row 10-1 review open
watch_once >/dev/null
expect "a finished row loses its boot mark on the notes remote" "" "$(mark_on_remote 10-1)"
[ -n "$(git -C "$scratch/notes.git" branch --list cloud/demo/10-1/t1)" ] && ok || fail "the notes branch of a finished row stays on the notes remote"

in_cloud 10-2 again
push_mark 10-2
row 10-2 exec open
watch_once >/dev/null
expect "a row with a next session loses its boot mark on the notes remote" "" "$(mark_on_remote 10-2)"

in_cloud 10-3 shipped
push_mark 10-3
row 10-3 exec open
verdict 3 "AUTOMERGE on · human · ui"
watch_once >/dev/null
expect "a shipped row loses its boot mark on the notes remote" "" "$(mark_on_remote 10-3)"

minutes_ago() {
  local epoch=$(( $(date -u +%s) - $1 * 60 - ${2:-0} ))
  date -u -r "$epoch" +%Y%m%dT%H%M%SZ 2>/dev/null || date -u -d "@$epoch" +%Y%m%dT%H%M%SZ
}
old_row() {
  mkdir -p "$FLOW_HOME/work/demo/$1"
  printf '%s\tdemo\t%s\texec\t%s\thttps://claude.ai/code/s\t-\ttrigger\tfeat\tcloud/demo/%s/t1\t%s\tcloud/prompts/p.txt\t%s\n' \
    "$2" "$1" "${4:--}" "$1" "$product" "$3" >> "$table"
  [ "$3" != open ] || { mkdir -p "$FLOW_HOME/work/demo/$1/cloud" && echo "$2" > "$FLOW_HOME/work/demo/$1/cloud/started-$2"; }
}
push_mark 8-1
printf '20200101T000000Z\tdemo\t8-1\texec\tsession_8\thttps://claude.ai/code/s8\t-\ttrigger\tfeat\tcloud/demo/8-1/t1\t%s\tcloud/prompts/p.txt\topen\n' "$product" >> "$table"
mkdir "$table.lock"
out=$(watch_once || true)
has "a held table lock stops the rewrite of the table" "$out" "the session table is busy"
expect "the row is not changed while the table is locked" open "$(state_of 8-1)"
rmdir "$table.lock"
out=$(watch_once)
has "an old row with no result becomes stale" "$out" "STALE demo 8-1"
expect "the stale row" stale "$(state_of 8-1)"
expect "a stale row loses its boot mark on the notes remote" "" "$(mark_on_remote 8-1)"
[ ! -e "$table.lock" ] && ok || fail "the table lock stays after a pass"

old_row 9-1 "$(minutes_ago 30 100)" open session_9
out=$(watch_once)
has "an old row with no notes branch and no mark is blocked" "$out" "BLOCKED demo 9-1"
expect "the row of a session that ran no bootstrap" blocked "$(state_of 9-1)"
has "the block says why in progress.md" "$(cat "$FLOW_HOME/work/demo/9-1/progress.md")" "Plan 9-1: blocked: the cloud session ran no bootstrap"

old_row 9-2 "$(minutes_ago 30 200)" open session_9
push_mark 9-2
out=$(watch_once)
expect "an old row with a boot mark stays open" open "$(state_of 9-2)"

row 9-3 exec open
out=$(watch_once)
expect "a fresh row with no mark stays open" open "$(state_of 9-3)"

old_row 9-4 "$(minutes_ago 30 400)" open session_9
git -C "$FLOW_HOME" remote set-url origin "$scratch/missing.git"
out=$(watch_once)
git -C "$FLOW_HOME" remote set-url origin "$scratch/notes.git"
expect "an old row stays open when the notes remote is unreachable" open "$(state_of 9-4)"
awk -F'\t' -v OFS='\t' 'NR > 1 && $13 == "open" { $13 = "closed" } { print }' "$table" > "$table.tmp" && mv "$table.tmp" "$table"

old_row 9-6 "$(minutes_ago 5 600)" open session_9
out=$(SIN_FLOW_CLOUD_BOOT_MINUTES=1 watch_once)
has "the boot limit follows the option" "$out" "BLOCKED demo 9-6"
has "the block names the limit of the option" "$(cat "$FLOW_HOME/work/demo/9-6/progress.md")" "ran no bootstrap in 1 min"

old_row 9-7 "$(minutes_ago 30 700)" open session_9
out=$(SIN_FLOW_CLOUD_BOOT_MINUTES=45 watch_once)
expect "a row younger than the option limit stays open" open "$(state_of 9-7)"

touched() { echo x > "$1/notes.txt"; }
in_cloud 9-8 touched
old_row 9-8 "$(minutes_ago 30 800)" open session_9
out=$(watch_once)
expect "an old row that has a result and no mark stays open" open "$(state_of 9-8)"

in_cloud 9-9 touched
old_row 9-9 "$(minutes_ago 30 900)" open session_9
old_row 9-10 "$(minutes_ago 30 1000)" open session_9
rm "$FLOW_HOME/work/demo/9-10/cloud/started-"*
mkdir "$FLOW_HOME/.autosave.lock"
out=$(SIN_FLOW_CLOUD_BOOT_MINUTES=0 watch_once)
rmdir "$FLOW_HOME/.autosave.lock"
expect "an old row with a notes branch stays open when the notes lock is busy" open "$(state_of 9-9)"
expect "an old open row with no start file and no mark stays open" open "$(state_of 9-10)"
awk -F'\t' -v OFS='\t' 'NR > 1 && $13 == "open" { $13 = "closed" } { print }' "$table" > "$table.tmp" && mv "$table.tmp" "$table"

queued_ts=$(minutes_ago 30 500)
old_row 9-5 "$queued_ts" queued
out=$(watch_once)
has "an old queued row starts" "$out" "STARTED demo 9-5"
[ -f "$FLOW_HOME/work/demo/9-5/cloud/started-$queued_ts" ] && ok || fail "the pass records no real start of a queued row"
out=$(watch_once)
expect "a queued row started a moment ago stays open with no mark" open "$(state_of 9-5)"
awk -F'\t' -v OFS='\t' 'NR > 1 && $13 ~ /^(open|queued)$/ { $13 = "closed" } { print }' "$table" > "$table.tmp" && mv "$table.tmp" "$table"

echo stale > "$FLOW_HOME/cloud/bootstrap.sh"
git -C "$FLOW_HOME" commit -q -am "stale bootstrap"
git -C "$FLOW_HOME" push -q origin HEAD:refs/heads/main
git clone -q --no-hardlinks "$scratch/notes.git" "$scratch/other"
git -C "$scratch/other" commit -q --allow-empty -m diverge
git -C "$scratch/other" push -q origin main
rejected_ts=$(minutes_ago 30 1100)
old_row 9-11 "$rejected_ts" queued
out=$(watch_once)
has "a queued row starts when the remote rejects the refresh push" "$out" "STARTED demo 9-11"
expect "the queued row is open after a rejected push" open "$(state_of 9-11)"
[ ! -e "$FLOW_HOME/work/demo/9-11/cloud/started-$rejected_ts" ] && ok || fail "a rejected push still records a start"
out=$(SIN_FLOW_CLOUD_BOOT_MINUTES=0 watch_once)
expect "a row with no start record stays open with the boot time long past" open "$(state_of 9-11)"
! grep -qs '^Plan 9-11: blocked' "$FLOW_HOME/work/demo/9-11/progress.md" && ok || fail "a row with no start record gets a block line"
awk -F'\t' -v OFS='\t' 'NR > 1 && $13 == "open" { $13 = "closed" } { print }' "$table" > "$table.tmp" && mv "$table.tmp" "$table"
echo stale > "$FLOW_HOME/cloud/bootstrap.sh"
first_ts=$(minutes_ago 30 1300)
second_ts=$(minutes_ago 30 1400)
old_row 9-13 "$first_ts" queued
old_row 9-14 "$second_ts" queued
out=$(watch_once)
has "the first of two queued rows starts when the remote rejects every push" "$out" "STARTED demo 9-13"
has "the second of two queued rows starts when the remote rejects every push" "$out" "STARTED demo 9-14"
[ ! -e "$FLOW_HOME/work/demo/9-13/cloud/started-$first_ts" ] && ok || fail "the row that copied the bootstrap records a start after a rejected push"
[ ! -e "$FLOW_HOME/work/demo/9-14/cloud/started-$second_ts" ] && ok || fail "a row that finds the copy already refreshed records a start after a rejected push"
awk -F'\t' -v OFS='\t' 'NR > 1 && $13 == "open" { $13 = "closed" } { print }' "$table" > "$table.tmp" && mv "$table.tmp" "$table"
git -C "$FLOW_HOME" update-ref refs/remotes/origin/main HEAD
unchanged_ts=$(minutes_ago 30 1200)
old_row 9-12 "$unchanged_ts" queued
out=$(watch_once)
has "a queued row starts when the remote rejects the push of a copy it already holds" "$out" "STARTED demo 9-12"
expect "the queued row is open after a rejected push of a copy the remote holds" open "$(state_of 9-12)"
[ -f "$FLOW_HOME/work/demo/9-12/cloud/started-$unchanged_ts" ] && ok || fail "a copy the remote holds with a rejected push records no start"
git -C "$FLOW_HOME" push -q -f origin HEAD:refs/heads/main
awk -F'\t' -v OFS='\t' 'NR > 1 && $13 ~ /^(open|queued)$/ { $13 = "closed" } { print }' "$table" > "$table.tmp" && mv "$table.tmp" "$table"

old_probe_ts=$(minutes_ago 30 1300)
mkdir -p "$FLOW_HOME/work/demo/11-1/cloud"
echo "$old_probe_ts" > "$FLOW_HOME/work/demo/11-1/cloud/started-$old_probe_ts"
printf '%s\tdemo\t11-1\t\tsession_11\thttps://claude.ai/code/s11\t-\ttrigger\tfeat\tcloud/demo/11-1/t1\t%s\tcloud/prompts/p.txt\topen\n' "$old_probe_ts" "$product" >> "$table"
in_cloud 11-1 reviewed
out=$(SIN_FLOW_CLOUD_BOOT_MINUTES=0 watch_once)
has "an old row with an empty stage is read with its columns in place" "$out" "DONE demo 11-1"
expect "an old row with an empty stage is closed" closed "$(state_of 11-1)"
lacks "an old row with an empty stage gets no block line" "$(cat "$FLOW_HOME/work/demo/11-1/progress.md" 2>/dev/null || true)" "ran no bootstrap"

printf '#!/bin/sh\nwhile read old new ref; do case "$new" in *[!0]*) ;; *) echo "$ref" >> "%s"; exit 1 ;; esac; done\n' "$SEEN/refused" > "$scratch/notes.git/hooks/pre-receive"
chmod +x "$scratch/notes.git/hooks/pre-receive"
in_cloud 11-2 reviewed
push_mark 11-2
row 11-2 review open
out=$(watch_once)
has "a refused delete of the boot mark prints a line" "$out" "MARK kept cloud/demo/11-2/t1-boot"
expect "the refused mark is still on the notes remote" "  cloud/demo/11-2/t1-boot" "$(mark_on_remote 11-2)"
in_cloud 11-3 reviewed
row 11-3 review open
out=$(watch_once)
lacks "a missing boot mark prints no line" "$out" "MARK kept"
rm "$scratch/notes.git/hooks/pre-receive"
printf '20200102T000000Z\tdemo\t11-5\texec\tsession_8\thttps://claude.ai/code/s8\t-\ttrigger\tfeat\tcloud/demo/11-5/t1\t%s\tcloud/prompts/p.txt\topen\n' "$product" >> "$table"
git -C "$FLOW_HOME" remote set-url origin "$scratch/missing.git"
out=$(watch_once)
git -C "$FLOW_HOME" remote set-url origin "$scratch/notes.git"
has "an unreachable notes remote prints the unknown line" "$out" "MARK unknown cloud/demo/11-5/t1-boot"
lacks "an unreachable notes remote does not claim a kept mark" "$out" "MARK kept"

printf '%s\tdemo\t11-4\t-\t-\t-\t-\tcli\tfeat\tcloud/demo/11-4/t1\t%s\tcloud/prompts/p.txt\tqueued\n' "$(minutes_ago 30 1400)" "$product" >> "$table"
mkdir -p "$FLOW_HOME/work/demo/11-4" "$FLOW_HOME/cloud/prompts"
echo prompt > "$FLOW_HOME/cloud/prompts/p.txt"
out=$(watch_once)
has "a queued row with no stage starts" "$out" "STARTED demo 11-4: session_01AbC"
expect "a queued row with no stage gives the session name of its id" "-n 11-4 --permission-mode auto --cloud prompt" "$(tail -1 "$SEEN/claude")"

printf '%s\tdemo\t11-6\texec\t-\t-\t-\tcli\tfeat\tcloud/demo/11-6/t1\t%s\tcloud/prompts/p.txt\tqueued\n' "$(minutes_ago 30 1500)" "$product" >> "$table"
mkdir -p "$FLOW_HOME/work/demo/11-6"
out=$(watch_once)
has "a queued row with a stage starts" "$out" "STARTED demo 11-6: session_01AbC"
expect "a queued row with a stage gives the session name of stage and id" "-n exec-11-6 --permission-mode auto --cloud prompt" "$(tail -1 "$SEEN/claude")"

awk -F'\t' -v OFS='\t' 'NR > 1 && $13 ~ /^(open|queued)$/ { $13 = "closed" } { print }' "$table" > "$table.tmp" && mv "$table.tmp" "$table"
call() { jq -n --arg t "$2" '{name: "exec-x", stage: "sin-flow:exec", target: $t, extra: "", goal: "the goal", task: "", model: ""}' > "$FLOW_HOME/work/demo/$1/cloud/call-$3.json"; }
back_option() { jq -n --arg r "$HOME/reviews" '{pluginConfigs: {"sin-flow@test": {options: {handoff: "cloud", reviews_dir: $r, cloud_return_minutes: 5}}}}' > "$CLAUDE_CONFIG_DIR/settings.json"; }
off_mark() { git -C "$scratch/notes.git" branch --list "cloud/demo/$1/t1-off"; }
back_option
young_ts=$(minutes_ago 3 10)
old_row 20-1 "$young_ts" open session_20
call 20-1 /plans/20-1/plan.md "$young_ts"
silent_ts=$(minutes_ago 6 20)
old_row 20-2 "$silent_ts" open session_21
call 20-2 /plans/20-2/plan.md "$silent_ts"
booted_ts=$(minutes_ago 6 30)
old_row 20-3 "$booted_ts" open session_22
call 20-3 /plans/20-3/plan.md "$booted_ts"
push_mark 20-3
: > "$SEEN/handoff"
out=$(watch_once)
expect "a silent start younger than the limit stays open" open "$(state_of 20-1)"
expect "a silent start older than the limit comes back" returned "$(state_of 20-2)"
expect "a start with a boot mark stays open" open "$(state_of 20-3)"
has "one line says that it came back" "$out" "RETURNED demo 20-2: the cloud session gave no sign of life in 5 min (https://claude.ai/code/s). It runs on this machine now."
expect "only the silent start runs on this machine, with its goal" "FLOW_CLOUD=off --cwd $product --name exec-x --goal the goal sin-flow:exec /plans/20-2/plan.md" "$(cat "$SEEN/handoff")"
[ -n "$(off_mark 20-2)" ] && [ -z "$(off_mark 20-1)$(off_mark 20-3)" ] && ok || fail "only the silent session gets the off mark"
has "the silent session is told to stop" "$(cat "$SEEN/claude")" "--cloud session_21 --output-format json"
has "the ledger says it" "$(cat "$FLOW_HOME/work/demo/20-2/progress.md")" "NOTE: cloud: the cloud session gave no sign of life in 5 min"
out=$(watch_once)
lacks "it comes back one time" "$out" "RETURNED"
git -C "$FLOW_HOME" remote set-url origin "$scratch/missing.git"
old_row 20-4 "$silent_ts" open session_23
call 20-4 /plans/20-4/plan.md "$silent_ts"
out=$(watch_once)
git -C "$FLOW_HOME" remote set-url origin "$scratch/notes.git"
expect "a start stays open when the notes remote is unreachable" open "$(state_of 20-4)"
awk -F'\t' -v OFS='\t' 'NR > 1 && $13 ~ /^(open|queued)$/ { $13 = "closed" } { print }' "$table" > "$table.tmp" && mv "$table.tmp" "$table"
mv "$HOME/.config/sin-flow/cloud/demo.env" "$scratch/demo.env"
old_row 20-5 "$silent_ts" queued
mkdir -p "$FLOW_HOME/work/demo/20-5/cloud"
call 20-5 /plans/20-5/plan.md "$silent_ts"
out=$(watch_once)
mv "$scratch/demo.env" "$HOME/.config/sin-flow/cloud/demo.env"
has "a queued start that fails comes back" "$out" "RETURNED demo 20-5: the cloud did not start it"
expect "the row of a queued start that failed" failed "$(state_of 20-5)"
front_option ""

listed() { printf 'Plan %s: shipped https://github.com/o/demo/pull/5\n\n## After the merge\n- run a: want 1\n- run b: want 2\n\n## Gates\n- unit: green\n' "${1##*/}" > "$1/progress.md"; }
in_cloud 21-1 listed
row 21-1 exec open
verdict 3 "AUTOMERGE on · human · ui"
has "the shipped line counts the checks that wait for the merge" "$(watch_once)" "the user decides the merge · 2 to run after the merge"

row 21-2 exec open
"$cloud" watch < /dev/null > "$scratch/watch.out" 2>&1 &
watcher=$!
for i in $(seq 1 100); do [ ! -f "$FLOW_HOME/cloud-watch.lock/pid" ] || break; sleep 0.1; done
for i in $(seq 1 100); do cwd_now=$(lsof -a -p "$watcher" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p'); [ "$cwd_now" != "$HOME" ] || break; sleep 0.1; done
if command -v lsof >/dev/null 2>&1; then expect "the watcher stands in the home folder and keeps no worktree" "$HOME" "$cwd_now"; fi
kill "$watcher" 2>/dev/null || true
wait "$watcher" 2>/dev/null || true
rm -rf "$FLOW_HOME/cloud-watch.lock"

awk -F'\t' -v OFS='\t' 'NR > 1 && $13 ~ /^(open|queued)$/ { $13 = "closed" } { print }' "$table" > "$table.tmp" && mv "$table.tmp" "$table"
"$cloud" watch
[ ! -e "$FLOW_HOME/cloud-watch.lock" ] && ok || fail "the watcher keeps its lock after it ends"

echo "cloud-watch: $cases cases ok"

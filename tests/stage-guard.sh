#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
unset FLOW_FRONT FLOW_UNIT FLOW_HOME CLAUDE_CODE_REMOTE
scratch=$(mktemp -d)
scratch=$(cd "$scratch" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

plugin="$scratch/plugin"
plugin2="$scratch/plugin2"
home="$scratch/home"
product="$scratch/product"
plain="$scratch/plain"
log="$home/.claude/sin-flow/hook-log.tsv"
mkdir -p "$plugin/hooks/scripts" "$plugin/bin" "$plugin2/hooks/scripts" "$plugin2/bin" "$home/.claude/state/sessions" "$scratch/bare"
cp "$root/hooks/scripts/stage-guard.sh" "$root/hooks/scripts/stage.sh" "$root/hooks/scripts/segments.sh" "$plugin/hooks/scripts/"
cp "$root/hooks/scripts/stage-guard.sh" "$root/hooks/scripts/segments.sh" "$plugin2/hooks/scripts/"
printf 'flow_stage() { echo called >> "$STAGE_CALLS"; echo "plan 7 sin-flow:plan"; }\n' > "$plugin2/hooks/scripts/stage.sh"
cat > "$plugin/bin/sin-flow-profile" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = key ]; then
  case "$PWD" in */product) echo shop ;; */plain) echo plain ;; *) exit 1 ;; esac
  exit 0
fi
[ "$1" != user ] || { printf '%s\n' "${EDIT_LINES:-0}"; exit 0; }
[ "$2" = get ] || exit 1
case "$1:$3" in
  shop:repo.fork) echo upstream-org/upstream-repo ;;
  shop:repo.base) echo trunk ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$plugin/bin/sin-flow-profile"
cp "$plugin/bin/sin-flow-profile" "$plugin2/bin/"
git init -q -b trunk "$product"
git init -q -b work "$plain"
git init -q "$home/.claude"
printf 'sent from <!-- sin-flow:plan 7 -->\n' > "$scratch/note.md"
printf 'plain text\n' > "$scratch/clean.md"

run_case() {
  local expect=$1 id=$2 stage=$3 tool=$4 arg=$5 kv ti json extra='{}' n out last reason at=- envs=()
  shift 5
  case "$tool" in
    Bash) ti=$(jq -cn --arg v "$arg" '{command: $v}') ;;
    Edit|Write|MultiEdit|Read) ti=$(jq -cn --arg v "$arg" '{file_path: $v}') ;;
    NotebookEdit) ti=$(jq -cn --arg v "$arg" '{notebook_path: $v}') ;;
    Skill) ti=$(jq -cn --arg v "$arg" '{skill: $v}') ;;
    Agent) ti=$(jq -cn --arg v "$arg" '{subagent_type: $v}') ;;
    *) ti='{}' ;;
  esac
  for kv in "$@"; do
    case "$kv" in
      agent_id=*|agent_type=*|cwd=*) extra=$(jq -c --arg k "${kv%%=*}" --arg v "${kv#*=}" '.[$k] = $v' <<<"$extra") ;;
      *) envs+=("$kv") ;;
    esac
    case "$kv" in agent_type=*) at=${kv#*=} ;; esac
  done
  json=$(jq -cn --arg t "$tool" --argjson ti "$ti" --argjson x "$extra" --arg cwd "$plain" '{session_id: "s1", tool_name: $t, cwd: $cwd, tool_input: $ti} + $x')
  if [ "$stage" = - ]; then rm -f "$home/.claude/state/sessions/s1.flow-stage"; else echo "$stage 7 sin-flow:$stage" > "$home/.claude/state/sessions/s1.flow-stage"; fi
  for n in $(seq 1 "${RUNS:-5}"); do
    out=$(printf '%s' "$json" | env HOME="$home" CLAUDE_PLUGIN_ROOT="$plugin" ${envs[@]+"${envs[@]}"} bash "$plugin/hooks/scripts/stage-guard.sh")
    cases=$((cases + 1))
    if [ "$expect" = deny ]; then
      jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$out" >/dev/null 2>&1 || fail "$id bad $n: no deny ($tool $arg)"
      reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$out")
      if grep -Eiqw 'stop|report|wait|owner' <<<"$reason"; then fail "$id bad $n: forbidden word in the reason"; fi
      [ "$(grep -oE '\.( |$)' <<<"$reason" | wc -l)" -ge 2 ] || fail "$id bad $n: the reason has fewer than two sentences"
      last=$(tail -n 1 "$log")
      awk -F'\t' -v id="stage:$id" -v st="$stage" -v at="$at" -v tool="$tool" '!(NF == 8 && $3 == st && $4 == id && $5 == "block" && $6 == at && $7 == tool) { exit 1 }' <<<"$last" || fail "$id bad $n: log row ($last)"
      echo "$id bad $n: deny"
    else
      [ -z "$out" ] || fail "$id good $n: want no output, got $out"
      echo "$id good $n: pass"
    fi
  done
}

bad() { run_case deny "$@"; }
good() { run_case pass "$@"; }
bad1() { RUNS=1 run_case deny "$@"; }
good1() { RUNS=1 run_case pass "$@"; }

R=CLAUDE_CODE_REMOTE=true
unit=(FLOW_FRONT=f FLOW_UNIT=u)
W="$home/.claude/sin-flow/work/shop"
PR="$home/.claude/sin-flow/profiles/shop/profile.md"
P="cwd=$product"
HD=$'cat <<EOF\ngh issue close 5\ngit reset --hard\nEOF'

bad unit-ask exec AskUserQuestion "" "${unit[@]}"
good unit-ask exec AskUserQuestion "" FLOW_FRONT=f
good1 unit-ask exec AskUserQuestion "" "${unit[@]}" $R
good1 unit-ask - AskUserQuestion "" "${unit[@]}"

bad cloud-worktree exec Bash "sin-flow-worktree --name a" $R
bad1 cloud-worktree plan Bash "sin-flow-worktree --name a" $R
good cloud-worktree exec Bash "sin-flow-worktree --name a"

bad cloud-merge exec Bash "sin-flow-automerge 5" $R
bad1 cloud-merge exec Bash "bash /p/merge.sh 5" $R
good cloud-merge review Bash "sin-flow-automerge 5" $R
good1 cloud-merge exec Bash "sin-flow-automerge 5"
good cloud-merge exec Bash "sin-flow-automerge look /w" $R
bad cloud-merge exec Bash "sin-flow-automerge look /w && sin-flow-automerge 5" $R

bad system-volume review Bash 'osascript -e "set volume output volume 0"'
bad1 system-volume exec Bash 'osascript -e "set volume 0"'
good system-volume review Bash 'osascript -e "display notification \"x\""'
good1 system-volume - Bash 'osascript -e "set volume 0"'

bad coordinator-type coordinator Bash "orca terminal send --terminal t --text hi"
good coordinator-type coordinator Bash "orca orchestration send --to d"
good1 coordinator-type exec Bash "orca terminal send --terminal t --text hi"

bad exec-agent-kind exec Agent "general-purpose"
bad1 exec-agent-kind exec Agent ""
good exec-agent-kind exec Agent "sin-flow:implementer"
good1 exec-agent-kind exec Agent "general-purpose" $R
good1 exec-agent-kind plan Agent "general-purpose"

bad exec-main-git exec Bash "git commit -m x"
for c in "git reset" "git reset -q" "git reset --quiet" "git -C /p reset -q" "git reset -q 2>&1" "git reset > /dev/null 2>&1" "git add a.rb && git reset -q && git status"; do good1 exec-main-git exec Bash "$c"; done
for c in "git reset HEAD~1" "git reset -q HEAD~1" "git reset --hard" "git reset -q --hard" "git reset a.rb" "git reset --mixed origin/main" "git reset > log HEAD~1" "git reset -q && git commit -m x"; do bad1 exec-main-git exec Bash "$c"; done
for c in "git push origin feat" "git reset --soft HEAD~1" "git rebase origin/main" "git -C /p tag v1" "sin-flow-gh pr create --title x" "gh pr create --title x"; do bad1 exec-main-git exec Bash "$c"; done
good exec-main-git exec Bash "git commit -m x" agent_id=a1
good1 exec-main-git exec Bash "git tag --list 'v*' && git tag -l"
good1 exec-main-git exec Bash 'echo "git push" && git log --grep="git commit"'
good1 exec-main-git plan Bash "git commit -m x"

bad base-push plan Bash "git push origin main"
for c in "git push -u origin main" "git push origin HEAD:trunk" "git push"; do bad1 base-push plan Bash "$c" "$P"; done
bad1 base-push exec Bash "git push -u origin main" agent_id=a1
good base-push plan Bash "git push origin feature/main"
good1 base-push plan Bash "git push"
good1 base-push - Bash "git push origin main"
good1 base-push plan Bash 'git commit -m "git push origin main"'
bad1 base-push plan Bash "git push origin main" agent_type=sin-flow:shipper
bad1 base-push plan Bash "git push -u origin main" agent_type=general-purpose
bad1 base-push exec Bash "git push origin HEAD:trunk" agent_type=general-purpose agent_id=a1 "$P"
good1 base-push plan Bash "git push origin feature/main" agent_type=general-purpose
good1 base-push plan Bash "git push origin feat" agent_type=sin-flow:shipper

bad exec-enterworktree exec EnterWorktree ""
good exec-enterworktree plan EnterWorktree ""

bad exec-main-edit exec Edit "$plain/app/a.rb"
bad1 exec-main-edit exec MultiEdit "$plain/app/a.rb"
bad1 exec-main-edit exec NotebookEdit "$plain/n.ipynb"
good exec-main-edit exec Edit "$W/7/brief.md" cwd="$home/.claude"
good1 exec-main-edit exec Edit "$scratch/bare/x.md"
good1 exec-main-edit exec Edit "$plain/app/a.rb" agent_id=a1

bad ingest-repo-write ingest Write "$plain/new/dir/x.md"
bad1 ingest-repo-write ingest Edit "$plain/x.md"
bad1 ingest-repo-write ingest MultiEdit "$plain/x.md"
bad1 ingest-repo-write ingest NotebookEdit "$plain/n.ipynb"
good ingest-repo-write ingest Write "$W/7/seed.md"
good1 ingest-repo-write ingest Write "$scratch/bare/x.md"
good1 ingest-repo-write plan Write "$plain/x.md"

bad ingest-git ingest Bash "git commit -m x"
bad1 ingest-git ingest Bash "git -C /p push origin work"
good ingest-git ingest Bash "git status && git log"
good1 ingest-git plan Bash "git commit -m x"

bad upstream-writes plan Bash "gh issue comment 5 --body x" "$P"
for c in "gh issue create --title x" "gh issue close 5" "gh pr close 3" "gh pr review 3 --approve" "gh project item-add 1" "gh issue edit 3 --milestone v1" "gh pr edit 3 --reviewer bob" "sin-flow-gh issue edit 3 --assignee bob" "gh api repos/o/r/issues/5/comments -f body=x" "gh pr comment 3 --body 'see ~/.claude/sin-flow/work/x'"; do bad1 upstream-writes plan Bash "$c" "$P"; done
bad1 upstream-writes exec Bash "gh pr edit 3 --add-assignee bob" "$P"
bad1 upstream-writes ingest Bash "gh issue edit 3 --body-file $scratch/note.md" "$P"
good upstream-writes plan Bash "gh issue comment 5 --body x" cwd="$plain"
good1 upstream-writes exec Bash "gh pr edit 3 --title x" "$P"
good1 upstream-writes ingest Bash "gh issue edit 3 --body-file $scratch/clean.md" "$P"
mkdir -p "$W/7"
printf 'plain pr body\n' > "$W/7/pr-body.md"
printf 'plain issue body\n' > "$W/7/issue-body.md"
printf 'body from <!-- sin-flow:plan 7 -->\n' > "$W/7/leak-body.md"
good upstream-writes exec Bash "sin-flow-gh pr create -R upstream-org/upstream-repo --base trunk --head me:feat --title t --body-file $W/7/pr-body.md" "$P" agent_id=a1
good1 upstream-writes ingest Bash "sin-flow-gh issue create --repo upstream-org/upstream-repo --title t --body-file $W/7/issue-body.md" "$P"
good1 upstream-writes exec Bash "gh pr create --title t -F ~/.claude/sin-flow/work/shop/7/pr-body.md" "$P" agent_id=a1
good1 upstream-writes exec Bash "gh pr create --title t --body-file '$W/7/pr-body.md'" "$P" agent_id=a1
good1 upstream-writes exec Bash "gh pr create --title t --body-file=$W/7/pr-body.md" "$P" agent_id=a1
bad upstream-writes exec Bash "sin-flow-gh pr create --title t --body-file $W/7/leak-body.md" "$P" agent_id=a1
bad1 upstream-writes exec Bash "gh pr create --title t --body-file $W/7/pr-body.md --body 'see ~/.claude/x'" "$P" agent_id=a1
bad upstream-writes plan Bash "gh api -X PATCH repos/o/r/issues/comments/9 -F body=@$W/7/leak-body.md" "$P"
bad1 upstream-writes plan Bash "sin-flow-gh api -X PATCH repos/o/r/issues/comments/9 -F \"body=@$W/7/leak-body.md\"" "$P"
good upstream-writes plan Bash "gh api -X PATCH repos/o/r/issues/comments/9 -F body=@$W/7/issue-body.md" "$P"
good1 upstream-writes ingest Bash "gh issue comment 5 --body x" "$P"
good1 upstream-writes exec Bash "gh issue comment 5 --body x" "$P"
good1 upstream-writes plan Bash "$HD" "$P"

bad plan-git plan Bash "git reset --hard HEAD~1"
bad1 plan-git plan Bash "git worktree remove -f ../wt"
bad1 plan-git plan Bash "git worktree remove --force ../wt"
good plan-git plan Bash "git worktree remove ../wt"
good1 plan-git ingest Bash "git reset --hard HEAD~1"

bad plan-issue-body plan Bash "gh issue edit 5 --body-file mirror.md"
for c in "gh issue edit 5 --body x" "gh issue edit 5 -b x" "gh issue edit 5 -F m.md" "gh api --method PATCH repos/o/r/issues/5 -F body=@m.md" "sin-flow-gh api -X PATCH repos/o/r/issues/5 -F body=@m.md"; do bad1 plan-issue-body plan Bash "$c"; done
good plan-issue-body plan Bash "gh issue edit 5 --add-label x"
good1 plan-issue-body plan Bash "gh api -X PATCH repos/o/r/issues/comments/9 -F body=@m.md"
good1 plan-issue-body plan Bash "gh api -X PATCH repos/o/r/issues/5/comments/9 -F body=@m.md"
good1 plan-issue-body exec Bash "gh issue edit 5 --body x"

bad plan-close plan Bash "gh issue close 5"
bad1 plan-close plan Bash "gh api repos/o/r/issues/5 -f state=closed"
bad1 plan-close plan Bash "gh project item-edit --id x --field-id f --value Blocked"
good plan-close plan Bash "gh issue view 5"
good1 plan-close exec Bash "gh issue close 5"
good1 plan-close plan Bash "$HD"

bad learning-merge learning Bash "gh pr merge 5 --squash"
bad1 learning-merge learning Bash "sin-flow-automerge 5"
good learning-merge learning Bash "gh pr view 5"
good1 learning-merge exec Bash "gh pr merge 5"

bad learning-live-edit learning Edit "$plugin/skills/plan/SKILL.md"
bad1 learning-live-edit learning Write "$home/.claude/sin-flow/profiles/shop/guards.tsv"
bad1 learning-live-edit learning MultiEdit "$plugin/agents/shipper.md"
bad1 learning-live-edit learning Edit "$plugin/hooks/hooks.json"
bad1 learning-live-edit learning Write "$plugin/bin/sin-flow-gate"
good learning-live-edit learning Edit "$W/7/plan.md"
good1 learning-live-edit learning Edit "$plugin/skills/plan/SKILL.md" agent_id=a1
good1 learning-live-edit exec Edit "$plugin/hooks/hooks.json" agent_id=a1

bad learning-downstream learning Skill "sin-flow:plan"
bad1 learning-downstream learning Skill "sin-flow:exec"
bad1 learning-downstream learning Bash "sin-flow-handoff --cwd /w sin-flow:exec /seed.md"
good learning-downstream learning Skill "sin-flow:review"
good1 learning-downstream learning Bash "sin-flow-handoff --cwd /w sin-flow:review /seed.md"
good1 learning-downstream plan Skill "sin-flow:exec"

bad sync-main-board sync Artifact ""
bad1 sync-main-board sync Read "$home/board/classification.json"
bad1 sync-main-board sync Read "$home/board/board-triage.html"
bad1 sync-main-board sync Edit "$home/board/classification.json"
bad1 sync-main-board sync Write "$home/board/board-triage.html"
bad1 sync-main-board sync Bash "bash fetch-board.sh --all"
bad1 sync-main-board sync Bash "gh project list --owner o"
good sync-main-board sync Artifact "" agent_type=sin-flow:board
good1 sync-main-board sync Read "$home/board/digest.md"
good1 sync-main-board sync Read "$home/board/classification.json" agent_type=sin-flow:board
good1 sync-main-board sync Bash "bash fetch-board.sh --all" agent_type=sin-flow:board
good1 sync-main-board plan Artifact ""

bad sync-profile-write sync Write "$PR"
bad1 sync-profile-write sync Edit "$PR"
bad1 sync-profile-write sync MultiEdit "$PR"
for c in "echo x >> $PR" "echo x > $PR" "echo x | tee $PR" "cp /tmp/new.md $PR" "mv /tmp/new.md $PR" "sed -i s/a/b/ $PR"; do bad1 sync-profile-write sync Bash "$c" agent_type=sin-flow:board; done
good sync-profile-write sync Write "${PR%profile.md}notes.md"
good1 sync-profile-write sync Bash "cat $PR"
good1 sync-profile-write sync Bash "cp $PR /tmp/x"
good1 sync-profile-write plan Write "$PR"
good1 sync-profile-write plan Bash "echo x > $PR"

bad review-main-read review Read "$W/final-review/findings/F1.md"
bad1 review-main-read exec Read "$W/review/r1/diff.patch"
good review-main-read review Read "$W/final-review/verdict.md"
good1 review-main-read review Read "$W/final-review/findings/F1.md" agent_id=a1
good1 review-main-read plan Read "$W/final-review/findings/F1.md"

bad bin-by-name plan Bash "/opt/x/bin/sin-flow-gate run"
bad1 bin-by-name exec Bash "cd /w && /opt/x/bin/sin-flow-profile key" agent_id=a1
good bin-by-name plan Bash "sin-flow-gate run"
good1 bin-by-name plan Bash 'echo "/opt/x/bin/sin-flow-gate"'
good1 bin-by-name - Bash "/opt/x/bin/sin-flow-gate run"

hook_input() { jq -cn --arg t "$1" --arg v "$2" --arg c "$3" --arg tp "${4:-}" --arg sid "${5:-s1}" '{session_id: $sid, transcript_path: $tp, tool_name: $t, cwd: $c, tool_input: (if $t == "Bash" then {command: $v} else {file_path: $v} end)}'; }
stage_calls() {
  rm -f "$scratch/calls"
  printf '%s' "$1" | env HOME="$home" CLAUDE_PLUGIN_ROOT="$plugin2" STAGE_CALLS="$scratch/calls" bash "$plugin2/hooks/scripts/stage-guard.sh" > /dev/null
  if [ -f "$scratch/calls" ]; then wc -l < "$scratch/calls" | tr -d ' '; else echo 0; fi
}
expect_calls() {
  cases=$((cases + 1))
  [ "$(stage_calls "$2")" = "$1" ] || fail "flow_stage calls: want $1 for $2"
  echo "stage-calls $1: ok"
}

expect_calls 0 "$(hook_input Bash "gh pr view 5" "$product")"
expect_calls 0 "$(hook_input Bash "git status" "$plain")"
expect_calls 0 "$(hook_input Bash "git log --grep='git push' --oneline" "$plain")"
expect_calls 0 "$(hook_input Bash "gh issue edit 5 --add-label x" "$product")"
expect_calls 0 "$(hook_input Read "/tmp/x.md" "$plain")"
expect_calls 0 "$(hook_input Edit "$home/.claude/x.md" "$plain")"
expect_calls 0 "$(hook_input Edit "$scratch/bare/x.md" "$plain")"
expect_calls 1 "$(hook_input Bash "gh issue close 5" "$product")"
expect_calls 1 "$(hook_input Bash "gh issue edit 5 --body x" "$plain")"
expect_calls 1 "$(hook_input Edit "$plain/a.rb" "$plain")"

transcript="$scratch/t.jsonl"
printf '{"type":"user","message":{"content":"hello"}}\n' > "$transcript"
rm -f "$home/.claude/state/sessions/s2.flow-stage"
expect_calls 0 "$(hook_input Edit "$plain/a.rb" "$plain" "$transcript" s2)"
printf '%s\n' '{"type":"user","message":{"content":"<command-name>/sin-flow:exec</command-name><command-args>/p/7/plan.md</command-args>"}}' >> "$transcript"
expect_calls 1 "$(hook_input Edit "$plain/a.rb" "$plain" "$transcript" s2)"
out=$(hook_input Edit "$plain/a.rb" "$plain" "$transcript" s2 | env HOME="$home" CLAUDE_PLUGIN_ROOT="$plugin" bash "$plugin/hooks/scripts/stage-guard.sh")
cases=$((cases + 1))
jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$out" > /dev/null || fail "a transcript with a flow command: no deny"
echo "transcript scan: deny"

small() {
  local want=$1 lines=$2 max=$3 tool=${4:-Edit} old=${5:-1} all=${6:-false} text got=pass
  text=$(seq 1 "$lines")
  echo "exec 7 sin-flow:exec" > "$home/.claude/state/sessions/s1.flow-stage"
  out=$(jq -cn --arg p "$plain/app/a.rb" --arg o "$(seq 1 "$old")" --arg n "$text" --arg cwd "$plain" --arg t "$tool" --argjson all "$all" '{session_id: "s1", tool_name: $t, cwd: $cwd, tool_input: {file_path: $p, old_string: $o, new_string: $n, replace_all: $all}}' \
    | env HOME="$home" CLAUDE_PLUGIN_ROOT="$plugin" EDIT_LINES="$max" bash "$plugin/hooks/scripts/stage-guard.sh")
  [ -z "$out" ] || got=deny
  cases=$((cases + 1))
  [ "$got" = "$want" ] || fail "small edit: $lines lines, old $old, limit $max, $tool, all $all: want $want, got $got"
}
reason() {
  cases=$((cases + 1))
  case "$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$out")" in "$1"*) ;; *) fail "small edit reason: want [$1], got [$out]" ;; esac
}
small pass 11 10
small deny 12 10
reason 'The exec session changes only 10 lines or fewer itself, with one `Edit` and no `replace_all`.'
small deny 1 0
reason 'The exec session edits no repo file.'
small deny 1 10 Write
small deny 1 10 Edit 12
small deny 1 10 Edit 1 true

changed() {
  local want=$1 max=$2 old=$3 new=$4 got=pass
  out=$(jq -cn --arg p "$plain/app/a.rb" --arg o "$old" --arg n "$new" --arg cwd "$plain" '{session_id: "s1", tool_name: "Edit", cwd: $cwd, tool_input: {file_path: $p, old_string: $o, new_string: $n}}' \
    | env HOME="$home" CLAUDE_PLUGIN_ROOT="$plugin" EDIT_LINES="$max" bash "$plugin/hooks/scripts/stage-guard.sh")
  [ -z "$out" ] || got=deny
  cases=$((cases + 1))
  [ "$got" = "$want" ] || fail "changed lines, limit $max: want $want, got $got for [$old] to [$new]"
}
twelve=$(seq 1 12)
changed pass 1 "$twelve" "${twelve/7/seven}"
changed pass 1 "$twelve"$'\n' "${twelve/7/seven}"
changed pass 2 "$twelve" "${twelve/7/7$'\n'7b$'\n'7c}"
changed deny 1 "$twelve" "${twelve/7/7$'\n'7b$'\n'7c}"
changed deny 5 "$twelve" "$(sed '3s/$/x/; 8s/$/x/' <<<"$twelve")"
changed pass 6 "$twelve" "$(sed '3s/$/x/; 8s/$/x/' <<<"$twelve")"
changed pass 1 $'a\na\na' $'a\na'
changed deny 1 $'a\na\na' a
changed pass 1 "$twelve" "$(sed 12d <<<"$twelve")"
changed deny 2 "" $'1\n2\n3'
changed deny 0 "$twelve" "${twelve/7/seven}"

echo "ok: $cases runs"

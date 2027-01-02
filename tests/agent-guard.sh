#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/agent-guard-lib.sh"

bad reviewer-write reviewer Write "$(file_in /pkg/notes.md)"
bad reviewer-write sin-flow:reviewer Write "$(file_in "$repo/src/app.rb")"
bad reviewer-write reviewer Write "$(file_in /pkg/findings/code.txt)"
bad reviewer-write reviewer Write "$(file_in /pkg/context.txt)"
bad reviewer-write sin-flow:reviewer Write "$(file_in /pkg/verdict.md.bak)"
good reviewer-write reviewer Write "$(file_in /pkg/context.md)"
good reviewer-write sin-flow:reviewer Write "$(file_in /pkg/findings/code.md)"
good reviewer-write reviewer Write "$(file_in /pkg/verdict.md)"
good reviewer-write reviewer Write "$(file_in /pkg/settle.md)"
good reviewer-write reviewer Write "$(file_in /pkg/findings/verify.md)"
for dir in "$scratch/plain" /tmp/sin-flow-none /private/tmp/sin-flow-none "${TMPDIR:-/tmp}"; do good reviewer-write reviewer Write "$(file_in "$dir/probe.rb")"; done
good reviewer-write reviewer Write "$(file_in probe.rb)" "$scratch/plain"
bad reviewer-write reviewer Write "$(file_in "$scratch/plain/../repo/a.rb")"
bad reviewer-write reviewer Write "$(file_in /tmp/../etc/probe.rb)"
bad reviewer-write reviewer Write "$(file_in /tmpfoo/probe.rb)"
bad reviewer-write reviewer Write "$(file_in probe.rb)" "$repo"

bad board-writes board Bash "$(bash_in 'git commit -m x')"
bad board-writes sin-flow:board Bash "$(bash_in 'git -C /w push origin feat')"
bad board-writes board Bash "$(bash_in 'gh issue comment 5 --body hi')"
bad board-writes board Bash "$(bash_in 'gh issue edit 5 --title New')"
bad board-writes board Bash "$(bash_in "gh api graphql -f query='mutation { addComment(input: {}) { clientMutationId } }'")"
bad board-writes board Bash "$(bash_in 'gh issue close 5')"
bad board-writes board Bash "$(bash_in 'gh issue reopen 5')"
bad board-writes board Bash "$(bash_in 'gh issue edit 5 --body text')"
bad board-writes board Bash "$(bash_in 'gh issue edit 5 --body-file b.md')"
bad board-writes board Bash "$(bash_in 'gh issue edit 5 -b text')"
bad board-writes board Bash "$(bash_in "gh api graphql -f query='mutation { updateIssue(input: {}) { x } }'")"
bad board-writes board Bash "$(bash_in 'gh issue delete 5')"
bad board-writes board Bash "$(bash_in 'gh issue lock 5')"
bad board-writes board Bash "$(bash_in 'gh issue transfer 5 org/repo')"
bad board-writes board Bash "$(bash_in 'gh issue pin 5')"
bad board-writes board Bash "$(bash_in 'gh issue develop 5')"
bad board-writes board Bash "$(bash_in "gh api graphql -f query='mutation { closeIssue(input: {}) { x } }'")"
bad board-writes board Bash "$(bash_in "gh api graphql -f query='mutation { reopenIssue(input: {}) { x } }'")"
bad board-writes board Bash "$(bash_in "gh api graphql -f query='mutation { deleteIssue(input: {}) { x } }'")"
good board-writes board Bash "$(bash_in 'git status')"
good board-writes board Bash "$(bash_in 'gh issue edit 5 --add-assignee me')"
good board-writes board Bash "$(bash_in 'gh issue list --limit 5')"
good board-writes board Bash "$(bash_in "gh api graphql -f query='mutation { updateProjectV2ItemFieldValue(input: {}) { x } }'")"
good board-writes sin-flow:board Bash "$(bash_in 'gh issue view 5 --comments')"
good board-writes board Bash "$(bash_in 'gh issue edit 5 --add-label bug')"

bad board-artifact board Artifact "$(art_in "$scratch/board/page.html" https://x/y publish true)"
bad board-artifact board Artifact "$(art_in "$scratch/board/page.html" '' publish false)"
bad board-artifact sin-flow:board Artifact "$(art_in "$scratch/board/page.html" '' update false)"
bad board-artifact board Artifact "$(art_in "$scratch/fresh/page.html" '' publish true)"
bad board-artifact board Artifact "$(jq -cn --arg f "$scratch/board/page.html" '{file_path: $f}')"
good board-artifact board Artifact "$(art_in "$scratch/board/page.html" https://x/y publish false)"
good board-artifact board Artifact "$(art_in "$scratch/board/page.html" '' list false)"
good board-artifact board Artifact "$(art_in "$scratch/board/page.html" '' read false)"
good board-artifact board Artifact "$(art_in "$scratch/fresh/page.html" '' publish false)"
good board-artifact board Artifact "$(art_in "$scratch/none/page.html" '' publish false)"

bad board-logs board Write "$(file_in "$scratch/w/board/runs.log")"
bad board-logs board Edit "$(file_in "$scratch/w/board/board-triage.rules.html")"
bad board-logs board Bash "$(bash_in "echo x > $scratch/w/board/runs.log")"
bad board-logs board Bash "$(bash_in "cp rules.html $scratch/w/board/board-triage.rules.html")"
bad board-logs sin-flow:board Bash "$(bash_in "sed -i s/a/b/ $scratch/w/board/runs.log")"
bad board-logs board Bash "$(bash_in "echo x | tee $scratch/w/board/runs.log")"
bad board-logs board Bash "$(bash_in "mv tmp.log $scratch/w/board/runs.log")"
bad board-logs board Bash "$(bash_in "cp tmp.log $scratch/w/board/runs.log")"
bad board-logs board MultiEdit "$(file_in "$scratch/w/board/runs.log")"
bad board-logs board MultiEdit "$(file_in "$scratch/w/board/board-triage.rules.html")"
good board-logs board Bash "$(bash_in "echo x >> $scratch/w/board/runs.log")"
good board-logs board Bash "$(bash_in "cp -n rules.html $scratch/w/board/board-triage.rules.html")"
good board-logs board Write "$(file_in "$scratch/w2/board/board-triage.rules.html")"
good board-logs board Bash "$(bash_in "echo x | tee -a $scratch/w/board/runs.log")"
good board-logs board Bash "$(bash_in "cat $scratch/w/board/runs.log")"
good board-logs board Bash "$(bash_in "cp $scratch/w/board/runs.log backup.log")"

verify_ids reviewer-write board-writes board-artifact board-logs

for agent in other:board sin-flow:no-such-agent; do
  out=$(run_hook "$agent" Bash "$(bash_in 'git commit -m x')" "$repo")
  [ -z "$out" ] || fail "an agent that is not a flow agent was checked: $agent"
done
out=$(run_hook sin-flow:read-only-analyst Write "$(file_in /pkg/notes.md)" "$repo")
[ -z "$out" ] || fail "a Write of an agent with no write rule was checked"

timer='use Time::HiRes qw(time); open STDOUT, ">/dev/null"; $t = time; system("bash", $ARGV[0]); printf STDERR "%d\n", (time - $t) * 1000;'
empty=$(jq -cn --arg c "$repo" '{session_id: "s1", agent_type: "", tool_name: "Bash", cwd: $c, tool_input: {command: "git push origin main"}}')
for n in 1 2 3 4 5; do
  ms=$(printf '%s' "$empty" | HOME="$home" FLOW_HOME="$flow" CLAUDE_PLUGIN_ROOT="$plugin" perl -e "$timer" "$guard" 2>&1)
  echo "delay $n: $ms ms"
  [ "$ms" -lt 60 ] || fail "delay $n: $ms ms is not under 60 ms"
done

echo "ok"

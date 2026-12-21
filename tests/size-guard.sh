#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

plugin="$scratch/plugin"
repo="$scratch/repo"
elsewhere="$scratch/elsewhere"
mkdir -p "$plugin/hooks/scripts" "$plugin/bin" "$scratch/home" "$scratch/flow" "$elsewhere" "$scratch/nojq"
cp "$root/hooks/scripts/size-guard.sh" "$root/hooks/scripts/segments.sh" "$root/hooks/scripts/stage.sh" "$plugin/hooks/scripts/"
cat > "$plugin/bin/sin-flow-profile" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = key ]; then
  [ "$(basename "$(git rev-parse --show-toplevel 2>/dev/null)")" = repo ] || exit 1
  echo demo
  exit 0
fi
[ "$1" = demo ] && [ "$2" = get ] || exit 1
[ -z "${KEYS_NEED_REPO:-}" ] || [ "$(basename "$(git rev-parse --show-toplevel 2>/dev/null)")" = repo ] || exit 0
case "$3" in
  size.limit) [ -z "${SIZE_LIMIT:-}" ] || echo "$SIZE_LIMIT" ;;
  size.skip) [ -z "${SIZE_SKIP:-}" ] || echo "$SIZE_SKIP" ;;
esac
STUB
chmod +x "$plugin/bin/sin-flow-profile"
export SIZE_LIMIT=20000 SIZE_SKIP=""

fresh() {
  rm -rf "$repo"
  mkdir -p "$repo"
  git -C "$repo" init -q -b main
  echo base > "$repo/base.txt"
  git -C "$repo" add base.txt
  git -C "$repo" commit -q -m base
}

mkfile() {
  mkdir -p "$(dirname "$repo/$1")"
  head -c "$2" /dev/zero | tr '\0' a > "$repo/$1"
}

stage() { git -C "$repo" add -A; }

feed() {
  (cd "${FEED_DIR:-$repo}" && HOME="$scratch/home" FLOW_HOME="${FLOW_HOME_TEST:-$scratch/flow}" CLAUDE_PLUGIN_ROOT="$plugin" bash "$plugin/hooks/scripts/size-guard.sh")
}

run() {
  local cwd=$1 command=$2
  jq -cn --arg c "$cwd" --arg k "$command" \
    '{session_id: "s1", tool_name: "Bash", cwd: $c, tool_input: {command: $k}}' | feed
}

run_as() {
  local tool=$1 agent=$2
  jq -cn --arg c "$repo" --arg t "$tool" --arg a "$agent" \
    '{session_id: "s1", tool_name: $t, agent_type: $a, cwd: $c, tool_input: {command: "git commit -m x"}}' | feed
}

reason_of() { jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$1"; }

eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

lacks() {
  cases=$((cases + 1))
  case "$3" in *"$2"*) fail "$1: unwanted substring [$2] in [$3]" ;; esac
}

denied() {
  cases=$((cases + 1))
  jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$2" >/dev/null 2>&1 || fail "$1: no deny ($2)"
}

allowed() {
  cases=$((cases + 1))
  [ -z "$2" ] || fail "$1: want no output, got $2"
}

names() {
  cases=$((cases + 1))
  case "$3" in *"$2"*) ;; *) fail "$1: want substring [$2], got [$3]" ;; esac
}

fresh; mkfile big.md 25000; stage
allowed "no size.limit" "$(SIZE_LIMIT= run "$repo" 'git commit -m x')"

fresh; mkfile big.md 20001; stage
out=$(run "$repo" 'git commit -m x')
denied "a 20001-byte file" "$out"
reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$out")
names "reason names the path and size" "big.md: 20001 bytes" "$reason"
names "reason names the fix" "Split" "$reason"
names "reason header, one file" "File size check: 1 staged file is above 20000 bytes (about 5000 tokens). A model reads a smaller file better." "$reason"
names "reason splits the file" "Split each file into smaller files, each below 20000 bytes." "$reason"
names "reason routes a role that cannot edit" "If your role does not let you edit this file, return STATUS: blocked with this text." "$reason"
names "reason routes a file no agent writes" "If no agent writes this file (generated code, a lockfile, captured data), return STATUS: blocked and say so." "$reason"
names "reason names size.skip" "size.skip of the flow profile" "$reason"
reason=$(reason_of "$(SIZE_LIMIT=1000 run "$repo" 'git commit -m x')")
names "reason tokens follow the limit" "above 1000 bytes (about 250 tokens)" "$reason"

fresh; mkfile one.md 20001; mkfile two.md 32886; stage
reason=$(reason_of "$(run "$repo" 'git commit -m x')")
names "reason header, two files" "File size check: 2 staged files are above 20000 bytes (about 5000 tokens)." "$reason"
names "reason lists the first file" "- one.md: 20001 bytes" "$reason"
names "reason lists the second file" "- two.md: 32886 bytes" "$reason"

fresh; mkfile edge.md 20000; stage
allowed "a file of exactly the limit" "$(run "$repo" 'git commit -m x')"

fresh; mkfile big.md 20001; stage; git -C "$repo" commit -q -m old
mkfile big.md 20002; stage
denied "a changed file that was large in HEAD" "$(run "$repo" 'git commit -m x')"

fresh; head -c 25000 /dev/zero > "$repo/blob.dat"; stage
allowed "a binary file" "$(run "$repo" 'git commit -m x')"

fresh; echo x > "$repo/Gemfile.lock"; git -C "$repo" add Gemfile.lock; git -C "$repo" commit -q -m lock
mkfile sub/package-lock.json 25000; mkfile sub/yarn.lock 25000; stage
allowed "a lockfile by base name" "$(run "$repo" 'git commit -m x')"

fresh; mkfile drizzle/meta/0001_snapshot.json 25000; stage
allowed "a default glob with a slash" "$(run "$repo" 'git commit -m x')"

fresh; mkfile fixtures/a/b.data.json 25000; stage
denied "a data file with no size.skip" "$(run "$repo" 'git commit -m x')"
allowed "size.skip" "$(SIZE_SKIP='"fixtures/*.data.json"' run "$repo" 'git commit -m x')"

fresh; mkfile big.md 25000; stage
allowed "a limit that is no number" "$(SIZE_LIMIT=20k run "$repo" 'git commit -m x')"

denied "cd into the repo" "$(run "$elsewhere" "cd $repo && git commit -m x")"
denied "git -C the repo" "$(run "$elsewhere" "git -C $repo commit -m x")"
allowed "no repo at the cwd" "$(run "$elsewhere" 'git commit -m x')"
denied "a relative cd" "$(run "$scratch" 'cd repo && git commit -m x')"
denied "a relative git -C" "$(run "$scratch" 'git -C repo commit -m x')"
denied "a chain of two cd" "$(run "$scratch" 'cd elsewhere && cd ../repo && git commit -m x')"
denied "a chain of an absolute cd and a relative cd" "$(run "$elsewhere" "cd $scratch && cd repo && git commit -m x")"
allowed "a chain of two cd that leaves the repo" "$(run "$scratch" 'cd repo && cd ../elsewhere && git commit -m x')"
denied "git -C after an absolute cd" "$(run "$elsewhere" "cd $scratch && git -C repo commit -m x")"
denied "a double-quoted cd dir" "$(run "$elsewhere" "cd \"$repo\" && git commit -m x")"
denied "a single-quoted cd dir" "$(run "$elsewhere" "cd '$repo' && git commit -m x")"
denied "a double-quoted git -C dir" "$(run "$elsewhere" "git -C \"$repo\" commit -m x")"
denied "a single-quoted git -C dir" "$(run "$elsewhere" "git -C '$repo' commit -m x")"

fresh; mkfile big.md 100; stage; git -C "$repo" commit -q -m tracked
mkfile big.md 25000
denied "commit -a with a tracked change" "$(run "$repo" 'git commit -am x')"
denied "commit --all" "$(run "$repo" 'git commit --all -m x')"
allowed "commit with no -a and nothing staged" "$(run "$repo" 'git commit -m x')"
denied "a bare -a" "$(run "$repo" 'git commit -a -m x')"
allowed "-a after -m is the message" "$(run "$repo" 'git commit -m -a')"
allowed "-a after -F is not read" "$(run "$repo" 'git commit -F msg.txt -a')"

fresh; mkfile edge.md 100; stage; git -C "$repo" commit -q -m tracked
mkfile edge.md 20000
allowed "commit -a with a tracked change of exactly the limit" "$(run "$repo" 'git commit -am x')"
mkfile edge.md 20001
reason=$(reason_of "$(run "$repo" 'git commit -am x')")
names "commit -a with a tracked change above the limit" "edge.md: 20001 bytes" "$reason"

fresh; printf aaaaaaaaaa > "$repo/blob.dat"; stage; git -C "$repo" commit -q -m tracked
head -c 25000 /dev/zero > "$repo/blob.dat"
allowed "commit -a with a tracked binary change" "$(run "$repo" 'git commit -am x')"

fresh; mkfile big.md 100; stage; git -C "$repo" commit -q -m tracked
mkfile big.md 25000; stage; mkfile big.md 26000
reason=$(reason_of "$(run "$repo" 'git commit -am x')")
names "a file both staged and changed is named once, by the work tree size" "File size check: 1 staged file is above 20000 bytes" "$reason"
names "a file both staged and changed has the work tree size" "- big.md: 26000 bytes" "$reason"
lacks "a file both staged and changed has no second row" "25000" "$reason"

mkdir -p "$scratch/sp ace"
ln -sfn "$repo" "$scratch/home/repo"
ln -sfn "$repo" "$scratch/sp ace/repo"

fresh; mkfile big.md 25000; stage
denied "cd with a ~ dir" "$(run "$elsewhere" 'cd ~/repo && git commit -m x')"
denied "git -C with a ~ dir" "$(run "$elsewhere" 'git -C ~/repo commit -m x')"
allowed "git -C with a variable dir is skipped" "$(run "$repo" 'git -C "$WT" commit -m x')"
allowed "cd with a variable dir is skipped" "$(run "$repo" 'cd "$WT" && git commit -m x')"
allowed "cd with a variable dir skips the add and the commit" "$(run "$repo" 'cd $WT && git add big.md && git commit -m x')"
allowed "a relative cd after an unknown dir stays unknown" "$(run "$repo" "cd \$WT && cd ${repo#/} && git commit -m x")"
denied "a variable that holds a literal dir" "$(run "$elsewhere" "W=$repo; cd \$W && git add big.md && git commit -m x")"
denied "an exported variable that holds a literal dir" "$(run "$elsewhere" "export W=$repo; cd \$W && git commit -m x")"
denied "a braced variable in a cd dir" "$(run "$elsewhere" "W=$repo; cd \${W} && git commit -m x")"
denied "a quoted variable in a git -C dir" "$(run "$elsewhere" "W=$repo; git -C \"\$W\" commit -m x")"
denied "a variable in a longer dir" "$(run "$elsewhere" "S=$scratch; cd \$S/repo && git commit -m x")"
allowed "a variable that was never set" "$(run "$repo" 'cd $UNSET && git commit -m x')"
allowed "a variable that holds a space is unknown" "$(run "$elsewhere" "W=\"$scratch/sp ace\"; cd \$W/repo && git commit -m x")"
allowed "a variable that holds nothing is unknown" "$(run "$repo" 'W=; cd $W && git commit -m x')"
allowed "a variable that holds a command result is unknown" "$(run "$elsewhere" 'W=$(pwd); cd $W && git commit -m x')"
allowed "the last assignment of a variable wins" "$(run "$repo" "W=$repo; W=$elsewhere; cd \$W && git commit -m x")"
denied "a cd to a known dir after an unknown dir" "$(run "$elsewhere" "cd \$WT && cd $repo && git commit -m x")"
denied "git -C with a quoted dir that has a space" "$(run "$elsewhere" "git -C \"$scratch/sp ace/repo\" commit -m x")"
denied "cd with a quoted dir that has a space" "$(run "$elsewhere" "cd \"$scratch/sp ace/repo\" && git commit -m x")"
denied "git -c before commit" "$(run "$repo" 'git -c k=v commit -m x')"
denied "git -c then git -C" "$(run "$elsewhere" "git -c k=v -C $repo commit -m x")"
denied "an env word before git" "$(run "$repo" 'GIT_X=1 git commit -m x')"
denied "a cd in a subshell" "$(run "$elsewhere" "(cd $repo && git commit -m x)")"
denied "a cd in a subshell does not leave it" "$(run "$repo" "(cd $elsewhere && true) ; git commit -m x")"
denied "a lone cd in a subshell does not leave it" "$(run "$repo" "(cd $elsewhere) ; git commit -m x")"
denied "a commit in a subshell with no cd" "$(run "$repo" '(git commit -m x)')"

denied "size.limit is read in the commit dir for git -C" "$(FEED_DIR="$elsewhere" KEYS_NEED_REPO=1 run "$elsewhere" "git -C $repo commit -m x")"
denied "size.limit is read in the commit dir for cd" "$(FEED_DIR="$elsewhere" KEYS_NEED_REPO=1 run "$elsewhere" "cd $repo && git commit -m x")"
fresh; mkfile fixtures/a/b.data.json 25000; stage
allowed "size.skip is read in the commit dir" "$(FEED_DIR="$elsewhere" KEYS_NEED_REPO=1 SIZE_SKIP='"fixtures/*.data.json"' run "$elsewhere" "git -C $repo commit -m x")"

fresh; mkfile big.md 25000; stage
out=$(FLOW_HOME_TEST="$scratch/missing" run "$repo" 'git commit -m x' 2>"$scratch/missing.err")
denied "a deny when the flow folder does not exist" "$out"
eq "a deny when the flow folder does not exist prints nothing to stderr" "" "$(cat "$scratch/missing.err")"

fresh; mkfile big.md 100; mkfile other.md 100; stage; git -C "$repo" commit -q -m tracked
mkfile big.md 25000
denied "commit with a path of a changed file" "$(run "$repo" 'git commit -m x big.md')"
denied "commit -o with a path" "$(run "$repo" 'git commit -o big.md -m x')"
denied "commit --only with a path" "$(run "$repo" 'git commit --only big.md -m x')"
denied "commit with a path after --" "$(run "$repo" 'git commit -m x -- big.md')"
allowed "commit with a path of another file" "$(run "$repo" 'git commit -m x other.md')"
allowed "commit with a message that names the changed file" "$(run "$repo" 'git commit -m "update big.md"')"
allowed "-uall is a value, not -a" "$(run "$repo" 'git commit -uall -m x')"
allowed "-m with an attached message that holds an a" "$(run "$repo" 'git commit -mdata')"
denied "-a in a group before the message flag" "$(run "$repo" 'git commit -avm x')"
denied "git add -u before the commit" "$(run "$repo" 'git add -u && git commit -m x')"

fresh; mkfile big.md 25000
reason=$(reason_of "$(run "$repo" 'git add big.md && git commit -m x')")
names "git add of a new file before the commit" "- big.md: 25000 bytes" "$reason"
denied "git add -A before the commit" "$(run "$repo" 'git add -A && git commit -m x')"
denied "git add . before the commit" "$(run "$repo" 'git add . && git commit -m x')"
denied "git add with --pathspec-from-file before the commit" "$(run "$repo" 'git add --pathspec-from-file=- && git commit -m x')"
denied "git -C add before git -C commit" "$(run "$elsewhere" "git -C $repo add big.md && git -C $repo commit -m x")"
allowed "git add of another file before the commit" "$(run "$repo" 'git add base.txt && git commit -m x')"
allowed "git add after the commit" "$(run "$repo" 'git commit -m x && git add big.md')"
allowed "git add -u skips a new file" "$(run "$repo" 'git add -u && git commit -m x')"
fresh; mkfile sub/big.md 25000
denied "git add of a folder" "$(run "$repo" 'git add sub && git commit -m x')"
fresh; mkfile package-lock.json 25000
allowed "git add of a file that a default glob skips" "$(run "$repo" 'git add package-lock.json && git commit -m x')"
fresh; head -c 25000 /dev/zero > "$repo/blob.dat"
allowed "git add of a binary file" "$(run "$repo" 'git add blob.dat && git commit -m x')"

fresh; mkfile big.md 25000; mkfile a.rb 10; mkfile b_spec.rb 10
allowed "git add from a printf list skips a file that is not listed" "$(run "$repo" $'printf \'%s\\n\' a.rb b_spec.rb | git add --pathspec-from-file=-\ngit diff --cached --name-only | sin-flow-gate notes core && git commit -q -F $W/commit-msg.txt')"
denied "git add from a printf list measures a listed file" "$(run "$repo" $'printf \'%s\\n\' a.rb big.md | git add --pathspec-from-file=-\ngit commit -q -F $W/commit-msg.txt')"
allowed "git add from a printf list with a separate flag value" "$(run "$repo" $'printf \'%s\\n\' a.rb | git add --pathspec-from-file - && git commit -m x')"
denied "git add from a printf format that names a listed file" "$(run "$repo" $'printf \'big.md\\n\' | git add --pathspec-from-file=-\ngit commit -m x')"
allowed "git add from a printf format that names a file that is not big" "$(run "$repo" $'printf \'a.rb\\n\' | git add --pathspec-from-file=-\ngit commit -m x')"
allowed "git add from a printf format with two names" "$(run "$repo" $'printf \'a.rb\\nb_spec.rb\\n\' | git add --pathspec-from-file=-\ngit commit -m x')"
denied "git add from a printf format with another % keeps the scan of the work tree" "$(run "$repo" $'printf \'%s %s\\n\' a.rb b_spec.rb | git add --pathspec-from-file=-\ngit commit -m x')"
denied "git add --pathspec-file-nul keeps the scan of the work tree" "$(run "$repo" $'printf \'%s\\n\' a.rb | git add --pathspec-from-file=- --pathspec-file-nul && git commit -m x')"
printf 'a.rb\nb_spec.rb\n' > "$scratch/list-small.txt"
denied "a variable in a list file path is not expanded" "$(run "$repo" "S=$scratch; git add --pathspec-from-file=\$S/list-small.txt && git commit -m x")"
cp "$scratch/list-small.txt" "$repo/list-small.txt"
printf 'big.md\n' > "$repo/list-big.txt"
allowed "a relative list file is read in the add dir" "$(FEED_DIR="$elsewhere" run "$elsewhere" "git -C $repo add --pathspec-from-file=list-small.txt && git -C $repo commit -m x")"
denied "a relative list file that names a big file" "$(FEED_DIR="$elsewhere" run "$elsewhere" "git -C $repo add --pathspec-from-file=list-big.txt && git -C $repo commit -m x")"
printf 'a.rb\nbig.md\n' > "$scratch/list-big.txt"
allowed "git add from a list file skips a file that is not listed" "$(run "$repo" "git add --pathspec-from-file=$scratch/list-small.txt && git commit -m x")"
denied "git add from a list file measures a listed file" "$(run "$repo" "git add --pathspec-from-file=$scratch/list-big.txt && git commit -m x")"
denied "git add from a list file with a variable name keeps the scan of the work tree" "$(run "$repo" 'git add --pathspec-from-file=$W/f1.txt && git commit -m x')"
denied "git add from a list file that does not exist keeps the scan of the work tree" "$(run "$repo" "git add --pathspec-from-file=$scratch/none.txt && git commit -m x")"
denied "git add from stdin with no printf keeps the scan of the work tree" "$(run "$repo" 'cat list | git add --pathspec-from-file=- && git commit -m x')"
fresh; mkfile big.md 25000; stage; mkfile big.md 100
reason=$(reason_of "$(run "$repo" 'git add --pathspec-from-file=$W/f1.txt && git commit -m x')")
names "an unreadable list measures the staged version" "- big.md: 25000 bytes" "$reason"
fresh; mkfile big.md 25000; stage; mkfile big.md 26000
reason=$(reason_of "$(run "$repo" 'git add --pathspec-from-file=$W/f1.txt && git commit -m x')")
names "an unreadable list names a file once" "File size check: 1 staged file is above 20000 bytes" "$reason"
fresh; mkfile big.md 100; stage; git -C "$repo" commit -q -m tracked
mkfile big.md 25000; stage; mkfile big.md 100
allowed "a printf list measures the work tree version of a listed file" "$(run "$repo" $'printf \'%s\\n\' big.md | git add --pathspec-from-file=- && git commit -m x')"

fresh; mkfile big.md 25000
secret_err="$scratch/secret.err"
chmod 000 "$repo/big.md"
out=$(run "$repo" 'git add -A && git commit -m x' 2>"$secret_err")
chmod 644 "$repo/big.md"
allowed "an unreadable untracked file" "$out"
eq "an unreadable untracked file prints nothing to stderr" "" "$(cat "$secret_err")"
fresh; mkfile big.md 100; stage; git -C "$repo" commit -q -m tracked
mkfile big.md 25000; chmod 000 "$repo/big.md"
out=$(run "$repo" 'git commit -am x' 2>"$secret_err")
chmod 644 "$repo/big.md"
allowed "an unreadable tracked file" "$out"
eq "an unreadable tracked file prints nothing to stderr" "" "$(cat "$secret_err")"

fresh; mkfile big.md 100; stage; git -C "$repo" commit -q -m tracked
mkfile big.md 25000; stage; rm -f "$repo/big.md"
allowed "commit -a that deletes a file with a large staged version" "$(run "$repo" 'git commit -am x')"
reason=$(reason_of "$(run "$repo" 'git commit -m x')")
names "a plain commit measures the staged version of a deleted file" "- big.md: 25000 bytes" "$reason"

fresh; echo hi > "$repo/small.txt"; ln -s small.txt "$repo/link"; stage; git -C "$repo" commit -q -m tracked
mkfile huge.md 25000; ln -sf huge.md "$repo/link"
allowed "commit -a with a changed symlink whose target is large" "$(run "$repo" 'git commit -am x')"

for glob_file in pnpm-lock.yaml a.generated.ts a.min.js a.min.css a.snap db/schema.rb pkg/drizzle/meta/x.json vendor/x.js dist/app.js; do
  fresh; mkfile "$glob_file" 25000; stage
  allowed "default skip $glob_file" "$(run "$repo" 'git commit -m x')"
done

fresh; mkfile big.md 25000; stage; mkfile big.md 100
reason=$(reason_of "$(run "$repo" 'git commit -m x')")
names "a plain commit measures the staged version" "- big.md: 25000 bytes" "$reason"

fresh; mkfile big.md 25000; stage
allowed "a heredoc body that holds git commit" "$(run "$repo" $'cat <<\'EOF\'\ngit commit -m x\nEOF')"
denied "a heredoc commit message" "$(run "$repo" $'git commit -F - <<\'EOF\'\nmessage\nEOF')"
denied "a cd line in a heredoc body does not move the commit" "$(run "$repo" "cat <<'EOF'"$'\n'"cd $elsewhere"$'\n'"EOF"$'\n''git commit -m x')"

allowed "git status" "$(run "$repo" 'git status')"
fresh
allowed "a commit with nothing staged" "$(run "$repo" 'git commit -m x')"
mkfile big.md 25000; stage; git -C "$repo" commit -q -m big
git -C "$repo" rm -q big.md
allowed "a staged deletion of a large file" "$(run "$repo" 'git commit -m x')"

fresh; mkfile "dir/my file.md" 20001; stage
out=$(run "$repo" 'git commit -m x')
denied "a path with a space" "$out"
names "a path with a space is named" "dir/my file.md: 20001 bytes" "$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$out")"

fresh; special=$'dir/caf\xc3\xa9 "q".md'; mkfile "$special" 20001; stage
out=$(run "$repo" 'git commit -m x')
denied "a non-ASCII path with a quote" "$out"
names "a non-ASCII path with a quote is named" "$special: 20001 bytes" "$(reason_of "$out")"

fresh; mkfile big.md 20001; stage
rm -f "$scratch/flow/hook-log.tsv"
run "$repo" 'git commit -m x' >/dev/null
eq "hook log header" $'time\tsid\tstage\trule\tmode\tagent_type\ttool\tdetail' "$(sed -n 1p "$scratch/flow/hook-log.tsv")"
IFS=$'\t' read -r time sid stage_cell rule mode agent tool detail <<<"$(sed -n 2p "$scratch/flow/hook-log.tsv")"
cases=$((cases + 1))
[[ $time =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || fail "hook log time: got [$time]"
eq "hook log sid" s1 "$sid"
eq "hook log stage with no stage cache" - "$stage_cell"
eq "hook log rule" size "$rule"
eq "hook log mode" block "$mode"
eq "hook log agent_type with none" - "$agent"
eq "hook log tool" Bash "$tool"
eq "hook log detail" big.md "$detail"

mkfile two.md 20001; stage
mkdir -p "$scratch/home/.claude/state/sessions"
echo "exec 7 sin-flow:exec" > "$scratch/home/.claude/state/sessions/s1.flow-stage"
run_as Bash sin-flow:shipper >/dev/null
rm -f "$scratch/home/.claude/state/sessions/s1.flow-stage"
IFS=$'\t' read -r time sid stage_cell rule mode agent tool detail <<<"$(sed -n 3p "$scratch/flow/hook-log.tsv")"
eq "hook log stage from the stage cache" exec "$stage_cell"
eq "hook log agent_type" sin-flow:shipper "$agent"
eq "hook log detail joins the paths" "big.md, two.md" "$detail"
eq "hook log has one row for each deny" 3 "$(wc -l < "$scratch/flow/hook-log.tsv" | tr -d ' ')"

allowed "a tool that is not Bash" "$(run_as Edit "")"
denied "an empty size.skip denies a file that no glob skips" "$(SIZE_SKIP= run_as Bash "")"

fresh; mkfile big.md 25000; stage
nojq_err="$scratch/nojq.err"
nojq_out=$(jq -cn --arg c "$repo" '{session_id: "s1", tool_name: "Bash", cwd: $c, tool_input: {command: "git commit -m x"}}' \
  | env PATH="$scratch/nojq" CLAUDE_PLUGIN_ROOT="$plugin" "$(command -v bash)" "$plugin/hooks/scripts/size-guard.sh" 2>"$nojq_err")
allowed "jq is not on PATH" "$nojq_out"
eq "jq is not on PATH: no command runs and nothing is printed to stderr" "" "$(cat "$nojq_err")"

hooks_json="$root/hooks/hooks.json"
cases=$((cases + 1))
jq -e '
  (.hooks.PreToolUse | map(.hooks[0].command)) as $c
  | ($c | map(test("/rule-guard.sh")) | index(true)) as $r
  | ($c | map(test("/size-guard.sh")) | index(true)) as $s
  | $s != null and $s == $r + 1
    and .hooks.PreToolUse[$s].matcher == "Bash"
    and .hooks.PreToolUse[$s].hooks[0].type == "command"
    and .hooks.PreToolUse[$s].hooks[0].timeout == 15
    and .hooks.PreToolUse[$s].hooks[0].command == "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/size-guard.sh\""' "$hooks_json" >/dev/null || fail "hooks.json: the size-guard item is not right after rule-guard with matcher Bash and timeout 15"

echo "ok: $cases cases"

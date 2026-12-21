#!/usr/bin/env bash

source "$(dirname "${BASH_SOURCE[0]}")/size-guard-lib.sh"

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

echo "ok: $cases cases"

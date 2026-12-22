#!/usr/bin/env bash

source "$(dirname "${BASH_SOURCE[0]}")/size-guard-lib.sh"

fresh; mkfile big.md 25000; stage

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

echo "ok: $cases cases"

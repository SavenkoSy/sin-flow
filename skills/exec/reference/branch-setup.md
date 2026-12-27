# Exec Setup step 4: base, branch, packages

- Base = the header's `base:`, else the profile's (`repo.base` or `## Inferred`). A plan that depends on an
  unmerged branch starts from that branch, and the PR is a draft against it; otherwise from a fresh
  `origin/<base>`. Go on with a base that is not ready.
- This session already in a clean checkout on the header's `branch:` → work in place. A clean checkout whose
  branch is merged into the base → `git switch -c <branch:> origin/<base>` there, no new worktree. The header's
  `worktree:` exists and this session is not in it → the § Hand-off command with `--cwd <that path>`, end the turn.
  This checkout busy (dirty tree, another branch, another session) → `sin-flow-worktree --repo <this checkout>
  --name <id> --branch <branch:> --base <base>`, then § Hand-off with `--cwd <its path:>`, end the turn.
  The live plugin checkout (`${CLAUDE_PLUGIN_ROOT}` points to it) is this case also when it is clean.
  No `branch:` → `sin-flow:shipper` names it on its first `local` / `commit`. Work on the feature branch.
- `git diff --name-only <old HEAD> HEAD` lists a lockfile → its folder needs the CI install step. A folder with a
  `package.json` that a gate enters needs it too when it has no `node_modules`, or a symlink to another checkout's
  (`find . -maxdepth 2 -name node_modules -type l`). Before the first dispatch, run the step yourself, with no gate
  and no `sin-flow:shipper`: one plain Bash call in each folder, `[rm <link> && ]cd <its folder> && <the CI install
  step>`. A hook denies it →
  link the main checkout's `node_modules` when its lockfile is the same (`cmp`) and its `.bin` exists; otherwise
  ledger `Ruling: packages missing — <folder>`, go on, and name the install command in the final message.
- The checkout is on a branch → run `sin-flow-worktree --repo <repo.path> --name <id> --branch <that branch> --base <base>`.
  It copies each file of `repo.local_files` that this checkout lacks, and prints `state: resume` and one `copied:` line
  for each file. Do not copy one by hand. Ledger `Base: <ref> (<why>)` and `Copied: <names>`.
- Look for the same work of another person, one call: `sin-flow-gh pr list --state open --limit 100 --json
  number,author,title,files --jq '.[] | "\(.number) \(.author.login) \(.title) \([.files[].path] | join(" "))"' >
  <workspace>/open-prs.txt`, then `grep` it for the files of the plan. A PR already does a unit → drop that unit, and name
  the PR in the final message. The call fails → go on.

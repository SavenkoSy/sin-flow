# Apply: from the proposed copies to the live files

## What `make-apply.sh` builds

`scripts/make-apply.sh D [<worktree>]` reads every `D/*/proposed/plugin/`, `D/*/proposed/user/` and `D/*/proposed/home/` tree
and writes `D/apply/`. The plugin root is the worktree when the call names one. It is `${CLAUDE_PLUGIN_ROOT}` without it.
When the plugin root is the live checkout, `apply-plugin.sh` refuses with exit 6 and changes nothing.

- `targets.tsv` with the columns `layer root path target sha256 proposed stages`. `target` is the real path below
  one root: the resolved plugin root, `~/.claude/sin-flow` or `~`. `sha256` is the live file that the proposed copy started from, read from
  `D/*/proposed/base.tsv` (`shasum -a 256`), or `absent` for a new file. A file with no record there gets the sha of
  the live file at build time. A copy equal to the live file gets no row.
- `proposed/`, the final copy of each target, and `patches.diff`.
- `apply-user.sh` for the `user` and `profile` layers, `apply-plugin.sh` for the `plugin` layer, and
  `apply-author.sh` for the `home` tree (layer `author`).

When two stages propose to the same file, the script merges the two copies against the base that `base.tsv` records.
On the first build it keeps a copy of that base in `D/base/<root>/<path>`, and every later build merges against that copy.
So a build after an apply gives the same merge. When the live file is not the recorded base and `D/base/` holds no copy
of it, the script stops and names the file. When the two copies change the same lines, it stops and names the file.
In both cases the main thread writes the merged copy to `D/merged/proposed/<root>/<path>` and runs the script again.
That copy wins, in each tree. The script also reads `D/merged/<root>/<path>`. A merged file with no stage copy of the
same path is not used, and the script names it.
With a worktree, when the record of a merged `plugin` copy differs from the worktree file, the script stops and names
the file. Make the merged copy again from that file, record its sha in `D/merged/proposed/base.tsv`, and run
`make-apply.sh` again.

Each apply script does these steps:
1. It checks the live sha of each target against `targets.tsv`. When one differs, another session edited the file.
   The script stops and changes nothing. Rebase the copy onto the live file, record the new base sha in `base.tsv`, and run `make-apply.sh` again.
   With a worktree, compare the sha of the worktree file with the record. When it is different, rebase the copy onto
   the worktree file and record its sha. The live checkout can be behind `origin/<base>`.
   A new file (sha `absent`) that exists live with other text is the one exception. The script names it on one line,
   does not apply it, and applies the other targets.
2. It copies each target to `LD/backups/<date>/<path below its root>` first. A backup from an earlier apply of that
   day stays. Then it copies the proposed file with `cp -p` to `<target>.new` and moves it over the target with `mv`,
   so that a script that runs at that moment keeps its old text. It checks the target with `cmp`. When a backup copy,
   a rollback copy or the file copy fails, it restores every target and stops with exit 4, before the next target.
3. `apply-plugin.sh` only: it runs `bash scripts/check-layers.sh` in the checkout. A failure restores every target
   and stops.

## After the user approves

1. The ledger quotes the user line verbatim with its HH:MM. An apply script runs only after that line exists in the
   transcript.
2. Make a partial approval, or a scope change in the user's line, in the copies under `D/*/proposed/` first. Then
   run `make-apply.sh D` again.
3. Author mode with an approved `plugin` target, before the apply scripts:
   Make the worktree: `sin-flow-worktree --repo "${CLAUDE_PLUGIN_ROOT}" --name learning-<date> --branch <branch> --base <base>`.
   `<branch>` follows the branch convention of `sin-flow:shipper`. Run `make-apply.sh D <path>` with the path that it prints.
   Each later build of this run names that path too.
4. Run `bash <abs D>/apply/apply-user.sh`, then in author mode `apply-plugin.sh`, then `apply-author.sh`, once each.
   `apply-plugin.sh` writes to the worktree.
   After a script changed a live file, run `make-apply.sh` for that layer in the next run only.
   When the call is denied, give the user the line
   `! bash <abs D>/apply/apply-<layer>.sh`. Set each approved plugin option with `claude plugin configure`.
5. When the applied text differs from the proposed text, add a `⚠ CORRECTION` note to the proposal entry, with why.
6. Author mode, after the applies: ship the changes from the worktree as one PR
   through `sin-flow:shipper`: `local` (it commits on the convention branch), then `gate` on that commit, then `ship`. Use the profile that
   `sin-flow-profile key` resolves in the plugin checkout. The change is live after the PR merges and the live checkout
   has the new base. Tell the user to run `git -C <live checkout> pull --ff-only` and then `/reload-plugins`.
7. Before the PR goes into the chat report, review it from the worktree: `cd <worktree> &&
   "${CLAUDE_PLUGIN_ROOT}"/skills/review/reference/build-package.sh pr <PR> <abs D>/review-pkg`, then `pipeline.md` as written. Its
   `reproduces` rows go to one fix as a new commit through `sin-flow:shipper` `gate`, then `commit` mode. The report
   names the review file and the rows left as `possible`.
8. In user mode, append each flow-layer proposal to `LD/proposals-for-author.md`, by `proposals.md`.

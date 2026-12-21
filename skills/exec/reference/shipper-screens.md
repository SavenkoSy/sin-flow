# Screens: the screenshots in the PR body

1. Use the first 8 lines of `shots` whose file exists. No line left → skip the other steps. Remove a `## Screens`
   block that the body file already has. Add the last heading `## Screens` to the body file. Below it, each shot gets
   three lines: its caption in English, then `![<the same text>](<absolute path>)`, then an empty line. The 200-word
   limit counts only the text above this heading.
2. No PR yet: add `--attach '<absolute path>'` for each shot to `sin-flow-gh pr create`. `gh` uploads each file and puts its link
   in the place of the path.
3. The branch has an open PR: read its body with `sin-flow-gh pr view <url> --json body -q .body`. Remove the `## Screens`
   heading and, below it, only the caption lines, the image lines and the empty lines up to the first other line.
   Put the block of step 1 at the end and write the result to `<work_dir>/pr-body-screens.md`. Run
   `sin-flow-gh pr edit <url> --body-file <that file>` with one `--attach` flag for each shot. The new shots replace the old ones.
4. `gh` exits non-zero and prints the PR URL → an upload failed, and the PR is open. Go on with that PR. Read
   the body back. Remove each shot whose image line still has a local path. No shot left → remove the heading also.
   Save it with `sin-flow-gh pr edit <url> --body-file`. `NOTE: screens: <n> of <m> attached`. The run goes on.
5. `gh` exits non-zero and prints no PR URL → run the command one more time with no `--attach` flag and with the body
   without the `## Screens` block. `NOTE: screens: not attached`. The run goes on.

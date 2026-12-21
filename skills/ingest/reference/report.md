# Release gap and report block

## A release gap found on the way

When step 1 or 2 shows the fix already merged but the failing environment does not carry it —
Rollbar occurrences on a version older than the fix's merge, or `git branch -r --contains
<merge-sha>` missing the deployed branch — say so in the recommendation and name the release command
or skill the repo's `CLAUDE.md` names. **Leave the run to the user.** A release is the user's move; the verdict
here is still one of the exits, usually `answer`.

## Report block

```
source:    <issue URL | GH-N | permalink | Rollbar item | "words" | screenshot | epic N | N-M …>   (one value for each source)
profile:   <key>   repo: <slug>   base: <branch> @ <sha>
verdict:   plan | hotfix | data-fix | answer | investigation     (<one-line reason>, <date>)
evidence:  <path>  |  not measured — <reason>  |  skipped — <reason>
notes:     ~/.claude/sin-flow/work/<key>/<id>/ (<files written>)
ticket:    <id> (created | reused | local) [, <id> after <id> …]  |  none
worktree:  <path> (made | user's row reused)  |  n/a
hand-off:  <stage> tab opened: <name> (board: In progress | not moved) | command given | on <id>'s branch (same repo) | waits for the PR of <id> (other repo) | failed: exit <code>, command given, inbox #<n>  |  human: <who>  |  user posts  |  none
open:      <count> open decisions  |  RULING_NEEDED: measure before exec  |  release gap: <named>  |  nothing
```

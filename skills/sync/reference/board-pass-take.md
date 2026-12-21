# sin-flow:sync board pass — release mode, take mode and the TAKE DIGEST

# Release mode

Runs only when the dispatch prompt says `mode: release` with ticket numbers. For each ticket with a `claims` entry:
when `status=on`, move it back to the claim's `from` status (step 12 shape). When `assign=on` or `assign=own`, remove
the user and add back each login in the claim's `was`. Then delete the claim. Run step 13 and return the `BOARD` and
`NOTES` lines of the TAKE DIGEST, plus `RELEASED: <prefix><n>, …`. Append `<ISO date>	release	released=<n>` to
`runs.log`.

# Take mode

Runs only when the dispatch prompt names a batch. The batch is whatever `DATA` currently holds for
that name — all of it, unless the prompt lists the ticket numbers, then exactly those.

## 11. Record the claim, then assign only when `assign=on` or `assign=own`

With `assign=own`, first drop from the take every ticket whose assignees are not empty and do not include the user
(state.json `owner`). Write nothing for it, and put `held: <prefix><n> by <login>` in the TAKE DIGEST `NOTES` slot.
A ticket that has the user among its assignees stays in the take. It gets no assign write, so each teammate on it stays.

Then, in each mode, write `claims[<n>] = {"batch": "<batch name>", "at": "<today>", "from":
"<status>", "was": [<assignee logins>]}` into `state.json` for each ticket of the take. `from` and `was`
are the status and the assignees before the take. `sin-flow:plan` reads them for a no-code ticket.
Keep every other key of `state.json`. The claim puts the ticket in the `Claimed` group of the page (step 7, `board-pass-page.md`).

When `assign=off`, assign nobody and put `assign: not written (switch off)` in the TAKE DIGEST
`NOTES` slot. When `assign=on` or `assign=own`, assign every ticket in the batch to the user (state.json `owner`).
With `tracker.adapter`, run `<adapter> write assign <key> <n> <owner>`: each line it prints is a
removed assignee. Else:

```bash
gh issue edit <N> --repo <repo.slug> \
  --add-assignee <state.json owner> --remove-assignee <previous assignee>
```

**Remove the previous assignee** (omit only when the ticket was unassigned). Re-read the assignees
afterwards and list every teammate displaced, by name and ticket, in the digest.

## 12. Move them to `In progress`, only when `status=on`

When `status=off`, skip this step and put `status: not written (switch off)` in the TAKE DIGEST
`NOTES` slot. With `tracker.adapter`, run `<adapter> write status <key> <n> "In progress"` for each
ticket and not the mutation.

Aliased mutations, in chunks (shape under **Reference** in `board-pass.md`): `projectId` from `state.json`, the `Status` field id and its `In progress`
option id from `<board>/rules.md`. Item ids come from the issue-side query under **Reference**,
filtered on `scope.projectNumber`.

## 13. Republish and hand back

When `status=on`, the taken tickets are now `In progress` and have left the page's scope. When
`status=off`, they stay in scope in the `Claimed` group: keep their blocks in
`tickets.md`. Re-run the read of step 2 (`board-pass.md`), regenerate `DATA` (step 7, `board-pass-page.md`), update `#footer` and
`lastSync.ticketCount`, publish to the same URL. When `status=on`, drop the taken blocks from
`tickets.md`. Write and return the `TAKE DIGEST`, and append to `runs.log`:

```
<ISO date>	take	batch=<name>	taken=<n>	displaced=<n>	publish=<ok|failed>
```

Hand back the digest and end the pass. The caller runs `sin-flow:ingest` on the batch.

## TAKE DIGEST

```
BOARD: <resolved line, verbatim> · batch <name> · <n> tickets taken · published <ok | FAILED: reason>
WRITES: light=<on|off> assign=<on|off|own> status=<on|off> · group_by: <mode>
TAKEN: <prefix><n>, …
DISPLACED: <login> off <prefix><n> · … <or none>
NOTES: <or none>
```

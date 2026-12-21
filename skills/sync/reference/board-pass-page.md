# sin-flow:sync board pass — steps 6 to 9, the light, the page, the publish and the checks

## 6. Push the light to the board, only when `light=on`

When `light=off`, skip this step and put `light: not written (switch off)` in the digest's `NOTES`
slot. With `tracker.adapter`, run `<adapter> write light <key> <n> <green|yellow|red>` for each
item and not the mutation below. When a ticket of the read has no `light` key, write nothing for it
and put `light: <prefix><n> not in read` in `NOTES`: without the board's value, a write can remove
a teammate's change.

Aliased mutations, in chunks (shape under **Reference** in `board-pass.md`), before the page is regenerated: `projectId` =
`scope.projectId`, `fieldId` = `scope.lightFieldId`, `singleSelectOptionId` =
`scope.lightOptionIds[<light>]`. Every classified item leaves this step with a colour. Parked items
get no write — deliberate, and the digest says so.

## 7. Rewrite the page

Regenerate from the sources: `DATA` = board fields (`fetch-board.sh`) + judgment
(`classification.json`). **One row per line**, so a diff reads per ticket. Refresh `#footer` (scope
sentence + sync date). Everything else computes itself from `DATA`. Every batch card renders, empty
or not — `renderBatchGrid` walks `BATCH_ORDER`, not the data. Keep every batch card.

**The group of each row.** Each `DATA` row gets `b`, its group, from `group_by`:

| `group_by` | `b` |
|---|---|
| `rules` | `classification.json` `b`, as before |
| `epic` | `e`, else `No epic` |
| `milestone` | `m` |
| `priority` | the resolved priority, without a `(inferred)` mark, else `No priority` |
| `label` | the first entry of `l` in sorted order, else `No label` |
| `field:<name>` | `g`, else `No <name>` |

In each mode, a ticket whose `m` is in `skip_milestones` gets `b: <its milestone>`. A ticket with a
`claims` entry gets `b: "Claimed"`, and that rule wins.

Inside each group, sort the `DATA` rows by resolved priority `High`, `Medium`, `Low`, then empty,
then by `n`. A `(inferred)` mark sorts with its level.

**The furniture for the groups.** The page reads `BATCH_META[d.b].name`, so each `b` value needs a
`BATCH_META` entry. An entry has `key`, `accent` (a CSS variable), `name` and `action`. A generated
entry:

- `key`: the group name in lower case, each run of non-alphanumeric characters as `-`;
- `accent`: `var(--b-fe)` when the page defines `--b-fe`, else `#55606E`;
- `name`: the group name;
- `action`: `""`.

When `group_by` is not `rules`:

1. Before the first write of `BATCH_ORDER`, copy the page to `<board>/board-triage.rules.html`,
   once.
2. Write `BATCH_ORDER` again: the group names sorted A to Z, each `No …` group at the end, then the
   `skip_milestones` groups, and
   `Claimed` last.
3. Write `BATCH_META` again: one generated entry for each group, in the shape of the current
   entries, with no prose.

When `group_by` is `rules`: if `<board>/board-triage.rules.html` exists and the page holds generated
groups, copy `BATCH_ORDER` and `BATCH_META` back from that file. Add `Claimed` to `BATCH_ORDER` (last)
and a generated `Claimed` entry to `BATCH_META` only when one row has `b: "Claimed"`.

## 8. Publish to the same URL

```
Artifact(file_path: "<board>/board-triage.html", url: "<state.json artifactUrl>",
         description: "<one line>")
```

Always pass the recorded `url` as it is, whatever an `Artifact(action: "list")` result shows:
the list can show the same page under a different address. A result with a different address is a success. Only a
refusal of the publish call itself is `FAILED: <refusal text>`.

A refusal saying *"this session hasn't viewed the latest version"* fires on most first publishes and
usually means nothing: `Artifact(action: "read", url: …)`, confirm the live page is just the
previous sync, publish again.

An empty `artifactUrl`: publish once **without** `url`, passing `favicon` and `artifactTitle` from
`state.json`, then write the returned URL into `artifactUrl` before anything else.

## 9. Verify

Re-run the read of step 2 (`board-pass.md`) and, only when `light=on`, confirm **zero divergences** against
`classification.json`, ignoring the parked tickets. Anything still divergent is a failed write or a
mid-sync edit — restore it the way step 6 does and put it in `NOTES`.

Check the shape of `<board>/tickets.md`: the line after each `### ` line starts with `Problem:`.
`awk '/^### /{h=1;next} h{if($0 !~ /^Problem:/) bad++; h=0} END{exit bad>0}' <board>/tickets.md`
exits 0. A non-zero exit: write the file again in the step 4 shape (`board-pass-briefs.md`), one block after the other, and run
the check again.

Then check the blocks against the board. `grep -c '^### ' <board>/tickets.md` equals
`jq length "$SCRATCH/board-fresh.json"`. `jq -r '.[] | "Problem: \(.t)"' "$SCRATCH/board-fresh.json" | grep -cxFf -
<board>/tickets.md` prints 0, so no `Problem:` line is only the ticket title. A failure: re-fetch the tickets
with a missing block or a title-only `Problem:` line, write those blocks again, and run both checks again.

Update `lastSync` in `state.json` (`at`, `by`, `ticketCount`).

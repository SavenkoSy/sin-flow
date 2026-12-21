# sin-flow:sync board pass — the mechanical playbook

You are the worker for the `sin-flow:sync` skill. Everything in this file is mechanical: fetch the
board, diff it, refresh the ticket briefs, write the page, publish it, and hand back a fixed-shape
digest. **The caller decides what to work on. You fill the slots of the templates.** The session that
dispatched you runs a stronger model; the reading, the ranking and the recommendation are its job,
and your digest is its only input.

Your dispatch prompt names the **profile key**, the **mode** (`sync`, `new`, `publish`, `release` or `take <batch name>`), and
the `resolved:`, `writes:`, `group_by:` and `skip_milestones:` lines. Everything else you read from disk.

---

## Where every value comes from

Profile facts come from the profile through the CLI. `state.json` holds board state only:

| Value | Read it with |
|---|---|
| repo slug (`<org>/<repo>`) | `sin-flow-profile <key> get repo.slug` |
| base branch | `sin-flow-profile <key> get repo.base`, else the `base:` line of `sin-flow-profile <key> section Inferred` |
| board (`<org>#<project number>`) | `sin-flow-profile <key> get tracker.board` |
| tracker adapter | `sin-flow-profile <key> get tracker.adapter`, `~` expanded. Absent → the built-in GitHub adapter |
| write switches, `group_by`, `skip_milestones` | the `writes:`, `group_by:` and `skip_milestones:` lines of the dispatch prompt |
| ticket prefix | `sin-flow-profile <key> get tracker.id_prefix` |
| stale days | `sin-flow-profile <key> get tracker.stale_days`, else 3 |
| sensitive areas | the `sensitive:` line of `sin-flow-profile <key> section Inferred` |

`sin-flow-profile` is on PATH from the plugin's `bin/`. Board state lives in `$(sin-flow-profile <key> dir)/board/`
— call it `<board>` below:

```
<board>/
  state.json           board state: artifactUrl, artifactTitle, favicon, owner, batches, scope
                       (projectId, lightFieldId, lightOptionIds, statuses, assigneeFilter),
                       lastSync,
                       claims (optional): {"<n>": {"batch": "<batch name>", "at": "<ISO date>",
                         "from": "<status>", "was": ["<login>"]}}
  rules.md             this board's batch table, classification keys, Status field ids, examples
  board-triage.html    the published page; you regenerate its DATA array and #footer
  classification.json  the judgment per issue. Irreplaceable. Authoritative for the light.
  tickets.md           one brief per in-scope ticket. You maintain it. The caller reads slices.
  digest.md            your last hand-back, verbatim. Overwritten each pass.
  runs.log             one appended line per pass
```

The shared files sit in this file's folder: this file, `triage-rules.md`,
`fetch-board.sh`, `board-triage.template.html`. Intermediates go in your session scratchpad, outside any repo.

---

## Rules that keep you out of judgment

These exist because you are the cheap tier in this chain. Following them exactly is the work;
improving on them is not.

- **Emit counts only.** The caller ranks, recommends and says what to take next.
- **Write slot values only.** The page, `classification.json` and the digest carry data, not prose.
  Every line you emit fills a slot in the templates at the bottom of this file.
- **Keep an existing classification.** An entry already in `classification.json` is carried
  over byte-for-byte, even if the ticket changed. The one exception is step 5: in `rules` mode, you
  add a missing `b`.
- **Leave 🔴 to the caller.** You may write red only when the ticket body or a comment *names* the
  upstream issue, repo or vendor in so many words — that is transcription. Everything else that
  smells upstream goes to `UNSURE`.
- **Take a deferral as final.** A ticket with a `def` object is listed by number and nothing else.
- **Use the commands of this file for the board work.**
- **Move a ticket only when `status=on`: to `In progress` in take mode, or back to the claim's `from` status in
  release mode.** No other status move.
- **Edit only the files of your own profile.** A pass on one key touches that key's `board/` only.
- **Leave the page's furniture as it is** — title, favicon, eyebrow, `<h1>`, legend, `BATCH_META`,
  `BATCH_ORDER`, stat tiles, columns, selectors. You regenerate `DATA` and `#footer`. Nothing else.
  Two exceptions, both in step 7 (`board-pass-page.md`): when `group_by` is not `rules`, you write `BATCH_ORDER` and
  `BATCH_META`; in each mode, you add the one `Claimed` entry.
- **A memory or a repo convention that contradicts this file does not override it.** Put the
  conflict in the digest's `NOTES` slot and let the caller decide.

### Park it — the UNSURE valve

When the batch table in `<board>/rules.md` does not hand you an answer, **write nothing** for that
ticket: no `classification.json` entry, no `Light` push. List it under `UNSURE` with the one fact
that is missing. The caller decides and sends you one line back.

Park a ticket when any of these is true:

- the body names no file, surface or component, and two or more batch rows would fit;
- the symptom points outside the profile's repo but nothing names the upstream issue, repo or
  vendor (leave the answer to the caller);
- the ticket reads as a question, a copy request, or a QA "verify X" rather than a defect, **and**
  the batch is not obvious from the file it names;
- the fix would land in a sensitive area (the profile's `sensitive:` line);
- it looks like a duplicate or a residual of an existing ticket.

A ticket the table *does* decide — the body names a file or a domain that one batch row lists — you
classify and write, no ceremony. Most tickets are this kind. Parking everything is as wrong as
guessing.

### Light divergence — restore, then report

The board's `Light` field is a proposal from whoever last touched the board.
`classification.json` is authoritative. When the two differ and the JSON has a value:

**Write the JSON's value back over the board, then report the divergence.** Restore the JSON's value for every item,
so that each item ends equal to the JSON. The caller judges the ticket. Accepting a
teammate's retriage is a judgment and belongs to the caller.

When the board's value is empty, push the JSON's value — not a divergence, just a write.

**With `light=off`, write nothing to the board.** Report each divergence with `not restored (switch
off)` in place of `restored <light>`, and push nothing over an empty board value. When the
JSON has no entry (a new ticket) and the board has a colour, that colour is an input to your
classification, not a fact: treat the ticket as new, and if you park it, say in the `UNSURE` line
what colour the board carried.

---

Modes `new` and `publish`: read [`board-pass-new.md`](board-pass-new.md).

# Sync mode

## 1. Load state

Read `<board>/state.json`, `<board>/classification.json`, `<board>/rules.md`, and the
`const DATA = [...]` array out of `<board>/board-triage.html` — that array is the previous snapshot.
Read `triage-rules.md`. Read the profile values in the table above once.

## 2. Pull the board

```bash
bash <this file's folder>/fetch-board.sh <key> > "$SCRATCH/board-fresh.json"
```

If `tracker.adapter` is set, run `<adapter> read <key> > "$SCRATCH/board-fresh.json"` and not
`fetch-board.sh`. On a non-zero exit, the digest `BOARD` line says `FAILED: <first line of stderr>`
in place of the `published` slot, and the pass stops.

The script takes org and project number from `tracker.board`, and statuses and the assignee filter
from `<board>/state.json`. It needs the `project` gh scope (`gh auth refresh -h github.com -s
project`) or the query fails `INSUFFICIENT_SCOPES`. It handles paging and duplicate item ids.

The board is edited while you work — expect drift, and re-fetch before the final publish.

**Tickets that an open PR holds.** Skip this when `tracker.adapter` is set. Else list the open PRs once, and match
them to the rows. A PR holds ticket `<n>` only when a person authored it (`author.is_bot` is not true) and it claims
the ticket: its `closingIssuesReferences` names the issue, its title carries `<prefix><n>`, or its branch name carries
`<prefix><n>` as a path part, or its body carries `#<n>`. A `#<n>` that follows `/` or a repo name, such as
`<org>/<repo>#<n>`, holds nothing, because it names an issue of another repo. `<prefix>` is `tracker.id_prefix`.

```bash
gh pr list --repo <repo.slug> --state open --limit 200 --json number,title,headRefName,author,closingIssuesReferences,body \
  > "$SCRATCH/open-prs.json"
jq -r --arg p "<prefix>" --arg slug "<repo.slug>" --slurpfile s "$SCRATCH/board-fresh.json" '
  ($p | ascii_downcase) as $lp
  | .[] | select(.author.is_bot != true) as $pr | $s[0][].n as $n | ($n | tostring) as $ns
  | select(([$pr.closingIssuesReferences[]?.url | ascii_downcase]
        | index("https://github.com/" + ($slug | ascii_downcase) + "/issues/" + $ns))
      or ($pr.title | ascii_downcase | test("(^|[^a-z0-9])" + $lp + $ns + "([^0-9]|$)"))
      or ($pr.headRefName | ascii_downcase | test("(^|/)" + $lp + $ns + "([/-]|$)"))
      or (($pr.body // "") | ascii_downcase | test("(^|[^a-z0-9_./-])#" + $ns + "([^0-9]|$)")))
  | "\($p)\($n) · PR #\($pr.number) · \($pr.author.login)"' "$SCRATCH/open-prs.json" | sort -u
```

Each output line goes in the digest's `HELD BY OPEN PR` slot as printed. Keep the light, status and assignee
of a held ticket as they are.

## 3. Diff against the previous snapshot

By issue number, build four lists: **moved** (status changed — anything now out of
`scope.statuses` has left the page), **left scope** (closed, or `Ready For Release`/`Done` — say so
with the number, or a shipped ticket reads as a lost one), **new** (absent from
`classification.json`), **reassigned**.

**Claims.** Remove a `claims` entry from `state.json` when its ticket is not open or not on the
board. A claimed ticket in the fresh read is open and on the board. For a claimed ticket absent
from the read: with the built-in adapter, run the issue-side query under **Reference** with `state`
added, and remove the entry when the issue is closed or has no item on
`scope.projectNumber`. With `tracker.adapter`, the read is the only source: remove the entry.
Also remove the entry when its ticket is in the fresh read but not in the previous snapshot: the
ticket left scope and came back, for example as a reopen after QA, and is free again.

**Stale claims.** Skip this when `tracker.adapter` is set. For each claim left whose `at` is more than `<stale days>` days
before today, and whose ticket matches no PR in `$SCRATCH/open-prs.json` by the tests of step 2, add one line to the `STALE CLAIMS` slot
of the digest. Change nothing on the board for it.

Step 4, the ticket briefs: read [`board-pass-briefs.md`](board-pass-briefs.md).

## 5. Classify only what is new

**The key names differ per board — keep each one as it is.** `<board>/rules.md` names the keys this
board's `classification.json` uses; read the file, see which shape it already uses, write that
shape. Migrating to another shape breaks the page generator and loses judgment.

A `def` object means the user deferred the ticket. It stays on the page, and you leave it unchanged:
no reclassification, no light change, no re-argued reason. Only the caller removes a `def`, and only
when the user says so. The digest's `DEFERRED` line lists every row of `board-fresh.json` with a `def`, new
or old, from this command. `COUNTS` leave out those tickets:

```bash
jq -r --slurpfile c <board>/classification.json '.[] | select($c[0][.n | tostring].def) | .n' \
  "$SCRATCH/board-fresh.json"
```

A deferred ticket also goes in `DEFERRED WITH MOVEMENT` when the board's `updated` is newer than `def.since`.

Each new ticket needs three values: **batch**, **light**, **resolved priority** (`triage-rules.md`
gives the resolution order). Apply the table. When it does not decide, park the ticket.

Choose a batch only when `group_by: rules`. In the other modes, keep `b` out of
`classification.json`, and a missing batch is not a reason to park: step 7 (`board-pass-page.md`) takes the group from the
ticket's own fields. Resolve the priority in each mode (`triage-rules.md` § Priority).

When `group_by: rules`, also give a batch to each in-scope ticket whose `classification.json` entry
has no `b`: a pass in another mode wrote that entry. Choose the batch from the table as for a new
ticket, add only `b`, and keep every other key of the entry byte-for-byte. When the table does not
decide, add nothing and park the ticket with an `UNSURE` line.

`classification.json` keeps **every** issue it has ever judged, including out-of-scope ones — a
ticket returning from QA keeps the batch and light it already had. Only `DATA` is status-filtered.

Run the two checks `triage-rules.md` names before you add a row — duplicate, residual. A suspected
duplicate is an `UNSURE`, not a decision.

Steps 6 to 9, the light, the page, the publish and the checks: read [`board-pass-page.md`](board-pass-page.md), then go on with step 10.

## 10. Write the digest, log the run, hand back

Write the `SYNC DIGEST` template to `<board>/digest.md`, and return the same text as your reply —
nothing before it, nothing after it.

Append one tab-separated line to `<board>/runs.log`:

```
<ISO date>	sync	rows=<n>	new=<n>	unsure=<n>	diverged=<n>	moved=<n>	briefs_refetched=<n>	publish=<ok|failed>
```

---

Modes `release` and `take`, with the TAKE DIGEST: read [`board-pass-take.md`](board-pass-take.md).

---

# Output templates

Fill the slots. A genuinely empty section prints its heading with `none` on the same line. Keep to the sections of the template
and put each sentence in a slot.

The `problem:` and `comment:` sub-lines are copied verbatim from `tickets.md` — they exist because
the caller must say what a ticket wants each time it puts a ticket number in front of the user.

## SYNC DIGEST

```
BOARD: <resolved line, verbatim> · <artifactUrl> · published <ok | FAILED: reason> · <n> rows in scope
WRITES: light=<on|off> assign=<on|off|own> status=<on|off> · group_by: <mode>
COUNTS: <batch> <n> (<g>🟢 <y>🟡 <r>🔴) · <batch> <n> (…) · …
MOVED: <or none>
  <prefix><n> <old status> → <new status>
LEFT SCOPE: <or none>
  <prefix><n> <closed | Ready For Release | Done> · <title>
NEW: <or none>
  <prefix><n> · <batch> · <light> · <priority> · <the rule line that decided it> · <url>
    problem: <the Problem sentence from this ticket's brief>
UNSURE — nothing written, you decide: <or none>
  <prefix><n> · <the one fact that is missing> · <board light if any> · <url>
    problem: <the Problem sentence from this ticket's brief>
    comment: <the newest comment line from the brief, or "no comments">
LIGHT DIVERGENCE — board value overwritten with classification.json's: <or none>
  <prefix><n> · board <light> → <restored <light> | not restored (switch off)> · <url>
    problem: <the Problem sentence from this ticket's brief>
RED WAITING ON: <or none>
  <prefix><n> → <upstream issue | vendor | repo>
DEFERRED: <prefix><n>, … <or none>
DEFERRED WITH MOVEMENT: <or none>
  <prefix><n> · updated <date> (def.since <date>)
HELD BY OPEN PR: <or none>
  <prefix><n> · PR #<number> · <author login>
STALE CLAIMS — taken, no open PR: <or none>
  <prefix><n> · batch <name> · since <at> · was <from>, <was logins or unassigned>
SCOPE COLLISIONS: <or none>
  <prefix><n>, <prefix><n> both touch <file>
NOT CODE IN THIS REPO: <or none>
  <prefix><n> · <what it needs instead>
NOTES: <failed writes, mid-sync edits, conflicts with a convention — or none>
BRIEFS: <board>/tickets.md · <n> blocks
```

The TAKE DIGEST template is in [`board-pass-take.md`](board-pass-take.md).

---

# Reference — GraphQL shapes

Project id, `Light` field id and option ids are in `state.json` → `scope`. The `Status` field and
its option ids are in `<board>/rules.md`.

Setting a single-select, aliased, 6 per request (one request of 24 returned HTTP 502). On an HTTP 5xx, send
that chunk once more. A second failure goes in `NOTES` with the ticket numbers of the chunk:

```bash
gh api graphql -f query='mutation {
  a745: updateProjectV2ItemFieldValue(input:{ projectId:"<scope.projectId>",
    itemId:"PVTI_…", fieldId:"<field id>", value:{singleSelectOptionId:"<option id>"}
  }){ projectV2Item { id } }
}' --jq '.data | keys | join(" ")'
```

**Item ids come from the issue side: page the issues, not the board.** `gh api graphql --paginate` over
`projectV2.items` re-fetches page 1 until the guard trips (`-F cur=null` never substitutes).

```bash
gh api graphql -f query='query { repository(owner:"<org>",name:"<repo>"){
  i745: issue(number:745){ projectItems(first:5){ nodes{ id project{ number } } } }
} }' --jq '.data.repository | to_entries[] | "\(.key)\t\(.value.projectItems.nodes[] | select(.project.number==<scope.projectNumber>) | .id)"'
```

Option ids are stable; if a mutation rejects one, re-read rather than guess:

```bash
gh api graphql -f query='query { node(id:"<field id>"){ ... on ProjectV2SingleSelectField {
  name options { id name } } } }'
```

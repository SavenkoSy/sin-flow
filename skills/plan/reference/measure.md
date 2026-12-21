# Plan Steps 4 and 5 — the measurement route, measure and reconcile

## Step 4 — The measurement route

The route is the profile's `measure.doc` and `sources.*`, its `extends` profile included. Nothing else.
If the `extends` profile has a different `measure.doc`, read that doc in full too. Read the doc **in full**
before the first probe and measure only the ways it prescribes; print only the names of a credential, a
connection string or an env file, and print a value that the doc marks private as `<private>`. Read
`reference/probe-traps.md` before writing any probe.

**Preflight: check.** Run `measure.preflight` (or each source's `preflight`) before
Step 3. Down and the source has `tunnel` → run the `tunnel` string verbatim as its own Bash call,
nothing chained to it, then the preflight again. Still down → one status line `<source> down —
measuring when it is up`, start `until <preflight> >/dev/null 2>&1; do sleep 15; done` with
`run_in_background`, and keep going with Steps 2–3 and the draft. If it fires before Step 6, measure. If not, every claim that needed it is
`not measured — <source> unavailable (<reason>)`, stays `inferred`, gets its bounded query written
as that unit's first exec step, and the header carries `RULING_NEEDED: measure before exec`.
A probe the auto-mode classifier denies is the same path, with the reason `classifier denied`: treat the
first denial as final and finish the step without the user; write its inbox row (Step 10) and go on
with code reads and `work/` notes.

**`measure.doc: none`** → every number is `not measured — no route`; claims stay `inferred`; numbers
come from a measurement only, and a volume claim comes from the data route of the doc.

**Data routes (SQL, HTTP API).** Read-only queries and requests run by you; no runner scripts, no
writes. Every probe's query or request, the numbers, and the filter set go verbatim into
`evidence/<unit>.md` and the unit's VERIFIED block. A number without its query and filter set does
not count. Dev data is not prod data: take each volume or coverage claim from the route of the doc.

**Measure the change's query too.** When the change touches a query, a list endpoint, a job or a loop
over rows: `EXPLAIN (ANALYZE, BUFFERS)` of the NEW query on the route (a write: plain `EXPLAIN`, or
`BEGIN … ROLLBACK` only when the doc allows it); paste query, top plan nodes, rows, timing and filter
set. A local or test DB does not count. If it shows the change needs an index (concurrent), a schema
change or work moved into a job, that is part of this unit and goes into its plan block.

**Browser route** (the measure doc names a browser harness). Copy `reference/harness-template.mjs`
to `work/<key>/<id>/verify-<id>.mjs` and run it there, set its env from the doc (`probe-traps.md` § Browser harness),
sign in **as the account the ticket names**, and write the `deploy` probe first. The script stays in the work folder.
The plan cites that path, and exec runs it from there to re-verify. A probe that mutates shared state captures a baseline
first and restores it last, printing both. One probe per ticket, named for it; keep the variants.

**Deploy state.** Before believing a reopen, establish what the environment is running by whatever
the doc offers; if it offers nothing, write that down instead of assuming.

## Step 5 — Measure and reconcile

Run the probes yourself. **The measurement wins over the agents.** An agent report is a hypothesis
with citations; the probe is the referee. When a probe contradicts an agent, send that agent the
trace with `SendMessage` and make it close the gap — "recommend ONE, say what each alternative
breaks" — that agent resolves it. When a probe contradicts the ticket, that is
the finding, written in the ticket's own terms.

**A matching or linking rule** (names, addresses, people, dedup) is measured on the whole set that it runs on, not
on a sample. Print its precision (linked pairs that are wrong) and its recall (true pairs that it misses, also under
another spelling), with ten examples of each, against the rate that the ticket or the user names. No route for the
whole set → write the bound, and the unit gets `builder: hard`.

**A probe that produced one sample and stopped has measured nothing** — treat a suspiciously clean
result as a broken probe until proven otherwise. ≥ 5 reps for anything intermittent, every rep
printed. The layer you measured is part of the claim: "the API returns X" is not "the page shows X".

**Seed evidence is reused, not redone.** Per `## Evidence` entry: run one of its queries, compare one
number. Agrees and the base has not moved past its files → cite it by path with the spot-check number.
Disagrees or the base moved → re-measure in full and say which line went stale. An entry missing
query, numbers, date or base SHA is a claim and is measured as today.

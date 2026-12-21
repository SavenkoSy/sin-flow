# Measure

The route is the profile's, its `extends` profile included, and nothing else: `measure.doc` (a path, or `none`),
`measure.preflight`, the `## Measure` section and each `sources.<name>` (`kind`, `env_file`, `var`, `purpose`,
`tunnel`, `preflight`). Pick the source by `purpose`/`kind`; read `measure.doc` for the commands and the
rules it binds (roles, `LIMIT`, forbidden columns, how to close a tunnel). If the `extends` profile has a different
`measure.doc`, read that doc too.

- **Preflight: check, then act.** Run `measure.preflight` or the source's `preflight` silently. On
  failure with `tunnel` set: run the `tunnel` string verbatim as its own Bash call, nothing chained to
  it, then the preflight again. Still down: one line to the user naming the missing piece (VPN, SSO),
  then wait. Name the missing piece as a fact, and run the tunnel yourself in a Bash call.
- **No route → no number.** `measure.doc: none`, or the source is down: write "not measured: <why>",
  every claim stays `inferred`, and the seed carries `RULING_NEEDED: measure before exec`.
- **A route you had to find is a profile line.** A command, env file, table schema or login step that the
  profile lacks or has wrong, and that you found or fixed: write the working form, dated, into the
  profile's `## Measure` section in the same turn. A route still broken: `broken <date>: <error>` there.

Rules that bind every number:

- **A rate needs at least five repetitions, each printed.** One run of a query is a sample.
- **Every number carries its filter set** — the `WHERE`, the date range, the account — beside it.
- **Measure on the fixture the report names.** The report said account `<id>` → measure that account.
- **Read the notes on the record first**: a "reactivate" that was a deliberate cancellation two days
  earlier is a business decision, not a defect.
- **A failing spec is a task in the plan.**

Write `work/<key>/<id>/evidence/YYYY-MM-DD_ingest-<slug>.md` (a query or raw output beside it: `YYYY-MM-DD_ingest-<slug>.<ext>`): date, environment, base SHA, the source link,
each query verbatim, each result with its filter set, the repetition table for any rate, one line
per number saying what it is measured on. `sin-flow:plan` spot-checks this file instead of re-measuring,
so a number without its query is worthless there. **Skip only when nothing numeric is claimed** —
and say so in the first message: "not measured" is honest; a silent skip is not.

# Key, profile and ids

## Key and profile

`key` is optional: without it the profile is resolved from `git remote get-url origin` of the main
checkout (the parent of `git rev-parse --path-format=absolute --git-common-dir`), so any worktree
maps to its repo. A GitHub issue or repo URL (or `owner/repo`) in the source decides the key — the profile whose `repo.slug` is that slug (`grep -lE "^repo\.slug:[[:space:]]*\"?<slug>\"?([[:space:]]|$)" ~/.claude/sin-flow/profiles/*/profile.md`, the same match `agents/shipper.md` uses for the profile key); none → setup's onboard with that URL (§ Onboard step 0) — only when the cwd's
repo has no profile, or the slug is neither its `repo.slug` nor in that profile's `consumers`; a consumer slug keeps the cwd's key. With several sources, the first source decides the key. A source in another repo with a profile becomes a unit of that repo (`exits.md` § Ticket map). When the cwd is in no repo with a profile and no key or URL was given, ask in one line which repo —
then use the answer. Read the profile once. Use `sin-flow-profile <key> fields` for the keys and
`sin-flow-profile <key> section <heading>` for the prose. Hand an agent only the section it needs.
Resolve the grid row `ingest-reader` once for the resolved key's checkout (`sin-flow-profile <key> get repo.path`, `~` expanded; none → the cwd): `sin-flow-profile model ingest-reader <checkout>`. It prints the model and the effort of each read-only dispatch. An effort of `-` means: pass no effort.

## Ids and the notes folder

Every run owns `~/.claude/sin-flow/work/<key>/<id>/` (`mkdir -p`). `<id>` is `gh-<N>` when issues are
the tracker, `<N-M>` or `epic-<N>` when `tracker.id: N-M`, `<slug>` when `tracker.kind: local` and
no id applies. When issues are the tracker, a unit that holds two or more issues is `batch-<M>`: `<M>` is one above the highest number in the
names of `work/<key>/batch-*` (`batch-1` when there is none). Its notes folder, branch and worktree take that id from
the start, and each ticket keeps its own id in `## Tickets`. With several units, each unit keeps its own folder, named by its own id. The first unit's id names only the spec and the run. Before the issue exists, `ingest-<slug>` stands in and is renamed to `gh-<N>` once it does. The
folder holds `plan.md`, `evidence/`, `reply.md`, `investigation.md`. Status of a unit without a remote tracker lives in `status:` at the head of its
`plan.md`, nowhere else.

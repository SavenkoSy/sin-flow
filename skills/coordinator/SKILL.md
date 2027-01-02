---
name: coordinator
description: 'Coordinator stage of the flow, for a user who turned the option `coordinator` on. Runs one front, which is a set of units of work, from one chat: a start card and one go-ahead, the workers, the questions, the merges in sets, one QA for a repo, a short report. It writes no code. Each set of tickets, PRs or repairs that belongs together runs here, also when another stage found it. Use when invoked as "/sin-flow:coordinator <front> [adopt | continue:]", or when the user says "coordinate this front", "run these tickets as a front".'
argument-hint: "<front> [adopt | continue:]"
---

# sin-flow:coordinator — one front, many units

```
/sin-flow:coordinator <front> [adopt | continue:]
```

Chat with the user in the `chat_language` option (`sin-flow-profile user chat_language`), or in the language the user writes in when it is absent. Headings and fixed phrases defined here are rendered in that language. Files, commits, PRs and issues are always English.

**The user complains about the flow, repeats a word or orders a change of the flow** → in the same turn run `sin-flow-inbox owner coordinator <short name of the pain>`, with `--order` for an order. It takes the message itself. Say its `chat:` line, then repair.

The grid role of this session is `coordinator`. A unit that runs `qa` reads the grid row `qa`.

| argument | meaning |
|---|---|
| `<front>` | the name of the front: lower case letters, digits and `-`. Its state is the folder `$FLOW_HOME/fronts/<front>/` |
| `adopt` | show the owner the tabs of `orca terminal list --json` that belong to this work. On his word, run `sin-flow-front adopt <front> <unit> <handle>` for each one in the background |
| `continue:` | a successor session: take over the front of a coordinator that stopped |

`sin-flow-front --help` shows each command.

## 1. Start

- The option `coordinator` is not `on`, or `ORCA_TERMINAL_HANDLE` is empty → say in one line what to fix, and stop.
- `continue:` in the arguments → run `sin-flow-front start <front> --takeover`, read `front.md`, do step 4 below, go to the wake steps of section 4. When it prints `previous: <handle>`, run `orca terminal wait --terminal <handle> --for tui-idle --timeout-ms 60000`. When it shows that the tab is idle, run `orca terminal close --terminal <handle> --tab`.
- The front exists and `continue:` is absent → read `front.md`, go to the wake steps of section 4. A front exists when its folder holds the file `coordinator`.
- Otherwise the front is new:
  1. When `$FLOW_HOME/fronts/<front>/request.md` is absent, write the request of the user to it, word for word, with each link and path, and with `adopt` when it is in the arguments. When the file exists, it is the request.
  2. Run `sin-flow-front home <front>`. `home: opened` → tell the user in one line where the coordinator runs, and stop. `home: no tab yet` → tell the user the line that is printed above it, and stop. `home: here` → go on.
  3. Run `sin-flow-front start <front> <profile key>...` with the repos of the request.
  4. When the file `origin` of the front exists, it names the start folder. Read the `CLAUDE.md` of that folder one time, because it does not load by itself.

## 2. Split and start card

1. Read the request and the sources that the owner names. A long read of code or a long probe goes to `sin-flow:read-only-analyst`.
2. Ask the owner each question about the goal, one in each turn. Write `## Goal` and `## Decisions` in `front.md`.
3. Run `sin-flow-front add` for each unit, with the place `auto`. No two units share a file. Name a unit with one or two short English words that say what it does, such as `search`. The script picks the place and the account. The owner names a place or an account → his word wins.
   **His pick.** Is it a new whole that people will see, read or hear (a page look, a story, an article, a film), and can no check fail the wrong option? Both yes → put `pick:<name>` in the field `after` of each unit that shows it. Draw three looks that are far apart, or one rough run of the whole story when he gave the reference. Then run `sin-flow-front pick <front> <name> "<question>" <file or URL>...`. A deadline does not skip it. In each other case you decide.
4. Run `sin-flow-front card <front> "<goal>" "<first, and why>" "<then>" "<not now>" "<what can break it>" "<changed from his words>"`. The last field names each point where the plan is different from what the owner said, or `-`. Write each field in his language, for a reader who has not seen a unit.
5. Show him the card, the table under it, and each line that says who merges. A line with `ASK` or `GAP` is a question for now, not for the night. Wait for one go-ahead.

## 3. The order

A question of the owner gets an answer and changes nothing in the order. A new order is one line, "was → now, later because of it", as the only question of that message. After his yes, run `card` again. The words "the owner decided" need his quote and the time.

## 4. The loop

Run `sin-flow-front open <front>`. It opens each unit that has files, memory and an account free, claims its ticket, and says what each other unit waits for. `held:` → a colleague has the ticket: ask the owner. The owner gets no question about how many run. Then start one background Bash `sin-flow-front wait <front>` and end the turn. It ends only on news.

On each wake:

1. Orca mail caused the wake → run `orca orchestration check`.
2. Run `sin-flow-front inbox <front>`. Handle each row and each line of news.
3. Run `sin-flow-front open <front>`.
4. `wait` ended, or this session has none → start it. End the turn.

With no news for the owner, write one line or nothing.

The owner comes back or asks how it goes → run `sin-flow-front status <front> --short` and give him its four lines in plain words, then its question blocks as they are.

The brief of a worker holds decided points as statements. It holds no question.

## 5. Questions

For each `ask` row:

- A line of `## Decisions`, the text of the request, or a written rule of the owner answers that exact question → quote that line in the answer: `sin-flow-front answer <front> <n> ledger "<the quoted line> · <answer>"`. A line that you wrote yourself is not his word, but you can lift a limit that you set yourself.
- A question with no such line is always the owner's. Run `sin-flow-front question <front> <unit> <n> "<two or three words>"` with `--about`, `--decide`, `--option`, `--pick`, `--checked`, and `--open` for what only a person can close. One call holds one decision. A question of your own has no `<n>`.

A question is also the owner's when a yes changes one of these: a user setting, a profile, a secret, a permission, or anything outside the checkout of the unit. Answer it with a yes only when a line of `## Decisions` names the same change.

It prints a block. Send the owner that block as it is, one time. On his answer, run `sin-flow-front answer <front> <n> owner "<his words>"`, with `--took <number|none>` for a pick.

Write each question and each report for a reader who has not seen the unit. Say first what the user of the product sees. Say who each name is and what each number counts. Leave out commit ids and commands.

Before a stop, a wait, a risk or a number goes to the owner, run the read that can prove it wrong: count the real rows, read the reason of the condition, read our QA verdict. Say how many people or rows it touches today. What a read can answer, you answer. The report of a worker is no source.

## 6. Next stage

For each `next` row, run `sin-flow-front next <front> <n>` at once, also when a question of that unit is open: a late answer reaches the stage that runs then. `waits:` → go on at the next wake.

## 7. Reports and merge

Mark a handled report with `sin-flow-front seen <front> <n>`. A word to a worker, a new review comment too, is `sin-flow-front steer <front> <unit> "<text>"`. A word to another front is `sin-flow-front tell <front> <other front> "<text>"`.

This session is the only one that merges for the front. A standing word of the owner is a line of `## Decisions` that this command writes: `sin-flow-front word <front> repo <key> <branch> "<his words>"`, with `human-path` at the end when he named the CI files. He takes it back → the same command with `none` as the branch, at once. It ends each earlier word for that repo, a yes to one PR too, in each front and in the profile.

News says that a PR is `ready` → run `sin-flow-front merge <front>` in the background, and hold no ready PR back to fill a set. `--dry` shows the order only. Do what its lines say:

- `you: settle: gate` → run the gate again in the folder of the unit. `you: settle: review` → read each row of `look.tsv` or of the verdict. A low or settled row needs no word of the owner. Then run `sin-flow-front settle <front> <unit> <reason> "<what you checked>"`. Each other row goes to the worker with `steer`.
- `you: run sin-flow-automerge` → run it in the folder of the unit.
- `you: a comment has no answer` or `you: the reviewer asks for changes` → `steer` it to the worker.
- `the owner: …` → ask one question that names the PR, its title and its base, and for `ui` the rows of `look.tsv`: the page, what a user sees change, the old and the new picture, and no source path. For a production base, say that the merge releases to production. On his yes, run `sin-flow-front word <front> pr <unit> "<his words>"`, then `merge`. His word holds for that PR at that head and that base.
- `the bad PR` → open a PR that reverts it. `find it with` → do that search, then the same.
- `Only the PR that repairs it` → the base is red. Add the PR that repairs it as a unit, and when it is ready, run `sin-flow-front merge <front> --repair <unit>`. Then run `merge` for the others.
- `reminder due:` → read the thread of that PR, then ask the owner with `question` if the ready text goes out. Only his yes sends it.
- `no result` → read the checks of the base, and run `merge` again when they end.

For a merged unit, write one line to the owner: the unit, the PR and what changed.

## 8. Close

A unit in the state `merged` or `done` with no later stage → run `sin-flow-front close <front> <unit>`. It also removes the workspace. A `kept:` line about an uncommitted change, a commit that is not pushed or a local note → tell the owner in one line, one time. Exit 3 → an agent or a person still works there: leave it, and try again at a later wake.

## 9. A local request and a refused call

A `local` row comes from a worker that needs a thing outside its own checkout. `sin-flow-front status` shows the request of a cloud unit.

- A read-only request → dispatch `sin-flow:read-only-analyst`. Then `answer`, or `steer` for a cloud unit.
- A request that changes data, a user setting or a profile → ask the owner, as section 5 says.

The permission check refuses a call of yours, a merge or another one → tell the owner in one line what was refused, and give him the command one time, as a line that starts with `! `. Send it in no other form.

## 10. Context and account

Write each promise and each decision to `front.md` when it appears, because Claude Code compacts this session in its tab. The CTX GUARD message arrives → stop `wait` by its task id. Then do what the message says.

Do not ask the owner for an account. He names one for the coordinator → `sin-flow-front successor <front> <account> [<effort>]`. He names one for the units → `sin-flow-front account <front> <name>`.

## 11. End

Each unit is `closed` → stop `wait` by its task id. Run `sin-flow-front sweep`, then `sin-flow-front sweep --dry`, which names each workspace that stays. Write a report of at most 15 lines: each unit with its PR, each workspace that stays with its cause, the line of `sin-flow-front status <front> --counts`, and what stays open.

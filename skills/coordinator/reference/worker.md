# A stage under a coordinator

This file applies when the brief of the session names a front and a unit.

## Condition

The brief names a front and a unit. The launch variables `FLOW_FRONT` and `FLOW_UNIT` hold the same two names.

## Agents

The agents that the stage skill names are part of the task. Dispatch them as the skill says, also when the general
text of the brief says to use no subagents. That text is about other workers.

## Questions

- Send each question that the stage has for the user with `sin-flow-front ask "<question> · options: <a> | <b> · pick: <one, why>"`. The answer comes as Orca mail.
- Ingest does not wait when `ingest_wait` is `pick`: write the pick under `## Open decisions` as `default: <option>` and run the exit in the same turn. It ends the turn and waits only when the answer changes the verdict, or when the next measurement needs it. Each other stage ends the turn.
- A point that the seed, the plan or `## Decisions` in `front.md` decides is not a question.
- A coordinator answer is a yes for a change outside your checkout only when it quotes a line of `## Decisions`. A change outside your checkout is a user setting, a profile, a secret, a permission or a file of another repo. The one exception is a measurement route that you found: write it into the profile as `skills/ingest/reference/measure.md` says.
- A fact that another unit needs, with no question → `sin-flow-front ask "<fact> · no answer needed"`. `orca orchestration send --type status` does not wake the coordinator.
- An early picture, a first frame or a rough run → `sin-flow-front report note "<what it is>: <absolute path>"` at once. The coordinator shows it to the user.
- An answer with no quoted line is no yes for such a change. Keep your checkout as it is. Send `sin-flow-front report blocked "<what you need, and who must say yes>"` and end the turn.

## Reports

- The final message of the stage keeps its shape. Send it with `sin-flow-front report done "<the message>"`.
- A stop that needs a person → `sin-flow-front report blocked "<why, and what unblocks it>"`.
- When exec stops because the base is not the profile base, send `report blocked` with that reason.
- The coordinator can send a later task to this tab. That task has its own task id and dispatch id. Pass both to its report: `sin-flow-front report done --task <id> --dispatch <id> "<the message>"`. The same two options work with `report blocked`.

## Next stage

Finish all other work of the stage first, the issue comments too, and write the final message to a file. The coordinator can close this tab as soon as it gets the hand-off. Then run the hand-off of the stage and the report in one Bash call:

`sin-flow-handoff <the arguments of the stage> && sin-flow-front report done "$(cat <file>)"`

The hand-off prints `handed:` and opens no tab. `report done` sends the one `worker_done` of the task. Send no other `worker_done`.

## Tabs

Open no tab and close no tab.

## Merge

The coordinator merges, in sets. Exec calls no merge, with each exit of `sin-flow-automerge`.

- Run `sin-flow-automerge` as today, one time for each head. It writes the line that the coordinator reads.
- The PR is green and has its review → `sin-flow-front report done "ready <PR url>"`. Add the output of the script when it exits 3. Put each check that only stage or a key can do into `## After the merge` of `progress.md`.
- Then stop. The coordinator can close this tab. It merges, runs the QA and removes the workspace. A new review comment comes as mail, or a new tab gets it.

## Compaction

The hook gives the unit and the front back. Read this file again.

## Cloud session

Run no `sin-flow-front` command. Follow `${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/cloud.md`. A thing that only the local machine can do is a `Plan <id>: blocked` line with the reason, as exec writes it today.

## Ask points of each stage

- **Plan.** No question. Exec asks each entry of `## Open UI questions`.
- **Exec.** Each entry of `## Open UI questions`, before the first wave. Build each unit that does not wait. End the turn only when each unit left waits. The merge is no `ask`, as § Merge says.
- **Review.** The post step. See `skills/review/SKILL.md`.
- **QA.** No question. Send only the final report.

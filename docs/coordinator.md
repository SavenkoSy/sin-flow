# Coordinator

The `coordinator` option turns on `/sin-flow:coordinator`. The `front_max_live` option (default 3) is the number of units of one front that run at one time.

The `close_finished` option (default `off`) closes the tab of a finished stage by itself. `sin-flow-handoff` writes each tab that it opens to `tabs.tsv` in the flow home. A `Stop` hook starts `sin-flow-front sweep` in the background, at most one time in 10 minutes for each front. It closes a tab whose PR is green, approved or in need of no review, and quiet for 5 minutes. After the merge it writes the ledger line and the QA row, and removes the workspace. A later comment, a conflict or a red check opens a new exec tab. A session of a front cleans only that front and the tabs that belong to no front. `sin-flow-front sweep --dry` shows what it would do, and `sweep/kept-*` in the flow home says why a tab stayed.

Before the start the coordinator shows a card of six lines: the goal, what comes first and why, what comes then, what waits, what can break it, and each point that differs from your words. While it runs, a line under its prompt shows what runs, what waits for you and what comes next. `sin-flow-statusline` prints it (`sin-flow-statusline --front` for your own status line script). The `front_words` option holds the words in your language.

A question to you is one block that `sin-flow-front question` makes: what you see and why it matters now, the decision, two or three options, the pick of the coordinator, what it checked and what nobody can check without you. The command refuses a part with a unit name, a code of its own, a PR with no title or a bare "not checked", and says what to repair. `sin-flow-front status <front> --short` and `inbox` print each open question in full. A `Stop` hook sends a coordinator back one time in a turn when its message has a code such as P-5. It does the same in a turn that news started, when the message ends in a question that has no row.

A pick is a question that you answer with your eyes: a new look, a story, a film. `sin-flow-front pick <front> <name> "<question>" <file or URL>...` refuses a file that does not exist. A unit with `pick:<name>` in its field `after` does not open before you take one. With the place `auto` it runs on this machine, where the file is. `answer --took none` keeps it waiting for the next drawing. In `questions.tsv` the cell `unit` of a pick is `pick:<name>`, and each file is a line `<number>. <absolute path or URL>` of the cell `text`, where `\n` stands for a new line. The cell `answer` starts with `took <number>` or `took none`.

When a unit opens in the stage ingest, plan or exec, its ticket goes to In progress and to you, as `tracker.write.status` and `tracker.write.assign` allow. A ticket of a colleague stays as it is, and the output says `held:`. A card in a later column stays there.

Each new tab takes the account that `sin-flow-account pick` names. `sin-flow-front account <front> <name>` sets one account for the units of a front. `sin-flow-front successor <front> [<account>] [<effort>]` moves the coordinator only, and it keeps the effort of its tab when you name none.

A coordinator merges only with your word. `coordinator.merge: <branch> "<your words>"` in a profile is a standing word for each front, and `sin-flow-front word` writes one for one front or one PR. Add `with human-path` after the branch when it includes CI files. `sin-flow-front merge <front> --dry` shows the order: a CI change first, then what shares no file, then the smaller of two that share one, each migration alone and last. `sin-flow-front rights <front>` shows who may merge where, and by which rule.

The profile key `merge.by` names the colleague who merges in a repo. An approved and green PR there waits for that person. After 2 hours the coordinator gets one line `reminder due:` with a ready text, and then one on each next working day. It sends the text only after your yes.

The `coordinator_home` option is one folder in which each coordinator tab opens, so all coordinators are under one project in the sidebar. Give an absolute path or a `~/` path, and add the folder to Orca as a project first. You can start a coordinator in any folder: it moves to a tab in the home and reads the `CLAUDE.md` of the folder where you started. When the option is empty, a new coordinator runs in the folder where you start it.

The profile keys `coordinator.label` and `coordinator.workspace` set the short title and the Orca workspace of such a tab.

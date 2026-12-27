# Coordinator

The `coordinator` option turns on `/sin-flow:coordinator`. The `front_max_live` option (default 3) is the number of units of one front that run at one time.

The `close_finished` option (default `off`) closes the tab of a finished stage by itself. `sin-flow-handoff` writes each tab that it opens to `tabs.tsv` in the flow home. A `Stop` hook starts `sin-flow-front sweep` in the background, at most one time in 10 minutes for each front. It closes a tab whose PR is green, approved or in need of no review, and quiet for 5 minutes. After the merge it writes the ledger line and the QA row, and removes the workspace. A later comment, a conflict or a red check opens a new exec tab. A session of a front cleans only that front and the tabs that belong to no front. `sin-flow-front sweep --dry` shows what it would do, and `sweep/kept-*` in the flow home says why a tab stayed.

Before the start the coordinator shows a card of six lines: the goal, what comes first and why, what comes then, what waits, what can break it, and each point that differs from your words. While it runs, a line under its prompt shows what runs, what waits for you and what comes next. `sin-flow-statusline` prints it (`sin-flow-statusline --front` for your own status line script). The `front_words` option holds the words in your language.

A coordinator merges only with your word. `coordinator.merge: <branch> "<your words>"` in a profile is a standing word for each front, and `sin-flow-front word` writes one for one front or one PR. Add `with human-path` after the branch when it includes CI files. `sin-flow-front merge <front> --dry` shows the order: a CI change first, then what shares no file, then the smaller of two that share one, each migration alone and last. `sin-flow-front rights <front>` shows who may merge where, and by which rule.

The `coordinator_home` option is one folder in which each coordinator tab opens, so all coordinators are under one project in the sidebar. Give an absolute path or a `~/` path, and add the folder to Orca as a project first. You can start a coordinator in any folder: it moves to a tab in the home and reads the `CLAUDE.md` of the folder where you started. When the option is empty, a new coordinator runs in the folder where you start it.

The profile keys `coordinator.label` and `coordinator.workspace` set the short title and the Orca workspace of such a tab.

# Visual check — when the profile sets `ui.visual_check: playwright`

Every change that renders something is checked in a real browser by an agent before it is handed over. The user
does not walk a UI checklist. This file is the one source.

## When

- Any plan unit with `UI surface: yes`, or a hotfix whose diff touches a path in the profile's `ui.surface_paths`.
  Once per plan, after the final-review fixes are committed, before the PR.
- Nothing rendered changed → no check; one ledger line `Visual check: skipped — no UI surface`. A small rendered
  change (one label, one value) is a change: it gets the check.

## What

The plan's `### UI checklist`, one check per item, each written as «URL → action → what must be there». The action
is what a user of the device does — tap, type into, paste then close the keyboard, scroll to the end, open a sheet,
edit a row that already exists — done in the page, not read off the DOM. With a phone device every changed surface
also gets `t.phone(page, '<name>')`, and once more with each sheet open as `t.phone(page, '<name>', true)` — that adds
the check that the page behind the sheet does not scroll. An item a browser
cannot see (a crawler's behaviour, a production-only header, a CDN rule) is a `SKIP` with its reason, so each item shows in the result. Add the one or two places the implementer was least sure of even if the checklist missed them.

How deep, by what the diff changed — the deepest kind present wins:

- copy, style or layout only → a screenshot of each changed screen beside the design reference (§ Every changed
  surface), and one line per difference;
- a new or changed control → each one used once, as the user would, and what it does after;
- a write (a form, an import, a setting) → done once on the test account the profile names, then read back on the page;
- a page that shows new or changed data → the page with real rows, each new value checked against its source.

## Every changed surface

Whatever the depth, each changed surface gets all of these:

- **The reference.** Compare each shot with the target the plan names (a prototype, the ticket's picture) and with
  the design reference: `ui.design_ref`, else the design system that the repo's `CLAUDE.md` or docs name. Also read
  the layout rules of the repo's `CLAUDE.md`. No reference found → the line `no design reference` reaches the user in
  the final message, and the page on the base is the only compare target.
- **Two widths.** Each surface 390 wide and 1280 wide, on each engine. The phone page is `ui.device`, with
  `viewport: { width: 390, height: 844 }` when that device has another width. The desktop page is
  `t.newPage({ viewport: { width: 1280, height: 800 }, isMobile: false, hasTouch: false })`.
- **Before and after.** The same server and data with the worktree at the base commit give the before shots:
  `git switch --detach <base sha>`, the shots, then `git switch <branch>`. A change to boot config needs a restart
  each time (§ How). The name of a before shot ends with `-before`, so it does not replace the after shot.
- **The same page.** Run `sin-flow-automerge look <workspace>`, with `--ui-surface` when a plan unit says
  `UI surface: yes`. When its line ends with `three passes`, only logic changed, and pictures can prove that the page is
  the same. Run `check.js` three times with `FLOW_UI_REPO=<checkout>`: two times at the base commit, with
  `FLOW_UI_PASS=before` and then `FLOW_UI_PASS=again`, and on the branch with `FLOW_UI_PASS=after`. Each shot name ends
  with its width, `-390` or `-1280`. The harness adds the other endings. Each `logic` file of `ui-files.tsv` needs a page
  that renders it: `t.shot(page, 'list-390', { shows: ['<path in the repo>'] })`. Name a file only when the imports of
  that page lead to it. A file with no page gives `ui`. Then run
  `node <this file's folder>/playwright/harness.js same <id>` in the workspace with the same environment. It writes
  `same-view.tsv` for the merge script. A later commit makes that file old, and the PR then waits for the user.
- **The longest real text.** Each card or row surface that the diff touches shows the record with the longest real
  name and the longest real title in the dev data, read through the route of the measure doc. The item names the
  record and the query that found it.
- **Card size.** For each touched card or row, at each width, before and after: the line count of each text line
  (its height divided by its computed `line-height`) and the card height in px. One line for each card:
  `CARDS: <surface> <component> <width> lines <before>→<after> height <before>→<after>px`. A taller card or one more
  line is a `FAIL`, unless a decision of the user in the plan asks for it.
- **No data, no shot.** A surface that cannot be shot (no dev rows, no route to it) is `VISUAL: blocked` with the
  surface and the reason. `VISUAL: blocked` is its only result.

## Where — the branch's code, before the merge

- Local first: the app from this worktree as the profile's `## Run` or the UI section of its `measure.doc` says. The
  local files exec linked in Setup 4 are already there; a missing secret is a setup fail: `VISUAL: blocked`, fixed from the profile as § After says.
- `ui.server` is the deployed base. Before the merge it shows the old code: a pass there is not a pass for this branch.
  Use it before the merge only for an item the diff cannot change (sign-in, a page outside the change).

## How

- The server: when `lsof -nP -iTCP:<port> -sTCP:LISTEN` shows none, start the app with
  `sin-flow-server run <workspace> app "<command>"` and `run_in_background`. The command is the one of the profile's
  `## Run` (or the repo README for a non-TTY shell). Start each stub server the same way, with its own name.
  A change to app boot config needs a restart: `sin-flow-server stop <workspace>`, then `run` again for each server.
- End the check with `sin-flow-server stop <workspace>`, also when the check failed. Keep the servers only when the user
  asked to look. The command stops each process of each server and looks at the processes again. A free port does not
  show that the server is dead. An `alive:` line → return it as a `FAIL:` line with its pids.
- The port is held by a server whose cwd (`lsof -a -p <pid> -d cwd -Fn`) is another worktree → another session
  runs its check. Leave it running, and start yours at once on the first free port of `<port>+10`,
  `<port>+20`, … (`lsof` prints nothing), with the same env, and use that port in every URL of this check.
- The script: `<workspace>/playwright/check.js`, outside the repo and out of every commit. Write it and run it in the work folder, which is outside this repo and every other repo. `playwright` and the sign-in come from the harness folder. It only holds the checks:

  ```js
  const { run } = require(`<this file's folder>/playwright/harness.js`);

  run('<id>', async (t) => {
    const page = await t.newPage({ as: '<role>' });
    await page.goto('/fresh');
    const chip = page.locator('[data-testid="genre-chip"]').first();
    t.check(await chip.getAttribute('rel') === 'nofollow', '/fresh chip has rel=nofollow');
    const stayed = await t.stayedInPlace(page, () => chip.click());
    t.check(stayed, 'chip tap is a client-side visit, not a reload');
    await t.shot(page, 'fresh-after-chip');
  });
  ```

  `t.newPage()` opens a page with no sign-in. `t.newPage({ as: '<role>' })` signs in as that role of `ui.roles` one
  time for each engine, and gives the page a fresh copy of that session. A check script gets each sign-in from `t.newPage({ as: '<role>' })`.
  Run it with the profile values in the environment: set `FLOW_PROFILE=<key>`, and the harness reads each variable
  below that is not set from the profile. A key that is absent → leave its variable unset.

  | profile key | variable | meaning |
  |---|---|---|
  | `ui.server` | `FLOW_UI_SERVER` | the origin that `page.goto('/<path>')` opens |
  | `ui.device` | `FLOW_UI_DEVICE` | a Playwright device name; absent → `iPhone 13` |
  | `ui.screenshots` | `FLOW_UI_SHOTS` | the screenshot folder |
  | `ui.env_file` | `FLOW_ENV_FILE` | the env file with the sign-in values; the harness loads it and never prints it |
  | `ui.signin` | `FLOW_UI_SIGNIN` | the sign-in page URL, on the host of `FLOW_UI_SERVER` |
  | `ui.signin_ready` | `FLOW_UI_SIGNIN_READY` | a JS expression that is true after the sign-in; absent → `true` |
  | `ui.roles` | `FLOW_UI_ROLES` | a JSON object: role → [email variable, password variable]; names only |
  | `ui.error_text` | `FLOW_UI_ERROR_TEXT` | a regex of the text on the app's error screens |
  | `ui.console_allow` | `FLOW_UI_CONSOLE_ALLOW` | a regex of console errors that do not fail a page |
  | `ui.sweep` | `FLOW_UI_SWEEP` | a JSON list of `"<path> <role>"` items for the route sweep; `-` = no sign-in |

  On a local server, `FLOW_UI_SERVER` and `FLOW_UI_SIGNIN` are the local URLs that the measure doc names.
  `FLOW_UI_EMAIL_LABEL` and `FLOW_UI_PASSWORD_LABEL` (defaults `Email` and `Password`) only when the measure doc names
  other labels. Then `node check.js`.
  (`FLOW_UI_SERVER_CHROMIUM` when the profile's `## Run` names a separate host for Chromium; `FLOW_UI_LOCALE` when it
  names a locale). `ui.screenshots` absent → `~/.claude/sin-flow/work/<key>/<id>/screens`. `playwright` is installed next to the harness (`npm ls playwright` in `reference/playwright/` exits non-zero → `npm ci` there first),
  the browsers in the Playwright browser cache; a launch that says a browser is missing → `npx playwright install
  chromium webkit` inside `reference/playwright/`.
- The harness runs every check on Chromium and WebKit, on the device viewport. Navigation waits for
  `domcontentloaded` — WebKit's `load` never fires on some pages.
- A page fails on its own errors. The sign-in flow and the pages it lands on are not checked. To check such a
  path, list it in `ui.sweep`. Each `console.error` is a `FAIL` line
  `<path>: console.error <text> @ <source>`, and each uncaught page error is a `FAIL` line `<path>: pageerror <message>`
  with no source, unless `ui.console_allow` matches the text after `<path>: `. A WebKit page error `… due to access
  control checks.` or `TypeError: Load failed` is a fetch that a navigation cancelled, and it does not fail the page. An engine whose script made no
  `t.check` call gets `FAIL no checks`. An allow entry goes into the profile only for an error that was measured on 5 or
  more loads of the same page, and the measure doc names its cause.
- A step that expects a status of 400 or more calls `t.expectStatus(page, <status>, '<part of the URL>')` before
  the request. The harness ignores a console line that the browser marks as Report Only, and it prints one `FAULT`
  line for each different browser line of a run.
- A link that leaves the app through a redirect on the app host (`/r/<partner>/…`): a route on the partner host does not
  stop the redirect. Route the app path, call `route.fetch({ maxRedirects: 0 })`, check its `Location` header and
  `route.fulfill` a local stub. The partner site gets no request.
- Real iOS Safari: for an item the plan marks `iOS simulator: yes` and for every copy, paste or on-screen-keyboard
  item — Playwright's WebKit skips exactly those, and a Chromium mock does not prove them. Drive the simulator through the `mobile` MCP tools when the profile's `## Run` names them; screenshots go to
  the same folder.
- Who: one `sin-flow:implementer` (grid role `visual`) writes and runs the script and returns
  `VISUAL: green | red`, the `RESULT` lines, one `FAIL:` line per failure (console errors, page errors and `no checks` included) and the `SHOTS` path. Before it returns, it
  opens each screenshot with Read and gives one `SHOT: <path> · <before | after> · <what the image shows>` line for it. When something
  covers or crops the checked element, it takes that shot again first. It also returns the `CARDS` lines. The
  orchestrator reads that block only.

## Judge

A different agent from the one that made the shots judges them. One `sin-flow:read-only-analyst` (grid role `adversarial`) gets the
shot paths, the `CARDS` lines, the design reference, the layout rules of the repo's `CLAUDE.md` and the plan's
decisions of the user. It does not get the diff or the script. It opens each shot with Read and returns
`JUDGE: green | red` and one `FAIL:` line for each finding: a difference from the reference, a taller card, a word
broken mid-word, a broken rule of the repo, a surface of the checklist with no shot.

## After

- Screenshots land in `<ui.screenshots>/<id>/` — the user looks and deletes them.
- Two kinds of not green. `VISUAL: blocked` is a setup fail — no secret, no sign-in, the server or its database down.
  `VISUAL: red` is a product fail. Blocked → one `Ruling:` that fixes the setup from the profile (the linked local files,
  the sign-in route of `measure.doc`), then the check once more.
- A `FAIL` of the check or of the judge is a fix round like a review finding: one implementer with every failure,
  then the check and the judge again, then gate + commit. Before the PR, not after. Still red → those items are «not checked», and the PR ships.
- Every `SKIP`, every «not checked» and a check still blocked reach the user in the final message, under what differs from the ticket,
  as «not checked before the merge — checked on `<ui.server>` after it»; the PR body does not carry it.
  Ledger `Visual check: <green | red | blocked | skipped — no UI surface>`.
- Ledger one line `visible: <page and what a user sees change>`, or `visible: none`. Use the words of a user. The merge
  question shows this line.
- Before the ship dispatch, one chat message to the user: the before and after shots of each changed surface at 390
  and at 1280, side by side, and the `CARDS` lines. A blocked surface is in it with its reason. The PR then opens
  without asking, and the user's reply on the shots is a fix round.
- The ship dispatch gets `shots`, made from the `SHOT:` lines of one engine (Chromium when it ran): the after shot of
  each changed surface at each width, then the before shots in the same order, 8 lines at most. Each line is
  `<absolute path> · <before | after>: <what the image shows>` in English. The shipper puts them in the PR body below
  `## Screens`. A fix round that ran the check again sends its new shots with the `commit` dispatch, and they replace
  the old ones. Upstream mode: no `shots`.

## After the merge

Once the deploy of the merge commit is live on `ui.after_merge` (absent → `ui.server`), dispatch one
`sin-flow:implementer` (grid role `visual`) for each job below whose condition holds, with `FLOW_UI_SERVER` set to
that URL. `FLOW_UI_SIGNIN` stays `ui.signin` only when its origin is the origin of that URL. With another origin, use the
sign-in URL that the measure doc names for that host, and when it names none, the job is `blocked`.

- Route sweep: the profile sets `ui.sweep`. It runs after every merge, also when the merged diff changed no rendered
  surface. The agent runs `FLOW_PROFILE=<key> node <this file's folder>/playwright/harness.js sweep <id>-sweep`, and writes no
  script. Each item gets these checks: the page opens (one retry after a `goto` error, then an
  HTTP status below 400), it stays on its path, and, when the profile sets `ui.error_text`, it shows none of that text. A console error fails it as
  § How says when both loads of the item show it, and one that a single load shows is a `SKIP` line. The agent returns `SWEEP: green | red | blocked`, the `RESULT` lines, one `FAIL:` line per failure and
  one `SHOT:` line for each item with a `FAIL` and a screenshot (an item that fails `signs in`, or fails `opens` after two
  `goto` errors, has none). No `ui.sweep` → no sweep. Ledger `Sweep: <green | red | blocked>`.
- Merge check: the merged diff changed a rendered surface, and the profile sets `ui.after_merge` or the ledger says
  `blocked`, `red` or has a `SKIP`. The same check as before the merge, through the profile's sign-in route. With `qa.check: on` the QA check does this job when its conditions hold a `ui` row. Otherwise this bullet runs.

A `FAIL` of either job → a fix PR at once, from a one-block plan that names each failing item, in this same workspace
in a new tab: the command of `skills/exec/reference/handoff.md` with `--cwd <this checkout>`. The new exec switches to the
plan's branch in place (Setup 4). Then one line to the user. `blocked` (every sign-in fails, a `signs in` FAIL that says `the email or the password variable is not set`, or the
host is down) →
one line to the user with the reason, and no fix PR. Green → one line to the user.

Then the user's close word («close», «done»): when the worktree is still there, `sin-flow-worktree --remove <its path>`
removes it as the `workspace` option made it and deletes the local branch. Drop the worktree DB only when the profile
names one. One line back.

A check before or after the merge that changes stage data (a name, a photo, a setting) reads the old value first
and writes it back through the app when the check ends. A value it cannot write back is a `FAIL:` line that names it.

## Pitfalls met so far

- A stream-response link is not a full client-side visit: a non-stream error response reloads the whole page. Check
  stream links separately from navigation links.
- A throttle or fuse counts per minute slot: start its trip right after a minute boundary and finish the checks
  inside the same minute.
- Sound: `t.newPage()` mutes each page. A check outside the harness (the iOS Simulator, `safaridriver`, a one-off
  script) mutes the track itself, or it skips the playback. Measure playback by the player state and the embed messages.

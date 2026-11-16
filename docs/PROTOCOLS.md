# Harbor — Protocols & Flows

Status: draft 2026-10-15. Formal behaviour of the app. Companion to `PRD.md` (what) and `ARCHITECTURE.md` (how it's built). Visual versions of everything here live on the Design canvas "Harbor Design Canvas".

Principle: **every number and badge on screen must be traceable to a source.** UI reads SQLite only; connectors write it.

## P1. First-run protocol
1. Grant folder access: scan root(s) (default `~/Projects`), `~/.claude/projects`, Obsidian vault + `App Ideas/`.
2. Auth: detect `gh auth token`; else ask for a read-only PAT (Keychain). Skippable (local-only mode works).
3. Discovery runs (P2). User sees a **Review screen**: proposed projects with name, kind, stage, paths, repo, vault note, session count. Per row: confirm / edit / merge with another / ignore.
4. First full sync, progress per source, then land on Overview. Target: < 5 min of manual work.

## P2. Discovery & mapping protocol
- Scan roots → each direct child dir = candidate project (`YYMMDD Name` → created date + name).
- Attach paths: nested sub-folders and git worktrees collapse to the parent project (worktree = `/.claude/worktrees/`, `/.worktrees/`, or same `git-common-dir`).
- Repos: `git remote get-url origin` per path → `owner/repo` (a project may have several).
- Claude sessions: map by record `cwd` (longest-prefix) → project; unmatched → **Unassigned** tray (adopt / ignore).
- Vault notes with `type: app-idea` → projects with no path (stages `idea`, `spec-drafted`→`spec`, `building`). A later folder with a matching name merges into it (by `related_build`, name, or wikilink); stage advances.
- Everything is a *suggestion* until confirmed; confirmed mappings are sticky and never silently re-guessed.

## P3. Sync protocol
| Source | Trigger | Method | Cost control |
|---|---|---|---|
| Local git | app focus, FSEvents on `.git` | `git status/log/rev-list` | free |
| Folders/docs | FSEvents + debounce 2 s | mtime + head parse | skip lists |
| Claude transcripts | FSEvents on `~/.claude/projects`, 60 s fallback | byte-offset tail parse | only new bytes |
| Obsidian | FSEvents on vault folder | frontmatter + head | skip iCloud placeholders |
| GitHub | app focus (debounced) + every 10 min | REST ETag probe → batched GraphQL for changed repos; slow sweep for CI/PR | 304s free; ≤ 20 repos per query |
Rules: one writer actor; connector errors show in Settings and as a dimmed "stale" chip on affected data, never as a blocking modal; offline = cached view with "as of" timestamps.

## P4. Open-loop lifecycle
`detected → open → (snoozed | dismissed | resolved)`.
- Types in v0.1: `unanswered_question`, `open_task`, `failing_ci`, `stale_pr`, `uncommitted_work` (local git), `todo_in_docs`. Off by default: question-phrase heuristic, `dropped_thread` (spike showed noise).
- Stable id = hash(type, origin) so reparsing never duplicates.
- Auto-resolve: user replied in session; tasks completed; PR merged/closed; CI green; changes committed. Superseded: a later session in the same `(cwd, branch)` exists.
- Ignore generic closers ("Anything else?", "Let me know if…").
- Window: show last 14 days by default; older collapsed under "Older".
- Actions: **Open origin** (jump to session / PR / file), **Snooze** (1 d / 1 w / until Monday), **Dismiss** (records `loop_feedback` so the rule learns), **Mark done**.
- Every loop shows its excerpt, age, and source.

## P5. Project Snapshot protocol (the detail screen's contract)
The snapshot is assembled from signals, never typed in. Sections and sources:

1. **Identity**: name, kind, stage, paths, repo(s), deploy URL, vault note, pinned manual status line.
2. **GitHub status**: default branch, ahead/behind (local), CI state (latest check run), open PRs (+ review state), open issues, latest release/tag, **total commit count** (`history.totalCount`), commits last 14/30 d, contributors; open branches with recent commits.
3. **Last commit**: message, author, time, files changed count, link. Plus the last 10 commits as a timeline.
4. **Functions / features inventory** ("what do we have"): v0.1 = extracted, not generated: headings and bullets under "Features/Scope/MVP" in README/CLAUDE.md/PRD, plus conventional-commit scopes (`feat(scope):`) from the last 90 days and top-level source folders/targets. Shown as a checklist with source links. v0.2 option (opt-in LLM): condensed feature summary, always labelled generated + sources.
5. **Pipeline (Now / Next / Previous)**: the answer to "what are we building, what's after, what was before":
   - **Now**: in-progress tasks from the latest session task list for this project; open non-default branch with commits in the last 7 d; open PR; items marked in-progress in `planning/`/sprint docs.
   - **Next** (ordered): remaining pending tasks (keeping their order, e.g. `S05-T01 → S05-T02`), unchecked items in `planning/`/`docs/`, GitHub issues with milestone/label `next`, unchecked items in the vault note.
   - **Previous**: last merged PRs, releases/tags, tasks completed (with completion time), newest first.
   - Each item carries its source and a confidence; empty columns show "no source found" rather than invented content.
6. **Open loops** (P4) for this project.
7. **Conversations**: last 5 Claude sessions (title, date, branch, state: answered / waiting on you / interrupted) with open-in-Claude.
8. **Docs**: README/CLAUDE.md/PRD/planning with mtime and open-checkbox counts.
9. **Gist**: 3–5 template lines built from the above; manual pinned line overrides; shows "generated at" and sources.
10. **Scores**: momentum, staleness, attention load, health, each clickable to its inputs (PRD §9).

## P6. Scene protocol (for every landscape view)
All 3D/2D views render the same **Scene JSON**, so views are swappable with no logic duplication:

```json
{ "projects": [{ "id","name","kind","stage",
    "momentum":0-1, "staleDays":int, "openLoops":int, "loopTypes":{"question":n,"task":n,"pr":n,"uncommitted":n},
    "openPRs":int, "ci":"passing|failing|none", "unpushed":bool, "health":0-1,
    "pinned":bool, "lastSignalAt":ts }],
  "groups": ["kind" → cluster key], "selected": id|null, "filters": {...} }
```
A **View** is a pure function `Scene → rendering` plus a **visual-encoding table** mapping the same fields to that metaphor. Contract every view must satisfy:
- every encoded state also exists as text/badge in the list view (accessibility);
- clicking an entity opens the same Project detail (P5);
- filters dim non-matching entities; "Focus oldest loop" works in every view;
- reduce-motion respected; ≥ 100 entities at 60 fps on base M-series.
Views planned: Archipelago (locked default), Town, Futuristic City, Metro Map. Adding a view = one new renderer + one encoding row; the user picks the default in Settings and can swap live from the toolbar.

## P7. Navigation & screens
Overview (board/list) · Landscape (view swapper) · Inbox · Project detail · Review/Adopt (first run, Unassigned) · Settings (roots, GitHub, privacy, refresh, default view) · menu-bar item (v0.3).
Global: ⌘K quick jump to project, ⌘1–4 switch screens, the "Waiting on you (N)" pill always visible.

## P8. Privacy protocol
Parse on-device; store excerpts ≤ 240 chars with secrets redacted; never persist tool outputs or file contents; no telemetry; tokens only in Keychain; any LLM call is opt-in with a "what will be sent" preview.

## P9. Error & empty states
Each connector has states `ok | syncing | stale | auth-needed | error(msg)`. A project with no repo shows a "Connect repo" prompt, not zeros. A project with no sessions shows "No Claude conversations yet". Never show a computed number without its source.

## P10. Growth and revenue protocol
Every project grows on two separate axes, so the user can tell "we are building a lot" from "it is making money".

**Code growth** (from GitHub, local git, Claude transcripts). Activity = commits30d + 3 x conversations30d; merged PRs and releases add "shipped" weight.
- Town: building floors and footprint (the village prototype levels). Port: container count. City: tower height. Archipelago: island size and trees.
- Container Port unit: 1 container = 1 commit while a project has 24 or fewer in 30 days, so small projects see every step. Busy projects step the unit to 2, 5 or 10 per container; the card always states the current unit.

**Revenue growth** (Lemon Squeezy, Stripe). Read-only, local, opt-in per project.
- Auth: Lemon Squeezy API key, or a Stripe *restricted* key with read-only access to Subscriptions, Charges and Customers. Keys live in the Keychain, never in SQLite or the repo. Harbor never creates charges or refunds.
- Mapping: the user links a store or Stripe product to a project once; suggestions come from the product name.
- Signals: `revenue_snapshot` (MRR, active subscribers, 30d gross, daily), `first_sale`, `new_subscriber`, `churn`, `refund`.
- Visual: revenue is never mixed into code activity. Town: gold roof trim and a coin flag grow with MRR tier (the village prototype scores MRR on a log scale); first sale triggers the confetti burst. City: gold crown ring. Port: 1 gold container per $250 MRR. Archipelago: a gold-roofed lighthouse, one light per $250.
- Privacy: only aggregates are stored (daily MRR, counts), never customer names or emails. Amounts can be hidden with a "private mode" toggle.

**Gradual growth, time-lapse.** `metric_snapshot(project_id, day, commits, sessions, merged, mrr, subs)` stores one row per project per day (backfilled from git history and Stripe/Lemon Squeezy history on connect). Buildings animate between snapshots with the same damped growth the village prototype uses, and a time slider replays a project, or the whole portfolio, from its first commit to today.

**Goals.** A project can carry a target (for example $1,000 MRR by a date). The landscape shows progress as a half-built next floor or an unfinished container row.

## P11. Traffic protocol (visitors)
A third axis, separate from code growth (commits, conversations) and revenue (MRR): how many people actually show up.
- Sources, all read-only and aggregate-only: Plausible Stats API, PostHog, Vercel Web Analytics, Google Analytics Data API, Cloudflare Web Analytics, Umami. One source per project, mapped once; keys in the Keychain.
- Signal: `traffic_snapshot` (daily visitors, optional top referrer). Stored as one row per project per day in `metric_snapshot` (see P10).
- Encoding: `trafficOf(p)` = clamp(round(sqrt(visitors per day / 4)), 1, 10) moving things; 0 visitors = none. It is square-root scaled so a project with 40 visitors a day still shows life and one with 4,000 does not drown the scene.
- Per view: Archipelago = boats sail from the horizon to the island dock, wait, and leave. Small town = visitors walk from the road to the building door. Futuristic city = speeders descend to the tower's landing pad. Container port = trucks drive from the gate to the project's yard (the same port also runs its own ambient trucks, cars and ships).
- Distinction from other axes: boats, trucks and speeders are always *arrivals*; containers, floors and tower tiers are *work done*; gold is *money*. A new idea with only commits grows containers/floors but has an empty harbor; a launched product with traffic and no revenue has a busy harbor and no gold.

## P12. Notes, ideas and tasks per project
Anything the user adds by hand lives with its project: `ProjectNode { id, projectId, kind: task | idea | note | bug | question, text, status: open | doing | done, parentId? }`.
- An idea or note becomes a task with one action; a task moves open, doing, done. Children hang off a parent node (the map view).
- Stored locally (localStorage in the web view for now; SQLite `node` table when the engine moves native). Never leaves the Mac.
- Classified by project everywhere: project dashboard (mini list), map (nodes around the project), board (all projects, columns by status, grouped by project), list.
- Visible in the landscape: open tasks add outlined containers to the project's yard and to the tasks badge; finished tasks become solid green "shipped" containers.
- Sources merge into the same board with a source tag: yours, Claude task lists (read from transcripts), GitHub issues and PRs.

## P13. Opening a conversation
Waiting questions and recent conversations open in the Claude desktop app: `claude://code/continue?session=local_<id>`. The `local_<id>` comes from `~/Library/Application Support/Claude/claude-code-sessions/*/*/local_*.json` (`cliSessionId` is the transcript id). Conversations that never lived in the desktop app fall back to `claude://code/new?folder=<project folder>`. Terminal resume (`claude --resume <id>`) stays as a secondary action. The app's "entry points" setting must be on for these links to work.

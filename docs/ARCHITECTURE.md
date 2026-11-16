# Harbor — Architecture & Decisions (first pass)

Status: draft 2026-10-15. Companion to `PRD.md` (source of truth for product scope). This doc covers the domain model, SQLite schema, connectors, stack recommendation, answers to PRD §15, and the Claude-transcript spike plan.

## 0. Notes on the data sources

- Claude Code transcripts live under `~/.claude/projects` as JSONL, and can be large. Parsing must be incremental (byte-offset tailing), never "reparse everything".
- The directory-name encoding is lossy (`/`, spaces and `.` all become `-`). Every record carries its own `cwd`, `sessionId`, `gitBranch` and `timestamp`: use those. The directory name is only a grouping key.
- Worktrees and branches show up as separate directories. Mapping must collapse them to the parent project (`git rev-parse --git-common-dir`, else a path-prefix rule on `/.claude/worktrees/`).
- Nested projects: a project root is the nearest ancestor that is a direct child of a scan root (or one carrying `.git` or `CLAUDE.md`); sub-paths attach as additional `paths` of one project. A project owns many paths and repos.
- Non-project working directories (`~`, Desktop, iCloud folders, scratch workspaces) go to an "Unassigned" bucket the user can ignore or adopt.
- Only `user` and `assistant` records (non-sidechain, non-meta) carry conversation. Both task-list schemas (`TodoWrite` snapshots and `TaskCreate`/`TaskUpdate` deltas) must be parsed, and `AskUserQuestion` is a first-class question signal.
- Toolchain: Xcode 26 / Swift 6.2, `gh` logged in, Node installed.

## 1. Domain model

```
Project 1─* ProjectPath        (a project owns several folders; kind: root|sub|worktree)
Project 1─* Source             (github_repo | local_folder | claude_dir | obsidian_note | vercel | ...)
Source  1─* Signal             (immutable normalized facts, append-only)
Project 1─* Session            (Claude Code session, derived from claude_dir sources)
Session / Signal ─* OpenLoop   (derived, stateful: open → snoozed|dismissed|resolved)
Project 1─* Gist               (versioned; manual pin overrides generated)
Project 1─* Metric snapshot    (momentum/health recomputed, not stored as truth)
```

Principles: Signals are facts and never edited; OpenLoops are *derived* interpretations with user state; scores are *computed* from signals on demand (cached), so tuning formulas never needs a migration. Every OpenLoop and Gist points back to `evidence` (source id + locator + short excerpt) so it is auditable.

## 2. SQLite schema (v1 sketch)

```sql
CREATE TABLE project (
  id TEXT PRIMARY KEY, name TEXT NOT NULL, slug TEXT UNIQUE,
  kind TEXT, stage TEXT DEFAULT 'building',            -- PRD §5 enums
  created_on TEXT,                                      -- from 'YYMMDD Name' folder convention
  deploy_url TEXT, vault_note TEXT, color TEXT, pinned INT DEFAULT 0,
  manual_status TEXT, ignored INT DEFAULT 0, created_at INT, updated_at INT);

CREATE TABLE project_path (
  id INTEGER PRIMARY KEY, project_id TEXT REFERENCES project(id),
  path TEXT NOT NULL UNIQUE, role TEXT,                 -- root|sub|worktree
  git_common_dir TEXT);                                 -- joins worktrees to parent

CREATE TABLE source (
  id TEXT PRIMARY KEY, project_id TEXT REFERENCES project(id),  -- nullable = unassigned
  type TEXT NOT NULL, locator TEXT NOT NULL,            -- 'owner/repo' | abs path | claude dir name
  config TEXT, enabled INT DEFAULT 1,
  cursor TEXT, etag TEXT, last_synced_at INT, last_error TEXT,
  UNIQUE(type, locator));

CREATE TABLE signal (
  id INTEGER PRIMARY KEY, source_id TEXT REFERENCES source(id),
  project_id TEXT, kind TEXT NOT NULL,                  -- commit|pr_opened|pr_merged|ci_failed|ci_passed|session_end|doc_edit|release...
  occurred_at INT NOT NULL, external_id TEXT, summary TEXT, payload TEXT,
  UNIQUE(source_id, kind, external_id));
CREATE INDEX signal_proj_time ON signal(project_id, occurred_at DESC);

CREATE TABLE session (                                   -- Claude Code
  id TEXT PRIMARY KEY,                                   -- sessionId
  project_id TEXT, source_id TEXT, cwd TEXT, git_branch TEXT, file TEXT,
  title TEXT, first_prompt TEXT, started_at INT, last_at INT, msg_count INT,
  last_role TEXT, last_state TEXT,                       -- answered|ask_pending|tool_pending|interrupted|user_pending
  last_assistant_excerpt TEXT, cost_usd REAL,
  byte_offset INT, file_size INT, mtime INT);            -- incremental parse state

CREATE TABLE open_loop (
  id TEXT PRIMARY KEY,                                   -- stable hash(kind, origin) → survives reparse
  project_id TEXT, type TEXT NOT NULL,                   -- unanswered_question|open_task|dropped_thread|blocked|failing_ci|stale_pr|todo_in_docs
  origin_kind TEXT, origin_ref TEXT,                     -- 'session:<id>#<uuid>' | 'pr:owner/repo#12' | 'file:path:line'
  title TEXT, excerpt TEXT, confidence REAL,
  opened_at INT, last_seen_at INT,
  state TEXT DEFAULT 'open',                             -- open|snoozed|dismissed|resolved
  snooze_until INT, resolved_by TEXT);                   -- 'auto:user_replied' | 'user'

CREATE TABLE loop_feedback (loop_id TEXT, action TEXT, at INT, rule TEXT);  -- dismiss → rule suppression stats
CREATE TABLE gist (id INTEGER PRIMARY KEY, project_id TEXT, body TEXT, sources TEXT,
  generated_at INT, method TEXT, pinned INT DEFAULT 0);
CREATE TABLE doc_index (project_id TEXT, path TEXT, kind TEXT, mtime INT, head TEXT,
  open_checkboxes INT, PRIMARY KEY(project_id, path));
```

Rules: UI reads SQLite only. WAL mode, one writer actor. Reparse is safe because OpenLoop ids are deterministic and `signal` upserts on its unique key. Open loops auto-resolve when the next scan sees the cause gone (user replied, PR merged, CI green).

## 3. Connectors

Common protocol: `discover() → [Source candidates]`, `sync(source, cursor) → (signals, derivedUpdates, newCursor)`, `watch() → change events` (optional). Scheduler runs per-source jobs with backoff, records `last_error` visibly in Settings, never blocks UI.

### 3.1 GitHub (read-only)
- **Auth**: v0 shells out to `gh auth token` (already logged in here). Fallback: fine-grained read-only PAT in Keychain. Never write the token to SQLite. Note the keyring token is `gho_` OAuth; scopes are broader than needed, so show the user what's in use and prefer the PAT for any future release.
- **Repo mapping**: from each project path run `git remote get-url origin` → `owner/repo`; suggest, user confirms. A project may have N repos (an app and its website).
- **Fetch**: one GraphQL query per repo batch (aliases `r0..r19`) fetching: `pushedAt`, default-branch `history(since: 30d, first: 30)`, open `pullRequests` (+`reviewDecision`, `statusCheckRollup` on head commit), open `issues`, `latestRelease`, and last check-suite state. ~1 point per aliased repo, so 50 repos ≈ 3 requests.
- **Caching**: GraphQL has no ETag/304 benefit. Use a cheap REST probe first (`GET /repos/{r}` or `/events` with `If-None-Match`; 304s are free against the rate limit) and only run the GraphQL batch for repos whose `pushed_at`/ETag changed, plus a slow sweep for CI/PR state (CI flips without pushes). Refresh on app focus (debounced) + every 10 min; store `etag` and `cursor` per source.
- **Docs**: fetch `CLAUDE.md`/`STATUS.md`/`README` only via local folder when a clone exists; hit GitHub contents API only for repos with no local path.
- Signals: `commit`, `pr_opened/merged/closed`, `ci_failed/passed`, `issue_opened`, `release`. Loops: `failing_ci` (default branch red > N h), `stale_pr` (open > 7 d, no activity), `blocked` (label `blocked`/draft+changes requested).
- Local git (no network): `git status --porcelain`, ahead/behind, last commit, stashes → "uncommitted changes" and "unpushed commits" loops. Likely the most trusted data source and costs nothing.

### 3.2 Claude Code transcripts
- **Discovery**: enumerate `~/.claude/projects/*/*.jsonl`; also `agent-*` subagent files (skip, `isSidechain`). FSEvents on the root for near-live; fall back to 60 s mtime scan.
- **Incremental parse**: per file store `byte_offset`+`size`; on change read only the new tail (append-only format); if size shrinks or the first-line hash differs, full reparse. Stream line-by-line; never load whole files (largest are >MBs).
- **Session→project**: take `cwd` from records → longest-prefix match against `project_path` → worktree collapse via `git_common_dir`/path rule → else Unassigned. Cache cwd→project. Handle deleted cwds by path-prefix only.
- **Extract per session**: `sessionId`, title (`custom-title` → else first user prompt trimmed), start/last timestamps, message count, branch, cost (`cost-state` max), last non-sidechain message + role, last `AskUserQuestion` result state, task-list reconstruction, final record kind.
- **Redaction**: store excerpts ≤ 240 chars, strip obvious secrets (regex for `sk-`, `ghp_`, `gho_`, `AKIA`, `-----BEGIN`), never persist tool_result bodies or file contents.

**Open-loop heuristics (v0, high precision first)** — each emits `confidence` and `rule` id so dismissals tune rules:

| Loop | Rule | Resolved when |
|---|---|---|
| `unanswered_question` | Last meaningful record is assistant `text` whose final paragraph ends with `?` (or contains "Want me to / Should I / Which / Do you want"), OR a final `AskUserQuestion` `tool_use` without a matching `tool_result`; no later user message | A later user message in same session, or a later session in same project started with a prompt referencing the same branch/topic is *not* enough: only a reply in-session auto-resolves; otherwise age-decay + manual dismiss |
| `open_task` | Reconstruct final task list: replay `TodoWrite` snapshots (last wins) and `TaskCreate`/`TaskUpdate` deltas by task id; any task `pending|in_progress` at session end where the session is > 1 h idle | All tasks completed, or a newer session in the same project/branch re-creates the same subject (fuzzy title match) → mark `superseded` |
| `dropped_thread` | Last record is an unanswered `tool_use`, a `tool_result` with `is_error`, or a user message with no assistant reply, and the file hasn't been touched for > 2 h. Exclude sessions with a `stop_hook_summary` + plain assistant statement (clean ends) | New activity in session; or auto-expire after 14 d (low confidence loops decay out, don't pile up) |
| `todo_in_docs` | Unchecked `- [ ]` in `docs/`, `planning/`, `STATUS.md`, `CLAUDE.md` changed in last 30 d | Checkbox ticked / file removed |

Noise guards: ignore sessions < 3 messages, scheduled/automated sessions (detect by `entrypoint`/`origin`, and the many `agent-*` dirs), the Harbor session itself, and rhetorical `?` inside code fences. Also treat 151/383 "ended on tool_result" with care: most are just interrupted/closed windows; show `dropped_thread` at low confidence, hidden by default until precision is measured. Optional phase 2: opt-in cheap-model classifier on the last 6 messages for items scoring 0.4–0.7; shows exactly what is sent.

### 3.3 Local folders
- Scan roots (default `~/Projects`; Settings allows more). A child dir matching `^\d{6,7}\s+(.+)$` yields `created_on` + name. Detect nested `.git`, `package.json`, `*.xcodeproj`, `Package.swift`, `Cargo.toml` → `kind` suggestion.
- Index `README.md`, `CLAUDE.md`, `STATUS.md`, `docs/**`, `planning/**` (path, mtime, first 400 chars, count of `- [ ]`/`- [x]`). Emit `doc_edit` signals from mtimes. FSEvents + debounce. Respect a skip list (`node_modules`, `.git`, `build`, `DerivedData`, `.next`).

### 3.4 Later
- **Obsidian write-back** (v0.3): atomic append into a delimited block, never rewriting user text. Read-only ingestion is in §3.5.
- **Vercel**: REST with a read-only token (deployments, latest state, domain); signal `deploy_failed/succeeded`; loop `failing_deploy`.
- **claude.ai**: not planned (all work is in Claude Code, see §5 Q2).

### 3.5 Obsidian (promoted to v0.1, read-only)
- Config: vault path (for an iCloud vault expect files that are not downloaded locally; skip `.icloud` placeholders) and the folders to scan (for example an `App Ideas/` folder). Walk `*.md`, parse YAML frontmatter (`type`, `status`, `domain`, `created`, `related_build`, `tags`) and the first heading/paragraph for the gist.
- Each note with `type: app-idea` becomes a Project (stage from `status`: `spec-drafted` → `spec`, otherwise `idea`) with an `obsidian_note` source; signal `doc_edit` from mtime. Notes that match an existing project (by name, `related_build`, or wikilink) attach as that project's vault note instead of creating a duplicate.
- Loops: `todo_in_docs` for unchecked items in the note, plus `idea_stale` (idea untouched > 60 d) at low priority, off by default.
- Read-only in v0.1; write-back stays v0.3. Vault is plain files so no auth, just a folder grant.

## 4. Stack decision

**Recommendation: native SwiftUI Mac app for the whole product (data, connectors, list/board/inbox, menu bar) + the Archipelago landscape as a separate `WKWebView` R3F module added at v0.2 (path C), shipped later. Do not start with Tauri.**

Reasoning, grounded in the PRD:
1. The v0.1 product is 100% data plumbing: FSEvents, streaming ~3 GB of JSONL incrementally, Keychain, SQLite, shelling to `gh`/`git`, menu bar. Those are first-class in Swift and a tax in Tauri (needs Rust; **cargo isn't installed**, so Tauri means a new toolchain *and* language). Electron would work but is heavy for an always-on background watcher.
2. 3D is explicitly v0.2 and "gated on v0.1 being useful" (PRD §13). Choosing the stack for the *later* milestone is backwards. R3F reuse is the one real argument for B/C; C keeps it: the landscape is a self-contained web bundle fed a JSON snapshot via `WKScriptMessageHandler` and sends back "select project X". The the village prototype code is reused unchanged and also doubles as the wallpaper/idle mode.
3. Swift 6.2 / Xcode 26 are already here; Mac App Store and open-core packaging later are simpler natively.
4. Counter-case: if you'd rather ship the first usable thing in days and you're more fluent in TS than Swift, **B' = keep the connectors as a headless Node/TS "engine" CLI** (reads/writes the SQLite file) and put either UI on top. This is the cheap hedge below.

**Hedge that keeps the decision reversible:** all parsing/derivation logic is specified by *fixtures + the schema above* (golden JSONL → expected sessions/loops). The spike below is written in Python/TS against those fixtures first, then ported to Swift with the same fixtures as the test suite. SQLite is the contract between engine and UI, so the UI choice can change without touching connectors.

SwiftUI specifics: GRDB.swift for SQLite (WAL, observation → live UI), `Process` for `gh`/`git`, `DispatchSource`/FSEventStream for watching, Swift Concurrency actors per connector. Min target macOS 15.

## 5. PRD §15 — proposed answers (confirm with the owner)

1. **Stack**: native SwiftUI + hybrid R3F landscape at v0.2 (§4).
2. **Where thinking lives**: **decided by the owner: everything happens in Claude Code**; PRDs for ideas not yet started live in Obsidian (e.g. `App Ideas/`). So: claude.ai export import is dropped from the roadmap (revisit only if usage changes), and **Obsidian read-only moves up to v0.1** as the source of `idea`/`spec`-stage projects that have no folder or repo yet. A Project may therefore exist with zero `project_path`s and only an `obsidian_note` source; when a `YYMMDD Name` folder later appears, match by name and merge (stage advances `idea → building`). The vault note frontmatter (`status`, `type: app-idea`, `related_build`) feeds stage and the link between idea and build.
3. **Project definition**: one project = many paths + many repos (nested folders and worktrees prove it). Folder-per-project is only the *default suggestion*.
4. **Non-code projects**: allowed in the model (`kind = content/other`, no repo needed) at zero extra cost; v0.1 UX doesn't specifically optimize for them.
5. **LLM use**: heuristics only in v0.1; opt-in cheap-model classifier is a v0.2 setting with a "what will be sent" preview. Template gists v0.1.
6. **Obsidian write-back**: no in v0.1 (read-only link only).

## 6. Spike plan — Claude transcript parsing (half day)

**Goal**: validate, with real data, that open-loop detection is ≥ 90% precise and the session→project mapping is correct, before any UI exists.

Deliverable: a single script `tools/parse_sessions.py` (stdlib only; run with `python3 -I`) + `tools/fixtures/` (5–8 redacted JSONL snippets) + `spike/REPORT.md`.

| Block | Time | Work | Exit check |
|---|---|---|---|
| 1 | 45 min | Streaming reader with offset-based incremental parse; extract fields in §3.2; handle string vs block `content`, sidechains, meta | Parses all 2,376 files without error; < 60 s cold, < 2 s warm; row counts match `wc -l` |
| 2 | 45 min | Project mapping: scan root → projects; cwd longest-prefix; worktree collapse; Unassigned bucket | Print table: project → #sessions → last_at. Hand-check 10 projects, incl. one with many worktrees and Blurry sub-folders. Target 0 mis-assigned of 10 |
| 3 | 60 min | Implement 3 loop rules (unanswered_question, open_task via both TodoWrite and TaskCreate/Update replay, dropped_thread) with `rule` + `confidence` + excerpt | Output JSON per session |
| 4 | 60 min | **Evaluation**: for the 10 projects with most recent activity, print 3 loops each with excerpt + session link. The owner labels real / not real (≈15 min of their time) | Precision per rule recorded in REPORT.md; ≥ 90% for `unanswered_question`; others get a go/needs-tuning verdict |
| 5 | 30 min | Write REPORT: precision table, false-positive patterns, format surprises, perf numbers, decision on whether a Haiku classifier is needed | Go/no-go for M4 scope |
| 6 | 30 min | Freeze fixtures into expected-output goldens to become the Swift test suite | Goldens committed (after approval) |

Risks to watch: lossy dir names (use `cwd`), sessions with tool-only endings, scheduled/automated sessions inflating "dropped", resumed sessions that reuse `sessionId` across files, format drift (`version` field exists in records, log it; fail soft on unknown record types), transcripts containing secrets (redaction test in fixtures).

Output of the spike feeds: confidence thresholds, default-visible loop types, and the final schema tweaks.

## 6b. Spike outcome (2026-10-15)

Go. Changes to §3.2 from real data: (1) supersede loops per `(cwd, gitBranch)`, not per project; (2) default 14-day window; (3) `dropped_thread` is cut from v0.1 (mostly noise) and `question-phrase` (R3) is off by default; (4) ignore `<task-notification>`/`<system-reminder>`/`<command-*>` user records; (5) a TaskCreate only counts if its result is not a `tool_use_error`. Cold parse of 1.4 GB takes 4 s. Vault: 69/70 notes have frontmatter, statuses `idea`/`spec-drafted`/`building`, so §3.5 ingestion is reliable.

## 7. Next steps

1. The owner confirms §5 (esp. #2) and stack recommendation (§4).
2. Run the spike (§6).
3. Then `project-kickstart` for epics/sprints; M1 starts with the SQLite schema and project discovery.

## 8. Update (2026-10-15): the Mac shell exists
Stack path C is now a working prototype: `mac/Harbor` (SwiftUI) hosts `landscape/` (React Three Fiber) in a WKWebView over a custom `bc://` scheme. Native: window, sidebar with filters and project list, view picker, time-of-day, inspector, menus. Web: only the 3D canvas and its in-scene icons. Views kept: Archipelago, Small town, Container port (city and metro removed).

# Harbor — PRD (v0.1 draft)

> **Working name:** Harbor. Open source.
> **Decisions locked:** 3D metaphor = Archipelago (§8.2).
> **One line:** A Mac-native ops center that shows every project you're building (apps, sites, anything) with its real status, pulled from GitHub and your Claude conversations, and tells you what is waiting on you.

---

## 1. Problem

You run many projects at once. Context lives in four disconnected places:

1. GitHub (commits, issues, PRs, CI, releases)
2. Claude Code / Claude conversations (decisions, half-finished tasks, unanswered questions)
3. Local folders (docs, PRDs, `CLAUDE.md`, sprint files)
4. Your head

Coming back to a project after a week means re-reading history to answer: *Where did I leave off? What did I last discuss? What is blocked? What did Claude ask me that I never answered?* Nothing today answers that across all projects at once.

## 2. Vision

Open Harbor and in 10 seconds know, for every project: **state, momentum, last conversation, and open loops**. Click in for a one-paragraph "gist" and the exact next action. Optionally switch to a **3D landscape** where project health is visible at a glance and the whole portfolio feels like a place you tend, not a spreadsheet you audit.

**Not** a city, not a game, no economy, no ads (that is the village prototype). Harbor is a *tool that happens to be beautiful*.

## 3. Users

- **Primary (now):** a solo builder or studio owner with dozens of projects across iOS, macOS, web, and non-code work, heavy Claude Code user, GitHub-based.
- **Future:** indie devs and small studios with the same sprawl (open-source or paid, see §14).

## 4. Landscape: what already exists (research, 2026-10-15)

Search-snippet level, not hands-on. **Licenses and activity were not all verified**; check each repo before reusing code.

| Tool | What it does | Gap vs Harbor |
|---|---|---|
| [gitdeck](https://alternativeto.net/software/gitdeck/about/) | Self-hosted dashboard of repos, issues, PRs, CI, Kanban across GitHub/GitLab/Forgejo (MIT) | No Claude data, no local folders, no notion of "projects" beyond repos, web only |
| [DashGit](https://github.com/javiertuya/dashgit) | Consolidated issues/PRs/review requests/statuses for GitHub + GitLab | PR inbox, not a project overview |
| [git-dashboard](https://pypi.org/project/git-dashboard/0.1.10/) | Local multi-repo status from a YAML file | Git state only |
| [DevTrack](https://gittrend.io/repo/Priyanshu-byte-coder/devtrack) | GitHub activity, streaks, goals | Personal analytics, not ops |
| [RepoBar](https://converter.brightcoding.dev/blog/repobar-stop-drowning-in-github-tabs-forever) | Native macOS menu-bar GitHub repo status (CI, issues, PRs, releases, local checkout) | **Closest Mac-native reference.** Menu bar only, no Claude, no 3D. License unconfirmed |
| [gitbar](https://hunted.space/dashboard/gitbar-2) | Menu-bar PRs/review requests | Narrow, MVP |
| [claude-code-session-tracker](https://libraries.io/npm/claude-code-session-tracker) | Local dashboard of Claude Code sessions grouped by project (MIT) | Sessions only, no repos, no open-loop detection |
| [Claude Code Karma](https://cdn.jsdelivr.net/gh/jayantdevkar/claude-code-karma@main/README.md) | Local dashboard over `~/.claude/` (Apache-2.0) | Usage/timeline focus |
| [claude-usage](https://docsearch.algolia.com/mcp/docs/repo/phuryn/claude-usage), [ccboard](https://docs.rs/ccboard), [claude-session-dashboard](https://github.com/dlupiak/claude-session-dashboard), [claude-viz](https://pkg.go.dev/github.com/TypicalDefender/claude-viz) | Parse local JSONL transcripts for cost/usage/sessions | Cost and usage analytics, not "what's pending on me" |

**Conclusion:** repo dashboards and Claude-session dashboards both exist, separately. As far as this search showed, **nothing joins them per project, extracts open questions/tasks, or offers a spatial view.** That join, plus open-loop tracking, is the product. Do not rebuild the commodity parts: study RepoBar (UX), gitdeck (GitHub data layer), and Claude Code Karma / session-tracker (JSONL parsing) before writing code.

## 5. Core concepts (domain model)

- **Project**: a thing you're building. Fields: name, kind (`ios`, `macos`, `web`, `api`, `cli`, `content`, `other`), stage (`idea → spec → building → shipped → maintained → paused → archived`), local path(s), GitHub repo(s), deploy URL, optional Vault note, color/emoji, pinned.
- **Source**: a connector attached to a project (GitHub repo, local folder, Claude project dir, Obsidian note, Vercel/App Store later).
- **Signal**: a normalized fact from a source (commit, PR opened, CI failed, session ended, question asked).
- **Open loop**: something awaiting action. Types: `unanswered-question` (Claude asked, you didn't reply), `open-task` (task list item unchecked), `blocked`, `failing-ci`, `stale-pr`, `todo-in-docs`. Each has source, age, and one-click jump to origin.
- **Gist**: a short generated summary of where the project stands (see §7.4).
- **Health / Momentum**: derived scores from signals (see §9).

## 6. Feature scope

### 6.1 MVP (v0.1) — "Know where everything stands"
1. **Auto-discovery of projects** from a root folder (default `~/Projects`; the `YYMMDD Name` convention gives created date and name). User confirms/edits.
2. **Project list + board view**: grouped by stage or kind, sortable by last activity. Card shows stage, last activity, open-loop count, CI state.
3. **Project detail**: gist, recent commits, open issues/PRs, last Claude conversation, open loops, local docs index, links (repo, deploy, vault note).
4. **GitHub connector**: auth via existing `gh` login or a fine-grained PAT stored in Keychain. Read-only.
5. **Claude Code connector**: parse local session transcripts, map session → project by working directory (see §7.2).
6. **"Waiting on you" inbox**: all open loops across projects, newest/oldest toggle, mark done / snooze / dismiss.
7. Local-only storage. No account, no server.

### 6.2 v0.2 — "Landscape"
3D landscape view (§8), live data driving it, wallpaper/idle mode reuse from the village prototype.

### 6.3 v0.3+ — Later
- Obsidian note per project (read gist notes, write status back to the vault).
- Vercel / App Store Connect / TestFlight / Stripe status.
- claude.ai web conversations via data-export import (§7.2).
- Menu-bar companion with the inbox count.
- Notifications (Claude waiting too long, CI red for >1 day, project gone cold).
- Multi-user / sync (only if productized).

### 6.4 Explicit non-goals (v0)
Not a task manager (no creating tasks to compete with ClickUp/Linear). Not a git client. Not a code editor. No write access to GitHub in v0. No cloud service.

## 7. Integrations

### 7.1 GitHub
- Data: repo metadata, README, default-branch commits (30d), open/closed issues and PRs, latest CI run and release, `STATUS.md` / `CLAUDE.md` / `docs/` files if present ("notes").
- Mechanism: GraphQL batch queries per repo to stay under rate limits; ETag caching; refresh on app focus + every 10 min.
- Mapping: repo ↔ project is manual-confirmed, auto-suggested from the local folder's git remote.
- Note: the projects root folder is **not** a git repo; each project folder may be. The scanner must handle nested/absent repos and monorepo subfolders.

### 7.2 Claude conversations
**Claude Code (reliable, local):** transcripts are JSONL files under `~/.claude/projects/<encoded-cwd>/`. The directory name encodes the working directory, which gives the session → project mapping. Parse: timestamps, first user message (title), last assistant message, any task-list updates, and the final turn's role.

**Open-loop detection from sessions:**
- *Unanswered question:* session's last turn is an assistant message that ends in a question or a `AskUserQuestion`-style prompt and no user reply followed.
- *Open task:* last known task-list state with items not completed.
- *Dropped thread:* session ended mid-task (last turn is a tool call / error / user message with no completion).
- Heuristics first; optionally a small LLM pass (cheap model) to classify the last N messages. Keep it local-first; if the LLM pass is used, user opts in and sees what's sent.

**claude.ai (web/desktop chat) conversations:** no public API to list a user's chats. Options, in order: (a) periodic **data-export import** (Settings → export, drop `conversations.json` into Harbor), (b) a manual "link a conversation URL to a project" action, (c) revisit if an official API appears. Not in MVP. **Open question:** how much of your project thinking happens in claude.ai vs Claude Code? That decides whether (a) is urgent.

**Privacy:** transcripts contain code, secrets and personal info. Parse on-device, store only derived metadata + short excerpts, never upload without explicit opt-in.

### 7.3 Local folders and the vault
- Index `README.md`, `CLAUDE.md`, `docs/`, `planning/` (the project-kickstart SOP's epics/sprints) per project to surface PRD/sprint status.
- Read-only link to a matching note in the Obsidian vault. Writing back to the vault is v0.3.

### 7.4 Gist generation
Per project, a 3–5 line status: *what it is, stage, last meaningful change, what's next, what's blocked.* Built from signals with a template first; LLM-enhanced later. Always show **sources** so the gist is auditable, and a visible "generated at" time. A stale or wrong gist is worse than none, so show confidence and let the user pin a manual status line that overrides it.

## 8. The 3D landscape (concept)

**Principle:** the landscape is a *visualization of signal*, not a decoration. If a visual element doesn't encode data, cut it. The list/board view is the primary interface; 3D is an alternate lens (and a great wallpaper).

### 8.1 How it differs from the village prototype
| | the village prototype | Harbor |
|---|---|---|
| Metaphor | City you inhabit | Terrain you survey |
| Driver | Growth, MRR, game feel | Status, attention, open loops |
| Ads/economy | Billboards, plots to sell | None |
| Purpose | Showcase / wallpaper / ambition | Ops, triage |
| Reuse | | R3F scene setup, camera rig, day/night, wallpaper mode, screenshot export |

### 8.2 Metaphor: Archipelago (locked 2026-10-15)
Each project is an island in a shared sea. Islands cluster into archipelagos by kind (mobile / Mac / web / content / experiments). It maps cleanly to "many separate things in one world," scales to 100+ projects, and reads at a glance from above. Weather and light are natural status channels. A small lighthouse built from a box motif nods to the Box brand, and Boxy can appear as a caretaker on the active island, reusing the Goalpost asset set.

*Considered and rejected:* continuous terrain/biomes (hard to lay out and to add or remove projects without reshuffling) and a container yard/port (strong Box tie-in, but reads industrial rather than as a landscape).

### 8.3 Visual encoding (Archipelago)
| Data | Visual |
|---|---|
| Stage | Island form: idea = sapling/seed mound, building = scaffolding/construction, shipped = finished structure, maintained = settled village, paused = dusk-lit and still, archived = faded reef |
| Momentum (recent commits/sessions) | Island size/height, lush vegetation, boat traffic |
| Open loops waiting on you | **Beacon/lantern on the island** (count = number of lights). The main attention signal |
| Failing CI / blocked | Storm cloud over the island |
| Stale (no signal 30d+) | Fog, then lowered into the water |
| Project kind | Architecture/biome style (phone-shaped lighthouse for mobile, workshop for Mac, harbor for web, etc.) |
| Selected / hover | Camera glides in, island label + gist popover |

### 8.4 Interaction
Orbit/zoom, click island → detail panel (same as list detail), filter chips dim non-matching islands, "focus mode" flies to the island with the oldest open loop, time-of-day follows the real clock, idle/wallpaper mode.

### 8.5 Tech notes
- Reuse React Three Fiber stack from `the village prototype` (`lib/` domain model pattern, camera, day/night).
- Performance target: 100 islands at 60 fps on a base M-series Mac; instanced meshes, LOD, no per-island unique textures.
- Accessibility: every visual state also exists as text/badge in the list view; respect reduce-motion.
- Asset note: the village prototype's image-to-3D asset experiments were dropped in favor of procedural primitives. Stay procedural (low-poly, stylized) here.

## 9. Derived metrics (initial, tune later)

- **Momentum** = weighted recent activity: `commits14d + 3*sessions14d + 2*mergedPRs14d`, decayed.
- **Heat/Staleness** = days since last signal of any kind (commit, session, doc edit).
- **Attention load** = count of open loops weighted by age.
- **Health** = f(CI state, attention load, staleness). Keep it transparent: clicking any score shows its inputs.

## 10. UX sketch (screens)

1. **Overview** (default): left rail (filters: kind, stage, tag), main board of project cards, top bar with "Waiting on you (N)".
2. **Project detail**: header (name, stage, links), Gist, Open loops, Timeline (commits + sessions interleaved), Conversations list, Docs.
3. **Inbox**: all open loops across projects.
4. **Landscape**: full-window 3D with a slim overlay.
5. **Settings**: roots to scan, GitHub auth, privacy/LLM toggle, refresh cadence.
6. Menu-bar item (v0.3): inbox count + quick jump.

## 11. Technical approach

**Stack decision (open, see §15).** Two credible paths:

- **A. Native SwiftUI Mac app** + SceneKit/RealityKit for 3D. Best Mac feel, Keychain, FSEvents, menu bar, and Mac App Store later. Cost: 3D must be rebuilt (the village prototype's R3F doesn't port).
- **B. Tauri (or Electron) + Next/React + R3F.** Reuses the village prototype code and web skills fastest; filesystem and Keychain via the shell layer. Cost: less native feel, larger binary.
- **C. Hybrid:** native SwiftUI shell + `WKWebView` hosting the R3F landscape; list/board native. Best of both, more integration work.

*Provisional recommendation:* **C** if the long-term goal is a polished Mac product, **B** if speed to a usable internal tool matters most. Because this starts as a private tool, B gets to value fastest; decide before sprint 1.

**Data:** local SQLite (signals, projects, loops, gists). Connectors run on a background scheduler and emit normalized Signals; UI reads from SQLite only. File watching (FSEvents) on `~/.claude/projects` and project roots for near-live updates.

**Security:** tokens in Keychain; fine-grained read-only GitHub PAT; no telemetry; transcripts never leave the machine by default.

## 12. Success criteria

Internal (v0.1):
- All active projects discovered and mapped to repo + Claude sessions with <5 min manual setup.
- Opening the app answers "what's waiting on me?" correctly: ≥90% of surfaced open loops are real (spot-check weekly).
- You choose Harbor over scrolling GitHub/Claude history for project resumption within two weeks of use.
- Cold start to populated overview < 3 s (cached), full refresh < 30 s for 50 projects.

## 13. Risks and mitigations

| Risk | Mitigation |
|---|---|
| Open-loop detection is noisy (false positives erode trust) | Start with high-precision rules, one-click dismiss feeds back into suppression, show the source excerpt |
| Claude transcript format changes | Isolate parsing behind an adapter with fixtures and version checks |
| claude.ai chats not accessible | Treat as later/export-based; MVP is Claude Code only |
| Sensitive data in transcripts | On-device parsing, excerpts only, explicit opt-in for any LLM call |
| 3D becomes a time sink | Ship list/board first; landscape is a separate milestone gated on v0.1 being useful |
| Overlap with the village prototype dilutes both | Keep concepts strictly separate (§8.1); share only engine code |
| Reinventing existing OSS | Evaluate RepoBar / gitdeck / session-tracker first; fork or adapt if license allows |

## 14. Distribution (later)

Private use first. If productized: **open-core** is the most natural fit (core local dashboard open source; paid tier for sync, team views, hosted gist generation, App Store packaging). Decide license (MIT/Apache vs source-available) only after v0.1 proves useful; keep third-party code license-clean from day one to preserve the option.

## 15. Open questions

1. **Stack:** native SwiftUI vs Tauri/R3F vs hybrid (§11)?
2. **Where does project thinking live?** Mostly Claude Code, or also claude.ai chats? (§7.2)
3. **Project definition:** is one folder = one project always, or do some projects span multiple folders/repos (e.g. `Vzla Map` + `Vzla API`)?
4. **Non-code projects** (client work, physical projects, content): in scope for v0.1 or only software?
5. **LLM use** for gists/open-loop classification: local-only heuristics for now, or allow an opt-in API call?
6. Should Harbor write back to Obsidian (status notes per project) in v0.1?

## 16. Suggested milestones

| Milestone | Deliverable | Rough size |
|---|---|---|
| M0 | Evaluate RepoBar, gitdeck, session-tracker; lock stack and project definition | 1–2 days |
| M1 | Project discovery + SQLite + list/board + detail shell | ~1 week |
| M2 | GitHub connector + commits/issues/PR/CI in detail | ~1 week |
| M3 | Claude Code connector + sessions per project + last-conversation | ~1 week |
| M4 | Open-loop detection + "Waiting on you" inbox | ~1 week |
| **v0.1** | Daily-usable internal tool | |
| M5–M6 | Archipelago landscape (static layout → live data → wallpaper mode) | 2 weeks |
| M7+ | Obsidian write-back, Vercel/App Store, menu bar, notifications | as needed |

*Estimates are rough single-builder guesses with AI assistance, not commitments.*

## 17. Next steps

- Answer §15 questions 1–3 (they gate everything else). Landscape metaphor is decided: Archipelago.
- Run the `project-kickstart` workflow to turn this PRD into foundation docs, epics, and sprints in a new `2610xx Harbor` project folder.
- Spike (half a day): parse one `~/.claude/projects/...` directory and print "last assistant message + was it a question?" for 10 projects, to validate open-loop detection before committing to the architecture.

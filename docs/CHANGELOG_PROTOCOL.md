# Change log, product doc and founder's pitch: protocol

Status: v1, 2026-10-27. Every app tracked in Harbor has three living documents on its dashboard:

| Tab | What it is | Where it lives | Who writes it |
|---|---|---|---|
| **Change log** | Append-only record of everything that changes the app | `~/Harbor Agent/worklog/<id>.json` (one file per entry) | Every agent, bot and person, right after a change |
| **Product doc** | The reference for the app: what it is, who it is for, features, how it works, stack, pricing, privacy and legal, status, roadmap, FAQ | `~/Harbor Agent/apps/<app>/product.md` | Written once, then kept true by whoever changes the app |
| **Founder's pitch** | What the founder needs to explain every feature, the pain point, why it exists vs alternatives. One self-contained HTML file, modelled on the Lumen Founder Briefing | `~/Harbor Agent/apps/<app>/pitch.html` | Written once, updated on releases and positioning changes |

The same three tabs appear on the iPhone and iPad app (read-only) when "Sync through iCloud" is on; see `docs/SYNC.md`. All three work **even when "Share with agents" is off**. Harbor only reads these files; it never edits them, except the "Log a change" button, which writes one new entry as "Me".

## The rule for every agent

1. **Before any task on an app, read its state.** `tools/hblog context --app "<App>"` prints the latest version, the newest entries (with details), anything blocked or needing review, and whether the product doc and pitch exist. Read `product.md` if you do not know the app.
2. **After every change that affects the app, log it.** One entry per meaningful change, written when the change is done, not at the end of the day.
3. **Never edit or delete an entry.** If one is wrong, log a new entry that corrects it.
4. **If your change makes `product.md` or `pitch.html` wrong, update it** and log a `docs` entry.

Put the snippet from the app's Change log tab ("Agent setup" > "Copy instructions for CLAUDE.md") into the app's own `CLAUDE.md` so every agent in that repo follows the rule without being told.

## What counts as a change (log all of these)

Code, bug fixes and patches, new features, UI and UX changes, a new version or release (set `version`), legal text (terms, privacy, licences), the website and marketing pages, docs, infrastructure and build, and decisions that change direction. Not worth logging: typo-level commits inside a larger piece of work you are about to log, and experiments you reverted.

## Entry format

One JSON file per entry: `~/Harbor Agent/worklog/<id>.json`.

```json
{
  "id": "claude-2026-10-27T14-02-11-ab12",
  "when": "2026-10-27T14:02:11Z",
  "actor": "Claude",
  "app": "Lumen",
  "type": "fix",
  "version": "0.3.7",
  "status": "Done",
  "event": "Fixed crash when the clipboard is empty",
  "details": "The paste handler assumed a string; it now guards nil. Added a regression test.",
  "link": "https://github.com/.../pull/42"
}
```

| Field | Required | Notes |
|---|---|---|
| `id` | yes | Globally unique and stable; letters, digits, `.` `_` `-`; max 128. It is also the Notion "Event ID". |
| `when` | yes | ISO 8601 UTC. |
| `actor` | yes | `Claude`, `Grok Bot`, `the user`, `Other bot`. |
| `app` | yes | The app's name as Harbor shows it (`Lumen`), or its project id. `Studio` = cross-app work (shown on no single app). Names match case-insensitively and ignore the part after " - ". |
| `type` | recommended | `feature`, `fix`, `improvement`, `design` (UI/UX), `release`, `legal`, `website`, `docs`, `infra`, `marketing`, `decision`, `other`. |
| `version` | on releases | Whenever the app's version changes. The dashboard shows the newest logged version as "Latest version". |
| `status` | no | `Done` (default), `In progress`, `Blocked`, `Needs review`. Blocked and Needs review are flagged on the dashboard for 14 days. |
| `event` | yes | One line. |
| `details` | no | What changed and why. Plain text. |
| `link` | no | PR, commit, page. Only http(s) links are clickable. |
| `category` | no | Older field (`Coding`, `Marketing`, `Operations`, `Design`, `Research`, `Release`, `Docs`). Used only to guess `type` when `type` is missing. |

Never put credentials, tokens, customer data or personal file paths in an entry. `hblog` refuses entries that look like they contain a key.

Write the file under a temporary name and rename it into `worklog/`, so Harbor never reads a half-written file. Files over 64 KB, symlinks and dot-files are ignored.

## Tools

`tools/hblog` (Python 3, standard library only):

```bash
tools/hblog context --app "Lumen"                       # read this first
tools/hblog list    --app "Lumen" --limit 25 [--type fix] [--json]
tools/hblog log     --app "Lumen" --type release --version 0.4.0 \
                    --event "Shipped 0.4.0" --details "Spanish accuracy pass" --link <url>
```

Set `BCLOG_ACTOR` to your name (default `Claude`). Set `HARBOR_AGENT` to use a different folder (tests).

## App docs

`apps/<app>/` uses the lowercase, hyphenated short name: `lumen`, `tempo`, `harbor`. Harbor matches the folder to the project by the same names as entries (full name, the part before " - ", the project id).

- `product.md`: Markdown. Sections: At a glance; What it is and why it exists; Target customer; Features (table with status); How it works; Tech stack and build; Business model; Data, privacy and legal; Status and roadmap; FAQ. Write "Not found in repo" for anything you cannot verify. The app renders it with scripts off.
- `pitch.html`: one self-contained HTML file (inline CSS and JS, no network). Follow the Lumen Founder Briefing's sections. Mark unverified claims "Unverified". Opened in the app with scripts on but no access to the app and no network (a Content-Security-Policy is injected; images must be `data:` URIs); the page can navigate nowhere but itself, and links you tap open in the browser.

Each tab has a "Copy prompt for Claude" button that produces the exact prompt to generate the file.

## Notion

Unchanged: agents mirror entries to the "Work Log" database in "your Notion App Docs hub" (Event ID = file id, query first, skip if present). Harbor never writes to Notion.

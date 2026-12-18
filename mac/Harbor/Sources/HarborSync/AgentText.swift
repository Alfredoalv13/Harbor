import Foundation

/// Static text and small pure helpers for the agent folder.
enum AgentText {
    static func isoString(_ d: Date) -> String { ISO8601DateFormatter().string(from: d) }
    static func parseISO(_ s: String) -> Date? { ISO8601DateFormatter().date(from: s) }

    /// "<kebab-name>-<id.prefix(8)>", ascii only; stable per id.
    static func slug(_ name: String, id: String) -> String {
        var out = "", lastDash = true
        for u in name.lowercased().unicodeScalars {
            if u.isASCII, (u >= "a" && u <= "z") || (u >= "0" && u <= "9") { out.unicodeScalars.append(u); lastDash = false }
            else if !lastDash { out += "-"; lastDash = true }
        }
        while out.hasSuffix("-") { out.removeLast() }
        if out.isEmpty { out = "project" }
        if out.count > 40 { out = String(out.prefix(40)); while out.hasSuffix("-") { out.removeLast() } }
        var short = ""
        for u in id.unicodeScalars where u.isASCII && ((u >= "a" && u <= "z") || (u >= "A" && u <= "Z") || (u >= "0" && u <= "9")) { short.unicodeScalars.append(u); if short.count == 8 { break } }
        if short.isEmpty { short = "x" }
        return out + "-" + short
    }

    static func agentsGuide(writeEnabled: Bool, approveFirst: Bool) -> String {
        let bot = AgentLimits.botName, marker = AgentLimits.botMarker
        let mode = !writeEnabled ? "READ ONLY. Anything you drop in inbox/ is rejected with the reason \"write disabled\" until the owner turns writing on in Harbor > Settings > Agents. Refresh requests still work."
            : approveFirst ? "WRITE WITH APPROVAL. Your edits are queued as \"pending\" until the owner approves them in Harbor."
            : "WRITE ENABLED. Valid edits are applied right away."
        return """
        # Harbor agent folder

        This folder is a live, read-only mirror of the owner's Harbor portfolio, plus an inbox where you (\(bot)) can ask for small edits.
        The owner's Mac app rewrites it automatically. Nothing here contains credentials, file paths or chat transcripts.

        Current mode: \(mode)

        ## Layout

        - `AGENTS.md` this file.
        - `SUMMARY.md` plain-language rundown, most urgent project first. Read this first.
        - `portfolio.json` whole-portfolio data: `stale`, `generatedAt`, `scannedAt`, `writeEnabled`, `approveFirst`, `pendingCount`, `projectFiles`, and `portfolio.nodes` (tasks, notes and ideas).
        - `projects/<slug>-<id>.json` one file per shared project: the project plus its `nodes`. Each node has `id`, `kind`, `text`, `status`, optional `detail`/`area`/`tag`, and `createdByBot`.
        - `activity.log` recent bridge activity, one line per event.
        - `inbox/` where you drop requests. `inbox/done/` and `inbox/rejected/` hold handled files.
        - `outbox/results.json` the outcome of each request you sent.

        ## Freshness

        If `stale` is true in `portfolio.json` (or SUMMARY.md says STALE), the Mac has not scanned in the last 30 minutes. Treat numbers as old. Request a refresh (below) and re-read after a few seconds.
        Harbor must be running on the Mac for any of this to update.

        ## Writing: one JSON file per action in `inbox/`

        Name the file anything ending in `.json` (for example `2026-01-01-add-task.json`). Write it to a temporary name first and rename it into `inbox/` so it is never read half-written. Keep files under 64 KB.

        ```json
        {"id":"unique-per-request","op":"add","project":"<project id or exact name>","kind":"task","text":"Short title","detail":"Optional longer note","area":"marketing"}
        {"id":"another-id","op":"update","nodeId":"bot-...","status":"done"}
        {"id":"third-id","op":"delete","nodeId":"bot-..."}
        {"id":"fourth-id","op":"refresh"}
        ```

        Fields: `id` (required, unique, at most 128 chars; re-sending an id is safe and never applies twice), `op` (`add`, `update`, `delete`, `refresh`),
        `project` (add only: project id, or exact case-sensitive name), `nodeId` (update/delete), `kind` (`task`, `note` or `idea`; default `task`),
        `text` (required for add, at most 2000 chars), `detail` (at most 8000 chars), `status` (`open`, `doing`, `done`; update only), `area` (`marketing` or `product`), `tag`.

        ## Rules

        - You may only update or delete items that YOU created. Items created by the owner are read-only to you.
        - Everything you create is marked: the first line of its `detail` is `\(marker)`. Do not remove it.
        - You cannot create bugs or questions, only tasks, notes and ideas.
        - Projects the owner hid from you are not in this folder. Unknown projects are rejected.
        - Read `outbox/results.json` for each request: `applied`, `pending` (waiting for the owner) or `rejected` with a `reason`. An applied `add` returns the new `nodeId`.
        - After an edit is applied, the folder is refreshed within a few seconds.

        ## Asking for a refresh

        Create an empty file named `inbox/refresh` (or send op `refresh`). The app rescans the projects and rewrites this folder. Do not do this more than once a minute.

        ## Change log and app docs: read first, log after (always on)

        `worklog/` and `apps/` work even when sharing is off. They are the shared memory of every agent that touches an app, and Harbor shows them in each app's Change log, Product doc and Founder's pitch tabs.

        **Before you start a task on an app, read its current state:** `tools/hblog context --app "<App>"` in the Harbor repo (or read the newest files in `worklog/` whose `app` matches, then `apps/<app>/product.md`).
        **After every change that affects the app, log it:** code, bug fix, new feature, UI or UX, new version or release, legal text, website, docs, infrastructure, decisions. One entry per meaningful change, written when it is done. In a repo: `tools/hblog log --app "<App>" --type fix --event "One line" --details "What and why" --version 1.2.3 --link <PR>`.

        Each event is one JSON file, `worklog/<id>.json`, written directly with no approval step and no `inbox/`. Write to a temporary name and rename, so a file is never read half-written. Never edit or delete an event; log a new one that supersedes it.
        You are responsible for mirroring these events to the Notion "Work Log" database. Harbor never pushes to Notion; it only reads this folder.

        ```json
        {"id":"claude-2026-10-26T14-02-11-ab12","when":"2026-10-26T14:02:11Z","actor":"Claude","app":"Sprout","type":"fix","version":"0.3.7","status":"Done","event":"Fixed crash when the clipboard is empty","details":"Paste handler assumed a string; now guards nil.","link":"https://github.com/..."}
        ```

        Fields: `id` (required, globally unique, stable: it is the Notion "Event ID" and makes mirroring idempotent), `when` (ISO 8601 UTC, required), `actor` (`Claude`, `Grok Bot`, `the user`, `Other bot`), `app` (the app's name as in Harbor, e.g. `Sprout`, or `Studio` for cross-app work), `type` (`feature`, `fix`, `improvement`, `design` for UI/UX, `release`, `legal`, `website`, `docs`, `infra`, `marketing`, `decision`, `other`), `version` (optional: set on releases and whenever the version changes), `category` (older field, optional: `Coding`, `Marketing`, `Operations`, `Design`, `Research`, `Release`, `Docs`), `status` (`Done`, `In progress`, `Blocked`, `Needs review`), `event` (required, one line), `details` (optional), `link` (optional: PR, commit, post, page or file).
        Never put credentials, tokens, customer data or personal file paths in an event. Log things worth finding later, not every keystroke.

        ### App docs: `apps/<app>/`

        - `apps/<app>/product.md`: the product document (what it is, target customer, features, how it works, stack, pricing, privacy and legal, status, roadmap, FAQ).
        - `apps/<app>/pitch.html`: the founder's pitch, one self-contained HTML file in the style of the Sprout Founder Briefing.
        `<app>` is the lowercase hyphenated app name (`sprout`, `tempo`). Verify every claim; write "Not found in repo" instead of guessing. When your change makes `product.md` wrong, fix it and log a `docs` event.

        ## Roadmap (not available yet)

        A local HTTP endpoint and importing the owner's notes folder may come later. Do not depend on them.
        """
    }
}

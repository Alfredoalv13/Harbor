# Marketing

## What it is for

A small content operations desk for a solo builder: plan ideas, record them, schedule posts, log what was posted, read the numbers, answer comments, find people to talk to, and see which posts actually led to signups. Everything is stored locally in one file; nothing is posted for you.

## Tabs

| Tab | Purpose | How to use it |
|---|---|---|
| **Library** | Your content ideas: hook, brief, proof, language, formats, status, flags | Add ideas by hand or **Import ideas.json**. Flag HOLD or VERIFY with a reason. |
| **Record** | A queue of ideas ready to film, with a teleprompter and suggested file names | Save raw clips to `~/Desktop/HarborContent/raw/`, then **Mark recorded**. |
| **Calendar** | Scheduled items per account, with a spacing rule and a repost planner | Schedule one item per channel; Harbor warns if two posts on the same account are too close. |
| **Posts** | The posting log with numbers at 24h, 7d and 30d | Mark scheduled items posted, or add a post by hand. Leave unknown numbers empty. |
| **Scoreboard** | Best and worst posts, groupings, double-down candidates, account medians | Read weekly to decide what to repeat. |
| **Inbox** | Comments awaiting replies | Draft replies; Harbor never sends them. |
| **Outreach** | People and threads worth joining, with a skip list | Track conversations; the same link is never added twice. |
| **Funnel** | Weekly visits, trials, activations and conversions per app, with attribution | Enter or import; connects posts to revenue. |
| **Truth list** | Approved and banned claims, plan names and prices | The single source your content and agents must follow. |
| **Agent feed** | A local JSON service for your own AI agent | See below. |

**Unknown is not zero**: a missing number is stored as unknown until a real one arrives.

## Demo mode

Press **Demo** in Marketing > Library to explore with invented content for a fictional app. It never touches your real data.

## Importing metrics from Postiz

If you schedule with [Postiz](https://postiz.com), Harbor can read its metrics export (`latest.json`, `comments.json`) from `~/.harbor/postiz-metrics` every ten minutes. Read-only. X numbers are entered by hand unless your tool supplies them.

## Agent feed

A server on `127.0.0.1:47615` that your agent can read from and, if you allow it, send suggestions to. Reads are read-only. Writes (ideas, flags, truth list, outreach, comments, calendar items, post records, metric updates) are validated, can be undone, and can require your approval. Expose it with a tunnel such as `cloudflared tunnel --url http://localhost:47615`. Every request needs the token shown in the app. Full reference: [../AGENT_FEED.md](../AGENT_FEED.md). A checklist for testing the whole section: [../CMO_TEST_GUIDE.md](../CMO_TEST_GUIDE.md).

## iPhone

A read-only Marketing tab syncs as one encrypted record when iCloud sync is on.

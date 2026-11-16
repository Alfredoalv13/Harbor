# Home and project dashboards

## Home

Home answers "what is the state of everything, and what is waiting on me?"

- **Pulse strip**: totals across the portfolio: asks waiting on you, open PRs, projects with failing CI, revenue and traffic if connected.
- **Lifted card**: the single project that needs you most right now, ordered by a shared *needs-you* score (questions waiting, failing CI, uncommitted work, staleness).
- **Compare**: pick projects and compare them as a board or as lines over twelve weeks.
- **Shipped**: the latest shipped item per project, parsed from recent commit messages.
- **The boxes**: one card per project with state, up to three chips, three KPIs and a sparkline.
- The sidebar has three states (full, rail, hidden). Hidden turns Home into a focus grid.

## Apps

A grid or list of every project. Open one to get its **dashboard** with these tabs:

| Tab | Shows | Needs |
|---|---|---|
| Overview | state, momentum, health pips, what needs you | folders |
| Code | commits, weekly activity, branch, uncommitted and unpushed work, PRs, CI | folders, GitHub for PR/CI |
| Revenue | MRR, subscribers, churn, revenue by plan, chart | Stripe or Lemon Squeezy |
| Traffic | visitors per day, sources, bounce rate, visit length | Plausible or Google Analytics |
| Conversations | Claude Code conversations and the last question | Claude Code source |
| Tasks | project tasks and notes ([guide](notes-and-tasks.md)) | none |
| Marketing | marketing tasks and the project's marketing items ([guide](marketing.md)) | none |
| Change log | what changed, by whom (you, Claude or another agent) | agent bridge or manual entries |
| Product doc | Markdown product document for the app | written by you or an agent |
| Founder's pitch | one self-contained HTML page explaining the app | written by you or an agent |

A missing source is shown as **not connected**, never as zero.

## Edit an app

Rename, choose an icon (or use the generated one), set kind, repo, site domain and GA4 property. Icons are stored locally.

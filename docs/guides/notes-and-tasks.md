# Notes and open tasks

## What it is for

Every project has a small **tasks and notes** space so the next step never lives only in your head, plus an **open work** view that pulls unfinished items out of your Claude Code conversations. Together they answer "what did I leave hanging?"

## Tasks and notes (per project)

- Add an item with the bar at the top. Choose **Task**, **Note** or **Idea**.
- **Board** (To do / Doing / Done) or **List** layout; the choice is remembered.
- Notes and ideas are not counted as open work; tasks that are not done are.
- The **Marketing** tab of a project has its own list for marketing work, with tags (Asset, Content, Copy revision, Campaign, Other).
- Items are stored locally and included in the iPhone snapshot when sync is on, so you can read them on the phone.
- Agents can add tasks through the agent bridge inbox ([BOT_INSTRUCTIONS.md](../BOT_INSTRUCTIONS.md)); you approve or reject them.

## Open tasks across projects

Home and the Landscape badges count open items. Sources:

1. Your own tasks (above).
2. **Claude Code tasks**: Harbor parses `TaskCreate`/`TaskUpdate` and `TodoWrite` task lists in your conversations and shows the ones left unfinished.
3. **Questions Claude is waiting on**: the last assistant message that ends in a question, or an `AskUserQuestion`, with no reply from you. These raise the project in the *needs you* ranking.

Clicking a question opens the conversation in the Claude desktop app when "entry points" is enabled there.

## Tips

- Treat the board as a launch list: keep *Doing* to one or two items per project.
- Convert a note to a task when it becomes actionable.
- Turn on notifications (Settings > Notifications) to be told when a question has been waiting for a long time.

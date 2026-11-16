# Harbor Marketing: test plan for the CMO agent

You are testing the new **Marketing** section of Harbor (Mac app, plus a read-only Marketing tab on iPhone and iPad). The goal is to find anything that is wrong, confusing, missing or slow, using real marketing work. You are not here to approve it. Break it.

**Rules while testing**
- The app never posts, replies or sends anything for you. You post and reply yourself, then record it in the app. If anything ever posts on its own, stop and report it as the top issue.
- Do not paste API keys, passwords or private customer data into the app.
- Back up before real data goes in: copy `~/Library/Application Support/Harbor/marketing.json` somewhere safe after each session.

## Part 1: Look around with demo content (15 minutes)

1. Open Harbor, click **Marketing** in the sidebar.
2. In the Library, click **Show me demo content** (or **Demo** in the toolbar). An orange banner confirms demo mode. Everything is invented and your real data is not touched. **Exit demo** returns to your real data; **Reset demo** restores the original demo.
3. Walk every tab and note whether you understand it without help:
   - **Library:** search, filter by category, language, status, VERIFY and HOLD. Open an idea: formats, flags, content check.
   - **Record:** reorder the queue, open the teleprompter (space starts and stops), copy the file name, read the file-name format.
   - **Calendar:** switch Week and Month, filter by channel, click an item, click **Schedule…**, plan the repost series (R0 to R5), look at the X spacing warnings.
   - **Posts:** open a post, switch between the 24h, 7d, 30d and Latest numbers, find the "due" markers.
   - **Scoreboard:** change the window, read "Double down", best and worst, the grouping tabs, account medians, followers.
   - **Inbox:** edit a drafted reply, copy it, mark replied or skipped.
   - **Outreach:** open items, note the competitor flagged from the skip list.
   - **Funnel:** weekly numbers, Founding 50 as X/50, "What brought them in".
   - **Truth list:** approved and banned claims, pricing, and the **Try a draft** box.
   - **Agent feed:** leave it off for now.
4. On iPhone or iPad (TestFlight build 15 or later), open the **Marketing** tab. It should show the same demo content (read only). Check every screen at phone size. Note anything cut off, unreadable or too slow.

## Part 2: Load real information (the real test)

Exit demo first. Then, in this order:

1. **Truth list.** (The agent can suggest entries too; see Part 3.) Enter the approved claims, banned claims and current pricing for each app. Use real ones. Then paste three real draft hooks into **Try a draft**: one clean, one with a banned claim, one with a wrong price. The banned claim must be flagged as blocking, and the wrong price as a warning.
2. **Library.** Click **Import ideas.json…** and choose the content studio's `ideas.json` (the 279 ideas). Check:
   - The import message at the top: how many were added, skipped, or noted.
   - IDs, app, category, language, hook, story brief, proof and the VERIFY and HOLD flags all look right on five random ideas, including at least two Spanish ones.
   - Import the same file again. Nothing should duplicate, and any status you changed should stay.
   - **If anything is blank or wrong, this is the most important bug.** Copy the notice text and send one sanitized sample row from the file.
3. **Statuses and queue.** Set 5 ideas to Ready. They should appear in **Record**. Mark one HOLD: it must not appear there.
4. **Record one.** Use the teleprompter and the suggested file name. Save a clip as `~/Desktop/HarborContent/raw/<that name>`. In Record, click **Mark recorded**. The idea should move to Recorded and the take should be logged.
5. **Calendar.** Schedule one real post per channel (X @acmestudio, X Lumen, X @founder, Instagram, LinkedIn, YouTube Shorts, TikTok). Put the two X posts 1 hour apart: you must get a spacing warning. Try scheduling a HOLD idea and an idea that uses a banned claim: both must be blocked. Plan one repost series and check the six dates are 1 to 2 months apart, with mirrored, new-hook and text versions in order.
6. **Posts.** When something really goes out, open it in the calendar and click **Mark posted** with its link. Check it lands in **Posts** and the idea becomes Posted (or Reposting for R1 and up).
7. **Numbers.** For X posts, enter views, likes, replies, reposts, saves, profile visits, link clicks and follows at the 24h, 7d and 30d marks. Leave some boxes empty. Check that empty means "unknown", not zero. Instagram and LinkedIn numbers should arrive on their own from Postiz within 10 minutes (**Agent feed > Read now** forces it).
8. **Inbox.** Add three comments by hand (two on X, one on LinkedIn), write replies, copy one, mark them replied and skipped. Reload the app: the state should hold.
9. **Outreach.** Add two Reddit threads and two X people, one reply in thread and one DM. Add a competitor to the skip list, then add an outreach item for that competitor: it must be flagged.
10. **Funnel.** Enter the last four weeks (visits, trials started, activated, Founding 50 sold, paid, revenue). Log two conversions and link one to a post and one to a thread. Check **What brought them in** and the Founding 50 bar.
11. **Scoreboard.** After you have about 10 posts with 7-day numbers, check that best and worst are what you expect, and that any post with at least 2× the account's median gets the flag.

## Part 3: The agent feed (an outside agent reading and suggesting)

The feed is how an agent reads the marketing data and **suggests** changes. It can never post, reply or send anything, and nothing it suggests takes effect until you click **Approve** in the app. Reference with an example for every request: `docs/AGENT_FEED.md`.

**Set up**
1. **Agent feed** tab: turn on **Serve the marketing data as JSON on this Mac**. Copy the token (Show, Copy) and give it only to the agent's secrets store, never into chats or documents.
2. Open a tunnel to port 47615. `cloudflared tunnel --url http://localhost:47615` gives an `https://….trycloudflare.com` address (`ngrok http 47615` also works if ngrok is free). Keep that window open. The address changes each time you restart it.
3. Give the agent the address. Check it: a request with no token must return **401**, with the token **200**: `curl -H "Authorization: Bearer <token>" https://<address>/v1/index`.
4. Turn on **Let the agent send suggestions** when you want it to write.

**Reading (GET).** `/v1/index`, `/v1/ideas`, `/v1/queue`, `/v1/calendar`, `/v1/posts`, `/v1/scoreboard`, `/v1/comments`, `/v1/outreach`, `/v1/funnel`, `/v1/truth`, `/v1/accounts` (followers and median views per account), `/v1/suggestions` (everything it sent, with status and timestamps), `/v1/all`. A missing number means **unknown**, never zero.

**Writing (`POST /v1/suggestions`).** Kinds: `ideaUpsert`, `ideaFlag`, `truthClaim`, `truthPrice`, `outreachItem`, `comment`, `draftReply`, `scheduleSuggestion`, `postRecord`, `metricUpdate`. Every response returns the suggestion id.

**Test these, in order**
1. **Ideas.** Have the agent send 20 ideas, then the 279 in batches. In **Agent feed > Suggestions from the agent**, a batch shows as one line ("N ideas, X new"). Click **Approve**. Check Library: ideas present, no duplicates. Send the same batch again: the response says `duplicateOf` or `existingIdeas`, and nothing changes.
2. **Your changes survive.** Change one idea's status and hook by hand, clear its VERIFY flag, then have the agent re-send it with different text. Approve. Your status, hook and flags must be unchanged.
3. **Flags.** The agent flags an idea HOLD with a reason. Approve. The idea shows HOLD, the reason is in its notes, and it can no longer be scheduled or queued. Then clear it the same way.
4. **Truth list.** The agent adds a banned claim and a price. Approve. Paste a draft using the banned claim into **Try a draft**: it must block. Have it send the same plan with a different price: it must fail with a message, not change the price.
5. **Comments and replies.** The agent sends a comment with a `url`, then a `draftReply` that uses that url. Approve both with **Approve all**: the reply appears as a draft on the comment, status still New. Nothing is sent anywhere.
6. **Outreach.** The agent adds a Reddit thread and an X DM. They land as To do. An item for a skip-listed competitor must be refused with a 422.
7. **Calendar.** The agent suggests a post that passes, one for a HOLD idea (must be refused with `block:`), and two X posts an hour apart on different X accounts (must come back with a `warn:` about spacing). Approve the good one and check the calendar.
8. **X posts.** The agent records one post each for `@founder`, `@acmestudio` and `@Lumen`. Check Posts. Sending the same link twice must not add it twice.
9. **Numbers.** The agent sends a metric update for an X post. Check that only the numbers it gave are set and the rest stay empty (unknown).
10. **Reject and undo.** Reject one suggestion. Approve another, then open **Decided** and click **Undo**: what it added disappears and what it changed is restored. Confirm `GET /v1/suggestions` shows approved, rejected and undone with timestamps.
11. **Accounts.** `GET /v1/accounts` lists all six channels' accounts (three on X) with followers and median views, and an account with no count shows no follower number rather than 0.
12. **Bad input.** Send a wrong token (401), an unknown `kind`, an idea id like `bad`, a `file://` link, and a body over 1 MB. Each must be refused with a clear message, and nothing may be queued.

## How to report a problem

One issue per message, in this format:

- **Where:** tab and screen (and Mac or iPhone or iPad, app version, TestFlight build)
- **What I did:** numbered steps
- **What I expected**
- **What happened:** exact text of any message, plus a screenshot
- **How bad:** *blocker* (lost or wrong data, something posted by itself, crash), *wrong* (a result is incorrect), *confusing* (works but unclear), or *nice to have*
- **Data:** for import or number problems, one sanitized sample row or value

Also send, at the end, a short list of: what you could not figure out without help, what you expected that is missing, and your top three requests.

## Already known, so no need to report

- The phone is read only by design. Scheduling, editing and importing happen on the Mac.
- The `ideas.json` field names are matched loosely because the file's exact layout was not available. Unmatched fields are reported in the import message.
- "R0 to R5" is built as the original plus five reposts (six posts), with gaps of 1, 2, 1, 2 and 2 months. Tell us if you want different gaps or order.
- X numbers are entered by hand until Postiz supports X.
- LinkedIn follower counts and per-post numbers are not available from Postiz's personal scope.
- Demo prices ($49 and $79) are placeholders.
- A price that already exists with a different value is never changed by the agent; change it yourself in the Truth list.
- Instagram reports 0 for everything in a post's first day; the app keeps that as unknown until a real number arrives.
- Tunnel addresses from `cloudflared` change every time it restarts.

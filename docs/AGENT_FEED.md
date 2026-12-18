# Harbor Marketing: agent feed

A local JSON service in the Mac app (Marketing > Agent feed). It listens on `127.0.0.1` only; expose it with a tunnel (`cloudflared tunnel --url http://localhost:47615`, or ngrok). Every request needs the token (Marketing > Agent feed > Show / Copy).

```
BASE=https://<your-tunnel-address>        TOKEN=<token>
curl -H "Authorization: Bearer $TOKEN" $BASE/v1/index
```

**What an agent can never do:** post, reply, send or schedule anything outside Harbor. Reads are read-only. Writes go to `POST /v1/suggestions`, only while "Let the agent send suggestions" is on, and **each one waits for the owner's Approve**. The owner can reject one, or undo an approval. A wrong or missing token gets 401; after 20 wrong tries in a minute further wrong tries get 429 (a correct token always works).

In every document, **a metric that is missing is unknown, not zero.** Instagram's first-day zeros from Postiz are stored as unknown until a real number arrives.

## Reading (GET)

| Endpoint | What it returns |
|---|---|
| `/v1/index` | endpoint list, counts, whether suggestions are accepted |
| `/v1/ideas` (`?status=ready`) | the content library |
| `/v1/queue` | the recording queue with the next file name and raw path |
| `/v1/calendar` | scheduled items, spacing rule, repost settings |
| `/v1/posts` (`?window=d7`) | the posting log with metrics per window, and which numbers are due |
| `/v1/scoreboard` (`?window=h24\|d7\|d30\|latest`) | best/worst, groupings, double-down posts, account medians |
| `/v1/comments` (`?status=new`) | the inbox |
| `/v1/outreach` | outreach items and the skip list |
| `/v1/funnel` | weeks, totals, revenue by app, conversions, attribution |
| `/v1/truth` | approved and banned claims, pricing |
| `/v1/accounts` | every channel and account: followers (latest, as-of, change), median views (7d and latest), posts logged, last post |
| `/v1/suggestions` (`?status=pending\|approved\|rejected\|undone\|failed`) | every suggestion with status, received and decided timestamps, result and checks |
| `/v1/all` | everything in one document |

```
curl -H "Authorization: Bearer $TOKEN" "$BASE/v1/accounts"
curl -H "Authorization: Bearer $TOKEN" "$BASE/v1/suggestions?status=pending"
```

## Writing: `POST /v1/suggestions`

Send one object, a list, or `{"suggestions":[...]}` (up to 20 items, body up to 1 MB). The response is `202`:

```json
{"accepted": 1, "duplicates": 0, "status": "waiting for approval in Harbor",
 "suggestions": [{"id": "6F2C…", "kind": "ideaUpsert", "status": "pending", "newIdeas": 270, "existingIdeas": 9}]}
```

Every item returns its `id`. Sending the same content again returns `duplicateOf` (the id already waiting) instead of queuing it twice. A bad item rejects the whole request with `422` and an `error`. Look up what happened later with `GET /v1/suggestions`.

### ideaUpsert: add ideas (one, or a batch of up to 300 in one suggestion)

Matched by `id`. Approving never creates duplicates and **never changes the status, flags, category, language or any text you already have**. It only adds ideas that are new, fills blank fields, and adds missing formats. New ideas start as `idea` or `ready`. Use `ideaFlag` to change flags.

```
curl -X POST $BASE/v1/suggestions -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{
  "kind": "ideaUpsert",
  "ideas": [{"id": "SP-001", "app": "Sprout", "category": "tips", "language": "English",
             "hook": "Water on a schedule, not on a hunch", "storyBrief": "Show the reminder arriving…",
             "proof": "Reminder on the lock screen", "formats": ["video", "mirrored", "newHook", "text"],
             "flags": ["VERIFY"], "status": "ready"}]}'
```
`category`: tips, how-tos, comparisons, myths, ai, promo. `formats`: video, mirrored, newHook, image, carousel, text. In the app, **Approve** on a batch adds all of them; **Approve all N** approves everything waiting.

### ideaFlag: set or clear HOLD or VERIFY (a reason is required)

```
curl -X POST $BASE/v1/suggestions -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"kind":"ideaFlag","ideaId":"SP-014","flag":"HOLD","set":true,"reason":"Pricing changed, claim is out of date"}'
```
Use `"set": false` to clear. The reason is added to the idea's notes.

### truthClaim and truthPrice

```
-d '{"kind":"truthClaim","app":"Sprout","text":"Works offline","type":"approved","note":"Verified 2026-10-27"}'
-d '{"kind":"truthPrice","app":"Sprout","plan":"Early access","price":"$19 once","currency":"USD","code":"EARLY19","note":"Seats 1 to 50"}'
```
A claim already on the list is a no-op. A price for a plan that exists with a **different** price is not applied (change it yourself in the Truth list). Banned claims are enforced at once in the content check.

### outreachItem

```
-d '{"kind":"outreachItem","platform":"reddit","url":"https://reddit.com/r/macapps/comments/abc","person":"u/sam","action":"thread","draft":"I use Sprout for that…","app":"Sprout"}'
```
`platform`: reddit or x. `action`: thread or dm. It lands in Outreach as **To do**. A competitor on the skip list is refused at once (`422`).

### comment, and draftReply by id or url

```
-d '{"kind":"comment","platform":"x","account":"@acmestudio","postLink":"https://x.com/acmestudio/status/1","author":"kai","text":"Does it work offline?","url":"https://x.com/kai/status/9"}'
-d '{"kind":"draftReply","comment":"https://x.com/kai/status/9","draft":"Yes, fully offline."}'
```
The `comment` response includes `commentId` (the same url always gives the same id). `draftReply` accepts that id, the comment's url, or an id/url of a comment suggestion that is still waiting; approve the comment first (**Approve all** does it in order). A draft is only text for you to send yourself.

### scheduleSuggestion

```
-d '{"kind":"scheduleSuggestion","ideaId":"SP-001","channel":"x","account":"@founder","datetime":"2026-11-12T15:00:00-05:00","version":"text"}'
```
`version`: original, mirrored, newHook, text (original means video on Instagram, YouTube and TikTok, text on X and LinkedIn). The same checks as the app run when it arrives, and the results come back in `checks`:
`block:` HOLD or a banned claim (the request is refused with `422`), `warn:` VERIFY, an unlisted price, a missing format, or X posts closer than the spacing rule (default 4 hours) to another X account's post. Approving accepts the warnings; a block is checked again at approval and fails the suggestion if it now applies.

### postRecord: log a post you made outside Postiz

```
-d '{"kind":"postRecord","account":"@founder","link":"https://x.com/founder/status/5","text":"Watered everything on time today","ideaId":"SP-001","version":"text","postedAt":"2026-10-27T14:30:00-05:00"}'
```
`account`: `@founder`, `@acmestudio`, `@Sprout` or any other tracked account. The same link is never added twice. If a matching item is on the calendar it is marked posted and the idea moves to Posted.

### metricUpdate

```
-d '{"kind":"metricUpdate","post":"https://x.com/acmestudio/status/1","window":"d7","metrics":{"views":900,"likes":12,"profileVisits":40}}'
```
`window`: h24, d7, d30 or latest. Whole numbers only; leave out what you do not know.

## Undo

In the app, Marketing > Agent feed > **Decided**: **Undo** on an approved suggestion removes what it added and restores what it changed. Ideas that posts already use are kept.

# Phone sync: snapshot contract and setup

The Mac app is the only writer. It publishes a derived snapshot of the portfolio to the user's private CloudKit database, and the iPhone app reads it. Code: `mac/Harbor/Sources/HarborSync` (schema, publisher, CloudKit store) and `Sources/Harbor/SyncCoordinator.swift` (mapping from live app data, debounce, Settings status).

## Records (zone `Harbor`, container `iCloud.dev.example.harbor`)

| Type | Record name | Fields |
|---|---|---|
| `Project` | `project.<id>` | `schema` Int, `hash` String, `updatedAt` Date, `payload` encrypted Bytes (JSON `ProjectSnapshot`) |
| `Portfolio` | `portfolio` | same fields, payload is JSON `PortfolioSnapshot` (attention order, urgent count, hidden, removed, user tasks, Mac name, scan time) |

- `payload` uses `encryptedValues`, so the server holds ciphertext only.
- Removed projects have their record deleted. Hidden projects stay, listed in `Portfolio.hidden`.
- `hash` is SHA-256 of the canonical JSON. The publisher skips records whose hash is unchanged, and `Portfolio.generatedAt` is excluded from its hash.
- `nil` for `prs`, `revenue` and `traffic` means "not connected". Readers must never show it as zero.
- Never included: API keys, source code, file paths, transcripts, customer data. Question text is optional (Settings > iPhone).
- Versioning: `SnapshotSchema.version` and `minReader`. A reader below `minReader` must ask the user to update the app.

## Turning it on (one-time, needs your Apple Developer account)

1. In the developer portal, register iCloud container `iCloud.dev.example.harbor` and add it to App ID `dev.example.harbor` with CloudKit enabled.
2. Create a Developer ID provisioning profile for that App ID and embed it as `Contents/embedded.provisionprofile` in the app.
3. Sign with `tools/Entitlements.cloudkit.plist` instead of `Entitlements.plist` (`tools/notarize.sh` still uses the old one).
4. Run once, turn on Settings > iPhone > Sync through iCloud. Record types are created on first save in the Development environment; deploy the schema to Production in the CloudKit console before shipping.

The ad-hoc build from `tools/make_app.sh` has no iCloud entitlement; the toggle is disabled there and nothing touches CloudKit.

## Phone edits (tasks and notes)
The phone can add, tick, edit, add context to and delete the user's own tasks and notes. Nothing else is writable from the phone.

- Each device writes one record, `edits.<device id>`, of type `Portfolio` (so no new CloudKit schema). Its payload is an `EditBatch`: every `NodeEdit` the Mac has not confirmed yet. The Mac never writes it, and the phone never writes `portfolio`, so no record has two writers.
- The Mac polls the zone every 20 seconds with a change token (`SyncCoordinator.pollEdits`), applies each edit id once (`AppModel.applyPhoneEdit`), remembers applied ids on disk, and lists them in `Portfolio.appliedEdits`.
- The phone shows its own edits at once by laying the queue over the Mac's nodes (`PhoneStore.overlay`), and drops an edit when its id shows up in `appliedEdits`. Offline edits stay queued.
- `add` carries the id the new node must get, so the same node exists on both sides. Edits are field-level (`update` only sends fields that changed), so a phone edit and a Mac edit to different fields of one task both survive.
- Needs the Mac app updated as well: an old Mac app ignores `edits.*` records.

## App order (shared by Mac, iPhone and iPad)
One manual order of the apps, set by dragging on any device.

- The Mac publishes it as `Portfolio.manualOrder` (project ids, hidden and removed left out) with `manualOrderStamp`. The stamp is milliseconds since 1970 (`OrderStamp`); a new reorder is always stamped later than the order it was made from.
- A phone that reorders writes `EditBatch.order` and `orderStamp` into its own `edits.<device>` record. These are separate fields, not a `NodeEdit`, so an older Mac still reads the task edits.
- Newest stamp wins. The Mac applies a phone order only if its stamp is newer than the Mac's own (`AppModel.applyPhoneOrder`), then republishes. The other devices pick it up from `Portfolio`.
- The phone shows its own order at once and drops it when `manualOrderStamp` reaches its stamp. The phone's "My order" sort (the default) uses it; dragging works there when search is empty and hidden apps are not shown.
- Clocks: stamps use each device's clock, bumped past the last known stamp, so a slow clock cannot lose to an older order.

## Change log, product doc and founder's pitch (Mac, iPhone, iPad)
The three per-app documents (see `docs/CHANGELOG_PROTOCOL.md`) sync to the phone as one record per app.

- Record `docs.<project id>`, type `Portfolio` (so no new CloudKit schema), payload `AppDocsSnapshot`: the newest 200 change-log entries (`changeTotal` says if more exist), `product` (Markdown) and `pitch` (HTML) with their modification times. A pitch over 600 KB is not sent (`pitchTooLarge`); a product doc over 200 KB is skipped. Projects with nothing to show get no record; a record is deleted when its project loses everything or is removed.
- Built by `AppDocsBuilder` from `~/Harbor Agent/worklog` and `apps/<app>/`. The Mac checks those folders every 15 seconds while sync is on and republishes when they change, so a log entry written by an agent reaches the phone within about a minute.
- Settings > iPhone > "Include change logs, product docs and pitches" turns it off (default on). Like everything else, the payload is in an encrypted field.
- The phone shows them as three tabs on the project screen (Change log, Product doc, Founder's pitch), read-only, cached for offline use. The product doc and pitch open in a full-screen reader; the pitch keeps its own scripts but has no access to the app, and its links open in the browser.
- Phone builds from before this change read every non-`edits.` Portfolio record as the portfolio, so after the Mac updates they can briefly show no portfolio data until the phone app is updated. Update the iPhone app together with the Mac.

## Not built yet
Pairing code, device heartbeat, CloudKit subscriptions on the phone, "remove my data from iCloud".

## iPhone app (phase 3)
Code: `mac/Harbor/Sources/HarborMobile` (all views and the store, cross-platform SwiftUI, tested with `swift test`) and `ios/HarborMobile` (a thin Xcode app target generated by XcodeGen).

```bash
cd ios/HarborMobile && xcodegen generate && open HarborMobile.xcodeproj
```

In Xcode, pick your phone and Run; automatic signing registers the iCloud container for the iOS app. Without a Mac that publishes, use "Try it with sample data".

Screens built: onboarding (welcome, iCloud check, find your Mac), Today, Projects (search, sort, show hidden), Project detail (Overview, Code, Revenue, Traffic, Chats, Tasks, Change log, Product doc, Founder's pitch, question sheet), Settings (Mac status, hidden projects, forget this Mac). Data is cached on the phone, so the app works offline.

Pairing uses the shared Apple ID, not a code. Staleness shows as "last change from your Mac", because the Mac only rewrites records when something changes; a heartbeat record is still to do.

## Marketing record

The Mac publishes the Marketing hub to the phone as one more `Portfolio`-type record named `marketing` (no new CloudKit schema, payload encrypted like the others). It is a trimmed, read-only `MarketingSnapshot` (`Sources/HarborMarketing/MarketingSnapshot.swift`): all ideas, the recording queue, the calendar window, the latest posts with their numbers, comments with drafts, outreach, funnel weeks, the product truth list, and precomputed scoreboards. File paths are stripped, long text is cut, and it is kept under 700 KB. The hash ignores the build time, so an unchanged hub is never re-sent. The phone shows it in the Marketing tab, read only. Settings > iPhone > "Include Marketing" turns it off, which deletes the record.

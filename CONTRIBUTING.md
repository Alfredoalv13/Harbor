# Contributing to Harbor

Thanks for helping. Harbor is small enough that one person can understand all of it; please keep it that way.

## Ground rules

1. **No secrets, no personal data.** Never commit keys, tokens, team ids, personal paths or real customer data. Demo data must be fictional (see `HarborMarketing/DemoContent.swift`, `HarborMobile/SampleData.swift`, `landscape/src/projects.sample.json`).
2. **Read-only integrations.** New connectors must only read. Anything that writes to a third-party service needs an explicit discussion first.
3. **Unknown is not zero.** If a metric is not connected or not available, show "not connected" rather than 0.
4. **Tests for logic.** Pure logic lives in Swift packages with tests (`mac/Harbor/Tests`). UI-only changes do not need tests but should be described with a screenshot in the PR.

## Setup

```bash
cd landscape && npm ci
cd ../mac/Harbor && swift build && swift test
```

Run the app against the freshly built web bundle:

```bash
cd landscape && npm run build
cd ../mac/Harbor && HB_DIST=../../landscape/dist swift run Harbor
```

Handy environment variables for development: `HB_DIST` (web bundle folder), `HB_MARKETING_FILE` (use another marketing data file), `HB_SCANNER` (scanner script path), `HB_VIEW` / `HB_SECTION` / `HB_MKTAB` (open on a given screen).

## Project map

| Path | Purpose |
|---|---|
| `mac/Harbor/Sources/Harbor` | SwiftUI Mac app |
| `.../HarborConnectors` | Stripe, Lemon Squeezy, Plausible, GA4 connectors, Keychain, connection tester |
| `.../HarborMarketing` | Marketing data model, planner, importers, agent feed server |
| `.../HarborSync` | Snapshot contract, CloudKit, change log, agent export/inbox |
| `.../HarborDesign` | Tokens and shared components |
| `.../HarborMobile` | iPhone/iPad UI |
| `landscape/` | React + three.js scenes |
| `tools/` | Build, release, scanner and change-log scripts |

## Adding a connector

1. Implement `Connector` in `HarborConnectors` (see `StripeConnector.swift`), GET-only, with a `MockHTTP` test.
2. Register it in `ConnectorHub.swift` and `ConnectionTester.swift`.
3. Add a `SourceGuide` in `WizardView.swift` (and `landscape/src/ui/Wizard.tsx`) listing the exact minimum permissions.
4. Document it in `docs/guides/connections.md`.

## Renaming the project

The name is intentionally a placeholder. To rename, replace `Harbor` (code, docs, bundle id `dev.example.harbor`, iCloud container `iCloud.dev.example.harbor`) and rename the `Harbor*` directories and targets. Replace `assets/icon` and `landscape/public` with your own artwork.

## Pull requests

Small, focused PRs with a clear description. Run `swift test` and `npx tsc --noEmit` first. Be kind in reviews.

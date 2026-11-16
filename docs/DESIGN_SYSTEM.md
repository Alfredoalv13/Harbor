# Design system

`mac/Harbor/Sources/HarborDesign` is the one place for Harbor's look. It builds for macOS and iOS and has no app dependencies.

- `Tokens.swift`: Ember colors (light and dark, signals, label-on-orange near-black), app icon colors (`AppColor`, stable per project id), spacing, radii, brand fonts (fall back to system faces when not bundled).
- `CardModel.swift`: pure logic that turns a neutral `HarborProjectInput` into a `HarborCardModel`: card state, needs-you chips (max 3), three KPI slots, latest shipped item parsed from the last commit, health (same rule as the web dashboard), and the needs-you score used to decide which box is lifted.
- `Components.swift`: `AppIconTile`, `SignalPill`, `HealthPips`, `Sparkline`, `KPIStrip`, `HarborCardView` (the corner card).

The Mac maps its scan in `Sources/Harbor/ProjectMapping.swift`; the iPhone maps its snapshot in `Sources/HarborMobile/HarborMapping.swift`. The iPhone's `Brand` colors forward to `HarborColor`, so the two apps share one palette. Today and Apps show the same corner card (`HarborCardView`), and the app detail screen has the same header (icon, state, KPIs, health ring), a Next pill, an open-loops timeline, latest shipped, and Health, explained.

The snapshot gained optional fields (weekly chats and commits, hasRepo, lastActivityAt) so the phone can draw the same sparkline, momentum and active time. Older snapshots still decode.

Mac Home (`HomeView.swift`): pulse strip, lifted card, Compare (Board or Lines) and Shipped, then the boxes. The sidebar has three states (full, rail, hidden); hidden turns Home into a focus grid. State is saved in UserDefaults (`sidebar.mode`, `home.compare`, `home.tab`, `home.metric`). Shortcuts: ⌃⌘S cycles the sidebar, ⌘1 to ⌘4 go to Home, Landscape, Apps, Connections.

Native screens (all use HarborDesign): `HomeView`, `AppsView`, `ConnectionsView`, `DashboardView` + `DashboardParts` (six tabs and Health, explained). The web scene stays alive underneath as the data source and for Landscape; the setup wizard is native too (`WizardView.swift`: overview, one step per source with keys going to the Keychain, project mapping, summary). The Mac app now owns the project mapping (`mapping.json`; the first launch copies it from the old web storage), and the web page is told the wizard is done so it never opens its own. When the web side tries to open its own dashboard, cards or connections screen, the app redirects to the native one (`AppModel.handle`, case "screen").

Not done yet: removing the unused web wizard, dashboards and cards code from the landscape app, bundling Bricolage Grotesque and JetBrains Mono, Dynamic Type in the card (sizes are fixed for now), and the scanner changes for a list of recent features and fixes.

## iPhone Landscape tab
The Landscape tab hosts the same 3D scene as the Mac (Islands, Town, Port) in a WKWebView, served from the bundled `landscape/dist` through a `hb://app/` scheme handler. The scene is built by a pre-build script in `ios/HarborMobile/project.yml`. Native controls sit on top: lens picker, signal filter menu, day/night toggle, reset camera, waiting and CI chips, and a peek card for the tapped box (Open goes to the app detail screen). Low Power Mode shows a placeholder with "Show it anyway". Snapshot data is mapped to the scene's scan format by `SceneData` (sorted keys, so the page only reloads on real changes).

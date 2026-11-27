# Design system

`mac/Harbor/Sources/HarborDesign` is the one place for Harbor's look. It has no app dependencies.

- `Tokens.swift`: Ember colors (light and dark, signals, label-on-orange near-black), app icon colors (`AppColor`, stable per project id), spacing, radii, brand fonts (fall back to system faces when not bundled).
- `CardModel.swift`: pure logic that turns a neutral `HarborProjectInput` into a `HarborCardModel`: card state, needs-you chips (max 3), three KPI slots, latest shipped item parsed from the last commit, health (same rule as the web dashboard), and the needs-you score used to decide which box is lifted.
- `Components.swift`: `AppIconTile`, `SignalPill`, `HealthPips`, `Sparkline`, `KPIStrip`, `HarborCardView` (the corner card).

The Mac maps its scan in `Sources/Harbor/ProjectMapping.swift`.


Mac Home (`HomeView.swift`): pulse strip, lifted card, Compare (Board or Lines) and Shipped, then the boxes. The sidebar has three states (full, rail, hidden); hidden turns Home into a focus grid. State is saved in UserDefaults (`sidebar.mode`, `home.compare`, `home.tab`, `home.metric`). Shortcuts: ⌃⌘S cycles the sidebar, ⌘1 to ⌘4 go to Home, Landscape, Apps, Connections.

Native screens (all use HarborDesign): `HomeView`, `AppsView`, `ConnectionsView`, `DashboardView` + `DashboardParts` (six tabs and Health, explained). The web scene stays alive underneath as the data source and for Landscape; the setup wizard is native too (`WizardView.swift`: overview, one step per source with keys going to the Keychain, project mapping, summary). The Mac app now owns the project mapping (`mapping.json`; the first launch copies it from the old web storage), and the web page is told the wizard is done so it never opens its own. When the web side tries to open its own dashboard, cards or connections screen, the app redirects to the native one (`AppModel.handle`, case "screen").

Not done yet: removing the unused web wizard, dashboards and cards code from the landscape app, bundling Bricolage Grotesque and JetBrains Mono, Dynamic Type in the card (sizes are fixed for now), and the scanner changes for a list of recent features and fixes.

# First-run onboarding

The first time Harbor opens with nothing set up, it walks you through every section. Everything can be skipped, and nothing is uploaded.

## The flow

1. **Welcome.** Take the tour, try sample data, or skip.
2. **Depth.** Full tour (10 steps), Essentials (5 steps: Archipelago, Home, Apps, Tasks, Connections), or Just connect (straight to setup).
3. **The tour.** One card per step, with Back, Next and Skip tour on each. Coach steps leave the app clickable so you can try the hint. The first and last steps are full cards.

   | Step | Section |
   |---|---|
   | 1 | How Harbor works: local and read-only |
   | 2 to 4 | Landscape: Archipelago, Container port, Small town |
   | 5 | Home |
   | 6 | Apps and dashboards |
   | 7 | Notes and tasks |
   | 8 | Marketing |
   | 9 | Connections |
   | 10 | Optional extras: iPhone sync and the agent bridge |

4. **Setup.** After the last step Harbor opens the setup wizard (projects folder, then each source, then your projects). Every source can be skipped and added later from Connections.

## Leaving early

Esc or **Skip tour** opens a dialog:

- **Keep going** returns to the step.
- **Resume later** saves the step. A *Resume the tour* chip on Home brings you back to it.
- **Skip for good** hides the chip and never starts the tour on its own again.

## Sample data

Until you connect a projects folder, Harbor shows a fictional portfolio so every screen has something in it. It is never saved to your Mac's scan, never published to iCloud or the agent folder, and is replaced by your own projects after the first scan. Turn it off in Settings, General, Onboarding.

## Replaying

- **Help, Harbor Tour** replays from the start or from one chapter (Landscape views, Home, Apps and dashboards, Notes and tasks, Marketing, Connections, iPhone and agents).
- **Settings, General, Onboarding** has *Replay onboarding* and the switches for the chip and for sample data.
- **Help, Reset Onboarding Progress** forgets what you did, so the tour offers itself on the next launch.

## For contributors

- Copy and order live in `mac/Harbor/Sources/Harbor/Onboarding.swift` (`Tour.all`). Add or reorder steps there; the step counts, the Essentials subset and the Help chapters follow.
- Views are in `OnboardingViews.swift`. The sample portfolio is `SampleScan.swift` (same shape as `landscape/src/projects.sample.json`).
- Progress is stored in `UserDefaults` under `onboarding.*`.
- Keep step copy free of durations. Long-sounding tours get skipped, and a test enforces it.
- To review the screens without launching the app: `HB_SHOTS_DIR=/tmp/shots swift test --filter OnboardingSnapshotTests`.

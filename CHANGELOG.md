# Changelog

All notable changes to Harbor are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Fixed
- The 3D scene and the app could not talk to each other, so the first-run tour never started and sample data never loaded. The message channel is named consistently now (found by launching the built app).
- The Archipelago view showed empty sea with the sample portfolio, because its islands are built from the data the scene starts with. The sample now loads with the scene.
- Closing the tour and replaying a chapter could leave no way back; the Resume chip now appears whenever there is a place to resume.
- Marketing empty state no longer refers to a specific studio's idea file.

### Added
- Continuous integration: type-check and build the 3D scene, build the Mac app and run its tests on every pull request.
- This changelog, and README screenshots.
- Sample dates move with the clock, so the sample portfolio never looks stale.

### Changed
- Reworded leftover companion-device wording in code comments. No behaviour change.

## [0.1.0] - 2026-11-27

First public release. Mac only, macOS 14 or later, Apple Silicon and Intel. Not notarized: see the README for the first-launch steps.

### Added
- Landscape views: Archipelago, Container port and Small town.
- Home, per-app dashboards, and notes and tasks pulled from Claude Code conversations.
- Marketing desk: ideas, recording queue, calendar, posts, scoreboard, inbox, outreach, funnel, truth list and agent feed.
- Bring-your-own connections (read-only, keys in the Keychain): GitHub, Stripe, Lemon Squeezy, Plausible and Google Analytics.
- Skippable first-run tour of every section, depth picker (full, essentials, just connect), resume later, skip for good, and replay from the Help menu.
- A fictional sample portfolio, shown until a projects folder is connected. It is never published or synced.
- Optional agent bridge: a sanitized export folder and a write inbox for your own AI agent.
- MIT license, security policy, contributing guide and issue templates.

[Unreleased]: https://github.com/Alfredoalv13/Harbor/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/Alfredoalv13/Harbor/releases/tag/v0.1.0

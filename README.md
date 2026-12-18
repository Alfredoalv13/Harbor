# Harbor

**A Mac ops center for people who build many things at once.**
Harbor shows every project you are working on as an island, a town building or a shipping container, with its real status: commits, open pull requests, CI, unanswered Claude Code questions, open tasks, revenue and traffic. It tells you what is waiting on *you*.

![License: MIT](https://img.shields.io/badge/license-MIT-orange) ![Platform: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey) ![Status: pre-release](https://img.shields.io/badge/status-pre--release-yellow)

> **Status: pre-release.** It builds and passes its tests, but there are no signed or notarized downloads yet. You build it yourself with the steps below. Forking under your own name? See [CONTRIBUTING.md](CONTRIBUTING.md#renaming-the-project).

Everything runs locally. Your keys live in the macOS Keychain, scans are read-only, and nothing is sent to any server of ours (there is none).

## Screenshots

These use the built-in sample portfolio and demo content, so nothing here is real data.

| | |
|---|---|
| ![Archipelago view with the first-run tour](docs/images/04-archipelago-tour.jpg) | ![Container port view](docs/images/05-container-port.jpg) |
| **Archipelago**: every project is an island, with badges for what needs you. | **Container port**: projects as container stacks, a pipeline at a glance. |
| ![Small town view](docs/images/06-small-town.jpg) | ![Home](docs/images/07-home.png) |
| **Small town**: buildings with smoke, flags and lamps. | **Home**: what needs you first, and how every project is moving. |
| ![App dashboard](docs/images/08-app-dashboard.png) | ![Marketing desk in demo mode](docs/images/09-marketing-demo.png) |
| **App dashboards**: health, what needs attention, tasks and notes. | **Marketing**: ideas, calendar, posts and numbers, shown here in demo mode. |

The first launch opens a short, skippable tour:

![Welcome screen](docs/images/01-welcome.png)

## What is inside

| Section | What it is for | Guide |
|---|---|---|
| **Archipelago view** | Every project as an island in one sea, grouped by kind. See at a glance what is alive, stale or on fire. | [docs/guides/landscape-views.md](docs/guides/landscape-views.md) |
| **Container port view** | Projects as container stacks and ships. Good for "what is shipping, what is stuck". | [docs/guides/landscape-views.md](docs/guides/landscape-views.md) |
| **Small town view** | Projects as buildings with attention props (smoke, lamps, flags) for things that need you. | [docs/guides/landscape-views.md](docs/guides/landscape-views.md) |
| **Home** | Pulse strip, the one project that needs you most, compare and shipped lists. | [docs/guides/home-and-apps.md](docs/guides/home-and-apps.md) |
| **Apps / project dashboards** | Overview, code, revenue, traffic, conversations, tasks, marketing, change log, product doc, founder's pitch. | [docs/guides/home-and-apps.md](docs/guides/home-and-apps.md) |
| **Notes and open tasks** | Per-project tasks and notes (board or list), plus the unfinished tasks and questions pulled from your Claude Code conversations. | [docs/guides/notes-and-tasks.md](docs/guides/notes-and-tasks.md) |
| **Marketing** | Idea library, recording queue, calendar, posts, scoreboard, inbox, outreach, funnel, truth list and an agent feed. | [docs/guides/marketing.md](docs/guides/marketing.md) |
| **Connections** | GitHub, Stripe, Lemon Squeezy, Plausible, Google Analytics 4 and Claude Code, all bring-your-own-account. | [docs/guides/connections.md](docs/guides/connections.md) |
| **First-run onboarding** | A skippable tour of every section, then setup. Replay any time from Help. | [docs/guides/onboarding.md](docs/guides/onboarding.md) |
| **Agent bridge** | A sanitized, live export plus a write inbox so your own AI agents can read your portfolio and log work. | [docs/BOT_INSTRUCTIONS.md](docs/BOT_INSTRUCTIONS.md) |

Before you connect anything you can still explore: the first launch shows a fictional sample portfolio, and Marketing has a demo mode with invented content.

## Requirements

- macOS 14 or later, Xcode 15+ / Swift 5.9+ (built and tested with Xcode 26)
- Node 18+ (for the 3D landscape bundle)
- Optional: `gh` (GitHub CLI), and `xcodegen` plus an Apple Developer account only if you want to sign and notarize your own build

## Download

Get the latest `Harbor-<version>-macos.zip` from the [Releases page](https://github.com/Alfredoalv13/Harbor/releases). It runs on Apple Silicon and Intel Macs with macOS 14 or later.

The app is **not notarized** (there is no paid developer account behind this project), so macOS blocks it the first time:

1. Unzip it and drag **Harbor** to your Applications folder.
2. Open it once. macOS says it cannot verify the app.
3. Open **System Settings, Privacy & Security**, scroll down and press **Open Anyway** next to Harbor, then confirm.

Prefer the terminal? `xattr -dr com.apple.quarantine /Applications/Harbor.app` does the same thing. Check the download against the `.sha256` file on the release page, or [build it yourself](#quick-start), which needs no trust at all.

## Quick start

```bash
git clone <your fork or this repo> harbor && cd harbor
tools/make_app.sh --install      # builds the web scene and the Mac app into ~/Applications/Harbor.app
open ~/Applications/Harbor.app
```

Or run it from the terminal while developing:

```bash
cd landscape && npm ci && npm run build
cd ../mac/Harbor && swift run Harbor
```

Then open **Connections** and follow the wizard. Full walkthrough: [docs/SETUP.md](docs/SETUP.md).

To try only the 3D scene in a browser (no Mac app needed):

```bash
cd landscape && npm ci && npm run dev   # http://127.0.0.1:5173, shows the sample portfolio
```

## Privacy and security in one paragraph

Keys are stored in the macOS Keychain, never in files. Harbor only issues read-only requests to Stripe, Lemon Squeezy, Plausible and Google Analytics (GET, plus Google Analytics report queries), and reads GitHub through `gh` or a read-only fine-grained token. Local scans read git history, folder names and Claude Code conversation metadata (titles, timestamps, task lists, the last question) and never upload them. Details and reporting: [SECURITY.md](SECURITY.md).

## Repository layout

```
mac/Harbor/          Swift package: the Mac app and its libraries (design, connectors, sync, marketing)
mac/HarborApp/       xcodegen project for signed builds
landscape/           React + three.js 3D scenes (archipelago, town, port), loaded in a WKWebView
tools/               build, release, scanner and agent change-log scripts
docs/                guides and design documents
```

## Tests

```bash
cd mac/Harbor && swift test        # 200+ tests
cd landscape && npx tsc --noEmit   # type-check the web scene
```

## License

[MIT](LICENSE). Why MIT rather than Apache-2.0 is in [docs/LICENSE-NOTES.md](docs/LICENSE-NOTES.md).

# Setup

## 1. Build

```bash
tools/make_app.sh --install     # web scene + release Swift build, creates build/Harbor.app and copies it to ~/Applications
```

`make_app.sh` produces an unsigned app for personal use. macOS may ask you to right-click > Open the first time.

For development, run from the terminal instead:

```bash
cd landscape && npm ci && npm run build
cd ../mac/Harbor && swift run Harbor
```

## 2. First launch

Open the app. A skippable tour of every section comes first ([guides/onboarding.md](guides/onboarding.md)), then the setup wizard below. The welcome wizard (also reachable from **Connections**) walks through the sources in a sensible order. You can skip everything and add sources later. Nothing is uploaded anywhere; see [SECURITY.md](../SECURITY.md).

1. **Folders**: choose the folder that contains one sub-folder per project (for example `~/Projects`), and the GitHub user or organisation names that own your repos. Press *Test connection*, then *Scan now*. macOS asks once for permission to read Desktop/Documents folders.
2. **Claude Code** (optional): nothing to paste. Harbor reads conversation metadata from `~/.claude/projects`.
3. **GitHub** (optional): easiest is the GitHub CLI (`brew install gh && gh auth login`). Or paste a fine-grained token with *Pull requests: read* and *Actions: read*.
4. **Revenue** (optional): Stripe restricted key or Lemon Squeezy API key.
5. **Traffic** (optional): Plausible Stats API key, or a Google Analytics 4 service account.
6. **Projects**: map each folder to its repo, site domain and GA4 property id; hide or remove projects you do not want to see.

Step-by-step instructions for each service, including the exact minimum permissions, are in [guides/connections.md](guides/connections.md).

## 3. Optional: iPhone companion and signed releases

You need an Apple Developer account and `xcodegen` (`brew install xcodegen`).

```bash
cp .env.example .env     # fill in HARBOR_TEAM_ID etc., then:
source .env
cd mac/HarborApp && xcodegen generate     # signed Mac build with iCloud entitlements
cd ../../ios/HarborMobile && xcodegen generate
```

Replace the placeholder bundle id `dev.example.harbor` and iCloud container `iCloud.dev.example.harbor` with your own (search the repo for `dev.example`). Then follow [SYNC.md](SYNC.md). Release helpers: `tools/release_mac.sh`, `tools/notarize.sh`, `tools/release_ios.sh` (all read your values from environment variables).

## 4. Optional: AI agent bridge

Turn on *Settings > Agents > Share* and point your agent at `~/Harbor Agent` using [BOT_INSTRUCTIONS.md](BOT_INSTRUCTIONS.md). Agents can read a sanitized copy of your portfolio and log work to a per-app change log with `tools/hblog`.

## Troubleshooting

- **Blank 3D scene**: run `cd landscape && npm run build` and relaunch; shaders can take a few seconds to compile on first load.
- **No projects**: check the folder in Connections > Folders and that sub-folders do not start with `.` or `_`.
- **GitHub shows "not connected"**: run `gh auth status`, or paste a token.
- **Debug flags for the scene**: see `landscape/README.md`.

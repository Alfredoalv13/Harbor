# Security

## Reporting a vulnerability

Please do **not** open a public issue for a security problem. Report it privately through GitHub:

**[Report a vulnerability](https://github.com/Alfredoalv13/Harbor/security/advisories/new)** (repository Security tab, then "Report a vulnerability")

Include steps to reproduce, the affected version, and the impact you see. We aim to acknowledge a report within a week and to fix confirmed issues in the next release. Please give us a reasonable chance to fix a problem before you disclose it.

## Design principles

- **Local first.** Harbor has no backend. Scans, caches and settings stay on your Mac. The maintainers never see your data.
- **Secrets in the Keychain only.** API keys and tokens are stored through `HarborConnectors/Keychain.swift` and are never written to files, logs, snapshots, or the agent export. The repository contains no real credentials; tests use obviously fake values such as `rk_live_SECRET123abc`.
- **Read-only integrations.** Stripe, Lemon Squeezy, Plausible and Google Analytics connectors send read-only requests (`GET`; Google Analytics uses read-only report queries). Create *restricted* keys with the read permissions listed in the connection wizard. Lemon Squeezy keys cannot be restricted; revoke the key in Lemon Squeezy if you stop using Harbor.
- **Redaction.** Conversation scanning stores short excerpts only, strips obvious secret patterns (`sk-`, `ghp_`, `AKIA`, PEM blocks) and never persists file contents or tool output.
- **Agent bridge.** The export folder (`~/Harbor Agent`) is sanitized: no file paths, no keys, no transcripts. Anything an agent writes back is validated (ids, links, sizes) and only `http(s)` links are ever opened. Agent writes to Marketing are validated, logged with history and can be undone.

## If you fork this project

1. Never commit `.env` files, `.p12`/`.cer` certificates, provisioning profiles, `GoogleService-Info.plist` or notary credentials. `.gitignore` already excludes the common ones.
2. Put your Apple team id and signing identity in environment variables (see `.env.example`), not in `project.yml`.
3. Run a secret scanner before publishing (for example `gitleaks detect`).
4. Rotate any key you pasted into a terminal or chat while testing.

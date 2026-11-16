# Connections

All connections are **bring-your-own-account**. Keys are pasted in *Connections*, saved to the macOS Keychain (service `dev.example.harbor`), and used only for read-only requests from your Mac. Nothing here is shared with the maintainers or any server of ours. Each wizard step has a *Test connection* button.

| Source | Unlocks | Minimum permission | Where to create the credential |
|---|---|---|---|
| **Folders** | project list, commits, weekly activity, uncommitted work | read access to your projects folder | none |
| **Claude Code** | questions waiting, unfinished tasks, conversation counts and links | reads `~/.claude/projects` | none |
| **GitHub** | open PRs, CI status, repo links | `gh auth login`, or a fine-grained token with Metadata, Pull requests and Actions read-only | github.com/settings/personal-access-tokens/new |
| **Stripe** | MRR, subscribers, churn, revenue by plan | a **restricted** key: Subscriptions, Charges, Refunds, Products, Prices all *Read* | dashboard.stripe.com/apikeys |
| **Lemon Squeezy** | MRR, subscribers, churn, revenue by plan | API key (cannot be restricted; Harbor only sends GET; revoke any time) | app.lemonsqueezy.com/settings/api |
| **Plausible** | visitors per day, sources, bounce rate, visit length | Stats API key | plausible.io/settings#api-keys |
| **Google Analytics 4** | same as Plausible | service account with Viewer on the property; scope `analytics.readonly` | console.cloud.google.com (enable *Google Analytics Data API*) |

## Stripe, step by step
1. Open the API keys page and choose **Create restricted key**.
2. Name it, set only the five *Read* permissions above, leave everything else as *None*.
3. Copy the key (starts `rk_live_`, or `rk_test_` for test mode), paste into Harbor, **Save to Keychain**, **Test connection**.
4. Never paste a full secret key (`sk_live_`).

## Lemon Squeezy, step by step
1. Open Settings > API, create a key, copy it immediately (shown once).
2. Paste, save, test.

## GitHub, step by step
Easiest: install the GitHub CLI and run `gh auth login`. Harbor uses your `gh` session for the accounts you list in *Folders*. Or paste a fine-grained token created for just the repos you choose.

## Google Analytics 4, step by step
1. In Google Cloud, enable the *Google Analytics Data API* and create a service account with a JSON key.
2. In Google Analytics > Admin > Property access management, add the service account email as *Viewer*.
3. Paste the entire JSON into Harbor, add each project's GA4 property id (Projects step), test.

## Per-project settings
In **Projects**, set each project's repo (`owner/name`), Plausible site domain, GA4 property id, and the Stripe or Lemon Squeezy product that belongs to it, so revenue lands on the right island.

## Removing a connection
Press **Remove** next to a source: the Keychain item is deleted. Revoke the key at the provider as well.

## Adding another provider
Connectors are small and GET-only; see "Adding a connector" in [CONTRIBUTING.md](../../CONTRIBUTING.md).

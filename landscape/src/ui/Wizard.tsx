import { useEffect, useState } from "react";
import { PROJECTS } from "../data";
import { inApp, postNative } from "../bridge";
import { SourceId, useOffIds, useStore } from "../store";
import { C, SOURCE_NAME, SOURCE_ORDER, UNLOCKS, useConnected } from "./wsCommon";

/*
 * Setup wizard. Opens on first run and from Connections. Each step says what it unlocks, the exact steps and settings URL,
 * the minimum read-only permission, where the secret goes (Keychain only), a Test connection button, and a skip.
 * Secrets are typed into the field here and go straight to the Keychain through the native bridge: they are never shown
 * again, logged, or kept in this page's state after saving.
 */
interface Guide { url?: string; urlLabel?: string; steps: string[]; perms?: string[]; note?: string; field?: "key" | "json"; fieldLabel?: string }
const GUIDES: Partial<Record<SourceId, Guide>> = {
  github: {
    steps: ["Easiest: use the GitHub command line. Click “Open Terminal and sign in”, choose GitHub.com, HTTPS, and sign in with the browser. Come back and press Test connection.",
      "Or paste a fine-grained personal access token below. Create it at the link: Resource owner = you, Repository access = “All repositories” (or only the ones you want), then set the permissions below. Set an expiry you are comfortable with."],
    url: "https://github.com/settings/personal-access-tokens/new", urlLabel: "Create a fine-grained token on GitHub",
    perms: ["Metadata: Read-only (added automatically)", "Pull requests: Read-only", "Actions: Read-only", "Everything else: No access"],
    note: "Harbor only reads pull request counts and the latest CI result. It never writes to GitHub.", field: "key", fieldLabel: "Fine-grained token (optional if you signed in with gh)",
  },
  claude: {
    steps: ["Nothing to paste. Harbor reads the Claude Code conversation files that already live in ~/.claude/projects on this Mac.",
      "Press Test connection. macOS may ask whether Harbor can access files; allow it.",
      "Conversations only open in the Claude desktop app if “entry points” is enabled in Claude's settings."],
    note: "Only titles, timestamps, task lists and the last question are read. Nothing is uploaded anywhere.",
  },
  folders: {
    steps: ["Choose the folder that contains one sub-folder per project (for example “Projects”).",
      "Enter the GitHub account or organisation names that own your repos, separated by commas. Clones of other people's repos you never worked on are skipped.",
      "Press Test connection, then Scan now. macOS asks permission the first time for Desktop or Documents folders."],
    note: "Scanning is read-only: git history, folder names and Claude Code conversations.",
  },
  lemonsqueezy: {
    url: "https://app.lemonsqueezy.com/settings/api", urlLabel: "Open Lemon Squeezy API settings",
    steps: ["Open the link and sign in.", "Click “+” to create an API key, name it “Harbor”, and copy it right away (it is shown once).", "Paste it below and press Save to Keychain, then Test connection."],
    perms: ["Lemon Squeezy API keys cannot be limited to read-only. Harbor sends only GET requests, and you can revoke the key at the same page at any time."],
    field: "key", fieldLabel: "Lemon Squeezy API key",
  },
  stripe: {
    url: "https://dashboard.stripe.com/apikeys", urlLabel: "Open Stripe API keys",
    steps: ["Open the link and choose “Create restricted key”.", "Name it “Harbor” and set only the permissions below. Leave everything else as None.", "Create the key, copy it (it starts with rk_live_), paste it below, then Save to Keychain and Test connection."],
    perms: ["Subscriptions: Read", "Charges: Read", "Refunds: Read", "Products: Read", "Prices: Read"], note: "Never use your full secret key (sk_live_…).", field: "key", fieldLabel: "Stripe restricted key (rk_…)",
  },
  plausible: {
    url: "https://plausible.io/settings#api-keys", urlLabel: "Open Plausible API keys",
    steps: ["Open the link and sign in.", "Under API Keys choose “New API key”, pick the Stats API type, and name it “Harbor”.", "Paste it below, Save to Keychain, then set each project's site domain in the Projects step and Test connection."],
    perms: ["Stats API (read-only by design)"], field: "key", fieldLabel: "Plausible Stats API key",
  },
  ga: {
    url: "https://console.cloud.google.com/iam-admin/serviceaccounts", urlLabel: "Open Google Cloud service accounts",
    steps: ["In Google Cloud pick or create a project, then enable the “Google Analytics Data API” (https://console.cloud.google.com/apis/library/analyticsdata.googleapis.com).",
      "Create a service account named “Harbor”, open it, then Keys → Add key → JSON. A .json file downloads.",
      "In Google Analytics (https://analytics.google.com/analytics/web/#/admin) open Property access management and add the service account's email as a Viewer.",
      "Paste the whole contents of the .json file below, Save to Keychain, add each project's GA4 property id in the Projects step, then Test connection."],
    perms: ["Viewer role on the GA4 property (read-only)", "Scope: analytics.readonly"], field: "json", fieldLabel: "Service account JSON key",
  },
};

function SourceStep({ id }: { id: SourceId }) {
  const g = GUIDES[id]!;
  const s = useStore((st) => st.sources[id]), t = useStore((st) => st.tests[id]), config = useStore((st) => st.config);
  const { setTest, openWizard } = useStore.getState();
  const [secret, setSecret] = useState(""), [saved, setSaved] = useState(false);
  const [root, setRoot] = useState(config.root), [owners, setOwners] = useState(config.owners);
  useEffect(() => { setRoot(config.root); setOwners(config.owners); }, [config.root, config.owners]);
  const next = SOURCE_ORDER[SOURCE_ORDER.indexOf(id) + 1];
  const test = () => { setTest(id, { ok: false, message: "Testing…", testing: true }); postNative({ type: "testSource", source: id }); };
  const keyed = !!g.field;
  return (
    <div className="wz-step">
      <h2>{SOURCE_NAME[id]}</h2>
      <div className="wz-unlocks"><b>Unlocks:</b> {UNLOCKS[id].join(" · ")}</div>
      <ol>{g.steps.map((x, i) => <li key={i}>{x}</li>)}</ol>
      {g.url && <a className="ws-btn blue" href={g.url}>{g.urlLabel}</a>}
      {g.perms && <div className="wz-perms"><b>Minimum permissions</b><ul>{g.perms.map((x) => <li key={x}>{x}</li>)}</ul></div>}
      {g.note && <p className="wz-note">{g.note}</p>}
      {id === "github" && <div className="wz-row"><button className="ws-btn" disabled={!inApp} onClick={() => postNative({ type: "ghLogin" })}>Open Terminal and sign in with gh</button></div>}
      {id === "folders" && (
        <div className="wz-form">
          <label>Projects folder<div className="wz-row"><input value={root} onChange={(e) => setRoot(e.target.value)} placeholder="/Users/you/Projects" /><button className="ws-btn" disabled={!inApp} onClick={() => postNative({ type: "chooseRoot" })}>Choose…</button></div></label>
          <label>GitHub owners<input value={owners} onChange={(e) => setOwners(e.target.value)} placeholder="your-github-name, your-org" /></label>
          <div className="wz-row"><button className="ws-btn" disabled={!inApp} onClick={() => postNative({ type: "setRoot", root, owners })}>Save</button>
            <button className="ws-btn blue" disabled={!inApp || !root || config.scanning} onClick={() => { postNative({ type: "setRoot", root, owners }); postNative({ type: "rescan" }); }}>{config.scanning ? "Scanning…" : "Scan now"}</button></div>
          {config.scanError && <p className="wz-bad">{config.scanError}</p>}
          {config.scannedAt && <p className="wz-good">Last scan finished. {PROJECTS.length} projects loaded.</p>}
        </div>
      )}
      {keyed && (
        <div className="wz-form">
          <label>{g.fieldLabel}
            {g.field === "json"
              ? <textarea rows={4} autoComplete="off" spellCheck={false} value={secret} onChange={(e) => { setSecret(e.target.value); setSaved(false); }} placeholder="Paste here. It goes straight to your Keychain." />
              : <input type="password" autoComplete="off" spellCheck={false} value={secret} onChange={(e) => { setSecret(e.target.value); setSaved(false); }} placeholder="Paste here. It goes straight to your Keychain." />}
          </label>
          <div className="wz-row">
            <button className="ws-btn blue" disabled={!secret.trim() || !inApp} onClick={() => { postNative({ type: "saveKey", source: id, secret }); setSecret(""); setSaved(true); }}>Save to Keychain</button>
            {s.status === "connected" && id !== "github" && <button className="ws-btn" onClick={() => postNative({ type: "deleteKey", source: id })}>Remove key</button>}
          </div>
          {!inApp && <p className="wz-note">Saving keys only works in the Mac app; this browser view cannot reach the Keychain.</p>}
          {saved && <p className="wz-good">Saved to the Keychain. The field was cleared; the key is not shown again.</p>}
        </div>
      )}
      <div className="wz-test">
        <button className="ws-btn" disabled={!inApp || t?.testing} onClick={test}>{t?.testing ? "Testing…" : "Test connection"}</button>
        {t && !t.testing && <span className={t.ok ? "wz-good" : "wz-bad"}>{t.ok ? "✓ " : "✗ "}{t.message}</span>}
        {!t && <span className="wz-note">{s.detail}</span>}
      </div>
      <div className="wz-nav"><button className="ws-btn" onClick={() => openWizard(next ?? "projects")}>Skip this one</button>
        <button className="ws-btn blue" onClick={() => openWizard(next ?? "projects")}>{s.status === "connected" ? "Next" : "Next without connecting"}</button></div>
    </div>
  );
}

const REF_HINT: Record<string, string> = { lemonsqueezy: "Store id (optional)", stripe: "Product id, prod_… (optional)", plausible: "Site domain, e.g. example.com", ga: "GA4 property id (digits)" };
function ProjectsStep() {
  const off = useOffIds(), mapping = useStore((s) => s.mapping), tests = useStore((s) => s.tests), metrics = useStore((s) => s.metrics), refreshing = useStore((s) => s.refreshing);
  const { setMapping, openWizard } = useStore.getState();
  const { is } = useConnected();
  const rows = PROJECTS.filter((p) => !off.has(p.id));
  const revenue = (["lemonsqueezy", "stripe"] as SourceId[]).filter(is), traffic = (["plausible", "ga"] as SourceId[]).filter(is);
  const host = (u?: string) => { try { return new URL(u!).hostname.replace(/^www\./, ""); } catch { return ""; } };
  return (
    <div className="wz-step wide">
      <h2>Projects</h2>
      <p className="wz-note">Confirm which repo, website and billing product belong to each project so the numbers land on the right card. Only connected sources can be picked. Changes save as you leave a field.</p>
      <div className="wz-table">
        <div className="wz-tr head"><span>PROJECT</span><span>GITHUB REPO</span><span>LIVE SITE URL</span><span>REVENUE</span><span>TRAFFIC</span></div>
        {rows.map((p) => { const m = mapping[p.id] ?? {}, live = metrics[p.id]; return (
          <div key={p.id} className="wz-tr">
            <b>{p.name}</b>
            <input aria-label={`${p.name} repo`} defaultValue={m.repo ?? p.repo ?? ""} placeholder="owner/name" onBlur={(e) => { const v = e.target.value.trim(); if (v !== (m.repo ?? p.repo ?? "")) setMapping(p.id, { repo: v || undefined }); }} />
            <input aria-label={`${p.name} site url`} defaultValue={m.deployUrl ?? ""} placeholder="https://example.com" onBlur={(e) => setMapping(p.id, { deployUrl: e.target.value.trim() || undefined })} />
            {(["revenue", "traffic"] as const).map((f) => { const k = (f + "Ref") as "revenueRef" | "trafficRef", opts = f === "revenue" ? revenue : traffic, cur = m[f] ?? ""; return (
              <div key={f} className="wz-cell">
                <select aria-label={`${p.name} ${f}`} value={cur} onChange={(e) => setMapping(p.id, { [f]: e.target.value || undefined, [k]: undefined, ...(f === "traffic" && e.target.value === "plausible" && !m.trafficRef && host(m.deployUrl) ? { trafficRef: host(m.deployUrl) } : {}) })}>
                  <option value="">{opts.length ? "Not set up" : "Connect a source first"}</option>{opts.map((o) => <option key={o} value={o}>{SOURCE_NAME[o]}</option>)}
                </select>
                {cur && <input aria-label={`${p.name} ${f} reference`} key={cur + (m[k] ?? "")} defaultValue={m[k] ?? (cur === "plausible" ? host(m.deployUrl) : "")} placeholder={REF_HINT[cur]} onBlur={(e) => setMapping(p.id, { [k]: e.target.value.trim() || undefined })} />}
                {cur && live?.errors.filter((x) => x.toLowerCase().startsWith(cur)).map((x) => <small key={x} className="wz-bad">{x}</small>)}
                {cur && live?.[f] && <small className="wz-good">Live</small>}
              </div>); })}
          </div>); })}
        {rows.length === 0 && <p className="wz-note">No projects yet. Finish the Project folders step and scan first.</p>}
      </div>
      <div className="wz-test"><button className="ws-btn blue" disabled={!inApp || refreshing} onClick={() => { useStore.getState().setRefreshing(true); postNative({ type: "refreshMetrics" }); }}>{refreshing ? "Refreshing…" : "Fetch numbers now"}</button>
        <span className="wz-note">{Object.keys(tests).length ? "" : "Revenue and traffic refresh every hour on their own."}</span></div>
      <div className="wz-nav"><button className="ws-btn" onClick={() => openWizard("folders")}>Back</button><button className="ws-btn blue" onClick={() => openWizard("done")}>Finish</button></div>
    </div>
  );
}

function Welcome() {
  const { count, total } = useConnected();
  return (
    <div className="wz-step">
      <h2>Set up Harbor</h2>
      <p>Harbor only shows real data. Each source below unlocks specific cards; anything you skip shows a “Connect …” message instead of a made-up number. Keys are stored in your Mac's Keychain, never in files, logs or chat.</p>
      <div className="wz-unlockgrid">{SOURCE_ORDER.map((id) => <div key={id}><b>{SOURCE_NAME[id]}</b><span>{UNLOCKS[id].join(" · ")}</span></div>)}</div>
      <p className="wz-note">{count} of {total} connected. You can reopen this wizard from Connections at any time.</p>
      <div className="wz-nav"><button className="ws-btn" onClick={() => useStore.getState().closeWizard()}>Skip setup</button><button className="ws-btn blue" onClick={() => useStore.getState().openWizard("folders")}>Start</button></div>
    </div>
  );
}

function Done() {
  const { sources, count, total } = useConnected();
  const missing = SOURCE_ORDER.filter((id) => sources[id].status !== "connected");
  return (
    <div className="wz-step">
      <h2>{count} of {total} connected</h2>
      {missing.length === 0 ? <p className="wz-good">Everything is connected. Every card now shows live data.</p> : (
        <>
          <p>Still missing, and what each would unlock:</p>
          <div className="wz-unlockgrid">{missing.map((id) => <div key={id}><b>{SOURCE_NAME[id]}</b><span>{UNLOCKS[id].join(" · ")}</span><button className="ws-btn" onClick={() => useStore.getState().openWizard(id)}>Set up</button></div>)}</div>
        </>
      )}
      <div className="wz-nav"><span /><button className="ws-btn blue" onClick={() => useStore.getState().closeWizard()}>Close</button></div>
    </div>
  );
}

export function Wizard() {
  useStore((s) => s.projectsTick); // re-render when a new scan lands
  const wizard = useStore((s) => s.wizard), wizardDone = useStore((s) => s.config.wizardDone), platform = useStore((s) => s.config.platform);
  const { sources, count, total } = useConnected();
  useEffect(() => { // first run in the Mac app: open once, until the wizard has been closed
    if (platform === "mac" && !wizardDone && !wizard) useStore.getState().openWizard("welcome");
  }, [platform, wizardDone, wizard]);
  if (!wizard) return null;
  const step = wizard.step;
  const rail: [string, string, boolean | null][] = [["welcome", "Overview", null], ...SOURCE_ORDER.map((id): [string, string, boolean] => [id, SOURCE_NAME[id], sources[id].status === "connected"]), ["projects", "Projects", null], ["done", "Summary", null]];
  return (
    <div className="wz" role="dialog" aria-label="Setup wizard">
      <aside className="wz-rail">
        <div className="wz-prog"><b>{count} of {total}</b> connected<div className="tr"><i style={{ width: `${(count / total) * 100}%` }} /></div></div>
        {rail.map(([id, label, ok]) => <button key={id} aria-current={step === id} onClick={() => useStore.getState().openWizard(id)}><i style={{ background: ok === null ? "transparent" : ok ? C.G : "#48484a", borderColor: ok === null ? "#48484a" : "transparent" }} />{label}</button>)}
        <button className="wz-close" onClick={() => useStore.getState().closeWizard()}>Close wizard</button>
      </aside>
      <div className="wz-main">
        {step === "welcome" && <Welcome />}
        {step === "projects" && <ProjectsStep />}
        {step === "done" && <Done />}
        {SOURCE_ORDER.includes(step as SourceId) && <SourceStep id={step as SourceId} key={step} />}
      </div>
    </div>
  );
}

import { ReactElement, useEffect, useMemo, useState } from "react";
import { NodeKind, PROJECTS, Project, GLYPHS, badgesOf, claudeLink, healthOf } from "../data";
import { inApp, postNative } from "../bridge";
import { ProjectTab, useOffIds, useStore, userTaskCounts } from "../store";
import { Bar, C, Live, Ring, Spark, Stat, Tag, Unlock, SOURCE_NAME, SOURCE_ORDER, UNLOCKS, ago, healthColor, money, path, repoUrl, useConnected } from "./wsCommon";

/*
 * Full-window screens: project dashboard, card view, connections. Nothing here is invented: every number comes from a
 * connected source, and anything without a source says exactly what to connect (see Unlock). "0" is only ever shown
 * when its source is connected and really reported zero; otherwise the message is "not connected".
 */
const KIND_COLOR: Record<string, string> = { mac: C.B, web: C.T, ios: C.P, other: C.M };
const weekLabels = () => Array.from({ length: 12 }, (_, i) => new Date(Date.now() - (11 - i) * 7 * 864e5).toLocaleDateString(undefined, { month: "short", day: "numeric" }));
const cur = (c: string | undefined) => (c && c !== "USD" ? c + " " : "$");

/** What is known for one project: local scan, connected sources and live metrics. */
function useFacts(p: Project) {
  const { is } = useConnected();
  const m = useStore((s) => s.metrics[p.id]);
  const map = useStore((s) => s.mapping[p.id]) ?? {};
  const nodes = useStore((s) => s.nodes);
  return { m, map, rev: m?.revenue ?? null, tr: m?.traffic ?? null, errors: m?.errors ?? [], mine: userTaskCounts(nodes, p.id),
    gh: p.ci !== "unknown" || p.prs !== null, claude: is("claude"), folders: is("folders"), repo: map.repo || p.repo, deploy: map.deployUrl };
}

// ---- growth chart: only real series -------------------------------------------------------------------------
function Growth({ p }: { p: Project }) {
  const f = useFacts(p);
  const [sel, setSel] = useState(11);
  const wl = useMemo(weekLabels, []);
  const x = (i: number) => 56 + i * 66.5, y = (v: number, mx: number) => 214 - (v / mx) * 190;
  const rev = f.rev?.weeklyRevenue, vis = f.tr?.weeklyVisitorsPerDay;
  const cmax = Math.max(4, ...p.weeklyCommits), mmax = Math.max(1, ...(rev ?? [1])) * 1.1, vmax = Math.max(1, ...(vis ?? [1])) * 1.1;
  const pts = (a: number[], mx: number) => a.map((v, i) => `${i ? "L" : "M"}${x(i).toFixed(1)} ${y(v, mx).toFixed(1)}`).join(" ");
  const bx = Math.min(Math.max(x(sel) - 85, 44), 690);
  if (!p.hasRepo && !rev && !vis) return <div className="ws-card"><div className="ws-head"><b>Growth</b></div><div className="ws-empty">No git repository was found in this project's folder, so there is no commit history to chart. Revenue and visitors appear here once connected.</div><Unlock sources={["lemonsqueezy", "stripe"]} what="revenue growth" compact /></div>;
  return (
    <div className="ws-card">
      <div className="ws-head"><b>Growth, last 12 weeks</b>
        <div className="ws-legend">{p.hasRepo && <span><i style={{ background: C.B }} />Commits per week</span>}{rev && <span><i className="l" style={{ background: C.Y }} />Revenue per week</span>}{vis && <span><i className="l" style={{ background: C.T }} />Visitors per day</span>}</div></div>
      <svg viewBox="0 0 860 250" width="100%" height={250} role="img" aria-label="Commits, revenue and visitors over twelve weeks" onMouseLeave={() => setSel(11)}>
        {[0, 1, 2, 3, 4].map((i) => <g key={i}><line x1={40} x2={840} y1={24 + i * 47.5} y2={24 + i * 47.5} stroke="#3a3a3c" /><text x={32} y={28 + i * 47.5} textAnchor="end" fontSize={11} fill={C.M}>{Math.round(cmax * (1 - i / 4))}</text></g>)}
        {p.hasRepo && p.weeklyCommits.map((v, i) => <rect key={i} x={x(i) - 17} y={y(v, cmax)} width={34} height={Math.max(0, 214 - y(v, cmax))} rx={5} fill={C.B} opacity={i === sel ? 1 : 0.55} onMouseEnter={() => setSel(i)} />)}
        {rev && <path d={pts(rev, mmax)} fill="none" stroke={C.Y} strokeWidth={3} strokeLinecap="round" strokeLinejoin="round" />}
        {vis && <path d={pts(vis, vmax)} fill="none" stroke={C.T} strokeWidth={2.5} strokeLinecap="round" strokeLinejoin="round" />}
        {wl.map((t, i) => <text key={i} x={x(i)} y={244} textAnchor="middle" fontSize={11} fill={C.M} onMouseEnter={() => setSel(i)}>{t}</text>)}
        <line x1={x(sel)} x2={x(sel)} y1={14} y2={222} stroke="#ebebf5" strokeDasharray="3 3" opacity={0.5} />
        <rect x={bx} y={18} width={190} height={rev || vis ? 62 : 46} rx={9} fill="#1c1c1e" stroke="#48484a" />
        <text x={bx + 10} y={38} fontSize={12} fontWeight={700} fill="#fff">Week of {wl[sel]}</text>
        <text x={bx + 10} y={56} fontSize={11.5} fill="#98a2ff">{p.hasRepo ? `${p.weeklyCommits[sel]} commits` : ""}{p.hasRepo && f.claude ? " · " : ""}{f.claude ? `${p.weeklyConvos[sel]} conversations` : ""}</text>
        {(rev || vis) && <text x={bx + 10} y={72} fontSize={11.5} fill={C.Y}>{rev ? `${cur(f.rev?.currency)}${Math.round(rev[sel]).toLocaleString()} revenue` : ""}{rev && vis ? " · " : ""}{vis ? `${Math.round(vis[sel])}/day` : ""}</text>}
      </svg>
      {!rev && !vis && <Unlock sources={["lemonsqueezy", "stripe", "plausible", "ga"]} what="revenue and visitors on this chart" compact />}
    </div>
  );
}

// ---- attention list ------------------------------------------------------------------------------------------
function Attention({ p }: { p: Project }) {
  const f = useFacts(p);
  const { setTab } = useStore.getState();
  const items: { c: string; title: string; sub?: string; href?: string; action?: string; onClick?: () => void }[] = [];
  const base = repoUrl(p, f.map.repo);
  p.questions.forEach((q) => items.push({ c: C.O, title: "Claude is waiting on you", sub: `${q.text} · ${ago(q.ts)}`, href: claudeLink(q.desktopId, q.cwd), action: q.desktopId ? "Open in Claude" : "New session in folder" }));
  if (p.ci === "fail") items.push({ c: C.R, title: "CI is failing on the default branch", href: base ? base + "/actions" : undefined, action: "Open Actions" });
  if (p.prs) items.push({ c: C.B, title: `${p.prs} open pull request${p.prs > 1 ? "s" : ""}`, href: base ? base + "/pulls" : undefined, action: "Open pull requests" });
  const open = p.tasks + f.mine.open;
  if (open) items.push({ c: C.P, title: `${open} unfinished task${open > 1 ? "s" : ""}`, sub: [p.tasks ? `${p.tasks} from Claude` : "", f.mine.open ? `${f.mine.open} yours` : ""].filter(Boolean).join(" · "), onClick: () => setTab("tasks"), action: "Open tasks" });
  if (p.dirty) items.push({ c: "#40c8e0", title: "Uncommitted or unpushed work", sub: "Local changes that are not on GitHub yet", onClick: () => postNative({ type: "revealProject", folder: p.folder }), action: inApp ? "Show in Finder" : undefined });
  if (p.staleDays > 30 && p.staleDays < 900) items.push({ c: C.M, title: `Gone quiet: no activity for ${p.staleDays} days`, sub: p.lastActivityTs ? `Last activity ${ago(p.lastActivityTs)}` : undefined });
  const missing: ReactElement[] = [];
  if (!f.gh) missing.push(<Unlock key="gh" sources={["github"]} what="pull requests and CI status" compact />);
  if (!f.claude) missing.push(<Unlock key="cl" sources={["claude"]} what="questions Claude is waiting on" compact />);
  return (
    <div className="ws-card">
      <div className="ws-head"><b>Needs your attention</b><span>{items.length ? `${items.length} item${items.length > 1 ? "s" : ""}` : f.gh && f.claude ? "all clear" : ""}</span></div>
      {items.map((it, i) => (
        <div key={i} className="ws-att" style={{ borderLeftColor: it.c }}>
          <div><b>{it.title}</b>{it.sub && <small>{it.sub}</small>}</div>
          {it.action && (it.href ? <a className="ws-btn" href={it.href}>{it.action}</a> : <button className="ws-btn" onClick={it.onClick}>{it.action}</button>)}
        </div>
      ))}
      {!items.length && f.gh && f.claude && <div className="ws-empty">Nothing is waiting on you in this project.</div>}
      {missing}
    </div>
  );
}

// ---- cards ---------------------------------------------------------------------------------------------------
function CodeCard({ p }: { p: Project }) {
  const f = useFacts(p);
  const base = repoUrl(p, f.map.repo);
  return (
    <div className="ws-card">
      <div className="ws-head"><b>Code</b><span>{p.branch ?? ""}{f.repo ? ` · ${f.repo}` : ""}</span></div>
      {p.hasRepo ? (
        <div className="ws-stats">
          <Stat v={String(p.commits)} l="commits total" /><Stat v={String(p.commits30d)} l="commits, 30 days" />
          <Stat v={p.prs === null ? "?" : String(p.prs)} l={p.prs === null ? "PRs: connect GitHub" : "open PRs"} c={p.prs ? C.B : undefined} />
          <Stat v={p.ci === "unknown" ? "?" : p.ci === "none" ? "none" : p.ci === "ok" ? "pass" : "fail"} l={p.ci === "unknown" ? "CI: connect GitHub" : p.ci === "none" ? "no workflow runs" : "CI, default branch"} c={p.ci === "ok" ? C.G : p.ci === "fail" ? C.R : undefined} />
        </div>
      ) : <div className="ws-empty">No local git repository was found in this project's folder.</div>}
      <div className="ws-rows">
        {p.lastCommitTs && <div><span>Last commit</span><b>{p.last.split(" · ")[0]} · {ago(p.lastCommitTs)}</b></div>}
        {p.hasRepo && <div><span>Merges in the last 30 days</span><b>{p.merged30d}</b></div>}
        {p.hasRepo && <div><span>Local state</span><b style={{ color: p.dirty ? C.O : C.G }}>{p.dirty ? "Uncommitted or unpushed work" : "Clean"}</b></div>}
        {base && <div><span>On GitHub</span><b><a href={base}>Repo</a> · <a href={base + "/pulls"}>Pull requests</a> · <a href={base + "/actions"}>Actions</a></b></div>}
        {f.deploy && <div><span>Deployed at</span><b><a href={f.deploy}>{f.deploy.replace(/^https?:\/\//, "")}</a></b></div>}
      </div>
      {p.ci === "unknown" && <Unlock sources={["github"]} what="pull requests and CI status" compact />}
      {!f.repo && <div className="ws-empty">Tell Harbor which GitHub repo this is in the setup wizard (Projects step).</div>}
    </div>
  );
}

function RevenueCard({ p }: { p: Project }) {
  const f = useFacts(p), rev = f.rev;
  const k = cur(rev?.currency);
  return (
    <div className="ws-card">
      <div className="ws-head"><b>Revenue{rev ? ` · ${SOURCE_NAME[rev.source as "stripe"]}` : ""}</b>{rev && <Live at={f.m?.fetchedAt} />}</div>
      {rev ? (
        <>
          <div className="ws-stats"><Stat v={`${k}${Math.round(rev.mrr).toLocaleString()}`} l="MRR" c={C.Y} /><Stat v={`${k}${Math.round(rev.mrr * 12).toLocaleString()}`} l="ARR (MRR × 12)" />
            <Stat v={String(rev.newCustomers30d)} l="new, 30 days" c={C.G} /><Stat v={String(rev.churned30d)} l="churned, 30 days" c={C.O} /></div>
          <div className="ws-stats"><Stat v={String(rev.subscribers)} l="subscribers" /><Stat v={`${k}${Math.round(rev.refunds30d).toLocaleString()}`} l="refunds, 30 days" c={rev.refunds30d ? C.O : undefined} /></div>
          {rev.plans.length > 0 && <div className="ws-sub">MRR by plan</div>}
          {rev.plans.map((x) => <Bar key={x.name} t={x.name} w={rev.mrr ? x.mrr / rev.mrr : 0} c={C.Y} v={`${k}${Math.round(x.mrr).toLocaleString()}`} />)}
          {rev.mrr === 0 && rev.subscribers === 0 && <div className="ws-empty">Connected. No active subscriptions yet.</div>}
        </>
      ) : f.map.revenue ? <div className="ws-empty">{f.errors.find((e) => e.toLowerCase().startsWith(f.map.revenue!)) ?? "Waiting for the first refresh from " + SOURCE_NAME[f.map.revenue as "stripe"] + "."}</div>
        : <Unlock sources={["lemonsqueezy", "stripe"]} what="MRR, subscribers and churn" />}
    </div>
  );
}

function TrafficCard({ p }: { p: Project }) {
  const f = useFacts(p), tr = f.tr;
  return (
    <div className="ws-card">
      <div className="ws-head"><b>Traffic{tr ? ` · ${SOURCE_NAME[tr.source as "ga"]}` : ""}</b>{tr && <Live at={f.m?.fetchedAt} />}</div>
      {tr ? (
        <>
          <div className="ws-stats"><Stat v={tr.visitors30d.toLocaleString()} l="visitors, 30 days" c={C.T} /><Stat v={String(Math.round(tr.visitorsPerDay))} l="visitors per day" />
            <Stat v={tr.avgVisitSeconds != null ? `${Math.round(tr.avgVisitSeconds)}s` : "n/a"} l="average visit" /><Stat v={tr.bounceRate != null ? `${Math.round(tr.bounceRate * 100)}%` : "n/a"} l="bounce" /></div>
          {tr.sources.length > 0 && <div className="ws-sub">Where visitors come from</div>}
          {tr.sources.map((x) => <Bar key={x.name} t={x.name} w={x.share} c={C.T} v={`${Math.round(x.share * 100)}%`} />)}
          {tr.visitors30d === 0 && <div className="ws-empty">Connected. No visitors recorded in the last 30 days.</div>}
        </>
      ) : f.map.traffic ? <div className="ws-empty">{f.errors.find((e) => e.toLowerCase().startsWith(f.map.traffic!)) ?? "Waiting for the first refresh from " + SOURCE_NAME[f.map.traffic as "ga"] + "."}</div>
        : <Unlock sources={["plausible", "ga"]} what="visitors, sources and bounce rate" />}
    </div>
  );
}

function ConvoCard({ p }: { p: Project }) {
  const f = useFacts(p);
  const mx = Math.max(4, ...p.weeklyConvos);
  if (!f.claude) return <div className="ws-card"><div className="ws-head"><b>Conversations · Claude Code</b></div><Unlock sources={["claude"]} what="conversations and questions waiting on you" /></div>;
  return (
    <div className="ws-card">
      <div className="ws-head"><b>Conversations · Claude Code</b><span>{p.sessions30d} in 30 days</span></div>
      <svg viewBox="0 0 400 70" width="100%" height={70} role="img" aria-label="Conversations per week">{p.weeklyConvos.map((v, i) => <rect key={i} x={6 + i * 33} y={66 - (v / mx) * 60} width={24} height={(v / mx) * 60} rx={4} fill={C.P} opacity={i === 11 ? 1 : 0.55} />)}</svg>
      {p.conversations.length === 0 && <div className="ws-empty">Connected. No Claude Code conversations were found for this project.</div>}
      {p.conversations.slice(0, 6).map((c) => (
        <a key={c.id} className="ws-conv" href={claudeLink(c.desktopId, c.cwd)}><span>{c.title}</span><small>{ago(c.ts)} · {c.msgs} messages{c.state !== "idle" ? ` · ${c.state === "waiting" ? "waiting on you" : "tasks left"}` : ""}</small></a>
      ))}
    </div>
  );
}

const KINDS: NodeKind[] = ["task", "idea", "note", "bug", "question"];
const KCOLOR: Record<string, string> = { task: C.P, idea: C.Y, note: C.M, bug: C.R, question: C.B };
function TasksCard({ p, wide }: { p: Project; wide?: boolean }) {
  const f = useFacts(p);
  const nodes = useStore((s) => s.nodes).filter((n) => n.projectId === p.id);
  const { addNode, setNode, deleteNode } = useStore.getState();
  const [draft, setDraft] = useState(""), [kind, setKind] = useState<NodeKind>("task");
  const cols = [["To do", "open", C.M], ["Doing", "doing", C.O], ["Done", "done", C.G]] as const;
  const row = (n: (typeof nodes)[number]) => {
    const passive = n.kind === "idea" || n.kind === "note";
    return (
      <div key={n.id} className={"ws-node " + n.status}>
        <input type="checkbox" aria-label="Done" disabled={passive} checked={n.status === "done"} onChange={(e) => setNode(n.id, { status: e.target.checked ? "done" : "open" })} />
        <span className="k" style={{ color: KCOLOR[n.kind] }}>{n.kind}</span><span className="t">{n.text}</span>
        {passive && <button onClick={() => setNode(n.id, { kind: "task" })}>Make task</button>}
        {!passive && n.status !== "done" && <button onClick={() => setNode(n.id, { status: n.status === "doing" ? "open" : "doing" })}>{n.status === "doing" ? "Pause" : "Start"}</button>}
        <button aria-label="Delete" onClick={() => deleteNode(n.id)}>×</button>
      </div>
    );
  };
  return (
    <div className="ws-card">
      <div className="ws-head"><b>Notes and tasks</b><span>{f.mine.open} open{f.claude ? ` · ${p.tasks} from Claude` : ""}</span></div>
      <form className="ws-add" onSubmit={(e) => { e.preventDefault(); addNode(p.id, draft, kind); setDraft(""); }}>
        <select aria-label="Kind" value={kind} onChange={(e) => setKind(e.target.value as NodeKind)}>{KINDS.map((k) => <option key={k}>{k}</option>)}</select>
        <input aria-label="New note or task" placeholder="Add a task or an idea" value={draft} onChange={(e) => setDraft(e.target.value)} />
        <button type="submit" className="ws-btn blue">Add</button>
      </form>
      {wide ? (
        <div className="ws-board">{cols.map(([t, st, c]) => { const items = nodes.filter((n) => n.status === st); return (
          <div key={st}><div className="ws-colhead"><i style={{ background: c }} />{t}<span>{items.length}</span></div>{items.map(row)}{items.length === 0 && <div className="ws-empty">Nothing here</div>}</div>); })}</div>
      ) : (<>{nodes.slice(0, 8).map(row)}{nodes.length === 0 && <div className="ws-empty">Nothing yet. Ideas stay ideas until you turn them into tasks.</div>}</>)}
      {f.claude && p.tasks > 0 && <div className="ws-note">Claude's own task lists add {p.tasks} more open items. They show in the port yard as outlined containers.</div>}
    </div>
  );
}

function Inspector({ p }: { p: Project }) {
  const h = healthOf(p);
  return (
    <aside className="ws-side">
      <div className="ws-cap">HEALTH, EXPLAINED</div>
      {h.parts.map((x) => { const c = !x.known || x.score === null ? C.M : x.score >= 0.8 ? C.G : x.score >= 0.55 ? C.Y : C.O; return (
        <div key={x.label} className="ws-hp"><div><span>{x.label}</span><b style={{ color: c }}>{x.value}</b></div><div className="tr">{x.known && x.score !== null && <i style={{ width: `${Math.round(x.score * 100)}%`, background: c }} />}</div></div>); })}
      <div className="ws-note">{h.score === null ? `Only ${h.known} of ${h.parts.length} signals are known, which is too few for a score. Connect GitHub to add more.` : `Score from the ${h.known} signals that are known. Grey rows are not counted.`}</div>
      <div className="ws-cap" style={{ marginTop: 18 }}>PIPELINE</div>
      <div className="ws-pipe"><small style={{ color: C.M }}>LAST COMMIT</small><div>{p.lastCommitTs ? `${p.last.split(" · ")[0]} (${ago(p.lastCommitTs)})` : "No commits found"}</div></div>
      <div className="ws-pipe"><small style={{ color: C.O }}>LAST CONVERSATION</small><div>{p.lastSessionTs ? `${p.now} (${ago(p.lastSessionTs)})` : "No conversations found"}</div></div>
      <div className="ws-pipe"><small style={{ color: C.G }}>OPEN WORK</small><div>{p.tasks ? `${p.tasks} tasks left in Claude conversations` : "No unfinished Claude tasks"}</div></div>
    </aside>
  );
}

// ---- project screen ------------------------------------------------------------------------------------------
const TABS: [ProjectTab, string][] = [["overview", "Overview"], ["code", "Code"], ["revenue", "Revenue"], ["traffic", "Traffic"], ["conversations", "Conversations"], ["tasks", "Tasks"]];
function ProjectScreen({ id, tab }: { id: string; tab: ProjectTab }) {
  const p = PROJECTS.find((x) => x.id === id);
  const { closeScreen, setTab, openScreen } = useStore.getState();
  const f = useFacts(p ?? PROJECTS[0]);
  if (!p) return null;
  const h = healthOf(p), open = p.tasks + f.mine.open;
  const kpi = (l: string, body: ReactElement) => <div className="ws-kpi" key={l}><span>{l}</span>{body}</div>;
  const chg = (a: number[]) => { const d = a[11] - a[10]; return `${d >= 0 ? "+" : ""}${d} vs last week`; };
  return (
    <>
      <header className="ws-bar">
        <button className="ws-back" onClick={closeScreen}>‹ Projects</button>
        <span className="ws-icon" style={{ background: KIND_COLOR[p.kind] }}><i /></span>
        <h1>{p.name}</h1><Tag t={p.stage[0].toUpperCase() + p.stage.slice(1)} c={C.O} />
        <div className="ws-seg">{TABS.map(([k, t]) => <button key={k} aria-pressed={tab === k} onClick={() => setTab(k)}>{t}</button>)}</div>
        <span className="sp" />
        {f.deploy && <a className="ws-btn" href={f.deploy}>Open site</a>}
        {repoUrl(p, f.map.repo) && <a className="ws-btn" href={repoUrl(p, f.map.repo)!}>GitHub</a>}
        <button className="ws-btn" onClick={() => openScreen("connections")}>Connections</button>
        {p.conversations[0] && <a className="ws-btn" href={claudeLink(p.conversations[0].desktopId, p.conversations[0].cwd)}>Open in Claude</a>}
      </header>
      <div className="ws-body">
        <main className="ws-main">
          {tab === "overview" && (
            <>
              <div className="ws-card ws-hero"><Ring n={h.score} />
                <div><p>{p.gist}</p>
                  <small>{p.lastActivityTs ? `Last activity ${ago(p.lastActivityTs)}` : "No activity found"}{p.lastCommitTs ? ` · last commit ${ago(p.lastCommitTs)}` : ""}{p.lastSessionTs ? ` · last conversation ${ago(p.lastSessionTs)}` : ""}</small></div></div>
              <Attention p={p} />
              <div className="ws-kpis">
                {kpi("Commits, 30d", p.hasRepo ? <><div><b>{p.commits30d}</b><i style={{ color: C.M }}>{chg(p.weeklyCommits)}</i></div><Spark a={p.weeklyCommits} color={C.B} label="Commits per week" /><small>local git</small></> : <div className="ws-kno">No git repo found</div>)}
                {kpi("Conversations, 30d", f.claude ? <><div><b>{p.sessions30d}</b><i style={{ color: C.M }}>{chg(p.weeklyConvos)}</i></div><Spark a={p.weeklyConvos} color={C.P} label="Conversations per week" /><small>Claude Code</small></> : <Unlock sources={["claude"]} what="conversations" compact />)}
                {kpi("Open tasks", f.claude || f.mine.open ? <><div><b>{open}</b><i style={{ color: C.M }}>{f.mine.done ? `${f.mine.done} done` : ""}</i></div><small>{f.claude ? "Claude + yours" : "yours only: connect Claude Code for its tasks"}</small></> : <Unlock sources={["claude"]} what="open tasks" compact />)}
                {kpi("MRR", f.rev ? <><div><b>{cur(f.rev.currency)}{Math.round(f.rev.mrr).toLocaleString()}</b></div><Spark a={f.rev.weeklyRevenue} color={C.Y} label="Revenue per week" /><small>live · {SOURCE_NAME[f.rev.source as "stripe"]}</small></> : <Unlock sources={["lemonsqueezy", "stripe"]} what="MRR" compact />)}
                {kpi("Visitors / day", f.tr ? <><div><b>{Math.round(f.tr.visitorsPerDay)}</b></div><Spark a={f.tr.weeklyVisitorsPerDay} color={C.T} label="Visitors per day by week" /><small>live · {SOURCE_NAME[f.tr.source as "ga"]}</small></> : <Unlock sources={["plausible", "ga"]} what="visitors" compact />)}
              </div>
              <Growth p={p} />
              <div className="ws-grid"><CodeCard p={p} /><RevenueCard p={p} /><TrafficCard p={p} /><ConvoCard p={p} /></div>
            </>
          )}
          {tab === "code" && <><CodeCard p={p} /><Growth p={p} /></>}
          {tab === "revenue" && <><RevenueCard p={p} /><Growth p={p} /></>}
          {tab === "traffic" && <><TrafficCard p={p} /><Growth p={p} /></>}
          {tab === "conversations" && <ConvoCard p={p} />}
          {tab === "tasks" && <TasksCard p={p} wide />}
          {tab === "overview" && <TasksCard p={p} />}
        </main>
        <Inspector p={p} />
      </div>
    </>
  );
}

// ---- cards screen -------------------------------------------------------------------------------------------
const CHIPS: [string, (p: Project) => boolean][] = [["All", () => true], ["Needs you", (p) => badgesOf(p).some(([k]) => k !== "stale" && k !== "dirty")], ["Building", (p) => p.stage === "building"], ["Shipped", (p) => p.stage === "shipped" || p.stage === "maintained"], ["Paused", (p) => p.stage === "paused" || p.stage === "idea"]];
function CardsScreen() {
  const off = useOffIds(), metrics = useStore((s) => s.metrics);
  const [chip, setChip] = useState(0), [q, setQ] = useState("");
  const { closeScreen, openProject, openScreen, openWizard } = useStore.getState();
  const { is } = useConnected();
  const list = PROJECTS.filter((p) => !off.has(p.id) && CHIPS[chip][1](p) && p.name.toLowerCase().includes(q.toLowerCase()));
  const waiting = PROJECTS.filter((p) => !off.has(p.id)).reduce((a, p) => a + p.claude, 0);
  return (
    <>
      <header className="ws-bar">
        <button className="ws-back" onClick={closeScreen}>‹ Landscape</button>
        <h1>Projects</h1>
        <div className="ws-seg">{CHIPS.map(([t], i) => <button key={t} aria-pressed={chip === i} onClick={() => setChip(i)}>{t}</button>)}</div>
        <span className="sp" />
        <input className="ws-search" type="search" placeholder="Search projects" aria-label="Search projects" value={q} onChange={(e) => setQ(e.target.value)} />
        <button className="ws-btn" onClick={() => openScreen("connections")}>Connections</button>
        {is("claude") && <span className="ws-pill">Waiting on you · {waiting}</span>}
      </header>
      {!is("github") && <div className="ws-banner"><span>Connect GitHub to see open pull requests and CI status on every card.</span><button className="ws-btn blue" onClick={() => openWizard("github")}>Connect GitHub</button></div>}
      <div className="ws-cards">
        {list.map((p) => { const h = healthOf(p), live = metrics[p.id]; const tags = badgesOf(p).filter(([k]) => k !== "stale").slice(0, 3);
          return (
            <button key={p.id} className="ws-pc" style={{ borderColor: h.score !== null && h.score < 60 ? "#ff9f0a55" : undefined }} onClick={() => openProject(p.id)}>
              <div className="top"><span className="ws-icon" style={{ background: KIND_COLOR[p.kind] }}><i /></span><div><b>{p.name}</b><small>{p.stage} · {p.kind}{p.staleDays > 30 && p.staleDays < 900 ? ` · quiet ${p.staleDays} days` : ""}</small></div><Ring n={h.score} size={44} stroke={5} /></div>
              <div className="k3">
                <Stat v={p.hasRepo ? String(p.commits30d) : "–"} l={p.hasRepo ? "commits, 30d" : "no git repo"} c={p.hasRepo && !p.commits30d ? C.O : undefined} />
                <Stat v={is("claude") ? String(p.sessions30d) : "–"} l={is("claude") ? "conversations" : "Claude: not connected"} c={is("claude") && !p.sessions30d ? C.O : undefined} />
                {live?.revenue ? <Stat v={money(live.revenue.mrr, cur(live.revenue.currency))} l="MRR" c={C.Y} /> : <Stat v={is("claude") ? String(p.tasks) : "–"} l={is("claude") ? "open tasks" : "tasks: not connected"} c={p.tasks ? C.P : undefined} />}
              </div>
              {p.hasRepo ? <svg viewBox="0 0 280 44" width="100%" height={44} preserveAspectRatio="none" aria-label="Commits over 12 weeks"><path d={path(p.weeklyCommits, 280, 44, 4) + " L280 44 L0 44 Z"} fill={(h.score === null ? C.M : healthColor(h.score)) + "22"} /><path d={path(p.weeklyCommits, 280, 44, 4)} fill="none" stroke={h.score === null ? C.M : healthColor(h.score)} strokeWidth={2} strokeLinejoin="round" strokeLinecap="round" /></svg> : <div className="ws-kno">No commit history</div>}
              <div className="tags">{tags.length ? tags.map(([k, n]) => <Tag key={k} t={`${n > 1 ? n + " " : ""}${GLYPHS[k].label.toLowerCase()}`} c={k === "claude" ? C.O : k === "ci" ? C.R : k === "pr" ? C.B : k === "tasks" ? C.P : "#40c8e0"} />) : is("claude") && is("github") ? <Tag t="Nothing waiting" c={C.G} /> : <Tag t="Unknown: connect more sources" c={C.M} />}</div>
              <div className="foot">{p.lastActivityTs ? `Last activity ${ago(p.lastActivityTs)}` : "No activity found"}{p.now !== "-" ? ` · ${p.now}` : ""}</div>
            </button>); })}
        {list.length === 0 && <div className="ws-empty">{PROJECTS.length === 0 ? "No projects yet. Choose your projects folder in the setup wizard." : "No projects match."}</div>}
      </div>
    </>
  );
}

// ---- connections --------------------------------------------------------------------------------------------
function ConnectionsScreen() {
  const mapping = useStore((s) => s.mapping), off = useOffIds(), metrics = useStore((s) => s.metrics), refreshing = useStore((s) => s.refreshing), tests = useStore((s) => s.tests);
  const { closeScreen, openWizard } = useStore.getState();
  const { sources, count, total } = useConnected();
  const rows = PROJECTS.filter((p) => !off.has(p.id)).slice(0, 60);
  return (
    <>
      <header className="ws-bar"><button className="ws-back" onClick={closeScreen}>‹ Back</button><h1>Connections</h1><Tag t={`${count} of ${total} connected`} c={count === total ? C.G : C.O} /><span className="sp" />
        <button className="ws-btn" onClick={() => openWizard("welcome")}>Setup wizard</button>
        <button className="ws-btn blue" disabled={!inApp || refreshing} onClick={() => { useStore.getState().setRefreshing(true); postNative({ type: "refreshMetrics" }); }}>{refreshing ? "Refreshing…" : "Refresh now"}</button></header>
      <div className="ws-conn">
        <div className="ws-srcs">
          {SOURCE_ORDER.map((id) => { const s = sources[id], t = tests[id]; return (
            <div key={id} className="ws-card">
              <div className="ws-srchead"><div><b>{SOURCE_NAME[id]}</b><small>{UNLOCKS[id].join(" · ")}</small></div><Tag t={s.status === "connected" ? "Connected" : s.status === "error" ? "Problem" : "Not connected"} c={s.status === "connected" ? C.G : s.status === "error" ? C.R : C.M} /></div>
              <small className="how">{s.detail}</small>
              {t && !t.testing && <small className={t.ok ? "good" : "bad"}>{t.message}</small>}
              <div className="ws-actions"><button className={"ws-btn " + (s.status === "connected" ? "" : "blue")} onClick={() => openWizard(id)}>{s.status === "connected" ? "Manage" : "Set up"}</button></div>
            </div>); })}
        </div>
        <div className="ws-card">
          <div className="ws-head"><b>Which source feeds which project</b><span>Edit the details in the wizard's Projects step.</span></div>
          <div className="ws-map head"><span>PROJECT</span><span>REPO</span><span>REVENUE</span><span>TRAFFIC</span></div>
          {rows.map((p) => { const m = mapping[p.id] ?? {}, live = metrics[p.id]; return (
            <div key={p.id} className="ws-map"><b>{p.name}</b>
              <span style={{ color: m.repo || p.repo ? undefined : C.O }}>{m.repo || p.repo || "No repo found"}</span>
              <span>{m.revenue ? `${SOURCE_NAME[m.revenue as "stripe"]}${m.revenueRef ? " · " + m.revenueRef : ""}${live?.revenue ? " · live" : ""}` : "Not set up"}</span>
              <span>{m.traffic ? `${SOURCE_NAME[m.traffic as "ga"]}${m.trafficRef ? " · " + m.trafficRef : ""}${live?.traffic ? " · live" : ""}` : "Not set up"}</span>
            </div>); })}
          {rows.length === 0 && <div className="ws-empty">No projects to map yet.</div>}
          <button className="ws-btn blue" style={{ alignSelf: "flex-start" }} onClick={() => openWizard("projects")}>Edit project mapping</button>
        </div>
      </div>
    </>
  );
}

export function Workspace() {
  const screen = useStore((s) => s.screen), wizard = useStore((s) => s.wizard);
  useStore((s) => s.projectsTick); // re-render when a new scan lands
  useEffect(() => {
    if (!screen || wizard) return;
    const k = (e: KeyboardEvent) => { if (e.key === "Escape" && !(e.target instanceof HTMLInputElement)) useStore.getState().closeScreen(); };
    window.addEventListener("keydown", k); return () => window.removeEventListener("keydown", k);
  }, [screen, wizard]);
  if (!screen) return null;
  return (
    <div className="ws" role="dialog" aria-label="Project workspace">
      {screen.kind === "project" && <ProjectScreen id={screen.id} tab={screen.tab} />}
      {screen.kind === "cards" && <CardsScreen />}
      {screen.kind === "connections" && <ConnectionsScreen />}
    </div>
  );
}

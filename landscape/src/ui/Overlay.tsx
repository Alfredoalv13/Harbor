import { useEffect, useMemo, useState } from "react";
import { GLYPHS, GLYPH_KEYS, NodeKind, PROJECTS, badgesOf, claudeLink } from "../data";
import { labelVars } from "../labels";
import { ViewId, useStore, userTaskCounts } from "../store";
import { GlyphIcon } from "./Glyph";
import { LabelPanel } from "./LabelPanel";

const VIEWS: { id: ViewId; label: string }[] = [
  { id: "archi", label: "Archipelago" },
  { id: "town", label: "Small town" },
  { id: "port", label: "Container port" },
];

const copy = (t: string) => { navigator.clipboard?.writeText(t).catch(() => {}); };

const hourLabel = (h: number) => {
  const hh = Math.floor(h), mm = Math.floor((h - hh) * 60);
  return String(hh).padStart(2, "0") + ":" + String(mm).padStart(2, "0");
};

export function Overlay() {
  const { selectedId, select, filter, toggleGlyph, settings, set, hour, setHour, goHome, view, setView, labels, query, setQuery, hidden, removed, hide, unhide, remove, restore, setLabels } = useStore();
  const [panel, setPanel] = useState(false);
  const nodes = useStore((st) => st.nodes);
  const { addNode, setNode, deleteNode } = useStore.getState();
  const [draft, setDraft] = useState("");
  const [draftKind, setDraftKind] = useState<NodeKind>("task");
  const off = useMemo(() => new Set([...hidden, ...removed]), [hidden, removed]);
  const [showOff, setShowOff] = useState(false);
  const matches = useMemo(() => (query.trim() ? PROJECTS.filter((x) => !off.has(x.id) && x.name.toLowerCase().includes(query.trim().toLowerCase())).slice(0, 8) : []), [query, off]);
  useEffect(() => {
    const r = document.documentElement;
    Object.entries(labelVars(labels)).forEach(([k, v]) => r.style.setProperty(k, v));
    r.dataset.lstyle = labels.style;
  }, [labels]);
  const p = PROJECTS.find((x) => x.id === selectedId) ?? null;
  const oldest = () => {
    const c = PROJECTS.filter((x) => !off.has(x.id) && (x.claude || x.tasks)).sort((a, b) => b.staleDays - a.staleDays)[0];
    if (c) select(c.id);
  };
  return (
    <>
      <div className="bar">
        <div className="brand"><img className="logo" src="/logo-glyph.svg" alt="" />Harbor</div>
        <div className="tabs" role="group" aria-label="Landscape view">
          {VIEWS.map((v) => (
            <button key={v.id} className="tab" aria-pressed={v.id === view} onClick={() => setView(v.id)}>{v.label}</button>
          ))}
        </div>
        <div className="sp" />
        {<label className="clockbox" htmlFor="hour">
          {hourLabel(hour)}
          <input id="hour" type="range" min={0} max={24} step={0.25} value={hour} onChange={(e) => setHour(parseFloat(e.target.value))} aria-label="Time of day" />
        </label>}
        {<button className="act" aria-pressed={settings.auto} onClick={() => set("auto", !settings.auto)}>Day cycle</button>}
        <button className="act" aria-pressed={settings.orbit} onClick={() => set("orbit", !settings.orbit)}>Auto-orbit</button>
        <button className="act" aria-pressed={settings.fx} onClick={() => set("fx", !settings.fx)}>Effects</button>
        <button className="act" aria-pressed={labels.mode === "off"} onClick={() => setLabels({ mode: labels.mode === "off" ? "smart" : "off" })} title="Hide or show project names">{labels.mode === "off" ? "Names hidden" : "Hide names"}</button>
        <button className="act" aria-pressed={panel} onClick={() => setPanel(!panel)}>Aa Labels</button>
        <button className="act" onClick={() => useStore.getState().openScreen("cards")}>Cards</button>
        <button className="act" onClick={() => useStore.getState().openScreen("connections")}>Connections</button>
        <button className="act" onClick={goHome}>Reset camera</button>
        <button className="act hot" onClick={oldest}>Focus oldest loop</button>
      </div>

      {panel && <LabelPanel onClose={() => setPanel(false)} />}
      <div className="rail">
        <div className="box">
          <input className="search" type="search" placeholder={`Find a project (${PROJECTS.length})`} aria-label="Find a project" value={query} onChange={(e) => setQuery(e.target.value)}
            onKeyDown={(e) => { if (e.key === "Enter" && matches[0]) { select(matches[0].id); } if (e.key === "Escape") setQuery(""); }} />
          {matches.length > 0 && (
            <div className="results">{matches.map((m) => <button key={m.id} onClick={() => select(m.id)}><span>{m.name}</span><small style={{ color: "var(--mute)" }}>{m.stage}</small></button>)}</div>
          )}
        </div>
        <div className="box">
          <div className="cap">NEEDS YOU · TAP TO FILTER</div>
          {GLYPH_KEYS.map((k) => (
            <button key={k} className="chip" aria-pressed={filter[k]} onClick={() => toggleGlyph(k)}>
              <GlyphIcon k={k} size={26} />
              <span>{GLYPHS[k].label}<small>{GLYPHS[k].sub}</small></span>
            </button>
          ))}
        </div>
        {view === "port" && (
          <div className="box">
            <div className="cap">CARGO</div>
            <div className="legend">
              <div><i style={{ background: "#4aa86a" }} />Shipped: 2 per merged PR or release</div>
              <div><i style={{ background: "#3a7fe0" }} />Commits: 1 each (steps up to 1 per 2, 5 or 10 when busy)</div>
              <div><i style={{ background: "#f2a03c" }} />Claude conversations: 1 each</div>
              <div><i style={{ background: "#f6c945" }} />Revenue: 1 gold per $250 MRR</div>
              <div style={{ color: "var(--mute)" }}>Last 30 days. Tallest stack = most work.</div>
            </div>
          </div>
        )}
        {(hidden.length + removed.length) > 0 && (
          <div className="box">
            <button className="act" aria-expanded={showOff} onClick={() => setShowOff(!showOff)}>{hidden.length} hidden · {removed.length} removed</button>
            {showOff && (
              <div className="results">
                {hidden.map((id) => <div key={id} className="offrow"><span>{PROJECTS.find((x) => x.id === id)?.name ?? id}<small>hidden</small></span><button onClick={() => unhide(id)}>Show</button></div>)}
                {removed.map((id) => <div key={id} className="offrow"><span>{PROJECTS.find((x) => x.id === id)?.name ?? id}<small>removed</small></span><button onClick={() => restore(id)}>Restore</button></div>)}
              </div>
            )}
          </div>
        )}
        <div className="box note">Real scan of your project folders, git and Claude Code history. Revenue and visitors appear once you connect a payment and an analytics source (Connections).</div>
      </div>

      <div className="box card">
        {!p ? (
          <>
            <div className="cap">NO PROJECT SELECTED</div>
            <div className="gist">Click an island to see where that project stands.</div>
          </>
        ) : (
          <>
            <div className="cap">PROJECT SNAPSHOT</div>
            <h2>{p.name}</h2>
            <div className="meta">{p.stage} · {p.kind} · quiet {p.staleDays}d</div>
            <div className="acts" style={{ marginTop: 8 }}>
              <button className="btnlink primary" onClick={() => useStore.getState().openProject(p.id)}>Open dashboard</button>
              <button onClick={() => hide(p.id)} title="Take it out of the scene for now">Hide</button>
              <button onClick={() => remove(p.id)} title="Take it off the map; restorable from the list">Remove</button>
            </div>
            <div className="gist">{p.gist}</div>
            <div className="stats">
              <div className="st"><b>{p.commits}</b><span>commits total</span></div>
              <div className="st"><b style={{ color: p.ci === "fail" ? "var(--red)" : p.ci === "ok" ? "var(--teal)" : "var(--mute)" }}>{p.ci === "unknown" ? "?" : p.ci === "none" ? "none" : p.ci === "ok" ? "pass" : "fail"}</b><span>{p.ci === "unknown" ? "CI · connect GitHub" : "CI"}</span></div>
              <div className="st"><b>{p.prs === null ? "?" : p.prs}</b><span>{p.prs === null ? "PRs · connect GitHub" : "open PRs"}</span></div>
            </div>
            <div className="stats">
              <div className="st"><b>{p.commits30d}</b><span>commits, 30d</span></div>
              <div className="st"><b>{p.sessions30d}</b><span>conversations</span></div>
              <div className="st"><b style={{ color: p.mrr ? "#f6c945" : "var(--mute)" }}>{p.mrr === null ? "?" : "$" + p.mrr}</b><span>{p.mrr === null ? "MRR · not connected" : "MRR"}</span></div>
            </div>
            <div className="row"><i style={{ color: "var(--teal)" }}>TRAFFIC</i>{p.visitors === null ? "Not connected. Add an analytics source in Connections." : p.visitors === 0 ? "Connected, no visitors recorded." : `${p.visitors} visitors a day: ${view === "archi" ? "boats sail in" : view === "town" ? "people walk to the door" : "trucks arrive at the yard"}`}</div>
            <div className="row"><i style={{ color: "var(--amber)" }}>LAST COMMIT</i>{p.last}</div>
            <div className="row"><i style={{ color: "var(--mute)" }}>PREVIOUS</i>{p.prev}</div>
            <div className="row"><i style={{ color: "var(--amber)" }}>NOW</i>{p.now}</div>
            <div className="row"><i style={{ color: "var(--teal)" }}>NEXT</i>{p.next}</div>
            <div className="cap" style={{ marginTop: 12 }}>NEEDS YOU</div>
            {badgesOf(p).length === 0 && <div className="row" style={{ color: "var(--mute)" }}>Nothing waiting. All clear.</div>}
            {badgesOf(p).map(([k, n]) => (
              <div key={k} className="loop"><GlyphIcon k={k} size={22} /><b>{GLYPHS[k].label}{n > 1 && k !== "stale" ? ` (${n})` : ""}</b></div>
            ))}
            <div className="cap" style={{ marginTop: 14 }}>NOTES AND TASKS · {userTaskCounts(nodes, p.id).open} open, {userTaskCounts(nodes, p.id).done} done</div>
            <form className="nodeadd" onSubmit={(e) => { e.preventDefault(); addNode(p.id, draft, draftKind); setDraft(""); }}>
              <select aria-label="Kind" value={draftKind} onChange={(e) => setDraftKind(e.target.value as NodeKind)}>
                {(["task", "idea", "note", "bug", "question"] as NodeKind[]).map((k) => <option key={k} value={k}>{k}</option>)}
              </select>
              <input aria-label="New note or task" placeholder="Add a task or an idea" value={draft} onChange={(e) => setDraft(e.target.value)} />
              <button type="submit" className="btnlink primary">Add</button>
            </form>
            {nodes.filter((n) => n.projectId === p.id).map((n) => (
              <div key={n.id} className={"node " + n.status}>
                <input type="checkbox" aria-label="Done" checked={n.status === "done"} onChange={(e) => setNode(n.id, { status: e.target.checked ? "done" : "open" })} disabled={n.kind === "idea" || n.kind === "note"} />
                <span className={"nk " + n.kind}>{n.kind}</span>
                <span className="nt">{n.text}</span>
                {(n.kind === "idea" || n.kind === "note") && <button title="Turn into a task" onClick={() => setNode(n.id, { kind: "task" })}>to task</button>}
                {n.kind !== "idea" && n.kind !== "note" && n.status !== "done" && <button title="Mark as in progress" onClick={() => setNode(n.id, { status: n.status === "doing" ? "open" : "doing" })}>{n.status === "doing" ? "doing" : "start"}</button>}
                <button aria-label="Delete" onClick={() => deleteNode(n.id)}>×</button>
              </div>
            ))}
            {p.questions.map((q) => (
              <div key={q.sessionId + q.text} className="convo">
                <b>{q.title || "Claude Code conversation"}</b>
                <small>{new Date(q.ts).toLocaleString()} · {q.branch && q.branch !== "HEAD" ? q.branch + " · " : ""}waiting on you</small>
                <p>{q.text}</p>
                <div className="acts">
                  <a className="btnlink primary" href={claudeLink(q.desktopId, q.cwd)}>{q.desktopId ? "Open in Claude" : "New session in folder"}</a>
                  <button onClick={() => copy(`cd "${q.cwd}" && claude --resume ${q.sessionId}`)}>Copy terminal command</button>
                </div>
              </div>
            ))}
            {p.conversations.length > 0 && <div className="cap" style={{ marginTop: 12 }}>RECENT CONVERSATIONS</div>}
            {p.conversations.slice(0, 5).map((c) => (
              <div key={c.id} className="convo" style={{ borderLeftColor: c.state === "waiting" ? "var(--amber)" : c.state === "tasks" ? "var(--violet)" : "var(--line)" }}>
                <b>{c.title}</b>
                <small>{new Date(c.ts).toLocaleDateString()} · {c.msgs} messages{c.state !== "idle" ? " · " + (c.state === "waiting" ? "waiting on you" : "tasks left") : ""}</small>
                <div className="acts"><a className="btnlink primary" href={claudeLink(c.desktopId, c.cwd)}>{c.desktopId ? "Open in Claude" : "New session in folder"}</a><button onClick={() => copy(`cd "${c.cwd}" && claude --resume ${c.id}`)}>Copy terminal command</button></div>
              </div>
            ))}
          </>
        )}
      </div>
      <div className="hint">drag: orbit · right-drag: pan · scroll: zoom · click an island</div>
    </>
  );
}

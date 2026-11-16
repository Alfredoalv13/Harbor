import { PROJECTS, badgesOf } from "../data";
import { badgeEls } from "../scene/anchors";
import { useOffIds, useStore, userTaskCounts } from "../store";
import { GlyphIcon } from "./Glyph";

const KIND: Record<string, string> = { mac: "#6ea8ff", web: "#3fc9b0", ios: "#c58bff", other: "#8fa3b5" };

function Badge({ id }: { id: string }) {
  const p = PROJECTS.find((x) => x.id === id)!;
  const filter = useStore((s) => s.filter);
  const selected = useStore((s) => s.selectedId === id);
  const select = useStore((s) => s.select);
  const nodes = useStore((st) => st.nodes);
  const mine = userTaskCounts(nodes, id);
  const shown = badgesOf({ ...p, tasks: p.tasks + mine.open }).filter(([k]) => filter[k]);
  return (
    <div
      className="badges"
      data-lod="full"
      ref={(el) => { if (el) badgeEls.set(id, el); else badgeEls.delete(id); }}
      style={{ position: "absolute", left: 0, top: 0, display: "none", ["--kind" as string]: KIND[p.kind] ?? KIND.other }}
    >
      {shown.length > 0 && (
        <div className="brow">
          {shown.map(([k, n]) => (
            <div key={k} className={"glyph" + (k === "claude" || k === "ci" ? " pulse" : "")} onClick={() => select(id)} title={k}>
              <GlyphIcon k={k} size={undefined} />
              {n > 1 && k !== "stale" && <span className="n">{n > 99 ? "99" : n}</span>}
            </div>
          ))}
        </div>
      )}
      {selected && <button className="dashbtn" onClick={() => useStore.getState().openProject(id)} title="Open dashboard">Dashboard ›</button>}
      <div className={"plabel" + (selected ? " sel" : "")} onClick={() => select(id)} onDoubleClick={() => useStore.getState().openProject(id)}>
        <span className="kdot" aria-hidden="true" />{p.name}
      </div>
      <span className="pdot" onClick={() => select(id)} aria-label={p.name} />
    </div>
  );
}

export function BadgeLayer() {
  const off = useOffIds();
  return <div className="badgelayer">{PROJECTS.filter((p) => !off.has(p.id)).map((p) => <Badge key={p.id} id={p.id} />)}</div>;
}

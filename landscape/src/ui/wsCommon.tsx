import { ReactNode } from "react";
import { Project } from "../data";
import { SourceId, useStore } from "../store";

export const C = { G: "#30d158", O: "#ff9f0a", R: "#ff453a", B: "#0a84ff", P: "#bf5af2", Y: "#ffd60a", T: "#64d2ff", M: "#8e8e93" };
export const healthColor = (n: number) => (n >= 80 ? C.G : n >= 60 ? C.Y : C.O);
export const money = (n: number, cur = "$") => (n >= 1000 ? `${cur}${(n / 1000).toFixed(1)}k` : `${cur}${Math.round(n)}`);

/** "12 minutes ago", "3 hours ago", "5 days ago". Empty string when the time is unknown. */
export function ago(iso: string | null | undefined): string {
  if (!iso) return "";
  const t = new Date(iso).getTime();
  if (!isFinite(t)) return "";
  const m = Math.max(0, Math.round((Date.now() - t) / 60000));
  if (m < 2) return "just now";
  if (m < 60) return `${m} minutes ago`;
  const h = Math.round(m / 60);
  if (h < 24) return `${h} hour${h === 1 ? "" : "s"} ago`;
  const d = Math.round(h / 24);
  return d === 1 ? "yesterday" : `${d} days ago`;
}

export const SOURCE_NAME: Record<SourceId, string> = {
  github: "GitHub", claude: "Claude Code", folders: "Project folders", lemonsqueezy: "Lemon Squeezy", stripe: "Stripe", plausible: "Plausible", ga: "Google Analytics",
};
/** What each source unlocks, in the words used on the dashboard cards. */
export const UNLOCKS: Record<SourceId, string[]> = {
  folders: ["The project list", "Commits and weekly activity", "Uncommitted work", "Last activity times"],
  claude: ["Questions Claude is waiting on", "Unfinished tasks", "Conversation counts and links"],
  github: ["Open pull requests", "CI status", "Links to the repo, Actions and PRs"],
  lemonsqueezy: ["MRR, subscribers and churn", "Revenue by plan", "Revenue chart"],
  stripe: ["MRR, subscribers and churn", "Revenue by plan", "Revenue chart"],
  plausible: ["Visitors per day", "Traffic sources", "Bounce rate and visit length"],
  ga: ["Visitors per day", "Traffic sources", "Bounce rate and visit length"],
};
export const SOURCE_ORDER: SourceId[] = ["folders", "claude", "github", "lemonsqueezy", "stripe", "plausible", "ga"];

export function useConnected() {
  const sources = useStore((s) => s.sources);
  const n = SOURCE_ORDER.filter((id) => sources[id].status === "connected").length;
  return { sources, count: n, total: SOURCE_ORDER.length, is: (id: SourceId) => sources[id].status === "connected" };
}

export const Tag = ({ t, c }: { t: string; c: string }) => <span className="ws-tag" style={{ background: c + "26", color: c }}>{t}</span>;
export const Live = ({ at }: { at?: string }) => <span className="ws-live">live{at ? ` · ${ago(at)}` : ""}</span>;
export const Stat = ({ v, l, c }: { v: string; l: string; c?: string }) => <div><b style={{ color: c }}>{v}</b><span>{l}</span></div>;
export const Bar = ({ t, w, c, v }: { t: string; w: number; c: string; v: string }) => <div className="ws-brow"><span>{t}</span><div><i style={{ width: `${Math.round(w * 100)}%`, background: c }} /></div><b>{v}</b></div>;

/** The in-place message for anything that has no source yet: names what to connect and opens that wizard step. */
export function Unlock({ sources, what, compact }: { sources: SourceId[]; what: string; compact?: boolean }) {
  const open = useStore.getState().openWizard;
  const names = sources.map((s) => SOURCE_NAME[s]).join(" or ");
  return (
    <div className={"ws-unlock" + (compact ? " compact" : "")}>
      <span>Connect {names} to see {what}.</span>
      <button className="ws-btn blue" onClick={() => open(sources[0])}>{sources.length > 1 ? "Set up" : `Connect ${SOURCE_NAME[sources[0]]}`}</button>
    </div>
  );
}

export function path(a: number[], w: number, h: number, pad = 3, mx?: number) {
  const hi = mx ?? Math.max(...a, 1), lo = mx ? 0 : Math.min(...a), r = hi - lo || 1;
  return a.map((v, i) => `${i ? "L" : "M"}${((i * w) / Math.max(1, a.length - 1)).toFixed(1)} ${(h - pad - ((v - lo) / r) * (h - 2 * pad)).toFixed(1)}`).join(" ");
}
export function Spark({ a, color, h = 28, label }: { a: number[]; color: string; h?: number; label: string }) {
  return <svg viewBox={`0 0 120 ${h}`} width="100%" height={h} preserveAspectRatio="none" role="img" aria-label={label}><path d={path(a, 120, h)} fill="none" stroke={color} strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" /></svg>;
}
/** Health ring. `n === null` means there are too few known signals, so it shows a dashed empty ring instead of a number. */
export function Ring({ n, size = 76, stroke = 8 }: { n: number | null; size?: number; stroke?: number }) {
  const r = size / 2 - stroke / 2 - 1;
  return (
    <div className="ws-ring" style={{ width: size, height: size }}>
      <svg viewBox={`0 0 ${size} ${size}`} width={size} height={size} role="img" aria-label={n === null ? "Health unknown" : `Health ${n} of 100`}>
        <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke="#3a3a3c" strokeWidth={stroke} strokeDasharray={n === null ? "3 5" : undefined} />
        {n !== null && <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke={healthColor(n)} strokeWidth={stroke} strokeLinecap="round" pathLength={100} strokeDasharray={`${n} 100`} transform={`rotate(-90 ${size / 2} ${size / 2})`} />}
      </svg>
      <div><b>{n === null ? "–" : n}</b>{size > 60 && <span>{n === null ? "not enough data" : "health"}</span>}</div>
    </div>
  );
}

export const repoUrl = (p: Project, mapRepo?: string) => { const r = mapRepo || p.repo; return r ? `https://github.com/${r}` : null; };
export const Section = ({ children }: { children: ReactNode }) => <>{children}</>;

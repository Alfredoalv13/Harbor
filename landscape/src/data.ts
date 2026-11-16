// Scene data contract (docs/PROTOCOLS.md P6). Every view renders this same shape.
// Every number here comes from a real source (local git, Claude Code transcripts, GitHub, payment and analytics connectors).
// null means "not connected / unknown" and is never drawn as a zero.

export type Stage = "idea" | "building" | "shipped" | "maintained" | "paused";
export type Kind = "mac" | "web" | "ios" | "other";
export type GlyphKey = "claude" | "tasks" | "pr" | "ci" | "dirty" | "stale";

/** A question Claude asked that still waits for an answer, with what is needed to jump to that conversation. */
export interface Question { text: string; sessionId: string; desktopId?: string | null; cwd: string; title: string; ts: string; file: string; branch?: string }
export interface Convo { id: string; desktopId?: string | null; title: string; cwd: string; branch?: string; ts: string; msgs: number; file: string; state: "waiting" | "tasks" | "idle" }

export interface Project {
  id: string;
  name: string;
  stage: Stage;
  kind: Kind;
  momentum: number; // 0..1
  claude: number; // unanswered Claude questions
  tasks: number; // unfinished tasks
  prs: number | null; // open pull requests; null = GitHub not connected
  ci: "ok" | "fail" | "none" | "unknown"; // "none" = GitHub reachable and the repo has no workflow runs; "unknown" = GitHub not connected
  dirty: boolean; // uncommitted or unpushed work
  staleDays: number;
  pos: [number, number]; // world x,z for the archipelago layout
  commits: number;
  commits30d: number;
  sessions30d: number; // Claude Code conversations in 30 days
  merged30d: number; // merged PRs + releases in 30 days
  visitors: number | null; // average daily visitors from the traffic connector; null = not connected (0 is a real zero)
  mrr: number | null; // monthly recurring revenue from the revenue connector; null = not connected
  last: string;
  prev: string;
  now: string;
  next: string;
  gist: string;
  questions: Question[];
  conversations: Convo[];
  repo: string | null;
  branch: string | null;
  folder: string; // project folder name under the scan root
  hasRepo: boolean; // a local git repository was found for this project
  lastCommitTs: string | null;
  lastSessionTs: string | null;
  lastActivityTs: string | null; // newest of commit, conversation or file change
  weeklyCommits: number[]; // 12 weeks, oldest first
  weeklyConvos: number[];
}

// ---- real portfolio ------------------------------------------------------------------------------------------
// projects.generated.json comes from tools/scan_projects.py: local git, Claude Code transcripts and `gh` (PRs, CI).
// Revenue and visitors need analytics and payment connectors that do not exist yet, so the few values below are samples.
// Your own scan (gitignored) wins; otherwise the fictional sample portfolio is shown so the scene is never empty.
const found = import.meta.glob("./projects.generated.json", { eager: true, import: "default" }) as Record<string, unknown[]>;
import sample from "./projects.sample.json";
const generated = (Object.values(found)[0] ?? sample) as unknown[];
// The Mac app injects the scan it ran itself (and an empty list before the first scan); the browser dev server uses your own scan if present, else the sample portfolio.
const injected = (window as unknown as { __HB_PROJECTS__?: Scanned[] }).__HB_PROJECTS__;

interface Scanned {
  id: string; name: string; folder: string; moved: boolean; stage: string; kind: string; repo: string | null; branch: string | null;
  commits: number; commits30d: number; merged30d: number; sessions: number; sessions30d: number; claude: number; tasks: number;
  dirty: boolean; unpushed: number; staleDays: number; last: string; lastSession: string; questions: Question[]; conversations: Convo[]; prs: number | null; ci: string; weeklyCommits?: number[]; weeklyConvos?: number[]; hasRepo?: boolean; lastCommitTs?: string | null; lastSessionTs?: string | null; lastActivityTs?: string | null;
}
function build(list: Scanned[]): Project[] {
  const base = list.map((r): Project => {
    const stage = (["idea", "building", "shipped", "maintained", "paused"].includes(r.stage) ? r.stage : "building") as Stage;
    const kind = (["mac", "web", "ios", "other"].includes(r.kind) ? r.kind : "other") as Kind;
    const momentum = Math.max(0.03, Math.min(1, (r.commits30d + 2 * r.sessions30d) / 70));
    return {
      id: r.id, name: r.name, stage, kind, momentum, claude: r.claude, tasks: r.tasks, prs: r.prs ?? null, ci: (r.ci as Project["ci"]) ?? "unknown",
      dirty: r.dirty || r.unpushed > 0, staleDays: r.staleDays, pos: [0, 0], commits: r.commits, commits30d: r.commits30d,
      sessions30d: r.sessions30d, merged30d: r.merged30d, visitors: null, mrr: null,
      last: r.last, prev: r.commits ? r.last : "no commits yet", now: r.lastSession || "-", next: r.tasks ? `${r.tasks} open tasks from Claude` : "-",
      gist: `${stage}${r.repo ? ` · ${r.repo}` : r.moved ? " · folder moved or deleted" : " · no git repo"}. ${r.sessions} Claude conversations, ${r.commits} commits${r.staleDays < 999 ? `, last activity ${r.staleDays}d ago` : ""}.`,
      questions: r.questions ?? [], conversations: r.conversations ?? [],
      repo: r.repo, branch: r.branch, folder: r.folder, hasRepo: !!r.hasRepo, lastCommitTs: r.lastCommitTs ?? null, lastSessionTs: r.lastSessionTs ?? null, lastActivityTs: r.lastActivityTs ?? null, weeklyCommits: r.weeklyCommits ?? Array(12).fill(0), weeklyConvos: r.weeklyConvos ?? Array(12).fill(0),
    };
  });
  // busiest first, so the layout puts the active work near the middle
  base.sort((a, b) => b.momentum + b.claude * 0.05 - (a.momentum + a.claude * 0.05));
  return base;
}

/** Spiral packing: biggest islands near the centre, each new island on the first free spot of a golden-angle spiral. */
function layoutArchipelago(list: Project[]) {
  const placed: { x: number; z: number; r: number }[] = [];
  list.forEach((p) => {
    const r = islandRadius(p);
    for (let k = 0; k < 4000; k++) {
      const ang = k * 2.39996, dist = 1.9 * Math.sqrt(k) * 1.55;
      const x = Math.cos(ang) * dist * 1.25, z = Math.sin(ang) * dist * 0.85;
      if (placed.every((q) => Math.hypot(q.x - x, q.z - z) > q.r + r + 6.5)) { placed.push({ x, z, r }); p.pos = [x, z]; return; }
    }
  });
}

export const PROJECTS: Project[] = build((injected ?? generated) as Scanned[]);
/** Swap in a fresh scan without reloading the page, so an open wizard or dashboard keeps its place. The 3D scene catches up on its next reload. */
export function replaceProjects(list: unknown) { PROJECTS.splice(0, PROJECTS.length, ...build(list as Scanned[])); }

export const GLYPHS: Record<GlyphKey, { label: string; sub: string; color: string }> = {
  claude: { label: "Claude is waiting", sub: "unanswered question", color: "#f5b544" },
  tasks: { label: "Unfinished tasks", sub: "task list left open", color: "#c58bff" },
  pr: { label: "Open pull request", sub: "not merged yet", color: "#6ea8ff" },
  ci: { label: "CI failing", sub: "red on default branch", color: "#ff6b5b" },
  dirty: { label: "Uncommitted work", sub: "local changes, not pushed", color: "#3fc9b0" },
  stale: { label: "Gone quiet", sub: "no signal 30+ days", color: "#8fa3b5" },
};
export const GLYPH_KEYS = Object.keys(GLYPHS) as GlyphKey[];

export function badgesOf(p: Project): [GlyphKey, number][] {
  const b: [GlyphKey, number][] = [];
  if (p.claude) b.push(["claude", p.claude]);
  if (p.ci === "fail") b.push(["ci", 1]);
  if (p.prs) b.push(["pr", p.prs]); // null (unknown) and 0 both draw nothing
  if (p.tasks) b.push(["tasks", p.tasks]);
  if (p.dirty) b.push(["dirty", 1]);
  if (p.staleDays > 30) b.push(["stale", p.staleDays]);
  return b;
}

export function mulberry32(a: number) {
  return () => {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
export function hashStr(s: string) {
  let h = 2166136261;
  for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619); }
  return h >>> 0;
}

// Island footprint radius shared by geometry, water foam and camera framing.
export function islandRadius(p: Project) {
  return p.stage === "idea" ? 3.1 : 3.3 + p.momentum * 2.6;
}

/**
 * Container Port encoding. One container = one commit while a project has 24 or fewer in 30 days, so small
 * projects see every bit of progress; busy projects step the unit up (2, 5, 10) so the stack stays readable.
 * Orange = one Claude conversation each, green = shipped (2 per merged PR or release), gold = $250 of MRR each.
 */
export function cargoOf(p: Project) {
  const n = p.commits30d;
  const unit = n <= 24 ? 1 : n <= 60 ? 2 : n <= 150 ? 5 : 10;
  const sessions = Math.min(12, p.sessions30d);
  const shipped = Math.min(10, p.merged30d * 2);
  const mrr = p.mrr ?? 0, gold = Math.min(6, Math.floor(mrr / 250) + (mrr > 0 ? 1 : 0));
  return { unit, commits: Math.ceil(n / unit), sessions, shipped, gold };
}

/** Traffic encoding: how many visitors-in-motion to draw (boats, cars, trucks, speeders, walkers). 0 for no traffic. */
export function trafficOf(p: Project) {
  const v = p.visitors ?? 0; return v <= 0 ? 0 : Math.min(10, Math.max(1, Math.round(Math.sqrt(v / 4))));
}

/** Link that opens a conversation in the Claude desktop app (needs "entry points" on in the app), or a new session in its folder. */
export function claudeLink(desktopId: string | null | undefined, cwd: string) {
  return desktopId && /^local_[A-Za-z0-9-]{1,64}$/.test(desktopId)
    ? `claude://code/continue?session=${desktopId}`
    : `claude://code/new?folder=${encodeURIComponent(cwd)}`;
}

/** Things the user adds to a project by hand: ideas, notes and tasks, plus how they relate. */
export type NodeKind = "idea" | "note" | "task" | "bug" | "question";
export type NodeStatus = "open" | "doing" | "done";
export interface ProjectNode {
  id: string;
  projectId: string;
  kind: NodeKind;
  text: string;
  status: NodeStatus;      // an idea or note becomes a task by changing kind; tasks move open -> doing -> done
  parentId?: string;       // lets nodes hang off each other in the map view
  detail?: string;         // context written on the task
  area?: string;           // "marketing" for marketing work; empty for product work
  tag?: string;            // marketing category
  createdAt: number;
  doneAt?: number;
}

/** Health 0..100, computed only from signals that are actually known. Unknown signals are listed but never scored,
 *  and with fewer than three known signals there is no score at all. */
export interface HealthPart { label: string; value: string; score: number | null; known: boolean }
export function healthOf(p: Project): { score: number | null; parts: HealthPart[]; known: number } {
  const ghKnown = p.ci !== "unknown";
  const recency = p.staleDays > 900 ? null : Math.max(0.05, 1 - p.staleDays / 90);
  const parts: (HealthPart & { w: number })[] = [
    { label: "CI and checks", w: 2, known: ghKnown && p.ci !== "none", value: p.ci === "ok" ? "Passing" : p.ci === "fail" ? "Failing" : p.ci === "none" ? "No workflow runs" : "GitHub not connected", score: p.ci === "ok" ? 1 : p.ci === "fail" ? 0.1 : null },
    { label: "Open questions", w: 1.5, known: true, value: p.claude ? `${p.claude} waiting` : "None waiting", score: Math.max(0.15, 1 - p.claude * 0.2) },
    { label: "Open pull requests", w: 1, known: p.prs !== null, value: p.prs === null ? "GitHub not connected" : p.prs ? `${p.prs} open` : "None open", score: p.prs === null ? null : Math.max(0.2, 1 - p.prs * 0.06) },
    { label: "Momentum", w: 2, known: true, value: `${p.commits30d} commits · ${p.sessions30d} chats`, score: Math.min(1, 0.2 + p.momentum * 1.2) },
    { label: "Uncommitted work", w: 0.7, known: p.hasRepo, value: !p.hasRepo ? "No local git repo" : p.dirty ? "Yes" : "Clean", score: !p.hasRepo ? null : p.dirty ? 0.7 : 1 },
    { label: "Recency", w: 1.8, known: recency !== null, value: recency === null ? "No activity found" : `${p.staleDays}d since activity`, score: recency },
  ];
  const known = parts.filter((x) => x.known && x.score !== null);
  const wsum = known.reduce((a, x) => a + x.w, 0);
  const score = known.length >= 3 ? Math.round((known.reduce((a, x) => a + (x.score as number) * x.w, 0) / wsum) * 100) : null;
  return { score, parts: parts.map(({ w: _w, ...x }) => x), known: known.length };
}

// ---- live metrics from the native connectors (Lemon Squeezy, Stripe, Plausible, Google Analytics) ----------------
export interface RevenueMetrics { source: string; currency: string; mrr: number; subscribers: number; newCustomers30d: number; churned30d: number; refunds30d: number; plans: { name: string; mrr: number }[]; weeklyRevenue: number[] }
export interface TrafficMetrics { source: string; visitors30d: number; visitorsPerDay: number; weeklyVisitorsPerDay: number[]; sources: { name: string; share: number }[]; bounceRate?: number | null; avgVisitSeconds?: number | null }
export interface ProjectMetrics { projectId: string; revenue?: RevenueMetrics | null; traffic?: TrafficMetrics | null; fetchedAt: string; errors: string[] }

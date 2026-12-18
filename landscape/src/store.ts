import { create } from "zustand";
import { GLYPH_KEYS, GlyphKey, NodeKind, NodeStatus, ProjectMetrics, ProjectNode } from "./data";
import { useMemo } from "react";
import { applyLayouts } from "./layout";
import { PROJECTS } from "./data";
import { LabelPrefs, loadLabels, saveLabels } from "./labels";

const NKEY = "hb-nodes-v1";
function loadNodes(): ProjectNode[] { try { return JSON.parse(localStorage.getItem(NKEY) ?? "[]"); } catch { return []; } }
function saveNodes(n: ProjectNode[]) { try { localStorage.setItem(NKEY, JSON.stringify(n)); } catch { /* private mode */ } }
const uid = () => Math.random().toString(36).slice(2, 10);

const VKEY = "hb-visibility-v1";
function loadVis(): { hidden: string[]; removed: string[] } {
  try { const j = JSON.parse(localStorage.getItem(VKEY) ?? "{}"); return { hidden: j.hidden ?? [], removed: j.removed ?? [] }; } catch { return { hidden: [], removed: [] }; }
}
function saveVis(hidden: string[], removed: string[]) { try { localStorage.setItem(VKEY, JSON.stringify({ hidden, removed })); } catch { /* private mode */ } }

// Mutable clock read every frame by Atmosphere (hour of day, 0..24), like the village prototype's `clock`.
export type ViewId = "archi" | "town" | "port";

export const clock = { t: 15 };

export type ProjectTab = "overview" | "code" | "revenue" | "traffic" | "conversations" | "tasks";
export type Screen = { kind: "project"; id: string; tab: ProjectTab } | { kind: "cards" } | { kind: "connections" } | null;
export type Source = "github" | "lemonsqueezy" | "stripe" | "ga" | "plausible" | "claude";
/** Everything the setup wizard walks through. "folders" = the root folder that holds the projects. */
export type SourceId = Source | "folders";
export interface SourceState { status: "connected" | "missing" | "error"; detail: string }
export interface TestResult { ok: boolean; message: string; testing?: boolean }
export interface AppConfig { root: string; owners: string; scannedAt: string | null; scanning: boolean; scanError: string | null; wizardDone: boolean; platform: "mac" | "web" }
export type Mapping = Partial<Record<"code" | "revenue" | "traffic" | "revenueRef" | "trafficRef" | "repo" | "deployUrl", string>>; // revenue/traffic hold a source id, *Ref the store, product, domain or property
const MKEY = "hb-mapping-v1";
const miss = (detail: string): SourceState => ({ status: "missing", detail });
/** The wizard step survives a page reload (sessionStorage), so a reload can never bounce you back to the first screen. */
function loadWizardStep(): { step: string } | null { try { const s = sessionStorage.getItem("hb-wizard-step"); return s ? { step: s } : null; } catch { return null; } }
function saveWizardStep(step: string | null) { try { if (step) sessionStorage.setItem("hb-wizard-step", step); else sessionStorage.removeItem("hb-wizard-step"); } catch { /* private mode */ } }
function loadWizardDone() { try { return localStorage.getItem("hb-wizard-done") === "1"; } catch { return false; } }
function loadMap(): Record<string, Mapping> { try { return JSON.parse(localStorage.getItem(MKEY) ?? "{}"); } catch { return {}; } }

interface Settings {
  auto: boolean; // day/night cycle runs
  fx: boolean; // post-processing
  orbit: boolean; // slow auto-orbit (wallpaper mode)
}
interface State {
  screen: Screen;
  openProject: (id: string, tab?: ProjectTab) => void;
  openScreen: (k: "cards" | "connections") => void;
  closeScreen: () => void;
  setTab: (t: ProjectTab) => void;
  sources: Record<SourceId, SourceState>; // what is connected right now, reported by the Mac app
  setSources: (s: Partial<Record<SourceId, SourceState>>) => void;
  config: AppConfig;
  setConfig: (c: Partial<AppConfig>) => void;
  tests: Partial<Record<SourceId, TestResult>>;
  setTest: (id: SourceId, r: TestResult) => void;
  projectsTick: number; // bumps when a new scan replaces PROJECTS in place
  bumpProjects: () => void;
  wizard: { step: string } | null; // "welcome" | a SourceId | "projects" | "done"
  openWizard: (step?: string) => void;
  closeWizard: () => void;
  keys: Source[]; // sources whose key is stored in the Keychain (native app only)
  setKeys: (k: Source[]) => void;
  mapping: Record<string, Mapping>;
  metrics: Record<string, ProjectMetrics>; // latest numbers from the connectors, keyed by project id
  refreshing: boolean;
  setMetrics: (m: ProjectMetrics[]) => void;
  setRefreshing: (r: boolean) => void;
  setMapping: (projectId: string, m: Mapping) => void;
  nodes: ProjectNode[];
  addNode: (projectId: string, text: string, kind?: NodeKind, parentId?: string, extra?: Partial<ProjectNode>) => void;
  setNode: (id: string, patch: Partial<Pick<ProjectNode, "kind" | "status" | "text" | "parentId" | "detail" | "area" | "tag">>) => void;
  deleteNode: (id: string) => void;
  hidden: string[];   // temporarily out of the scene, one click to bring back
  removed: string[];  // taken off the map; restorable from the list
  hide: (id: string) => void;
  unhide: (id: string) => void;
  remove: (id: string) => void;
  restore: (id: string) => void;
  labels: LabelPrefs;
  setLabels: (p: Partial<LabelPrefs>) => void;
  query: string;
  setQuery: (q: string) => void;
  view: ViewId;
  ready: boolean;
  setReady: (r: boolean) => void;
  setView: (v: ViewId) => void;
  selectedId: string | null;
  hoveredId: string | null;
  filter: Record<GlyphKey, boolean>;
  settings: Settings;
  hour: number; // mirrors clock.t for the slider
  homeTick: number;
  goHome: () => void;
  select: (id: string | null) => void;
  hover: (id: string | null) => void;
  toggleGlyph: (k: GlyphKey) => void;
  set: <K extends keyof Settings>(k: K, v: Settings[K]) => void;
  setHour: (h: number) => void;
}

export const useStore = create<State>((set) => ({
  screen: null,
  openProject: (id, tab = "overview") => set({ screen: { kind: "project", id, tab }, selectedId: id }),
  openScreen: (k) => set({ screen: { kind: k } }),
  closeScreen: () => set({ screen: null }),
  setTab: (tab) => set((s) => (s.screen?.kind === "project" ? { screen: { ...s.screen, tab } } : {})),
  sources: { github: miss("Not checked yet"), claude: miss("Not checked yet"), folders: miss("No project folder chosen"), lemonsqueezy: miss("No key saved"), stripe: miss("No key saved"), plausible: miss("No key saved"), ga: miss("No key saved") },
  setSources: (p) => set((s) => ({ sources: { ...s.sources, ...p } })),
  config: { root: "", owners: "", scannedAt: null, scanning: false, scanError: null, wizardDone: loadWizardDone(), platform: "web" },
  setConfig: (c) => set((s) => ({ config: { ...s.config, ...c } })),
  tests: {},
  setTest: (id, r) => set((s) => ({ tests: { ...s.tests, [id]: r } })),
  projectsTick: 0,
  bumpProjects: () => set((s) => ({ projectsTick: s.projectsTick + 1 })),
  wizard: loadWizardStep(),
  openWizard: (step = "welcome") => { saveWizardStep(step); set({ wizard: { step } }); },
  closeWizard: () => { saveWizardStep(null); try { localStorage.setItem("hb-wizard-done", "1"); } catch { /* private mode */ } set((s) => ({ wizard: null, config: { ...s.config, wizardDone: true } })); },
  keys: [],
  setKeys: (keys) => set({ keys }),
  mapping: loadMap(),
  metrics: {},
  refreshing: false,
  setRefreshing: (refreshing) => set({ refreshing }),
  setMetrics: (list) => set((s) => { const metrics = { ...s.metrics }; for (const m of list) { metrics[m.projectId] = m; const p = PROJECTS.find((x) => x.id === m.projectId); if (p) { if (m.revenue) p.mrr = Math.round(m.revenue.mrr); if (m.traffic) p.visitors = Math.round(m.traffic.visitorsPerDay); } } return { metrics, refreshing: false }; }),
  setMapping: (pid, m) => set((s) => { const mapping = { ...s.mapping, [pid]: { ...s.mapping[pid], ...m } }; try { localStorage.setItem(MKEY, JSON.stringify(mapping)); } catch { /* private mode */ } return { mapping }; }),
  view: (["archi", "town", "port"] as ViewId[]).find((v) => typeof location !== "undefined" && location.hash.slice(1) === v) ?? "archi",
  nodes: loadNodes(),
  addNode: (projectId, text, kind = "task", parentId, extra) => set((s) => {
    const t = text.trim(); if (!t) return {};
    const nodes = [...s.nodes, { id: uid(), projectId, kind, text: t, status: "open" as NodeStatus, parentId, createdAt: Date.now(), ...extra }]; saveNodes(nodes); return { nodes };
  }),
  setNode: (id, patch) => set((s) => {
    const nodes = s.nodes.map((n) => n.id !== id ? n : { ...n, ...patch, doneAt: patch.status === "done" ? Date.now() : patch.status ? undefined : n.doneAt });
    saveNodes(nodes); return { nodes };
  }),
  deleteNode: (id) => set((s) => { const nodes = s.nodes.filter((n) => n.id !== id && n.parentId !== id); saveNodes(nodes); return { nodes }; }),
  hidden: loadVis().hidden,
  removed: loadVis().removed,
  hide: (id) => set((s) => { const hidden = [...new Set([...s.hidden, id])]; saveVis(hidden, s.removed); return { hidden, homeTick: s.homeTick + 1, selectedId: s.selectedId === id ? null : s.selectedId }; }),
  unhide: (id) => set((s) => { const hidden = s.hidden.filter((x) => x !== id); saveVis(hidden, s.removed); return { hidden, homeTick: s.homeTick + 1 }; }),
  remove: (id) => set((s) => { const removed = [...new Set([...s.removed, id])], hidden = s.hidden.filter((x) => x !== id); saveVis(hidden, removed); return { removed, hidden, homeTick: s.homeTick + 1, selectedId: s.selectedId === id ? null : s.selectedId }; }),
  restore: (id) => set((s) => { const removed = s.removed.filter((x) => x !== id), hidden = s.hidden.filter((x) => x !== id); saveVis(hidden, removed); return { removed, hidden, homeTick: s.homeTick + 1 }; }),
  labels: loadLabels(),
  setLabels: (p) => set((s) => { const labels = { ...s.labels, ...p }; saveLabels(labels); return { labels }; }),
  query: "",
  setQuery: (q) => set({ query: q }),
  ready: false,
  setReady: (r) => set({ ready: r }),
  setView: (v) => { if (useStore.getState().view === v) return; try { history.replaceState(null, "", "#" + v); } catch { /* file:// or sandbox */ } return set((s) => ({ ready: false, view: v, selectedId: null, homeTick: s.homeTick + 1 })); },
  selectedId: null,
  hoveredId: null,
  filter: Object.fromEntries(GLYPH_KEYS.map((k) => [k, true])) as Record<GlyphKey, boolean>,
  settings: { auto: false, fx: true, orbit: false },
  hour: clock.t,
  homeTick: 0,
  goHome: () => set((s) => ({ selectedId: null, homeTick: s.homeTick + 1 })),
  select: (id) => set({ selectedId: id }),
  hover: (id) => set({ hoveredId: id }),
  toggleGlyph: (k) => set((s) => ({ filter: { ...s.filter, [k]: !s.filter[k] } })),
  set: (k, v) => set((s) => ({ settings: { ...s.settings, [k]: v } })),
  setHour: (h) => { clock.t = h; set({ hour: h }); },
}));

/** Ids that are currently not drawn (hidden or removed). */
export function useOffIds(): Set<string> {
  const hidden = useStore((s) => s.hidden), removed = useStore((s) => s.removed);
  return useMemo(() => new Set([...hidden, ...removed]), [hidden, removed]);
}

/** Open and finished user tasks for one project. Ideas and notes do not count until they become tasks. */
export function userTaskCounts(nodes: ProjectNode[], projectId: string) {
  let open = 0, done = 0;
  for (const n of nodes) if (n.projectId === projectId && n.kind !== "idea" && n.kind !== "note") { if (n.status === "done") done++; else open++; }
  return { open, done };
}

/** Projects that are drawn right now. Calling this also refreshes the shared layout, so call it near the top of the scene. */
export function useVisible() {
  const off = useOffIds();
  return useMemo(() => {
    const v = PROJECTS.filter((p) => !off.has(p.id));
    applyLayouts(v);
    return v;
  }, [off]);
}

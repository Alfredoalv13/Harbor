// Core domain model for the village prototype: districts, apps, levels and plot layout.

export type DistrictId = "harbor" | "hamlet" | "market" | "works";
export type DistrictStyle = "modern" | "timber" | "shop" | "industrial";

export interface District {
  id: DistrictId;
  name: string;
  tagline: string;
  sx: 1 | -1; // quadrant sign on x
  sz: 1 | -1; // quadrant sign on z
  style: DistrictStyle;
  ground: string;
  pad: string;
  walls: string[];
  roofs: string[];
  trim: string;
  accent: string;
}

export const DISTRICTS: Record<DistrictId, District> = {
  harbor: {
    id: "harbor",
    name: "SaaS Harbor",
    tagline: "Subscription products by the water",
    sx: 1,
    sz: 1,
    style: "modern",
    ground: "#9ed8b4",
    pad: "#d9dfe8",
    walls: ["#f4efe6", "#e8eef5", "#f2e3d3", "#dfe9ee"],
    roofs: ["#3b5fb0", "#2f8f9a", "#4a6fc4", "#35557d"],
    trim: "#ffffff",
    accent: "#4a7bd6",
  },
  hamlet: {
    id: "hamlet",
    name: "Indie Hamlet",
    tagline: "Side projects and hobby apps",
    sx: -1,
    sz: -1,
    style: "timber",
    ground: "#8fd070",
    pad: "#cfa979",
    walls: ["#b9774a", "#c4895a", "#a96a41", "#cf9a66"],
    roofs: ["#c4552f", "#b6482a", "#d2693a", "#a8472f"],
    trim: "#6e4429",
    accent: "#e0803e",
  },
  market: {
    id: "market",
    name: "Consumer Market",
    tagline: "Apps for everyday people",
    sx: -1,
    sz: 1,
    style: "shop",
    ground: "#c5dc78",
    pad: "#e8d3b8",
    walls: ["#f6c8a0", "#f2b48b", "#f7dcb4", "#efc2b2"],
    roofs: ["#d5603f", "#c9503a", "#b3452f", "#e0714a"],
    trim: "#fff3e0",
    accent: "#ee6c4d",
  },
  works: {
    id: "works",
    name: "Tools Works",
    tagline: "Dev tools and internal utilities",
    sx: 1,
    sz: -1,
    style: "industrial",
    ground: "#a9cf93",
    pad: "#c9c3bd",
    walls: ["#d98b5f", "#c97a4e", "#e0a07a", "#b8694a"],
    roofs: ["#2a7f86", "#3a8f8a", "#256f7a", "#4a9c94"],
    trim: "#2f6d73",
    accent: "#2a9d8f",
  },
};

export const DISTRICT_ORDER: DistrictId[] = ["harbor", "hamlet", "market", "works"];

import type { Project } from "../data";

export interface AppData {
  project: Project;
  id: string;
  name: string;
  district: DistrictId;
  commits30d: number;
  deploys30d: number;
  mrr: number;
  seed: number;
}

export const LEVEL_NAMES = ["Seedling", "Startup", "Growing", "Established", "Landmark"];
export const LEVEL_AT = [0, 20, 60, 130, 250];

// Growth score. MRR is log-scaled so a $50k app does not dwarf everything else.
export function scoreOf(a: Pick<AppData, "commits30d" | "deploys30d" | "mrr">): number {
  return a.commits30d + a.deploys30d * 5 + 60 * Math.log10(1 + a.mrr / 20);
}

export function levelOf(a: AppData): number {
  const s = scoreOf(a);
  let lvl = 1;
  for (let i = 0; i < LEVEL_AT.length; i++) if (s >= LEVEL_AT[i]) lvl = i + 1;
  return lvl;
}

export function progressOf(a: AppData): { score: number; from: number; to: number | null; pct: number } {
  const score = scoreOf(a);
  const lvl = levelOf(a);
  const from = LEVEL_AT[lvl - 1];
  const to = lvl < LEVEL_AT.length ? LEVEL_AT[lvl] : null;
  const pct = to === null ? 1 : Math.min(1, (score - from) / (to - from));
  return { score, from, to, pct };
}

// ---- Plot layout -----------------------------------------------------------
// Building slots sit on a 7-unit grid. Walking alleys run between slots.
export const SPACING = 7;
export const ISLAND_HALF = 36;
export const SLOTS_PER_DISTRICT = 16;
export const WALK_LINES = [3.5, 10.5, 17.5, 24.5, 31.5].flatMap((v) => [-v, v]);

const slotCache = new Map<DistrictId, [number, number][]>();

function slotsFor(id: DistrictId): [number, number][] {
  const cached = slotCache.get(id);
  if (cached) return cached;
  const d = DISTRICTS[id];
  const list: [number, number][] = [];
  for (let i = 1; i <= 4; i++) for (let j = 1; j <= 4; j++) list.push([i * d.sx, j * d.sz]);
  // closest to the plaza first, so the village grows outward
  list.sort((a, b) => a[0] ** 2 + a[1] ** 2 - (b[0] ** 2 + b[1] ** 2) || Math.abs(a[0]) - Math.abs(b[0]));
  slotCache.set(id, list);
  return list;
}

export function slotWorldPos(id: DistrictId, index: number): { x: number; z: number } {
  const [i, j] = slotsFor(id)[index % SLOTS_PER_DISTRICT];
  return { x: i * SPACING, z: j * SPACING };
}

export function slotTransform(id: DistrictId, index: number): { x: number; z: number; rot: number } {
  const { x, z } = slotWorldPos(id, index);
  // face the nearer road
  let rot: number;
  if (Math.abs(x) <= Math.abs(z)) rot = x > 0 ? -Math.PI / 2 : Math.PI / 2;
  else rot = z > 0 ? Math.PI : 0;
  return { x, z, rot };
}

// ---- Deterministic randomness ---------------------------------------------
export function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export function hashStr(s: string): number {
  let h = 2166136261;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

export function pick<T>(r: () => number, arr: T[]): T {
  return arr[Math.floor(r() * arr.length) % arr.length];
}

// ---- Harbor projects as village apps --------------------------------
// Districts group by project kind; ideas from the vault live in the hamlet.
// commits30d is activity: commits + 3 x Claude sessions; deploys30d is merged PRs and releases.
export const DISTRICT_LABEL: Record<DistrictId, string> = {
  harbor: "Mac apps",
  hamlet: "Idea hamlet",
  market: "Web",
  works: "Experiments",
};

const preferred = (p: Project): DistrictId => (p.stage === "idea" ? "hamlet" : p.kind === "mac" || p.kind === "ios" ? "harbor" : p.kind === "web" ? "market" : "works");

/** Each district holds 16 plots; when one is full the next project goes to the emptiest district. Recomputed for whatever is visible. */
export function assignDistricts(list: Project[]): Map<string, DistrictId> {
  const counts: Record<DistrictId, number> = { harbor: 0, hamlet: 0, market: 0, works: 0 };
  const map = new Map<string, DistrictId>();
  list.forEach((p) => {
    let d = preferred(p);
    if (counts[d] >= SLOTS_PER_DISTRICT) d = [...DISTRICT_ORDER].sort((x, y) => counts[x] - counts[y])[0];
    counts[d]++; map.set(p.id, d);
  });
  return map;
}

export function toApp(p: Project, district: DistrictId = preferred(p)): AppData {
  return {
    project: p,
    id: p.id,
    name: p.name,
    district,
    commits30d: p.commits30d + p.sessions30d * 3,
    deploys30d: p.merged30d,
    mrr: p.mrr ?? 0,
    seed: hashStr(p.id),
  };
}

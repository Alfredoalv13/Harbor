// Pedestrian network: sidewalks along both sides of every arm, zebra crossings, and a link around the roundabout.
import { DIRS, INNER_T, CROSS_T, SW, ARM_LEN, armPoint } from "./roads";
import { AppData, DISTRICT_ORDER, SLOTS_PER_DISTRICT, slotTransform } from "./village";

export interface Placed {
  app: AppData;
  x: number;
  z: number;
  rot: number;
  door: [number, number];
  node: string; // door node id
}
interface Edge { to: string; pts: [number, number][]; len: number; cross: number } // cross: arm index or -1
export interface Graph {
  pos: Map<string, [number, number]>;
  adj: Map<string, Edge[]>;
}
export interface Waypoint { x: number; z: number; wait: number; crossing: number } // wait/crossing: arm index or -1

const nid = (a: number, s: number, t: number) => `L${a}:${s}:${t.toFixed(2)}`;
const dist = (a: [number, number], b: [number, number]) => Math.hypot(a[0] - b[0], a[1] - b[1]);

/** Slots are filled in order per district; the same rule as the scene. */
export function layout(apps: AppData[]): Placed[] {
  const counters: Record<string, number> = {};
  return apps.map((app) => {
    const i = (counters[app.district] = (counters[app.district] ?? -1) + 1);
    const { x, z, rot } = slotTransform(app.district, i % SLOTS_PER_DISTRICT);
    const door: [number, number] = [x + Math.sin(rot) * 2.5, z + Math.cos(rot) * 2.5];
    return { app, x, z, rot, door, node: `D:${app.id}` };
  });
}

/** Which arm / sidewalk side / distance a building's door connects to. */
function curbOf(b: Placed): { a: number; s: number; t: number } {
  const { x, z } = b;
  if (Math.abs(x) <= Math.abs(z)) {
    const a = z > 0 ? 1 : 3; // arms along the z axis; the curb is at x = +-SW
    const s = a === 1 ? -Math.sign(x) : Math.sign(x);
    return { a, s, t: Math.abs(z) };
  }
  const a = x > 0 ? 0 : 2;
  const s = a === 0 ? Math.sign(z) : -Math.sign(z);
  return { a, s, t: Math.abs(x) };
}

export function buildGraph(placed: Placed[]): Graph {
  const pos = new Map<string, [number, number]>();
  const adj = new Map<string, Edge[]>();
  const link = (A: string, B: string, via: [number, number][] = [], cross = -1) => {
    const pa = pos.get(A)!, pb = pos.get(B)!;
    const pts = [pa, ...via, pb];
    let len = 0;
    for (let i = 1; i < pts.length; i++) len += dist(pts[i - 1], pts[i]);
    (adj.get(A) ?? adj.set(A, []).get(A)!).push({ to: B, pts, len: len + (cross >= 0 ? 3 : 0), cross });
    (adj.get(B) ?? adj.set(B, []).get(B)!).push({ to: A, pts: [...pts].reverse(), len: len + (cross >= 0 ? 3 : 0), cross });
  };
  const lineT: Record<string, number[]> = {};
  const add = (a: number, s: number, t: number) => {
    const id = nid(a, s, t);
    pos.set(id, armPoint(a, t, s * SW));
    const k = `${a}:${s}`;
    (lineT[k] ??= []).push(t);
    return id;
  };
  for (let a = 0; a < 4; a++) for (const s of [-1, 1]) { add(a, s, INNER_T); add(a, s, CROSS_T); add(a, s, ARM_LEN - 1); }
  const curbs = placed.map((b) => ({ b, c: curbOf(b) }));
  for (const { c } of curbs) add(c.a, c.s, c.t);
  // along each sidewalk line
  for (let a = 0; a < 4; a++) for (const s of [-1, 1]) {
    const ts = [...new Set(lineT[`${a}:${s}`].map((t) => +t.toFixed(2)))].sort((p, q) => p - q);
    for (let i = 1; i < ts.length; i++) link(nid(a, s, ts[i - 1]), nid(a, s, ts[i]));
  }
  // zebra crossings
  for (let a = 0; a < 4; a++) link(nid(a, -1, CROSS_T), nid(a, 1, CROSS_T), [], a);
  // around the roundabout: arm a side + meets arm a+1 side -
  for (let a = 0; a < 4; a++) {
    const b = (a + 1) % 4, A = nid(a, 1, INNER_T), B = nid(b, -1, INNER_T);
    const pa = pos.get(A)!, pb = pos.get(B)!;
    const m = [(pa[0] + pb[0]) / 2, (pa[1] + pb[1]) / 2], r = Math.hypot(m[0], m[1]), k = 6.05 / r;
    link(A, B, [[m[0] * k, m[1] * k]]);
  }
  // doors
  for (const { b, c } of curbs) {
    pos.set(b.node, b.door);
    link(b.node, nid(c.a, c.s, c.t));
  }
  return { pos, adj };
}

const routeCache = new WeakMap<Graph, Map<string, Waypoint[]>>();

/** Shortest walk between two doors as a list of waypoints (zebra crossings are flagged). */
export function route(g: Graph, from: string, to: string): Waypoint[] {
  let m = routeCache.get(g);
  if (!m) routeCache.set(g, (m = new Map()));
  const key = from + ">" + to;
  const hit = m.get(key);
  if (hit) return hit;
  const D = new Map<string, number>([[from, 0]]), prev = new Map<string, { n: string; e: Edge }>(), open = new Set<string>([from]);
  while (open.size) {
    let u = "", best = Infinity;
    for (const n of open) if ((D.get(n) ?? Infinity) < best) { best = D.get(n)!; u = n; }
    open.delete(u);
    if (u === to) break;
    for (const e of g.adj.get(u) ?? []) {
      const nd = best + e.len;
      if (nd < (D.get(e.to) ?? Infinity)) { D.set(e.to, nd); prev.set(e.to, { n: u, e }); open.add(e.to); }
    }
  }
  const edges: Edge[] = [];
  for (let c = to; c !== from; ) {
    const p = prev.get(c);
    if (!p) return []; // unreachable
    edges.unshift(p.e);
    c = p.n;
  }
  const wp: Waypoint[] = [{ x: g.pos.get(from)![0], z: g.pos.get(from)![1], wait: -1, crossing: -1 }];
  for (const e of edges) for (let i = 1; i < e.pts.length; i++) {
    wp.push({ x: e.pts[i][0], z: e.pts[i][1], wait: e.cross >= 0 && i === 1 ? e.cross : -1, crossing: e.cross });
  }
  m.set(key, wp);
  return wp;
}
export { DISTRICT_ORDER };

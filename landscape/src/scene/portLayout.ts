/*
 * Port layout and road graph, recomputed whenever the number of visible projects changes (see layout.ts).
 * The exports are live bindings: after recomputePort(n) every importer sees the new grid.
 *
 * Yards sit in COLS x ROWS lots. One street runs along the bottom of every row (aisles) and one between every pair of
 * columns (streets), so the roads form a grid with an intersection at every crossing. All roads are one way, alternating,
 * and the outer ring closes into a loop, so a truck can always reach any yard:
 *   aisles: even rows east, odd rows west      streets: west edge north, east edge south, inner streets alternate
 * Trucks enter at the IN gate (top-left), drive a route of turns to their yards, and leave through the OUT gate (bottom-left).
 */
export type V2 = [number, number];
export const COL_GAP = 19, ROW_GAP = 16;
export const YARD_W = 13, YARD_D = 11;

export let COLS = 6, ROWS = 6, AISLES = 6;
export let X_MAX = 0, X_E = 0, X_W = 0, X_GATE = 0;
export let SLAB_X0 = 0, SLAB_X1 = 0, SLAB_Z0 = 0, SLAB_Z1 = 0, QUAY_Z = 0;
export let SLAB = { cx: 0, cz: 0, w: 1, d: 1 };
export let ROAD_X0 = 0, ROAD_X1 = 0;
export let NODE_COUNT = 0;
let Z0 = 0;

export function recomputePort(n: number) {
  const count = Math.max(1, n);
  COLS = Math.min(6, Math.max(3, Math.ceil(Math.sqrt(count * 1.4))));
  ROWS = Math.max(2, Math.ceil(count / COLS));
  AISLES = ROWS % 2 === 0 ? ROWS : ROWS + 1;
  Z0 = -((ROWS - 1) * ROW_GAP) / 2 - 4;
  X_MAX = ((COLS - 1) / 2) * COL_GAP + 9.5;
  X_E = X_MAX + 4; X_W = -X_E; X_GATE = X_W - 8;
  SLAB_X0 = X_GATE - 4; SLAB_X1 = X_E + 7;
  QUAY_Z = aisleZ(AISLES - 1) + 11;
  SLAB_Z0 = Z0 - 15; SLAB_Z1 = QUAY_Z + 5;
  SLAB = { cx: (SLAB_X0 + SLAB_X1) / 2, cz: (SLAB_Z0 + SLAB_Z1) / 2, w: SLAB_X1 - SLAB_X0, d: SLAB_Z1 - SLAB_Z0 };
  ROAD_X0 = X_GATE; ROAD_X1 = X_E + 2.2;
  NODE_COUNT = AISLES * (COLS + 1);
}
export const portPos = (i: number): V2 => [((i % COLS) - (COLS - 1) / 2) * COL_GAP, Z0 + Math.floor(i / COLS) * ROW_GAP];
export const aisleZ = (k: number) => Z0 + k * ROW_GAP + 8;
export const streetX = (j: number) => (j === 0 ? X_W : j === COLS ? X_E : (j - COLS / 2) * COL_GAP);
export const aisleEast = (k: number) => k % 2 === 0;
export const streetSouth = (j: number) => (j === 0 ? false : j === COLS ? true : j % 2 === 1);
recomputePort(31); // after the helpers it uses are defined

// ---- graph --------------------------------------------------------------------------------------------
const N = (k: number, j: number) => k * (COLS + 1) + j;
const nodeK = (id: number) => Math.floor(id / (COLS + 1)), nodeJ = (id: number) => id % (COLS + 1);
export const nodePos = (id: number): V2 => [streetX(nodeJ(id)), aisleZ(nodeK(id))];

function out(id: number): number[] {
  const k = nodeK(id), j = nodeJ(id), r: number[] = [];
  if (aisleEast(k)) { if (j < COLS) r.push(N(k, j + 1)); } else if (j > 0) r.push(N(k, j - 1));
  if (streetSouth(j)) { if (k < AISLES - 1) r.push(N(k + 1, j)); } else if (k > 0) r.push(N(k - 1, j));
  return r;
}
function bfs(from: number, to: number): number[] {
  if (from === to) return [from];
  const prev = new Map<number, number>([[from, -1]]);
  const q = [from];
  while (q.length) {
    const u = q.shift()!;
    for (const v of out(u)) if (!prev.has(v)) { prev.set(v, u); if (v === to) { const path = [v]; let c = u; while (c !== -1) { path.unshift(c); c = prev.get(c)!; } return path; } q.push(v); }
  }
  return [from];
}

function rounded(points: V2[], radius: number, steps = 6): V2[] {
  const o: V2[] = [points[0]];
  for (let i = 1; i < points.length - 1; i++) {
    const [px, pz] = points[i - 1], [cx, cz] = points[i], [nx, nz] = points[i + 1];
    const a = Math.hypot(cx - px, cz - pz), b = Math.hypot(nx - cx, nz - cz);
    const straight = (cx - px) * (nz - cz) - (cz - pz) * (nx - cx) === 0;
    if (straight || a < 1e-6 || b < 1e-6) { o.push(points[i]); continue; }
    const ra = Math.min(radius, a / 2), rb = Math.min(radius, b / 2);
    const p0: V2 = [cx + ((px - cx) / a) * ra, cz + ((pz - cz) / a) * ra];
    const p1: V2 = [cx + ((nx - cx) / b) * rb, cz + ((nz - cz) / b) * rb];
    for (let k = 0; k <= steps; k++) { const t = k / steps, u = 1 - t; o.push([u * u * p0[0] + 2 * u * t * cx + t * t * p1[0], u * u * p0[1] + 2 * u * t * cz + t * t * p1[1]]); }
  }
  o.push(points[points.length - 1]);
  return o;
}

export interface Route { pts: V2[]; cum: number[]; len: number; stops: { s: number; yard: number }[]; nodes: { id: number; s: number }[] }

function nearestS(pts: V2[], cum: number[], x: number, z: number, lo: number, hi: number): number {
  let best = lo, bd = Infinity;
  for (let i = 0; i < pts.length; i++) {
    if (cum[i] < lo || cum[i] > hi) continue;
    const d = Math.hypot(pts[i][0] - x, pts[i][1] - z);
    if (d < bd) { bd = d; best = cum[i]; }
  }
  return best;
}

/** Route for visiting the given yards in order of the road, then leaving. */
export function buildRoute(yards: number[]): Route {
  const seq: number[] = [N(0, 0)];
  const bays: { yard: number; a: number; b: number }[] = [];
  const visits = yards.map((i) => {
    const k = Math.min(Math.floor(i / COLS), AISLES - 1), c = i % COLS;
    const east = aisleEast(k);
    return { yard: i, a: east ? N(k, c) : N(k, c + 1), b: east ? N(k, c + 1) : N(k, c) };
  });
  const todo = [...visits];
  let cur = seq[0];
  while (todo.length) {
    let bi = 0, bl = Infinity;
    todo.forEach((v, i) => { const l = bfs(cur, v.a).length; if (l < bl) { bl = l; bi = i; } });
    const v = todo.splice(bi, 1)[0];
    seq.push(...bfs(cur, v.a).slice(1));
    seq.push(v.b);
    bays.push({ yard: v.yard, a: v.a, b: v.b });
    cur = v.b;
  }
  seq.push(...bfs(cur, N(AISLES - 1, 0)).slice(1));

  const raw: V2[] = [[X_GATE - 2, aisleZ(0)], ...seq.map(nodePos), [X_GATE - 2, aisleZ(AISLES - 1)]];
  const pts = rounded(raw, 3.4);
  const cum: number[] = [];
  pts.forEach((p, i) => cum.push(i === 0 ? 0 : cum[i - 1] + Math.hypot(p[0] - pts[i - 1][0], p[1] - pts[i - 1][1])));
  const len = cum[cum.length - 1];
  const approx: number[] = [];
  raw.forEach((p, i) => approx.push(i === 0 ? 0 : approx[i - 1] + Math.hypot(p[0] - raw[i - 1][0], p[1] - raw[i - 1][1])));
  const nodes = seq.map((id, i) => { const [x, z] = nodePos(id); return { id, s: nearestS(pts, cum, x, z, approx[i + 1] - 9, approx[i + 1] + 3) }; });
  const stops = bays.map((b) => {
    const ia = seq.findIndex((id, i) => id === b.a && seq[i + 1] === b.b);
    const [x] = portPos(b.yard);
    const [, az] = nodePos(b.a);
    return { yard: b.yard, s: nearestS(pts, cum, x, az, approx[ia + 1] - 3, approx[ia + 2] + 3) };
  });
  stops.sort((p, q) => p.s - q.s);
  return { pts, cum, len, stops, nodes };
}

export function sampleRoute(r: Route, s: number): { x: number; z: number; heading: number } {
  const d = Math.max(0, Math.min(r.len, s));
  let lo = 0, hi = r.cum.length - 1;
  while (hi - lo > 1) { const m = (lo + hi) >> 1; if (r.cum[m] < d) lo = m; else hi = m; }
  const [ax, az] = r.pts[lo], [bx, bz] = r.pts[hi];
  const k = (d - r.cum[lo]) / Math.max(1e-6, r.cum[hi] - r.cum[lo]);
  return { x: ax + (bx - ax) * k, z: az + (bz - az) * k, heading: Math.atan2(bz - az, bx - ax) };
}

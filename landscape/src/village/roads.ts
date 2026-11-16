// Road network: a roundabout in the centre and four arms (0 east, 1 south, 2 west, 3 north).
// Right-hand traffic; on the roundabout cars circulate counter-clockwise as seen from above.

export const DIRS: ReadonlyArray<readonly [number, number]> = [
  [1, 0],
  [0, 1],
  [-1, 0],
  [0, -1],
];
export const ISLAND_R = 3.1;
export const RING_OUT = 5.9;
export const LANE_R = 4.5; // car lane radius on the roundabout
export const LANE = 1.1; // lane centre offset from the arm axis
export const SW = 3.2; // sidewalk centre offset from the arm axis
export const ARM_LEN = 35;
export const CROSS_T = 9.9; // zebra crossing distance from the centre
export const LINE_T = 11.4; // stop line
export const STOP_T = 12.2; // where a stopped car's centre waits
export const HEAD_T = 10.9; // traffic light pole
export const INNER_T = 5.13; // where the sidewalks meet the roundabout

/** Unit vector perpendicular to arm `a` (the "+" sidewalk side). */
export const perp = (a: number): readonly [number, number] => [-DIRS[a][1], DIRS[a][0]];
export const armPoint = (a: number, t: number, lat: number): [number, number] => {
  const d = DIRS[a], p = perp(a);
  return [d[0] * t + p[0] * lat, d[1] * t + p[1] * lat];
};

// ---------------------------------------------------------------- signals
// Cycle: east-west green, yellow, all red, north-south green, yellow, all red.
const PHASES: { dur: number; axis: 0 | 1; kind: "g" | "y" | "r" }[] = [
  { dur: 10, axis: 0, kind: "g" },
  { dur: 1.5, axis: 0, kind: "y" },
  { dur: 1.2, axis: 0, kind: "r" },
  { dur: 10, axis: 1, kind: "g" },
  { dur: 1.5, axis: 1, kind: "y" },
  { dur: 1.2, axis: 1, kind: "r" },
];
const CYCLE = PHASES.reduce((s, p) => s + p.dur, 0);
export type Light = "green" | "yellow" | "red";

export function phaseAt(t: number) {
  let x = ((t % CYCLE) + CYCLE) % CYCLE;
  for (const p of PHASES) {
    if (x < p.dur) return { ...p, elapsed: x, remaining: p.dur - x };
    x -= p.dur;
  }
  return { ...PHASES[0], elapsed: 0, remaining: PHASES[0].dur };
}
export function lightFor(arm: number, t: number): Light {
  const p = phaseAt(t), axis = arm % 2;
  if (p.kind === "r" || p.axis !== axis) return "red";
  return p.kind === "g" ? "green" : "yellow";
}
/** Pedestrians may start crossing arm `arm` while cross traffic has the green and enough time is left. */
export function canCross(arm: number, t: number): boolean {
  const p = phaseAt(t), axis = arm % 2;
  return p.kind === "g" && p.axis !== axis && p.elapsed > 0.8 && p.remaining > 3.4;
}
/** True while the cars on this arm are held (red or all-red), used to hold walkers who are already crossing. */
export const carsHeld = (arm: number, t: number) => lightFor(arm, t) === "red";

// ---------------------------------------------------------------- car paths
export interface Path {
  x: Float32Array;
  z: Float32Array;
  cum: Float32Array;
  total: number;
  stopS: number; // distance along the path of the stop line (centre target)
  ringStart: number;
  exitStart: number;
}
const cache = new Map<string, Path>();

function bez(p0: number[], p1: number[], p2: number[], p3: number[], n: number, out: number[][]) {
  for (let i = 1; i <= n; i++) {
    const u = i / n, v = 1 - u;
    out.push([
      v * v * v * p0[0] + 3 * v * v * u * p1[0] + 3 * v * u * u * p2[0] + u * u * u * p3[0],
      v * v * v * p0[1] + 3 * v * v * u * p1[1] + 3 * v * u * u * p2[1] + u * u * u * p3[1],
    ]);
  }
}

export function getPath(aIn: number, aOut: number): Path {
  const key = `${aIn}>${aOut}`;
  const hit = cache.get(key);
  if (hit) return hit;
  const pts: number[][] = [];
  const dIn = DIRS[aIn], dOut = DIRS[aOut];
  // 1) inbound straight (lane is on the right of the travel direction = -perp)
  const startT = ARM_LEN, endT = 8.2;
  for (let t = startT; t >= endT; t -= 0.5) pts.push(armPoint(aIn, t, -LANE));
  const ringStart = pts.length;
  // 2) merge onto the ring
  const th1 = Math.atan2(dIn[1], dIn[0]) - 0.5;
  const q1 = [LANE_R * Math.cos(th1), LANE_R * Math.sin(th1)];
  const t1 = [Math.sin(th1), -Math.cos(th1)];
  const p0 = armPoint(aIn, endT, -LANE);
  bez(p0, [p0[0] - dIn[0] * 2.2, p0[1] - dIn[1] * 2.2], [q1[0] - t1[0] * 1.7, q1[1] - t1[1] * 1.7], q1, 14, pts);
  // 3) arc counter-clockwise (angle decreasing)
  const th2 = Math.atan2(dOut[1], dOut[0]) + 0.5;
  let sweep = th1 - th2;
  while (sweep < 0.2) sweep += Math.PI * 2;
  const steps = Math.max(6, Math.ceil(sweep / 0.06));
  for (let i = 1; i <= steps; i++) {
    const th = th1 - (sweep * i) / steps;
    pts.push([LANE_R * Math.cos(th), LANE_R * Math.sin(th)]);
  }
  const exitStart = pts.length;
  // 4) leave the ring
  const q2 = pts[pts.length - 1];
  const t2 = [Math.sin(th2), -Math.cos(th2)];
  const p3 = armPoint(aOut, endT, LANE);
  bez(q2, [q2[0] + t2[0] * 1.7, q2[1] + t2[1] * 1.7], [p3[0] - dOut[0] * 2.2, p3[1] - dOut[1] * 2.2], p3, 14, pts);
  // 5) outbound straight
  for (let t = endT + 0.5; t <= startT; t += 0.5) pts.push(armPoint(aOut, t, LANE));
  const n = pts.length;
  const x = new Float32Array(n), z = new Float32Array(n), cum = new Float32Array(n);
  for (let i = 0; i < n; i++) {
    x[i] = pts[i][0];
    z[i] = pts[i][1];
    if (i) cum[i] = cum[i - 1] + Math.hypot(x[i] - x[i - 1], z[i] - z[i - 1]);
  }
  const path: Path = { x, z, cum, total: cum[n - 1], stopS: cum[Math.round((startT - STOP_T) / 0.5)], ringStart: cum[ringStart], exitStart: cum[exitStart] };
  cache.set(key, path);
  return path;
}

/** Position and heading at distance s (cursor makes repeated lookups cheap). */
export function sample(path: Path, s: number, cur: { i: number }, out: { x: number; z: number; hx: number; hz: number }) {
  const c = path.cum, n = c.length;
  let i = Math.min(cur.i, n - 2);
  while (i > 0 && c[i] > s) i--;
  while (i < n - 2 && c[i + 1] < s) i++;
  cur.i = i;
  const seg = c[i + 1] - c[i] || 1, u = Math.min(1, Math.max(0, (s - c[i]) / seg));
  out.x = path.x[i] + (path.x[i + 1] - path.x[i]) * u;
  out.z = path.z[i] + (path.z[i + 1] - path.z[i]) * u;
  const dx = path.x[i + 1] - path.x[i], dz = path.z[i + 1] - path.z[i], l = Math.hypot(dx, dz) || 1;
  out.hx = dx / l;
  out.hz = dz / l;
}

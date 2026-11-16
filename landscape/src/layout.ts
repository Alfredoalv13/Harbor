import { PROJECTS, Project, islandRadius } from "./data";
import { recomputePort } from "./scene/portLayout";

/*
 * Layout follows what is visible. Whenever a project is hidden, removed or brought back, every view recomputes from the
 * visible list: the archipelago repacks its islands, the port refits its grid and roads, the town reassigns plots.
 * Components read this state while rendering; `version` changes each time so memoised pieces can rebuild.
 */
export const layoutState = {
  version: 0,
  visible: [] as Project[],
  archi: new Map<string, [number, number]>(),       // target island positions
  live: new Map<string, [number, number, number]>(), // positions islands are actually at right now (x, z, radius), for the water shader
};

/** Spiral packing: biggest islands near the centre, each new island on the first free spot of a golden-angle spiral. */
function packArchipelago(list: Project[]) {
  const placed: { x: number; z: number; r: number }[] = [];
  const map = new Map<string, [number, number]>();
  list.forEach((p) => {
    const r = islandRadius(p);
    for (let k = 0; k < 4000; k++) {
      const ang = k * 2.39996, dist = 1.9 * Math.sqrt(k) * 1.55;
      const x = Math.cos(ang) * dist * 1.25, z = Math.sin(ang) * dist * 0.85;
      if (placed.every((q) => Math.hypot(q.x - x, q.z - z) > q.r + r + 6.5)) { placed.push({ x, z, r }); map.set(p.id, [x, z]); return; }
    }
  });
  return map;
}

let lastKey = "";
export function applyLayouts(visible: Project[]) {
  const key = visible.map((p) => p.id).join("|");
  if (key === lastKey && layoutState.visible.length) return;
  lastKey = key;
  layoutState.visible = visible;
  layoutState.archi = packArchipelago(visible);
  recomputePort(visible.length);
  layoutState.version++;
}

export function archiBounds() {
  const pts = [...layoutState.archi.values()];
  if (!pts.length) return { cx: 0, cz: 0, ext: 60 };
  const xs = pts.map((p) => p[0]), zs = pts.map((p) => p[1]);
  const cx = (Math.min(...xs) + Math.max(...xs)) / 2, cz = (Math.min(...zs) + Math.max(...zs)) / 2;
  return { cx, cz, ext: Math.max(Math.max(...xs) - Math.min(...xs), (Math.max(...zs) - Math.min(...zs)) * 1.4) };
}
applyLayouts(PROJECTS);

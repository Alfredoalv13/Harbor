import { useFrame, useThree } from "@react-three/fiber";
import * as THREE from "three";
import { PROJECTS } from "../data";
import { useStore } from "../store";
import { anchors, badgeEls } from "./anchors";

const v = new THREE.Vector3();
const cam = new THREE.Vector3();
const byId = new Map(PROJECTS.map((p) => [p.id, p]));
interface Size { lw: number; lh: number; gw: number; gh: number }
const sizes = new Map<string, Size>();
let measureKey = "";

const attention = (id: string) => {
  const p = byId.get(id); if (!p) return 0;
  return p.claude * 30 + (p.ci === "fail" ? 25 : 0) + (p.prs ?? 0) * 10 + (p.tasks > 0 ? 8 : 0) + (p.dirty ? 3 : 0) + p.momentum * 12 - Math.min(p.staleDays, 200) / 40;
};

/**
 * Projects each project's anchor to the screen, scales it with distance, and decides how much of the badge to show.
 * Labels compete for space in priority order (selected, hovered, search hit, needs-you, busy) so the ones that matter
 * stay readable: full label and icons, then icons only, then just a dot.
 */
export function LabelProjector() {
  const { camera, size } = useThree();
  useFrame(() => {
    const st = useStore.getState();
    const L = st.labels, sel = st.selectedId, hov = st.hoveredId, q = st.query.trim().toLowerCase();
    const key = JSON.stringify([L.size, L.style, L.shape, L.icons, st.view, size.width]);
    const remeasure = key !== measureKey;
    if (remeasure) { measureKey = key; sizes.clear(); }
    cam.copy(camera.position);

    type Item = { id: string; el: HTMLElement; x: number; y: number; k: number; pri: number; z: number };
    const items: Item[] = [];
    badgeEls.forEach((el, id) => {
      const a = anchors[id];
      if (!a) return;
      v.set(a.x, a.y + L.height, a.z).project(camera);
      if (v.z > 1 || v.z < -1) { el.style.display = "none"; return; }
      el.style.display = "";
      if (!sizes.has(id)) {
        el.dataset.lod = "full"; el.style.transform = "none";
        const lab = el.querySelector<HTMLElement>(".plabel"), row = el.querySelector<HTMLElement>(".brow");
        sizes.set(id, { lw: lab?.offsetWidth ?? 80, lh: lab?.offsetHeight ?? 26, gw: row?.offsetWidth ?? 0, gh: row?.offsetHeight ?? 0 });
      }
      const dist = Math.max(1, cam.distanceTo(a));
      const k = L.depthScale ? Math.min(1.2, Math.max(0.55, 105 / dist)) : 1;
      const match = q && byId.get(id)!.name.toLowerCase().includes(q);
      const pri = (id === sel ? 1e6 : 0) + (id === hov ? 5e5 : 0) + (match ? 2e5 : 0) + attention(id) + (1 - v.z) * 5;
      items.push({ id, el, x: (v.x * 0.5 + 0.5) * size.width, y: (-v.y * 0.5 + 0.5) * size.height, k, pri, z: Math.round((1 - v.z) * 1000) });
    });
    items.sort((a, b) => b.pri - a.pri);

    const taken: [number, number, number, number][] = [];
    const hits = (r: [number, number, number, number]) => taken.some((t) => r[0] < t[2] && r[2] > t[0] && r[1] < t[3] && r[3] > t[1]);
    const pad = 4;
    for (const it of items) {
      const s = sizes.get(it.id)!;
      const hasGlyphs = L.icons && s.gw > 0;
      const isSel = it.id === sel || it.id === hov;
      const wantLabel = L.mode === "all" || L.mode === "smart" || (L.mode === "attention" && attention(it.id) > 20) || isSel || (q && it.pri >= 2e5 && it.pri < 5e5);
      const labelOn = L.mode !== "off" && wantLabel;
      const fw = (Math.max(s.lw, hasGlyphs ? s.gw : 0)) * it.k, fh = ((hasGlyphs ? s.gh + 5 : 0) + s.lh) * it.k;
      const gwk = s.gw * it.k, ghk = s.gh * it.k;
      let lod: "full" | "glyphs" | "label" | "dot" = "dot";
      const rectFull: [number, number, number, number] = [it.x - fw / 2 - pad, it.y - fh - pad, it.x + fw / 2 + pad, it.y + pad];
      const rectGly: [number, number, number, number] = [it.x - gwk / 2 - pad, it.y - ghk - pad, it.x + gwk / 2 + pad, it.y + pad];
      const rectLab: [number, number, number, number] = [it.x - (s.lw * it.k) / 2 - pad, it.y - s.lh * it.k - pad, it.x + (s.lw * it.k) / 2 + pad, it.y + pad];
      const force = isSel || L.mode === "all";
      if (labelOn && (force || !hits(rectFull))) { lod = hasGlyphs ? "full" : "label"; taken.push(rectFull); }
      else if (hasGlyphs && (force || !hits(rectGly))) { lod = "glyphs"; taken.push(rectGly); }
      else if (labelOn && !hasGlyphs && !hits(rectLab)) { lod = "label"; taken.push(rectLab); }
      else if (!hasGlyphs && L.mode === "off") { lod = "dot"; }
      it.el.dataset.lod = lod;
      it.el.dataset.dim = q && !(it.pri >= 2e5) ? "1" : "";
      it.el.style.transform = `translate(${it.x.toFixed(1)}px, ${it.y.toFixed(1)}px) translate(-50%, -100%) scale(${it.k.toFixed(3)})`;
      it.el.style.zIndex = String(Math.min(9999, Math.round(it.pri > 1e5 ? 9000 + it.z / 1000 : it.z)));
    }
  });
  return null;
}

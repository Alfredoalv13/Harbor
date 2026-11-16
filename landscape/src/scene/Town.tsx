import { useMemo, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import * as THREE from "three";
import { trafficOf } from "../data";
import { layoutState } from "../layout";
import { useOffIds } from "../store";
import { currentApps } from "../village/useVillage";
import { Building } from "../village/Building";
import { DISTRICT_ORDER, slotTransform } from "../village/village";
import { Ground, Harbor, Lamps, Roads, Vegetation, Windmill } from "../village/Terrain";
import { Cars, Intersection, Walkers } from "../village/Traffic";

/** Visitors from analytics: little people walk from the road to the building door and back. */
function VisitorWalkers() {
  const refs = useRef<(THREE.Group | null)[]>([]);
  const counters: Record<string, number> = {};
  const list = useMemo(() => {
    const APPS = currentApps();
    const out: { sx: number; sz: number; ex: number; ez: number; off: number; color: string }[] = [];
    APPS.forEach((a) => {
      const index = (counters[a.district] = (counters[a.district] ?? -1) + 1);
      const n = Math.min(6, trafficOf(a.project));
      const { x, z, rot } = slotTransform(a.district, index);
      const c = Math.cos(rot), s = Math.sin(rot);
      const at = (lx: number, lz: number) => ({ x: x + lx * c + lz * s, z: z - lx * s + lz * c });
      for (let k = 0; k < n; k++) {
        const lx = (k % 3 - 1) * 0.9, a0 = at(lx * 1.4, 6.2), a1 = at(lx * 0.4, 3.2);
        out.push({ sx: a0.x, sz: a0.z, ex: a1.x, ez: a1.z, off: k * 2.1 + index, color: ["#ff7a7a", "#ffd27a", "#7ac7ff", "#9be58a", "#d6a2ff"][k % 5] });
      }
    });
    return out;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [layoutState.version]);
  useFrame(({ clock }) => {
    list.forEach((w, i) => {
      const g = refs.current[i]; if (!g) return;
      const period = 12, u = ((clock.elapsedTime + w.off) % period) / period;
      const e = u < 0.4 ? u / 0.4 : u < 0.6 ? 1 : 1 - (u - 0.6) / 0.4;
      g.position.set(w.sx + (w.ex - w.sx) * e, 0.12 + Math.abs(Math.sin(clock.elapsedTime * 9 + i)) * 0.05, w.sz + (w.ez - w.sz) * e);
      g.visible = u < 0.6 || u > 0.62;
    });
  });
  return (
    <group>
      {list.map((w, i) => (
        <group key={i} ref={(g) => { refs.current[i] = g; }}>
          <mesh castShadow position={[0, 0.34, 0]}><capsuleGeometry args={[0.13, 0.32, 4, 8]} /><meshStandardMaterial color={w.color} /></mesh>
          <mesh position={[0, 0.74, 0]}><sphereGeometry args={[0.12, 8, 8]} /><meshStandardMaterial color="#f2c9a0" /></mesh>
        </group>
      ))}
    </group>
  );
}

// The Small town view is the village prototype's village, with projects as buildings and the attention props added in Building.
const OFF = new Set((new URLSearchParams(location.search).get("off") ?? "").split(",")); // debug: ?off=traffic,visitors,windmill
export function Town() {
  useOffIds();
  const APPS = currentApps();
  const counters: Record<string, number> = {};
  return (
    <group>
      <Ground />
      {!OFF.has("roads") && <Roads />}
      {!OFF.has("lamps") && <Lamps />}
      {!OFF.has("veg") && <Vegetation />}
      {!OFF.has("windmill") && <Windmill />}
      {!OFF.has("harbor") && <Harbor />}
      {!OFF.has("traffic") && <><Intersection /><Cars /><Walkers /></>}
      {!OFF.has("visitors") && <VisitorWalkers />}
      {APPS.map((a) => {
        const index = (counters[a.district] = (counters[a.district] ?? -1) + 1);
        return OFF.has("buildings") ? null : <Building key={a.id} app={a} index={index} />;
      })}
    </group>
  );
}
void DISTRICT_ORDER;

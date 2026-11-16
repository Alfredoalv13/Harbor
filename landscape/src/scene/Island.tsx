import { useEffect, useMemo, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import { RoundedBox } from "@react-three/drei";
import * as THREE from "three";
import { Project, hashStr, islandRadius, mulberry32, trafficOf } from "../data";
import { layoutState } from "../layout";
import { useStore } from "../store";
import { anchors } from "./anchors";
import { lampMat, windowMat } from "./shared";
import { RowboatModel, SailboatModel } from "./vehicles";

const GREENS = ["#5fb04a", "#6cc152", "#4f9f45", "#7bc95a"];
const PINES = ["#2f8a4a", "#3a9a52", "#2a7a44"];
const AUTUMN = ["#e0a23a", "#d9822b", "#c4552f"];

/** Low-poly blob with a wobbly outline, so no two islands are the same disc. */
function blobGeo(rTop: number, rBot: number, h: number, seed: number, jit: number) {
  const g = new THREE.CylinderGeometry(rTop, rBot, h, 22, 2, false);
  const p = g.attributes.position;
  for (let i = 0; i < p.count; i++) {
    const x = p.getX(i), z = p.getZ(i);
    const a = Math.atan2(z, x);
    const n = 1 + jit * (Math.sin(a * 3 + seed) + 0.6 * Math.sin(a * 5 + seed * 1.7) + 0.35 * Math.sin(a * 9 + seed * 0.4));
    p.setX(i, x * n); p.setZ(i, z * n);
  }
  g.computeVertexNormals();
  return g;
}

const smokeMat = new THREE.MeshStandardMaterial({ color: "#f4f1ec", transparent: true, opacity: 0.55, roughness: 1 });
const smokeGeo = new THREE.IcosahedronGeometry(0.2, 0);
export function Smoke({ position }: { position: [number, number, number] }) {
  const refs = useRef<(THREE.Mesh | null)[]>([]);
  useFrame(({ clock }) => {
    refs.current.forEach((m, i) => {
      if (!m) return;
      const p = (clock.elapsedTime * 0.28 + i / 4) % 1;
      m.position.set(Math.sin(p * 5 + i) * 0.15 + p * 0.5, p * 2.2, 0);
      m.scale.setScalar(0.5 + p * 1.6);
      m.visible = p < 0.97;
    });
  });
  return (
    <group position={position}>
      {[0, 1, 2, 3].map((i) => (
        <mesh key={i} ref={(m) => { refs.current[i] = m; }} geometry={smokeGeo} material={smokeMat} />
      ))}
    </group>
  );
}

const Wake = ({ len = 3 }: { len?: number }) => (
  <mesh rotation={[-Math.PI / 2, 0, 0]} position={[-len * 0.55, 0.03, 0]}>
    <planeGeometry args={[len, 0.9]} />
    <meshBasicMaterial color="#ffffff" transparent opacity={0.32} depthWrite={false} />
  </mesh>
);

/** Largest orbit radius (from a preferred list) that keeps this boat clear of every other island. */
function freeOrbit(center: [number, number], r: number, id: string) {
  for (const k of [1.55, 1.4, 1.28]) {
    const R = r * k;
    const ok = layoutState.visible.every((q) => { const qp = layoutState.archi.get(q.id); return q.id === id || !qp || Math.hypot(qp[0] - center[0], qp[1] - center[1]) > R + islandRadius(q) * 1.15 + 1.5; });
    if (ok) return R;
  }
  return null;
}

export function Sailboat({ radius, color, phase }: { radius: number; color: string; phase: number }) {
  const g = useRef<THREE.Group>(null);
  useFrame(({ clock }) => {
    if (!g.current) return;
    const a = clock.elapsedTime * 0.2 + phase;
    g.current.position.set(Math.cos(a) * radius, 0.05 + Math.sin(clock.elapsedTime * 1.6 + phase) * 0.05, Math.sin(a) * radius);
    // forward (+x) follows the circle's tangent so the boat always sails bow first
    g.current.rotation.y = -(a + Math.PI / 2);
    g.current.rotation.x = Math.sin(clock.elapsedTime * 1.2 + phase) * 0.04;
  });
  return (
    <group ref={g}>
      <SailboatModel stripe={color} />
      <Wake />
    </group>
  );
}

function Rowboat({ angle, radius }: { angle: number; radius: number }) {
  const g = useRef<THREE.Group>(null);
  useFrame(({ clock }) => {
    if (!g.current) return;
    g.current.position.y = 0.04 + Math.sin(clock.elapsedTime * 1.7 + angle) * 0.06;
    g.current.rotation.y = -(angle + Math.PI / 2) + Math.sin(clock.elapsedTime * 0.6) * 0.35;
  });
  return (
    <group ref={g} position={[Math.cos(angle) * radius, 0, Math.sin(angle) * radius]}>
      <RowboatModel />
    </group>
  );
}

const NO_STORM = new URLSearchParams(location.search).get("off")?.split(",").includes("storm");
export function Storm({ y }: { y: number }) {
  if (NO_STORM) return null;
  const g = useRef<THREE.Group>(null);
  const bolt = useRef<THREE.Mesh>(null);
  const light = useRef<THREE.PointLight>(null);
  useFrame(({ clock }) => {
    const t = clock.elapsedTime;
    if (g.current) g.current.position.x = Math.sin(t * 0.4) * 0.5;
    const flash = Math.sin(t * 5.1) > 0.93 || Math.sin(t * 2.3 + 1) > 0.985;
    if (bolt.current) bolt.current.visible = flash;
    if (light.current) light.current.intensity = flash ? 9 : 0;
  });
  const mat = <meshStandardMaterial color="#4b5560" roughness={1} flatShading />;
  return (
    <group position={[0, y, 0]}>
      <group ref={g}>
        {([[-1.6, 0, 1.2], [0, 0.55, 1.7], [1.7, 0, 1.3], [0.2, -0.2, 1.4]] as number[][]).map((c, i) => (
          <mesh key={i} castShadow position={[c[0], c[1], 0]} scale={c[2]}><icosahedronGeometry args={[1, 1]} />{mat}</mesh>
        ))}
      </group>
      <mesh ref={bolt} position={[0.3, -2.1, 0]} rotation={[0, 0, 0.18]} visible={false}>
        <coneGeometry args={[0.22, 3.4, 4]} /><meshBasicMaterial color="#fff2a0" />
      </mesh>
      <pointLight ref={light} position={[0, -1.4, 0]} color="#fff2a0" intensity={0} distance={20} />
    </group>
  );
}

/** Picks an approach direction for the dock that does not cross any other island. */
function clearApproach(center: [number, number], dock: [number, number], r: number, id: string) {
  const base = Math.atan2(dock[1] - center[1], dock[0] - center[0]);
  const reach = r + 70;
  for (const off of [0, 0.35, -0.35, 0.7, -0.7, 1.05, -1.05, 1.5, -1.5, 2.1, -2.1, 2.8]) {
    const ang = base + off;
    const far: [number, number] = [dock[0] + Math.cos(ang) * reach, dock[1] + Math.sin(ang) * reach];
    const hits = layoutState.visible.some((q) => {
      const qp = layoutState.archi.get(q.id);
      if (q.id === id || !qp) return false;
      const [dx, dz] = [far[0] - dock[0], far[1] - dock[1]], [fx, fz] = [qp[0] - dock[0], qp[1] - dock[1]];
      const t = Math.max(0, Math.min(1, (fx * dx + fz * dz) / (dx * dx + dz * dz)));
      return Math.hypot(fx - dx * t, fz - dz * t) < islandRadius(q) * 1.2 + 2;
    });
    if (!hits) return { ang, far };
  }
  return null;
}

/** Visitor boats from analytics: sail in along a clear channel, tie up at the dock, wait, then sail out bow first. */
function VisitorBoats({ n, p, c, r, seed }: { n: number; p: Project; c: [number, number]; r: number; seed: number }) {
  const refs = useRef<(THREE.Group | null)[]>([]);
  const dockLocal = useMemo(() => new THREE.Vector3(Math.cos(-2.2) * r * 1.3, 0.1, Math.sin(-2.2) * r * 1.3), [r]);
  const ver = layoutState.version;
  const route = useMemo(() => clearApproach(c, [c[0] + dockLocal.x, c[1] + dockLocal.z], r, p.id), [p, c, r, dockLocal, ver]); // eslint-disable-line react-hooks/exhaustive-deps
  const tmpA = useMemo(() => new THREE.Vector3(), []);
  useFrame(({ clock }) => {
    if (!route) return;
    refs.current.forEach((g, k) => {
      if (!g) return;
      // lanes: each boat sails a slightly different line into the channel so they never overlap
      const side = (k - (n - 1) / 2) * 1.3;
      const perp = route.ang + Math.PI / 2;
      const far = tmpA.set(dockLocal.x + Math.cos(route.ang) * (r + 70) + Math.cos(perp) * side, 0.1, dockLocal.z + Math.sin(route.ang) * (r + 70) + Math.sin(perp) * side);
      const period = 34, u = ((clock.elapsedTime + (k * period) / n + (seed % 7)) % period) / period;
      const moving = u < 0.5 || u > 0.72;
      const e = u < 0.5 ? 1 - Math.pow(1 - u / 0.5, 2) : u < 0.72 ? 1 : 1 - Math.pow((u - 0.72) / 0.28, 2);
      g.position.set(far.x + (dockLocal.x - far.x) * e, 0.1 + Math.sin(clock.elapsedTime * 1.8 + k) * 0.05, far.z + (dockLocal.z - far.z) * e);
      const heading = u > 0.72 ? Math.atan2(far.z - dockLocal.z, far.x - dockLocal.x) : Math.atan2(dockLocal.z - far.z, dockLocal.x - far.x);
      g.rotation.y = -heading;
      const wake = g.children[1] as THREE.Mesh | undefined;
      if (wake) wake.visible = moving;
    });
  });
  if (!route) return null;
  return (
    <group>
      {Array.from({ length: n }, (_, k) => (
        <group key={k} ref={(g) => { refs.current[k] = g; }}>
          <SailboatModel sail={["#ffffff", "#ffe9b8", "#e8f2ff", "#ffe0d6"][k % 4]} stripe={["#ffd27a", "#6ea8ff", "#ff9a7a", "#8fe6e6"][k % 4]} />
          <Wake len={2.4} />
        </group>
      ))}
    </group>
  );
}

export function Island({ p }: { p: Project }) {
  const r = islandRadius(p);
  const select = useStore((s) => s.select);
  const hover = useStore((s) => s.hover);
  const selected = useStore((s) => s.selectedId === p.id);
  const hovered = useStore((s) => s.hoveredId === p.id);
  const group = useRef<THREE.Group>(null);
  const rootRef = useRef<THREE.Group>(null);
  const ring = useRef<THREE.Mesh>(null);

  const target: [number, number] = layoutState.archi.get(p.id) ?? [0, 0];
  const initial = useRef<[number, number, number]>([target[0], 0, target[1]]).current;
  const lay = layoutState.version;
  const orbit = useMemo(() => freeOrbit(target, r, p.id), [p, r, lay]); // eslint-disable-line react-hooks/exhaustive-deps
  const stale = p.staleDays > 30;
  const dim = stale || p.stage === "paused";
  const seed = hashStr(p.id);

  const geo = useMemo(() => ({
    sand: blobGeo(r, r * 1.22, 2.4, seed % 97, 0.1),
    grass: blobGeo(r * 0.8, r * 0.92, 0.55, (seed % 97) + 1, 0.13),
    rock: blobGeo(r * 1.15, r * 0.75, 3.2, (seed % 97) + 2, 0.16),
  }), [r, seed]);

  const scatter = useMemo(() => {
    const R = mulberry32(seed);
    const n = p.stage === "idea" ? 2 : 3 + Math.floor(p.momentum * 7);
    const items: { x: number; z: number; s: number; type: "round" | "pine"; c: string }[] = [];
    let guard = 0;
    while (items.length < n && guard++ < 80) {
      const a = R() * Math.PI * 2, d = r * (0.28 + R() * 0.42);
      const x = Math.cos(a) * d, z = Math.sin(a) * d;
      if (Math.hypot(x, z) < 1.9) continue;
      if (Math.abs(a - 0.9) < 0.35) continue; // keep the lantern corner clear
      const pine = R() < 0.4;
      const palette = dim ? ["#7d9a82", "#6f8f78"] : p.stage === "paused" ? AUTUMN : pine ? PINES : GREENS;
      items.push({ x, z, s: 0.8 + R() * 0.7, type: pine ? "pine" : "round", c: palette[Math.floor(R() * palette.length)] });
    }
    return items;
  }, [p, r, seed, dim]);

  const houseH = 1.3 + p.momentum * 2.4;
  const houseTop = p.stage === "idea" ? 2.2 : 1.1 + houseH + 1.5;
  const top = Math.max(houseTop, p.claude ? 5.4 : 0) + (p.ci === "fail" ? 2.4 : 0);

  useEffect(() => {
    anchors[p.id] = new THREE.Vector3(initial[0], top + 0.6, initial[2]);
    return () => { layoutState.live.delete(p.id); };
  }, [p, top, initial]);

  useFrame((_, dt) => {
    // glide to the current layout spot
    const g = rootRef.current;
    if (g) {
      const k = 1 - Math.exp(-dt * 2.6);
      g.position.x += (target[0] - g.position.x) * k; g.position.z += (target[1] - g.position.z) * k;
      layoutState.live.set(p.id, [g.position.x, g.position.z, r * 1.05]);
      const a = anchors[p.id]; if (a) { a.x = g.position.x; a.z = g.position.z; }
    }
    if (group.current) {
      const target = hovered || selected ? 1.035 : 1;
      group.current.scale.lerp(new THREE.Vector3(target, target, target), 1 - Math.exp(-dt * 8));
    }
    if (ring.current) ring.current.rotation.z += dt * 0.4;
  });

  const sandC = dim ? "#b9b39a" : "#f0d9a0";
  const grassC = dim ? "#7f9a7c" : ({ idea: "#8fd070", building: "#7ac45b", shipped: "#6cc152", maintained: "#5fb04a", paused: "#7a9a78" } as const)[p.stage];
  const wallC = p.stage === "shipped" || p.stage === "maintained" ? "#fff6e8" : p.stage === "paused" ? "#c9c4b8" : "#f2e6cf";
  const roofC = (p.mrr ?? 0) > 0 ? "#f6c945" : p.stage === "paused" ? "#8a7a8a" : p.stage === "shipped" ? "#d9573f" : p.stage === "maintained" ? "#8a62b0" : "#e8923a";

  const lanternAngle = 0.9;
  const lx = Math.cos(lanternAngle) * r * 0.68, lz = Math.sin(lanternAngle) * r * 0.68;

  return (
    <group ref={rootRef} position={initial}>
      <group
        ref={group}
        onClick={(e) => { e.stopPropagation(); select(p.id); }}
        onDoubleClick={(e) => { e.stopPropagation(); useStore.getState().openProject(p.id); }}
        onPointerOver={(e) => { e.stopPropagation(); hover(p.id); }}
        onPointerOut={() => hover(null)}
      >
        <mesh geometry={geo.rock} position={[0, -1.7, 0]} castShadow><meshStandardMaterial color="#8a6a4a" roughness={1} flatShading /></mesh>
        <mesh geometry={geo.sand} position={[0, -0.4, 0]} castShadow receiveShadow><meshStandardMaterial color={sandC} roughness={1} flatShading /></mesh>
        <mesh geometry={geo.grass} position={[0, 0.82, 0]} castShadow receiveShadow><meshStandardMaterial color={grassC} roughness={1} flatShading /></mesh>

        {scatter.map((t, i) => (
          <group key={i} position={[t.x, 1.1, t.z]} scale={t.s}>
            <mesh castShadow position={[0, 0.3, 0]}><cylinderGeometry args={[0.08, 0.13, 0.7, 5]} /><meshStandardMaterial color="#7a5a3a" roughness={1} /></mesh>
            {t.type === "round"
              ? <mesh castShadow position={[0, 1.05, 0]}><icosahedronGeometry args={[0.62, 0]} /><meshStandardMaterial color={t.c} roughness={1} flatShading /></mesh>
              : <mesh castShadow position={[0, 1.25, 0]}><coneGeometry args={[0.55, 1.6, 6]} /><meshStandardMaterial color={t.c} roughness={1} flatShading /></mesh>}
          </group>
        ))}

        {p.stage === "idea" && (
          <group position={[0, 1.1, 0]}>
            <mesh castShadow position={[0, 0.2, 0]} scale={[1.6, 0.6, 1.6]}><icosahedronGeometry args={[0.9, 1]} /><meshStandardMaterial color="#9a7a55" roughness={1} flatShading /></mesh>
            <mesh castShadow position={[0, 1.05, 0]}><cylinderGeometry args={[0.07, 0.1, 1.2, 5]} /><meshStandardMaterial color="#7a5a3a" /></mesh>
            <mesh castShadow position={[0, 1.8, 0]}><icosahedronGeometry args={[0.55, 0]} /><meshStandardMaterial color="#5cc47a" flatShading /></mesh>
          </group>
        )}

        {p.stage === "maintained" && (
          <group position={[0, 1.1, 0]}>
            {([[-1.5, -0.6, 1.2], [0.2, 0.9, 1.5], [1.5, -0.7, 1.1]] as number[][]).map((h, i) => (
              <group key={i} position={[h[0], 0, h[1]]}>
                <RoundedBox args={[1.1, h[2], 1.1]} radius={0.06} smoothness={2} position={[0, h[2] / 2, 0]} castShadow receiveShadow><meshStandardMaterial color={wallC} roughness={0.9} /></RoundedBox>
                <mesh castShadow position={[0, h[2] + 0.45, 0]} rotation={[0, Math.PI / 4, 0]}><coneGeometry args={[0.95, 0.9, 4]} /><meshStandardMaterial color={roofC} roughness={0.85} flatShading /></mesh>
                <mesh position={[0, 0.5, 0.56]} material={windowMat}><boxGeometry args={[0.28, 0.32, 0.04]} /></mesh>
              </group>
            ))}
          </group>
        )}

        {(p.stage === "building" || p.stage === "shipped" || p.stage === "paused") && (
          <group position={[0, 1.1, 0]}>
            <RoundedBox args={[2.1, houseH, 2.1]} radius={0.08} smoothness={2} position={[0, houseH / 2, 0]} castShadow receiveShadow>
              <meshStandardMaterial color={wallC} roughness={0.9} />
            </RoundedBox>
            <mesh castShadow position={[0, houseH + 0.7, 0]} rotation={[0, Math.PI / 4, 0]}><coneGeometry args={[1.85, 1.4, 4]} /><meshStandardMaterial color={roofC} roughness={0.85} flatShading /></mesh>
            <mesh position={[0, 0.55, 1.06]}><boxGeometry args={[0.5, 1.0, 0.05]} /><meshStandardMaterial color="#6a4a35" roughness={1} /></mesh>
            {[-0.65, 0.65].map((x) => (
              <mesh key={x} position={[x, houseH * 0.62, 1.06]} material={windowMat}><boxGeometry args={[0.42, 0.5, 0.05]} /></mesh>
            ))}
            {p.momentum > 0.3 && <><mesh castShadow position={[0.6, houseH + 1.2, -0.4]}><boxGeometry args={[0.35, 0.9, 0.35]} /><meshStandardMaterial color="#8a5a40" /></mesh><Smoke position={[0.6, houseH + 1.7, -0.4]} /></>}
            {p.stage === "shipped" && (
              <group position={[-0.8, houseH + 1.4, 0.5]}>
                <mesh position={[0, 0.6, 0]}><cylinderGeometry args={[0.03, 0.03, 1.2, 5]} /><meshStandardMaterial color="#c8d6e2" /></mesh>
                <mesh position={[0.3, 1.0, 0]}><boxGeometry args={[0.6, 0.35, 0.03]} /><meshStandardMaterial color="#f5b544" /></mesh>
              </group>
            )}
            {(p.stage === "building" || p.tasks > 0) && (
              <group>
                {([[-1.35, -1.35], [1.35, -1.35], [-1.35, 1.35], [1.35, 1.35]] as number[][]).map((c, i) => (
                  <mesh key={i} position={[c[0], (houseH + 0.9) / 2, c[1]]}><boxGeometry args={[0.07, houseH + 0.9, 0.07]} /><meshStandardMaterial color="#9a7a50" /></mesh>
                ))}
                {[0.35, 0.75].map((f) => (
                  <mesh key={f} position={[0, (houseH + 0.9) * f, 0]}><boxGeometry args={[2.8, 0.06, 2.8]} /><meshStandardMaterial color="#b8955a" /></mesh>
                ))}
              </group>
            )}
          </group>
        )}

        {p.claude > 0 && (
          <group position={[lx, 1.1, lz]}>
            <mesh castShadow position={[0, 1.5, 0]}><boxGeometry args={[0.5, 3, 0.5]} /><meshStandardMaterial color="#e6edf2" roughness={0.8} /></mesh>
            <mesh castShadow position={[0, 3.15, 0]}><boxGeometry args={[0.8, 0.16, 0.8]} /><meshStandardMaterial color="#c8d6e2" /></mesh>
            {Array.from({ length: Math.min(p.claude, 4) }, (_, i) => (
              <mesh key={i} position={[0, 3.55 + i * 0.7, 0]} material={lampMat}><sphereGeometry args={[0.3, 12, 10]} /></mesh>
            ))}
          </group>
        )}
      </group>

      {trafficOf(p) > 0 && <VisitorBoats n={Math.min(4, trafficOf(p))} p={p} c={target} r={r} seed={seed} />}
      {(p.prs ?? 0) > 0 && orbit && <Sailboat radius={orbit} color="#6ea8ff" phase={seed % 6} />}
      {p.dirty && <Rowboat angle={2.5} radius={r * 1.42} />}
      {(p.prs ?? 0) > 0 && (
        <mesh position={[Math.cos(-2.2) * r * 1.02, 0.35, Math.sin(-2.2) * r * 1.02]} rotation={[0, 2.2, 0]}><boxGeometry args={[0.8, 0.12, 2.6]} /><meshStandardMaterial color="#8a6a45" roughness={1} /></mesh>
      )}
      {p.ci === "fail" && <Storm y={Math.max(houseTop, 4.5) + 2.6} />}
      {stale && (
        <mesh position={[0, 2.6, 0]} renderOrder={4}>
          <icosahedronGeometry args={[r * 0.5, 1]} />
          <meshBasicMaterial color="#dcecf4" transparent opacity={0.2} depthWrite={false} />
        </mesh>
      )}

      {(selected || hovered) && (
        <mesh ref={ring} rotation={[-Math.PI / 2, 0, 0]} position={[0, 0.08, 0]}>
          <ringGeometry args={[r * 1.45, r * 1.55, 64]} />
          <meshBasicMaterial color={selected ? "#ffffff" : "#ffe9b0"} transparent opacity={0.85} depthWrite={false} />
        </mesh>
      )}

    </group>
  );
}

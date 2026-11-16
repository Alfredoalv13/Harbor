import { useMemo, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import { RoundedBox } from "@react-three/drei";
import * as THREE from "three";
import { PROJECTS, Project, cargoOf, mulberry32, trafficOf } from "../data";
import { layoutState } from "../layout";
import { useOffIds, useStore, userTaskCounts } from "../store";
import { Interactive } from "./parts";
import { lampMat } from "./shared";
import {
  AISLES, COLS, NODE_COUNT, QUAY_Z, ROAD_X0, ROAD_X1, Route, SLAB, SLAB_X0, SLAB_X1, SLAB_Z0, SLAB_Z1, X_E, X_GATE, X_W, YARD_D, YARD_W,
  aisleEast, aisleZ, buildRoute, nodePos, portPos, sampleRoute, streetSouth, streetX,
} from "./portLayout";
import { CargoShipModel, CarModel, TruckModel } from "./vehicles";

/*
 * Container Port. A grid of one-way streets runs between the yard lots. Trucks enter at the IN gate, turn through the grid
 * to the yards they serve, stop at the bay, load or unload, and leave through the OUT gate. They hold at intersections until
 * the crossing is clear and keep a gap behind the truck in front, so they queue instead of overlapping.
 */

export { portPos };
export const CARGO_COLORS = { shipped: "#4aa86a", commits: "#3a7fe0", sessions: "#f2a03c", gold: "#f6c945" } as const;
const LANE_W = 3.8, CURB_W = 0.45, CURB = "#a9b1b6", ASPHALT = "#454d55";

// ---- cargo yards --------------------------------------------------------------------------------------
function signTexture(p: Project) {
  const c = document.createElement("canvas");
  c.width = 512; c.height = 256;
  const x = c.getContext("2d")!;
  x.fillStyle = "#0b141d"; x.beginPath(); x.roundRect(4, 4, 504, 248, 26); x.fill();
  x.strokeStyle = "#f5b544"; x.lineWidth = 6; x.stroke();
  x.fillStyle = "#ffffff"; x.font = "800 52px 'Bricolage Grotesque',sans-serif"; x.textBaseline = "alphabetic";
  let name = p.name;
  while (x.measureText(name).width > 450 && name.length > 4) name = name.slice(0, -2);
  x.fillText(name === p.name ? name : name + "…", 28, 76);
  x.fillStyle = "#8fa3b5"; x.font = "600 30px 'JetBrains Mono',monospace";
  x.fillText(`${p.commits30d} commits · ${p.sessions30d} chats`, 28, 124);
  const chips: [string, string][] = [];
  if (p.claude) chips.push([`${p.claude} waiting`, "#f5b544"]);
  if (p.prs) chips.push([`${p.prs} PR`, "#6ea8ff"]);
  if (p.tasks) chips.push([`${p.tasks} tasks`, "#c58bff"]);
  chips.push([p.ci === "fail" ? "CI red" : p.ci === "ok" ? "CI ok" : p.staleDays > 30 ? `quiet ${p.staleDays}d` : p.ci === "none" ? "no CI runs" : "CI unknown", p.ci === "fail" ? "#ff6b5b" : p.ci === "ok" ? "#3fc9b0" : "#8fa3b5"]);
  let cx = 28;
  chips.forEach(([t, col]) => {
    x.font = "700 27px 'JetBrains Mono',monospace";
    const w = x.measureText(t).width + 30;
    x.fillStyle = col; x.beginPath(); x.roundRect(cx, 156, w, 52, 14); x.fill();
    x.fillStyle = "#0b141d"; x.fillText(t, cx + 15, 192);
    cx += w + 10;
  });
  if (p.mrr) { x.fillStyle = "#f6c945"; x.font = "800 30px 'Bricolage Grotesque',sans-serif"; x.fillText(`$${p.mrr} MRR`, 28, 236); }
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4;
  return t;
}

function Yard({ p, i }: { p: Project; i: number }) {
  const pos = portPos(i);
  const stale = p.staleDays > 30;
  const nodes = useStore((st) => st.nodes);
  const mine = useMemo(() => userTaskCounts(nodes, p.id), [nodes, p.id]);
  const cargo = useMemo(() => { const c = cargoOf(p); return { ...c, shipped: Math.min(12, c.shipped + mine.done) }; }, [p, mine.done]);
  const boxes = useMemo(() => {
    const order: (keyof typeof CARGO_COLORS)[] = [
      ...Array<"shipped">(cargo.shipped).fill("shipped"),
      ...Array<"commits">(cargo.commits).fill("commits"),
      ...Array<"sessions">(cargo.sessions).fill("sessions"),
      ...Array<"gold">(cargo.gold).fill("gold"),
    ];
    return order.map((kind, n) => {
      const layer = Math.floor(n / 6), r = n % 6, ix = r % 3, iz = Math.floor(r / 3);
      return { x: (ix - 1) * 3.2, y: 0.65 + layer * 1.2, z: (iz - 0.5) * 1.5 + 0.4, c: stale ? "#8a8f94" : CARGO_COLORS[kind], gold: kind === "gold" };
    });
  }, [cargo, stale]);
  const layers = Math.max(1, Math.ceil(boxes.length / 6));
  const ghosts = Math.min(9, p.tasks + mine.open);
  const sign = useMemo(() => signTexture(p), [p]);
  const ghostEdges = useMemo(() => new THREE.EdgesGeometry(new THREE.BoxGeometry(3, 1.1, 1.3)), []);
  const trolley = useRef<THREE.Mesh>(null);
  const beacon = useRef<THREE.Mesh>(null);
  useFrame(({ clock }) => {
    if (trolley.current) trolley.current.position.x = Math.sin(clock.elapsedTime * 0.8) * 3.4;
    if (beacon.current) (beacon.current.material as THREE.MeshStandardMaterial).emissiveIntensity = 1.5 + Math.sin(clock.elapsedTime * 6) * 1.5;
  });
  const top = 1.3 + layers * 1.2 + (p.tasks ? 6 : p.claude ? 4 : 1.5);
  const hw = YARD_W / 2, hd = YARD_D / 2;
  return (
    <Interactive p={p} pos={pos} ring={8} top={top}>
      <mesh receiveShadow position={[0, 0.06, 0]}><boxGeometry args={[YARD_W, 0.12, YARD_D]} /><meshStandardMaterial color="#838d94" roughness={1} /></mesh>
      {/* painted corner brackets and a gate line toward the bay */}
      {[[-1, -1], [1, -1], [-1, 1], [1, 1]].map(([a, b], k) => (
        <group key={k} position={[a * (hw - 0.4), 0.13, b * (hd - 0.4)]}>
          <mesh position={[-a * 0.6, 0, 0]}><boxGeometry args={[1.2, 0.01, 0.14]} /><meshStandardMaterial color="#f3e9c4" /></mesh>
          <mesh position={[0, 0, -b * 0.6]}><boxGeometry args={[0.14, 0.01, 1.2]} /><meshStandardMaterial color="#f3e9c4" /></mesh>
        </group>
      ))}
      {boxes.map((b, k) => (
        <mesh key={k} castShadow receiveShadow position={[b.x, b.y, b.z]}>
          <boxGeometry args={[3, 1.1, 1.3]} />
          <meshStandardMaterial color={b.c} roughness={b.gold ? 0.25 : 0.7} metalness={b.gold ? 0.8 : 0.15} emissive={b.gold ? "#f6c945" : "#000000"} emissiveIntensity={b.gold ? 0.35 : 0} flatShading />
        </mesh>
      ))}
      {/* pending work: planned containers drawn as translucent outlines */}
      {Array.from({ length: ghosts }, (_, k) => (
        <group key={k} position={[(k % 3 - 1) * 3.2, 0.65 + Math.floor(k / 3) * 1.2, -3.6]}>
          <mesh><boxGeometry args={[3, 1.1, 1.3]} /><meshBasicMaterial color="#c58bff" transparent opacity={0.16} depthWrite={false} /></mesh>
          <lineSegments geometry={ghostEdges}><lineBasicMaterial color="#c58bff" /></lineSegments>
        </group>
      ))}
      {p.tasks > 0 && (
        <group position={[0, 0, 4.1]}>
          {[-4.8, 4.8].map((x) => <mesh key={x} castShadow position={[x, 3.4, 0]}><boxGeometry args={[0.35, 6.8, 0.35]} /><meshStandardMaterial color="#f5b544" /></mesh>)}
          <mesh castShadow position={[0, 6.8, 0]}><boxGeometry args={[10.4, 0.5, 0.6]} /><meshStandardMaterial color="#f5b544" /></mesh>
          <mesh ref={trolley} castShadow position={[0, 5.9, 0]}><boxGeometry args={[0.9, 1.3, 0.9]} /><meshStandardMaterial color="#2a3b4a" /></mesh>
        </group>
      )}
      {p.ci === "fail" && (
        <>
          {[[0, -hd + 0.25, YARD_W, 0.4], [0, hd - 0.25, YARD_W, 0.4], [-hw + 0.25, 0, 0.4, YARD_D], [hw - 0.25, 0, 0.4, YARD_D]].map(([x, z, w, d], k) => (
            <mesh key={k} position={[x, 0.16, z]}><boxGeometry args={[w, 0.08, d]} /><meshStandardMaterial color="#f5c542" emissive="#f5a000" emissiveIntensity={0.6} /></mesh>
          ))}
          <group position={[4.8, 0, -4.2]}>
            <mesh castShadow position={[0, 1.6, 0]}><cylinderGeometry args={[0.09, 0.09, 3.2, 5]} /><meshStandardMaterial color="#2a3b4a" /></mesh>
            <mesh ref={beacon} position={[0, 3.4, 0]}><sphereGeometry args={[0.45, 12, 10]} /><meshStandardMaterial color="#ff6b5b" emissive="#ff3b2b" emissiveIntensity={2} toneMapped={false} /></mesh>
          </group>
        </>
      )}
      {p.claude > 0 && (
        <group position={[-4.8, 0, -4.2]}>
          <mesh castShadow position={[0, 2.6, 0]}><cylinderGeometry args={[0.12, 0.14, 5.2, 6]} /><meshStandardMaterial color="#c8d6e2" /></mesh>
          {Array.from({ length: Math.min(p.claude, 3) }, (_, k) => <mesh key={k} position={[0, 5.5 + k * 0.7, 0]} material={lampMat}><sphereGeometry args={[0.32, 12, 10]} /></mesh>)}
        </group>
      )}
      {(p.prs ?? 0) > 0 && <group position={[2.8, 0.12, 3.9]} scale={0.7}><TruckModel cab="#6ea8ff" box={null} /></group>}
      {p.dirty && [0, 1].map((k) => <mesh key={k} castShadow position={[4.8, 0.4 + k * 0.5, 3.8]}><boxGeometry args={[1.5, 0.5, 1.1]} /><meshStandardMaterial color="#b8895a" /></mesh>)}
      {/* info board standing on the lot */}
      <group position={[-4.9, 0, 3.0]} rotation={[0, 0.2, 0]}>
        {[-2.2, 2.2].map((x) => <mesh key={x} castShadow position={[x, 0.9, 0]}><boxGeometry args={[0.14, 1.8, 0.14]} /><meshStandardMaterial color="#3a4048" /></mesh>)}
        <mesh position={[0, 2.35, 0]}><planeGeometry args={[5.4, 2.7]} /><meshBasicMaterial map={sign} toneMapped={false} side={THREE.DoubleSide} /></mesh>
      </group>
    </Interactive>
  );
}

// ---- streets, curbs, lights, gates ------------------------------------------------------------------
function Street({ x, z, w, d }: { x: number; z: number; w: number; d: number }) {
  const horiz = w > d;
  return (
    <group position={[x, 0, z]}>
      <mesh position={[0, 0.075, 0]} receiveShadow><boxGeometry args={[w, 0.06, d]} /><meshStandardMaterial color={ASPHALT} roughness={1} /></mesh>
      {[-1, 1].map((s) => (
        <mesh key={s} position={horiz ? [0, 0.15, s * (d / 2 + CURB_W / 2)] : [s * (w / 2 + CURB_W / 2), 0.15, 0]} castShadow receiveShadow>
          <boxGeometry args={horiz ? [w, 0.22, CURB_W] : [CURB_W, 0.22, d]} /><meshStandardMaterial color={CURB} roughness={1} />
        </mesh>
      ))}
      {[-1, 1].map((s) => (
        <mesh key={"e" + s} position={horiz ? [0, 0.11, s * (d / 2 - 0.2)] : [s * (w / 2 - 0.2), 0.11, 0]}>
          <boxGeometry args={horiz ? [w, 0.01, 0.09] : [0.09, 0.01, d]} /><meshStandardMaterial color="#f1f1e6" />
        </mesh>
      ))}
    </group>
  );
}

function Roads() {
  const ks = useMemo(() => Array.from({ length: AISLES }, (_, k) => k), []);
  const js = useMemo(() => Array.from({ length: COLS + 1 }, (_, j) => j), []);
  const z0 = aisleZ(0), z1 = aisleZ(AISLES - 1);
  const arrows = useMemo(() => {
    const out: { x: number; z: number; ry: number }[] = [];
    ks.forEach((k) => { for (let j = 0; j < COLS; j++) out.push({ x: (streetX(j) + streetX(j + 1)) / 2 + (j === 0 ? 2 : 0), z: aisleZ(k), ry: aisleEast(k) ? 0 : Math.PI }); });
    js.forEach((j) => { for (let k = 0; k < AISLES - 1; k++) out.push({ x: streetX(j), z: (aisleZ(k) + aisleZ(k + 1)) / 2, ry: streetSouth(j) ? Math.PI / 2 : -Math.PI / 2 }); });
    return out;
  }, [ks, js]);
  const lights = useMemo(() => {
    const out: [number, number][] = [];
    for (let k = 0; k < AISLES; k++) for (let j = 0; j <= COLS; j++) out.push([streetX(j) + 3.2, aisleZ(k) + 3.2]);
    for (let x = X_W; x <= X_E; x += 15) out.push([x, QUAY_Z + 3.4]);
    return out;
  }, []);
  const stopLines = useMemo(() => {
    const out: { x: number; z: number; horiz: boolean }[] = [];
    ks.forEach((k) => js.forEach((j) => {
      const [nx, nz] = nodePos(k * (COLS + 1) + j);
      const dirX = aisleEast(k) ? -1 : 1;                 // approaching along the aisle
      if (j !== (aisleEast(k) ? 0 : COLS)) out.push({ x: nx + dirX * 3.1, z: nz, horiz: false });
      const dirZ = streetSouth(j) ? -1 : 1;               // approaching along the street
      if (k !== (streetSouth(j) ? 0 : AISLES - 1)) out.push({ x: nx, z: nz + dirZ * 3.1, horiz: true });
    }));
    return out;
  }, [ks, js]);
  return (
    <group>
      {ks.map((k) => <Street key={"a" + k} x={(ROAD_X0 + ROAD_X1) / 2} z={aisleZ(k)} w={ROAD_X1 - ROAD_X0} d={LANE_W} />)}
      {js.map((j) => <Street key={"s" + j} x={streetX(j)} z={(z0 + z1) / 2} w={LANE_W} d={z1 - z0} />)}
      {stopLines.map((s, i) => (
        <mesh key={i} position={[s.x, 0.115, s.z]}><boxGeometry args={s.horiz ? [LANE_W - 0.3, 0.01, 0.22] : [0.22, 0.01, LANE_W - 0.3]} /><meshStandardMaterial color="#f1f1e6" /></mesh>
      ))}
      {arrows.map((a, i) => <mesh key={i} position={[a.x, 0.12, a.z]} rotation={[-Math.PI / 2, 0, a.ry]}><circleGeometry args={[0.5, 3]} /><meshStandardMaterial color="#f1f1e6" /></mesh>)}
      {/* quay road, cars only */}
      <Street x={SLAB.cx} z={QUAY_Z} w={SLAB.w} d={4.4} />
      {lights.map(([x, z], i) => (
        <group key={i} position={[x, 0, z]}>
          <mesh castShadow position={[0, 1.9, 0]}><cylinderGeometry args={[0.07, 0.1, 3.8, 6]} /><meshStandardMaterial color="#3a4048" /></mesh>
          <mesh position={[0, 3.85, 0]} material={lampMat}><sphereGeometry args={[0.28, 10, 8]} /></mesh>
        </group>
      ))}
    </group>
  );
}

function Gate() {
  const arms = useRef<(THREE.Group | null)[]>([]);
  const gates = [{ z: aisleZ(0), label: "inT" }, { z: aisleZ(AISLES - 1), label: "outT" }];
  const tex = useMemo(() => {
    const mk = (text: string, col: string) => {
      const c = document.createElement("canvas"); c.width = 256; c.height = 96;
      const x = c.getContext("2d")!;
      x.fillStyle = col; x.fillRect(0, 0, 256, 96);
      x.fillStyle = "#0b141d"; x.font = "800 64px 'Bricolage Grotesque',sans-serif"; x.textAlign = "center"; x.textBaseline = "middle"; x.fillText(text, 128, 52);
      const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; return t;
    };
    return { inT: mk("IN", "#4aa86a"), outT: mk("OUT", "#f5b544") };
  }, []);
  useFrame(({ clock }) => {
    arms.current.forEach((g, i) => { if (g) g.rotation.z = -Math.abs(Math.sin(clock.elapsedTime * 0.35 + i * 1.7)) * 1.35; });
  });
  return (
    <group position={[X_GATE + 3, 0, 0]}>
      {gates.map((g, i) => (
        <group key={g.label} position={[0, 0, g.z]}>
          <mesh castShadow position={[0, 3.2, 0]}><boxGeometry args={[0.8, 0.9, LANE_W + 3.4]} /><meshStandardMaterial color="#2a3b4a" /></mesh>
          {[-1, 1].map((s) => <mesh key={s} castShadow position={[0, 1.5, s * (LANE_W / 2 + 1.3)]}><boxGeometry args={[0.8, 3, 0.8]} /><meshStandardMaterial color="#2a3b4a" /></mesh>)}
          <mesh position={[0.45, 3.2, 0]}><planeGeometry args={[3.4, 1.28]} /><meshBasicMaterial map={i === 0 ? tex.inT : tex.outT} toneMapped={false} /></mesh>
          <mesh position={[-0.45, 3.2, 0]} rotation={[0, Math.PI, 0]}><planeGeometry args={[3.4, 1.28]} /><meshBasicMaterial map={i === 0 ? tex.inT : tex.outT} toneMapped={false} /></mesh>
          <mesh castShadow position={[0.2, 1, LANE_W / 2 + 1.7]}><boxGeometry args={[1.8, 2, 1.8]} /><meshStandardMaterial color="#e8eef4" /></mesh>
          <mesh position={[0.2, 2.15, LANE_W / 2 + 1.7]}><boxGeometry args={[2.2, 0.2, 2.2]} /><meshStandardMaterial color="#c9503a" /></mesh>
          <group ref={(grp) => { arms.current[i] = grp; }} position={[2.4, 1.1, -LANE_W / 2 + 0.2]}>
            <mesh position={[0, 0, LANE_W / 2 - 0.2]}><boxGeometry args={[0.18, 0.18, LANE_W - 0.4]} /><meshStandardMaterial color="#e8554e" emissive="#e8554e" emissiveIntensity={0.3} /></mesh>
          </group>
        </group>
      ))}
    </group>
  );
}

/** Everything that makes it a harbour rather than a parking lot: warehouses, control tower, tanks, fencing, bollards, floodlights. */
function Facilities() {
  const northZ = SLAB_Z0 + 5.5;
  const fence = useMemo(() => {
    const posts: [number, number][] = [];
    for (let x = SLAB_X0 + 3; x <= SLAB_X1 - 3; x += 6) posts.push([x, SLAB_Z0 + 1.2]);
    for (let z = SLAB_Z0 + 1.2; z <= SLAB_Z1 - 6; z += 6) { if (Math.abs(z - aisleZ(0)) > 5 && Math.abs(z - aisleZ(AISLES - 1)) > 5) posts.push([SLAB_X0 + 1.2, z]); posts.push([SLAB_X1 - 1.2, z]); }
    return posts;
  }, []);
  const bollards = useMemo(() => Array.from({ length: Math.floor(SLAB.w / 7) }, (_, i) => SLAB_X0 + 4 + i * 7), []);
  const towers: [number, number][] = [[SLAB_X0 + 5, SLAB_Z0 + 4], [SLAB_X1 - 5, SLAB_Z0 + 4], [SLAB_X0 + 5, SLAB_Z1 - 7], [SLAB_X1 - 5, SLAB_Z1 - 7]];
  const depot = useMemo(() => {
    const R = mulberry32(88); const cols = ["#8a8f94", "#a0a6ab", "#7b8288", "#9aa0a5"];
    return Array.from({ length: 12 }, (_, i) => ({ x: SLAB_X0 + 18 + (i % 6) * 3.3, y: 0.6 + Math.floor(i / 6) * 1.15, c: cols[Math.floor(R() * cols.length)] }));
  }, []);
  return (
    <group>
      {/* warehouses along the north edge */}
      {[-0.28, 0.08, 0.34].map((f, i) => (
        <group key={i} position={[SLAB.cx + f * SLAB.w, 0, northZ]}>
          <mesh castShadow receiveShadow position={[0, 2.4, 0]}><boxGeometry args={[i === 1 ? 26 : 20, 4.8, 8]} /><meshStandardMaterial color={["#cfd6dc", "#e6e2d8", "#cfd6dc"][i]} roughness={0.9} /></mesh>
          <mesh castShadow position={[0, 5.0, 0]}><boxGeometry args={[i === 1 ? 26.6 : 20.6, 0.5, 8.6]} /><meshStandardMaterial color={["#4a6a8a", "#a8503a", "#4a6a8a"][i]} roughness={0.8} /></mesh>
          {Array.from({ length: i === 1 ? 5 : 4 }, (_, k) => <mesh key={k} position={[(k - (i === 1 ? 2 : 1.5)) * 4.6, 1.5, 4.02]}><boxGeometry args={[3, 3, 0.1]} /><meshStandardMaterial color="#6a7882" /></mesh>)}
        </group>
      ))}
      {/* empty-container depot */}
      {depot.map((d, i) => <mesh key={i} castShadow position={[d.x, d.y, northZ - 1.2 + (i % 2) * 0.1]}><boxGeometry args={[3, 1.1, 1.3]} /><meshStandardMaterial color={d.c} roughness={0.8} /></mesh>)}
      {/* control tower beside the IN gate */}
      <group position={[X_GATE + 12, 0, aisleZ(0) - 9]}>
        <mesh castShadow position={[0, 5, 0]}><boxGeometry args={[2.4, 10, 2.4]} /><meshStandardMaterial color="#d8dee3" /></mesh>
        <mesh castShadow position={[0, 10.6, 0]}><boxGeometry args={[4.6, 1.8, 4.6]} /><meshStandardMaterial color="#2a3b4a" /></mesh>
        <mesh position={[0, 10.6, 2.32]}><boxGeometry args={[4.2, 1.2, 0.05]} /><meshStandardMaterial color="#9fd0f0" emissive="#6fb8e8" emissiveIntensity={0.5} /></mesh>
        <mesh position={[0, 11.9, 0]}><boxGeometry args={[5, 0.3, 5]} /><meshStandardMaterial color="#c9503a" /></mesh>
        <mesh position={[0, 13, 0]}><cylinderGeometry args={[0.05, 0.06, 2.2, 6]} /><meshStandardMaterial color="#8a949c" /></mesh>
      </group>
      {/* fuel tanks */}
      {[0, 1, 2].map((i) => (
        <group key={i} position={[SLAB_X1 - 11 - i * 7, 0, northZ + 1]}>
          <mesh castShadow position={[0, 2.4, 0]}><cylinderGeometry args={[3, 3, 4.8, 20]} /><meshStandardMaterial color="#e9edf0" metalness={0.2} roughness={0.5} /></mesh>
          <mesh position={[0, 4.9, 0]}><cylinderGeometry args={[3.1, 3.1, 0.2, 20]} /><meshStandardMaterial color="#c9503a" /></mesh>
        </group>
      ))}
      {/* fence */}
      {fence.map(([x, z], i) => <mesh key={i} castShadow position={[x, 0.7, z]}><boxGeometry args={[0.14, 1.4, 0.14]} /><meshStandardMaterial color="#6a7882" /></mesh>)}
      <mesh position={[SLAB.cx, 1.2, SLAB_Z0 + 1.2]}><boxGeometry args={[SLAB.w - 6, 0.08, 0.08]} /><meshStandardMaterial color="#6a7882" /></mesh>
      {/* quay: fender strip and bollards */}
      <mesh position={[SLAB.cx, 0.12, SLAB_Z1 - 0.25]}><boxGeometry args={[SLAB.w, 0.25, 0.5]} /><meshStandardMaterial color="#2b343c" /></mesh>
      {bollards.map((x) => <mesh key={x} castShadow position={[x, 0.35, SLAB_Z1 - 1.3]}><cylinderGeometry args={[0.28, 0.34, 0.7, 8]} /><meshStandardMaterial color="#c9503a" /></mesh>)}
      {/* floodlight masts */}
      {towers.map(([x, z], i) => (
        <group key={i} position={[x, 0, z]}>
          <mesh castShadow position={[0, 6, 0]}><cylinderGeometry args={[0.18, 0.28, 12, 6]} /><meshStandardMaterial color="#59626a" /></mesh>
          {[-0.8, 0, 0.8].map((dx) => <mesh key={dx} position={[dx, 12.2, 0]} material={lampMat}><boxGeometry args={[0.6, 0.35, 0.5]} /></mesh>)}
        </group>
      ))}
    </group>
  );
}

// ---- truck simulation ---------------------------------------------------------------------------------
interface Truck {
  active: boolean; readyAt: number; route: Route; s: number; v: number; stopIdx: number; nodeIdx: number; timer: number; wait: number;
  loaded: boolean; cab: string; box: string; heading: number; x: number; z: number; hx: number; hz: number;
}
const VMAX = 6, GAP_MIN = 8.2, LOOK = 13;
const CAB = ["#e0653a", "#3a8fe0", "#e0b83a", "#4aa86a", "#b7c2cc", "#9b4fd0"];
const BOX = ["#e0653a", "#3a7fe0", "#f2a03c", "#4aa86a", "#b7c2cc"];

function TrafficSim() {
  const groups = useRef<(THREE.Group | null)[]>([]);
  const boxes = useRef<(THREE.Mesh | null)[]>([]);
  const brakes = useRef<(THREE.Mesh | null)[]>([]);
  const rng = useMemo(() => mulberry32(2026), []);
  const owners = useMemo(() => new Map<number, { t: number; at: number }>(), []);
  const cool = useRef(0);
  const count = Math.min(14, 5 + Math.round(layoutState.visible.length / 5));

  const plan = (t: Truck, now: number) => {
    const pool = layoutState.visible.map((p, i) => ({ i, w: 0.6 + trafficOf(p) * 2 + (p.staleDays > 60 ? 0 : 1) + Math.min(2, p.commits30d / 15) }));
    const total = pool.reduce((a, b) => a + b.w, 0);
    const chosen = new Set<number>();
    const n = 1 + Math.floor(rng() * 3);
    let guard = 0;
    while (chosen.size < Math.min(n, pool.length) && guard++ < 40) { let r = rng() * total; for (const w of pool) { r -= w.w; if (r <= 0) { chosen.add(w.i); break; } } }
    t.route = buildRoute([...chosen]);
    t.s = -6; t.v = 0; t.stopIdx = 0; t.nodeIdx = 0; t.timer = 0; t.wait = 0; t.active = false; t.readyAt = now + 1 + rng() * 5;
    t.loaded = rng() > 0.4; t.cab = CAB[Math.floor(rng() * CAB.length)]; t.box = BOX[Math.floor(rng() * BOX.length)];
  };
  const trucks = useMemo<Truck[]>(() => Array.from({ length: count }, (_, k) => {
    const t: Truck = { active: false, readyAt: 0, route: buildRoute([0]), s: -6, v: 0, stopIdx: 0, nodeIdx: 0, timer: 0, wait: 0, loaded: false, cab: CAB[0], box: BOX[0], heading: 0, x: 0, z: 0, hx: 1, hz: 0 };
    plan(t, k * 3.2);
    return t;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }), []);

  useFrame(({ clock }, dtRaw) => {
    const dt = Math.min(dtRaw, 0.05), now = clock.elapsedTime;
    trucks.forEach((t, idx) => {
      const g = groups.current[idx];
      if (!t.active) {
        // enter through the IN gate one at a time
        const gateBusy = trucks.some((o) => o !== t && o.active && o.s < 14);
        if (now >= t.readyAt && now >= cool.current && !gateBusy) { t.active = true; t.s = -5; cool.current = now + 3.2; }
        if (g) g.visible = false;
        return;
      }
      const R = t.route;
      let target = VMAX;
      // bay stops
      const stop = R.stops[t.stopIdx];
      if (t.timer > 0) {
        target = 0; t.timer -= dt;
        if (t.timer <= 0) t.stopIdx++;
        else if (t.timer < 1.4 && stop) t.loaded = !t.loaded;
      } else if (stop) {
        const dist = stop.s - t.s;
        if (dist < -1.2) t.stopIdx++;
        else {
          if (dist < 9) target = Math.min(target, Math.max(1.2, dist * 0.9));
          if (dist <= 0.2) { t.timer = 2.6 + rng() * 2.2; target = 0; }
        }
      }
      // intersections: wait at the stop line until the crossing is free
      while (t.nodeIdx < R.nodes.length && R.nodes[t.nodeIdx].s < t.s - 4.6) {
        const n = R.nodes[t.nodeIdx]; const o = owners.get(n.id); if (o && o.t === idx) owners.delete(n.id); t.nodeIdx++;
      }
      const nd = R.nodes[t.nodeIdx];
      if (nd) {
        const d = nd.s - t.s;
        const o = owners.get(nd.id);
        const free = !o || o.t === idx || now - o.at > 7 || !trucks[o.t].active;
        if (d < 8 && d > -1 && !free && t.wait < 6) { target = Math.min(target, Math.max(0, (d - 4.9) * 1.6)); if (t.v < 0.3) t.wait += dt; }
        else if (d < 4.4 && free) { owners.set(nd.id, { t: idx, at: now }); t.wait = 0; }
      }
      // keep a gap to whatever is ahead
      for (let j = 0; j < trucks.length; j++) {
        if (j === idx) continue;
        const o = trucks[j]; if (!o.active || o.s < -2) continue;
        const dx = o.x - t.x, dz = o.z - t.z;
        const fwd = dx * t.hx + dz * t.hz, lat = Math.abs(dx * t.hz - dz * t.hx);
        if (fwd > 0.5 && fwd < LOOK && lat < 2.3 && o.hx * t.hx + o.hz * t.hz > -0.4) target = Math.min(target, Math.max(0, (fwd - GAP_MIN) * 1.6));
      }
      t.v += (target - t.v) * Math.min(1, dt * 3.4);
      if (t.v < 0.02 && target === 0) t.v = 0;
      t.s += t.v * dt;
      const q = sampleRoute(R, Math.max(0, t.s)), h = sampleRoute(R, Math.max(0, t.s) + 1.6).heading;
      let dh = h - t.heading; while (dh > Math.PI) dh -= 2 * Math.PI; while (dh < -Math.PI) dh += 2 * Math.PI;
      t.heading += dh * Math.min(1, dt * 7);
      t.x = q.x; t.z = q.z; t.hx = Math.cos(t.heading); t.hz = Math.sin(t.heading);
      if (g) { g.visible = true; g.position.set(q.x, 0.1, q.z); g.rotation.y = -t.heading; }
      const b = boxes.current[idx]; if (b) { b.visible = t.loaded; (b.material as THREE.MeshStandardMaterial).color.set(t.box); }
      const br = brakes.current[idx]; if (br) (br.material as THREE.MeshStandardMaterial).emissiveIntensity = t.v < 0.5 ? 2.2 : 0.2;
      if (t.s > R.len + 3) { owners.forEach((v, k) => { if (v.t === idx) owners.delete(k); }); plan(t, now); }
    });
  });
  void NODE_COUNT;
  return (
    <group>
      {trucks.map((t, i) => (
        <group key={i} ref={(g) => { groups.current[i] = g; }} scale={0.8} visible={false}>
          <TruckModel cab={t.cab} box={t.box} boxRef={(m) => { boxes.current[i] = m; }} brakeRef={(m) => { brakes.current[i] = m; }} />
        </group>
      ))}
    </group>
  );
}

/** Cars on the quay road, one lane each way. */
function QuayCars() {
  const refs = useRef<(THREE.Group | null)[]>([]);
  const cars = useMemo(() => Array.from({ length: 10 }, (_, i) => ({ dir: i % 2 ? 1 : -1, speed: 7 + (i % 3) * 2, off: i * 31, col: ["#ff6b5b", "#f5b544", "#6ea8ff", "#3fc9b0", "#e8eef4", "#c58bff"][i % 6] })), []);
  useFrame(({ clock }) => {
    const span = SLAB.w + 8;
    cars.forEach((c, i) => {
      const g = refs.current[i]; if (!g) return;
      const u = ((clock.elapsedTime * c.speed + c.off) % span) - span / 2;
      g.position.set(SLAB.cx + u * c.dir, 0.1, QUAY_Z + (c.dir > 0 ? -1.1 : 1.1));
      g.rotation.y = c.dir > 0 ? 0 : Math.PI;
    });
  });
  return <group>{cars.map((c, i) => <group key={i} ref={(g) => { refs.current[i] = g; }}><CarModel color={c.col} /></group>)}</group>;
}

function Ship({ phase, band }: { phase: number; band: string }) {
  const g = useRef<THREE.Group>(null);
  useFrame(({ clock }) => {
    if (!g.current) return;
    const period = 80;
    const u = ((clock.elapsedTime + phase) % period) / period;
    const berth = SLAB.cx - 30 + ((phase * 0.7) % 60);
    const far = SLAB.w / 2 + 160;
    let x: number;
    if (u < 0.3) { const k = u / 0.3; x = SLAB.cx - far + (berth - (SLAB.cx - far)) * (1 - Math.pow(1 - k, 2)); }
    else if (u < 0.7) x = berth;
    else { const k = (u - 0.7) / 0.3; x = berth + (SLAB.cx + far - berth) * k * k; }
    g.current.position.set(x, 0.1 + Math.sin(clock.elapsedTime * 1.3 + phase) * 0.07, QUAY_Z + 14);
    g.current.rotation.z = Math.sin(clock.elapsedTime * 1.1 + phase) * 0.02;
  });
  return <group ref={g}><CargoShipModel band={band} /></group>;
}

function QuayCrane({ x, phase }: { x: number; phase: number }) {
  const trolley = useRef<THREE.Group>(null);
  const hook = useRef<THREE.Mesh>(null);
  const z0 = QUAY_Z + 6;
  useFrame(({ clock }) => {
    const t = clock.elapsedTime + phase;
    if (trolley.current) trolley.current.position.z = z0 + 3 + Math.sin(t * 0.5) * 5;
    if (hook.current) hook.current.position.y = 4.5 + Math.sin(t * 1.1) * 1.6;
  });
  return (
    <group position={[x, 0, 0]}>
      {[-3, 3].map((dx) => [z0 - 3.5, z0 + 3].map((z) => <mesh key={dx + "," + z} castShadow position={[dx, 6, z]}><boxGeometry args={[0.45, 12, 0.45]} /><meshStandardMaterial color="#f5b544" /></mesh>))}
      <mesh castShadow position={[0, 12.2, z0]}><boxGeometry args={[7, 0.7, 17]} /><meshStandardMaterial color="#f5b544" /></mesh>
      <mesh castShadow position={[0, 12.2, z0 + 9]} rotation={[0.12, 0, 0]}><boxGeometry args={[1.2, 0.5, 14]} /><meshStandardMaterial color="#e8a830" /></mesh>
      <group ref={trolley} position={[0, 12, z0 + 3]}>
        <mesh castShadow position={[0, -0.3, 0]}><boxGeometry args={[1.6, 0.8, 1.6]} /><meshStandardMaterial color="#2a3b4a" /></mesh>
        <mesh ref={hook} position={[0, 4.5, 0]}><boxGeometry args={[1.6, 0.9, 1.2]} /><meshStandardMaterial color="#c9503a" /></mesh>
      </group>
    </group>
  );
}

export function Port() {
  useOffIds();
  const visible = layoutState.visible, ver = layoutState.version;
  return (
    <group>
      {/* everything that depends on the grid is rebuilt when the layout changes */}
      <group key={ver}>
        <RoundedBox args={[SLAB.w, 1, SLAB.d]} radius={0.3} smoothness={2} position={[SLAB.cx, -0.5, SLAB.cz]} receiveShadow><meshStandardMaterial color="#6f7a82" roughness={1} /></RoundedBox>
        <Roads />
        <Gate />
        <Facilities />
        {[-0.3, 0, 0.3].map((f, i) => <QuayCrane key={i} x={SLAB.cx + f * SLAB.w} phase={i * 2} />)}
        <Ship phase={0} band="#3a8fe0" /><Ship phase={27} band="#e0653a" /><Ship phase={54} band="#4aa86a" />
        <TrafficSim />
        <QuayCars />
      </group>
      {visible.map((p, i) => <Yard key={p.id} p={p} i={i} />)}
    </group>
  );
}

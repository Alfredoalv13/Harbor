
import { useLayoutEffect, useMemo, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import { RoundedBox } from "@react-three/drei";
import * as THREE from "three";
import { useVillage } from "./useVillage";
import {
  DISTRICTS,
  DISTRICT_ORDER,
  DistrictId,
  ISLAND_HALF,
  SLOTS_PER_DISTRICT,
  mulberry32,
  slotWorldPos,
} from "./village";
import { lampMat, waterMat } from "../scene/shared";
import { DIRS, INNER_T, ISLAND_R, RING_OUT, SW, armPoint } from "./roads";

// ---- Island + water --------------------------------------------------------
export function Ground() {
  return (
    <group>
      <RoundedBox args={[ISLAND_HALF * 2, 0.5, ISLAND_HALF * 2]} radius={0.22} smoothness={3} position={[0, -0.25, 0]} receiveShadow>
        <meshStandardMaterial color="#8fd070" roughness={1} />
      </RoundedBox>
      <RoundedBox args={[ISLAND_HALF * 2 - 1.2, 3.2, ISLAND_HALF * 2 - 1.2]} radius={0.5} smoothness={3} position={[0, -2.1, 0]} castShadow>
        <meshStandardMaterial color="#8a5a3c" roughness={1} />
      </RoundedBox>
      {DISTRICT_ORDER.map((id) => {
        const d = DISTRICTS[id];
        return (
          <mesh key={id} rotation={[-Math.PI / 2, 0, 0]} position={[d.sx * (ISLAND_HALF / 2), 0.012, d.sz * (ISLAND_HALF / 2)]} receiveShadow>
            <planeGeometry args={[ISLAND_HALF - 0.4, ISLAND_HALF - 0.4]} />
            <meshStandardMaterial color={d.ground} roughness={1} />
          </mesh>
        );
      })}
    </group>
  );
}

export function Water() {
  useFrame(({ clock }) => {
    waterMat.uniforms.uTime.value = clock.elapsedTime;
  });
  return (
    <mesh rotation={[-Math.PI / 2, 0, 0]} position={[0, -2.1, 0]} material={waterMat}>
      <planeGeometry args={[700, 700]} />
    </mesh>
  );
}

// ---- Roads, plaza, lamps -----------------------------------------------------
export function Roads() {
  const dashes = useRef<THREE.InstancedMesh>(null);
  const items = useMemo(() => {
    const list: { x: number; z: number; ry: number }[] = [];
    for (let p = -34; p <= 34; p += 4) {
      if (Math.abs(p) < 14) continue;
      list.push({ x: p, z: 0, ry: 0 });
      list.push({ x: 0, z: p, ry: Math.PI / 2 });
    }
    return list;
  }, []);
  useLayoutEffect(() => {
    const m = dashes.current;
    if (!m) return;
    const o = new THREE.Object3D();
    items.forEach((it, i) => {
      o.position.set(it.x, 0.087, it.z);
      o.rotation.set(-Math.PI / 2, 0, it.ry);
      o.updateMatrix();
      m.setMatrixAt(i, o.matrix);
    });
    m.instanceMatrix.needsUpdate = true;
  }, [items]);

  const L = ISLAND_HALF * 2;
  const armLen = ISLAND_HALF - INNER_T;
  const armMid = INNER_T + armLen / 2;
  return (
    <group>
      {/* asphalt arms */}
      <mesh position={[0, 0.04, 0]} receiveShadow>
        <boxGeometry args={[L, 0.08, 4.4]} />
        <meshStandardMaterial color="#6b6a80" roughness={0.95} />
      </mesh>
      <mesh position={[0, 0.045, 0]} receiveShadow>
        <boxGeometry args={[4.4, 0.08, L]} />
        <meshStandardMaterial color="#6b6a80" roughness={0.95} />
      </mesh>
      {/* roundabout ring */}
      <mesh position={[0, 0.086, 0]} rotation={[-Math.PI / 2, 0, 0]} receiveShadow>
        <ringGeometry args={[ISLAND_R, RING_OUT, 64]} />
        <meshStandardMaterial color="#6b6a80" roughness={0.95} />
      </mesh>
      {/* sidewalks along the arms (they stop at the roundabout) */}
      {[0, 1, 2, 3].flatMap((a) => [-1, 1].map((s) => {
        const p = armPoint(a, armMid, s * SW);
        const alongX = DIRS[a][0] !== 0;
        return (
          <mesh key={`${a}${s}`} position={[p[0], 0.07, p[1]]} receiveShadow>
            <boxGeometry args={alongX ? [armLen, 0.12, 2] : [2, 0.12, armLen]} />
            <meshStandardMaterial color="#e6cdb8" roughness={1} />
          </mesh>
        );
      }))}
      {/* lane dashes */}
      <instancedMesh ref={dashes} args={[undefined, undefined, items.length]}>
        <planeGeometry args={[1.8, 0.14]} />
        <meshBasicMaterial color="#f2efe6" />
      </instancedMesh>
      {/* central island */}
      <mesh position={[0, 0.12, 0]} receiveShadow castShadow>
        <cylinderGeometry args={[ISLAND_R, ISLAND_R + 0.1, 0.22, 48]} />
        <meshStandardMaterial color="#e6cdb8" roughness={0.9} />
      </mesh>
      <mesh position={[0, 0.235, 0]} receiveShadow>
        <cylinderGeometry args={[ISLAND_R - 0.35, ISLAND_R - 0.35, 0.04, 48]} />
        <meshStandardMaterial color="#8fd070" roughness={1} />
      </mesh>
      <mesh position={[0, 0.26, 0]} receiveShadow>
        <cylinderGeometry args={[1.6, 1.7, 0.06, 32]} />
        <meshStandardMaterial color="#ecd7c2" roughness={0.9} />
      </mesh>
      <group position={[0, 0.08, 0]}>
        <ClockTower />
      </group>
    </group>
  );
}

function ClockTower() {
  return (
    <group position={[0, 0.18, 0]}>
      <mesh position={[0, 3.0, 0]} castShadow>
        <boxGeometry args={[0.8, 6, 0.8]} />
        <meshStandardMaterial color="#c9bba6" roughness={0.9} />
      </mesh>
      {[-1, 1].map((s) => (
        <mesh key={s} position={[0, 5.0, s * 0.41]} rotation={[0, s === 1 ? 0 : Math.PI, 0]}>
          <circleGeometry args={[0.32, 24]} />
          <meshBasicMaterial color="#fff9ec" />
        </mesh>
      ))}
      <mesh position={[0, 6.55, 0]} castShadow>
        <coneGeometry args={[0.75, 1.2, 4]} />
        <meshStandardMaterial color="#2f8f9a" flatShading />
      </mesh>
      <mesh position={[0, 0.3, 0]} castShadow>
        <boxGeometry args={[1.5, 0.6, 1.5]} />
        <meshStandardMaterial color="#b6a58f" />
      </mesh>
    </group>
  );
}

export function Lamps() {
  const spots = useMemo(() => {
    const list: [number, number][] = [];
    for (const p of [-24.5, -10.5, 10.5, 24.5]) {
      list.push([p, 4.0], [p, -4.0], [4.0, p], [-4.0, p]);
    }
    return list;
  }, []);
  return (
    <group>
      {spots.map(([x, z], i) => (
        <group key={i} position={[x, 0, z]}>
          <mesh position={[0, 1.1, 0]} castShadow>
            <cylinderGeometry args={[0.05, 0.07, 2.2]} />
            <meshStandardMaterial color="#3a3f4a" />
          </mesh>
          <mesh position={[0, 2.3, 0]} material={lampMat}>
            <sphereGeometry args={[0.2, 10, 10]} />
          </mesh>
        </group>
      ))}
    </group>
  );
}

// ---- Instanced vegetation ---------------------------------------------------
interface Item {
  p: [number, number, number];
  s: number | [number, number, number];
  ry?: number;
  c: string;
}

function Instances({ geometry, items, max = 500, flat = true }: { geometry: THREE.BufferGeometry; items: Item[]; max?: number; flat?: boolean }) {
  const ref = useRef<THREE.InstancedMesh>(null);
  useLayoutEffect(() => {
    const m = ref.current;
    if (!m) return;
    const o = new THREE.Object3D();
    const col = new THREE.Color();
    items.forEach((it, i) => {
      o.position.set(it.p[0], it.p[1], it.p[2]);
      o.rotation.set(0, it.ry ?? 0, 0);
      const s = typeof it.s === "number" ? ([it.s, it.s, it.s] as const) : it.s;
      o.scale.set(s[0], s[1], s[2]);
      o.updateMatrix();
      m.setMatrixAt(i, o.matrix);
      m.setColorAt(i, col.set(it.c));
    });
    m.count = items.length;
    m.instanceMatrix.needsUpdate = true;
    if (m.instanceColor) m.instanceColor.needsUpdate = true;
  }, [items]);
  return (
    <instancedMesh ref={ref} args={[undefined, undefined, max]} geometry={geometry} castShadow receiveShadow frustumCulled={false}>
      <meshStandardMaterial flatShading={flat} roughness={0.9} />
    </instancedMesh>
  );
}

const geo = {
  trunk: new THREE.CylinderGeometry(0.12, 0.2, 1, 6),
  blob: new THREE.IcosahedronGeometry(1, 0),
  cone: new THREE.ConeGeometry(1, 1, 7),
  rock: new THREE.DodecahedronGeometry(1, 0),
};

const GREENS = ["#5fb04a", "#6cc152", "#4f9f45", "#7bc95a"];
const PINES = ["#2f8a4a", "#3a9a52", "#2a7a44"];
const AUTUMN = ["#e0a23a", "#d9822b", "#c4552f"];
const FLOWERS = ["#ff7aa8", "#ffd34d", "#ffffff"];

interface Scatter {
  trunks: Item[];
  blobs: Item[];
  cones: Item[];
  rocks: Item[];
}

function addRoundTree(out: Scatter, x: number, z: number, s: number, r: () => number, palette: string[]) {
  const col = palette[Math.floor(r() * palette.length)];
  out.trunks.push({ p: [x, 0.5 * s, z], s: [s, s, s], c: "#7a4e2d" });
  out.blobs.push({ p: [x, 1.45 * s, z], s: [0.95 * s, 0.85 * s, 0.95 * s], ry: r() * 6, c: col });
  out.blobs.push({ p: [x + 0.35 * s, 1.15 * s, z + 0.2 * s], s: 0.6 * s, ry: r() * 6, c: col });
}

function addPine(out: Scatter, x: number, z: number, s: number, r: () => number) {
  const col = PINES[Math.floor(r() * PINES.length)];
  out.trunks.push({ p: [x, 0.5 * s, z], s: [s, s, s], c: "#6e4429" });
  out.cones.push({ p: [x, 1.0 * s, z], s: [1.1 * s, 1.2 * s, 1.1 * s], c: col });
  out.cones.push({ p: [x, 1.7 * s, z], s: [0.85 * s, 1.1 * s, 0.85 * s], c: col });
  out.cones.push({ p: [x, 2.35 * s, z], s: [0.55 * s, 1.0 * s, 0.55 * s], c: col });
}

function emptyPlot(out: Scatter, id: DistrictId, index: number) {
  const { x, z } = slotWorldPos(id, index);
  const r = mulberry32(Math.floor(x * 131 + z * 17 + 5));
  const style = DISTRICTS[id].style;
  const n = 2 + Math.floor(r() * 2);
  for (let i = 0; i < n; i++) {
    const ox = x + (r() - 0.5) * 3.6;
    const oz = z + (r() - 0.5) * 3.6;
    const s = 0.8 + r() * 0.5;
    if (style === "timber") (r() > 0.4 ? addPine(out, ox, oz, s, r) : addRoundTree(out, ox, oz, s, r, r() > 0.7 ? AUTUMN : GREENS));
    else if (style === "industrial") (r() > 0.5 ? out.rocks.push({ p: [ox, 0.3, oz], s: [0.7 * s, 0.5 * s, 0.6 * s], ry: r() * 6, c: "#9a9aa3" }) : addRoundTree(out, ox, oz, s * 0.8, r, GREENS));
    else addRoundTree(out, ox, oz, s, r, GREENS);
  }
  // bushes + flowers
  for (let i = 0; i < 4; i++) {
    const ox = x + (r() - 0.5) * 4.2;
    const oz = z + (r() - 0.5) * 4.2;
    if (i < 2) out.blobs.push({ p: [ox, 0.25, oz], s: [0.42, 0.3, 0.42], c: GREENS[Math.floor(r() * GREENS.length)] });
    else out.blobs.push({ p: [ox, 0.1, oz], s: 0.13, c: FLOWERS[Math.floor(r() * FLOWERS.length)] });
  }
}

function rim(out: Scatter) {
  const r = mulberry32(2024);
  for (let t = -33; t <= 33; t += 3.4) {
    if (Math.abs(t) < 4.5) continue;
    const edge = ISLAND_HALF - 1.4;
    const pts: [number, number][] = [[t, -edge], [t, edge], [-edge, t], [edge, t]];
    pts.forEach(([x, z]) => {
      if (x > 30 && z > 13 && z < 22) return; // pier
      const jx = x + (r() - 0.5) * 1.2;
      const jz = z + (r() - 0.5) * 1.2;
      const s = 0.8 + r() * 0.6;
      if (r() > 0.45) addPine(out, jx, jz, s, r);
      else addRoundTree(out, jx, jz, s, r, GREENS);
    });
  }
}

export function Vegetation() {
  const sig = useVillage((s) => DISTRICT_ORDER.map((d) => s.apps.filter((a) => a.district === d).length).join(","));
  const scatter = useMemo(() => {
    const out: Scatter = { trunks: [], blobs: [], cones: [], rocks: [] };
    const counts = sig.split(",").map(Number);
    DISTRICT_ORDER.forEach((id, k) => {
      for (let i = counts[k]; i < SLOTS_PER_DISTRICT; i++) emptyPlot(out, id, i);
    });
    rim(out);
    return out;
  }, [sig]);
  return (
    <group>
      <Instances geometry={geo.trunk} items={scatter.trunks} />
      <Instances geometry={geo.blob} items={scatter.blobs} max={1200} />
      <Instances geometry={geo.cone} items={scatter.cones} />
      <Instances geometry={geo.rock} items={scatter.rocks} max={200} />
    </group>
  );
}

// ---- Landmarks ----------------------------------------------------------------
export function Windmill() {
  const blades = useRef<THREE.Group>(null);
  useFrame((_, dt) => {
    if (blades.current) blades.current.rotation.z -= dt * 0.7;
  });
  return (
    <group position={[-31.5, 0, -31.5]} rotation={[0, Math.PI / 4, 0]} scale={1.15}>
      <mesh position={[0, 0.7, 0]} castShadow>
        <cylinderGeometry args={[1.7, 1.9, 1.4, 8]} />
        <meshStandardMaterial color="#c4552f" flatShading />
      </mesh>
      <mesh position={[0, 3.0, 0]} castShadow>
        <cylinderGeometry args={[1.1, 1.6, 3.2, 8]} />
        <meshStandardMaterial color="#f2c14e" flatShading />
      </mesh>
      <mesh position={[0, 5.1, 0]} castShadow>
        <coneGeometry args={[1.5, 1.6, 8]} />
        <meshStandardMaterial color="#c4552f" flatShading />
      </mesh>
      <mesh position={[0, 1.3, 1.65]} castShadow>
        <boxGeometry args={[0.8, 1.2, 0.1]} />
        <meshStandardMaterial color="#6e4429" />
      </mesh>
      <group position={[0, 4.1, 1.35]} ref={blades}>
        <mesh>
          <sphereGeometry args={[0.28, 10, 10]} />
          <meshStandardMaterial color="#6e4429" />
        </mesh>
        {[0, 1, 2, 3].map((i) => (
          <group key={i} rotation={[0, 0, (i * Math.PI) / 2]}>
            <mesh position={[0, 1.5, 0.05]} castShadow>
              <boxGeometry args={[0.55, 2.6, 0.08]} />
              <meshStandardMaterial color="#d9a066" flatShading />
            </mesh>
          </group>
        ))}
      </group>
    </group>
  );
}

function Sailboat({ radius, speed, phase, color }: { radius: number; speed: number; phase: number; color: string }) {
  const g = useRef<THREE.Group>(null);
  useFrame(({ clock }) => {
    if (!g.current) return;
    const a = phase + clock.elapsedTime * speed;
    g.current.position.set(Math.cos(a) * radius, -2.12 + Math.sin(clock.elapsedTime * 1.6 + phase) * 0.06, Math.sin(a) * radius);
    g.current.rotation.y = -(a + Math.PI / 2) + (speed < 0 ? Math.PI : 0); // bow (+x) points along the circle
    g.current.rotation.z = Math.sin(clock.elapsedTime * 1.3 + phase) * 0.05;
  });
  const procedural = (
    <group position={[0, 0.1, 0]}>
      <mesh position={[0, 0.2, 0]} castShadow>
        <boxGeometry args={[2.2, 0.5, 0.9]} />
        <meshStandardMaterial color="#f5f1ea" flatShading />
      </mesh>
      <mesh position={[1.25, 0.2, 0]} rotation={[0, 0, -Math.PI / 2]} castShadow>
        <coneGeometry args={[0.45, 0.6, 4]} />
        <meshStandardMaterial color="#f5f1ea" flatShading />
      </mesh>
      <mesh position={[0, 0.55, 0]} castShadow>
        <boxGeometry args={[2.2, 0.1, 0.92]} />
        <meshStandardMaterial color={color} />
      </mesh>
      <mesh position={[0, 1.6, 0]}>
        <cylinderGeometry args={[0.04, 0.04, 2.2]} />
        <meshStandardMaterial color="#6e4429" />
      </mesh>
      <mesh position={[-0.1, 1.55, 0]} castShadow>
        <coneGeometry args={[0.85, 1.8, 3]} />
        <meshStandardMaterial color="#ffffff" flatShading side={THREE.DoubleSide} />
      </mesh>
    </group>
  );
  return (
    <group ref={g}>
      {procedural}
    </group>
  );
}

export function Harbor() {
  return (
    <group>
      {/* pier */}
      <mesh position={[40.5, -0.15, 17.5]} castShadow receiveShadow>
        <boxGeometry args={[11, 0.25, 2.6]} />
        <meshStandardMaterial color="#c58b55" flatShading />
      </mesh>
      {[36, 38.5, 41, 43.5, 45.5].flatMap((x) =>
        [-1.15, 1.15].map((dz) => (
          <mesh key={`${x}${dz}`} position={[x, -1.1, 17.5 + dz]} castShadow>
            <cylinderGeometry args={[0.14, 0.14, 2.2, 6]} />
            <meshStandardMaterial color="#6e4429" />
          </mesh>
        ))
      )}
      {[0, 1, 2].map((i) => (
        <mesh key={i} position={[38 + i * 1.1, 0.25, 18.4]} castShadow>
          <boxGeometry args={[0.8, 0.7, 0.8]} />
          <meshStandardMaterial color={["#b9774a", "#c4895a", "#a96a41"][i]} flatShading />
        </mesh>
      ))}
      <Sailboat radius={52} speed={0.045} phase={0.4} color="#e8554e" />
      <Sailboat radius={62} speed={-0.035} phase={2.4} color="#3f8fd2" />
      <Sailboat radius={74} speed={0.03} phase={4.4} color="#f2b63d" />
    </group>
  );
}

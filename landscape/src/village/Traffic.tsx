
import { useEffect, useMemo, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import { RoundedBox } from "@react-three/drei";
import * as THREE from "three";
import { useVillage } from "./useVillage";
import { lampMat } from "../scene/shared";
import { mulberry32 } from "./village";
import { ARM_LEN, CROSS_T, DIRS, HEAD_T, LINE_T, Path, armPoint, canCross, getPath, lightFor, sample } from "./roads";
import { Placed, buildGraph, layout, route, Waypoint } from "./walk";

/** Shared simulation state: the clock drives the lights, `crossing[arm]` counts walkers on each zebra crossing. */
export const sim = { t: 0, crossing: [0, 0, 0, 0] };
if (typeof window !== "undefined") (window as unknown as { __sim: typeof sim }).__sim = sim; // handy for debugging in the console

// ------------------------------------------------------------------ signals, zebra crossings, stop lines
const bulbMats = [0, 1, 2, 3].map(() => ({
  r: new THREE.MeshStandardMaterial({ color: "#ff4d4d", emissive: "#ff2d2d", emissiveIntensity: 0.1 }),
  y: new THREE.MeshStandardMaterial({ color: "#ffd24d", emissive: "#ffb800", emissiveIntensity: 0.1 }),
  g: new THREE.MeshStandardMaterial({ color: "#5cf08a", emissive: "#20d060", emissiveIntensity: 0.1 }),
}));

export function Intersection() {
  useFrame((_, dt) => {
    sim.t += Math.min(dt, 0.05);
    for (let a = 0; a < 4; a++) {
      const L = lightFor(a, sim.t), m = bulbMats[a];
      m.r.emissiveIntensity = L === "red" ? 3 : 0.08;
      m.y.emissiveIntensity = L === "yellow" ? 3 : 0.08;
      m.g.emissiveIntensity = L === "green" ? 3 : 0.08;
    }
  });
  return (
    <group>
      {[0, 1, 2, 3].map((a) => {
        const d = DIRS[a], alongX = d[0] !== 0;
        const stripes = [-2, -1.35, -0.7, -0.05, 0.6, 1.25, 1.9];
        const head = armPoint(a, HEAD_T, -2.75);
        const line = armPoint(a, LINE_T, -1.1);
        return (
          <group key={a}>
            {stripes.map((lat) => {
              const p = armPoint(a, CROSS_T, lat);
              return (
                <mesh key={lat} position={[p[0], 0.088, p[1]]}>
                  <boxGeometry args={alongX ? [1.4, 0.01, 0.34] : [0.34, 0.01, 1.4]} />
                  <meshStandardMaterial color="#f4f1ea" roughness={1} />
                </mesh>
              );
            })}
            <mesh position={[line[0], 0.088, line[1]]}>
              <boxGeometry args={alongX ? [0.22, 0.01, 2.2] : [2.2, 0.01, 0.22]} />
              <meshStandardMaterial color="#f4f1ea" roughness={1} />
            </mesh>
            <group position={[head[0], 0, head[1]]} rotation={[0, Math.atan2(d[0], d[1]), 0]}>
              <mesh position={[0, 1.2, 0]} castShadow>
                <cylinderGeometry args={[0.05, 0.06, 2.4, 8]} />
                <meshStandardMaterial color="#3a3f4a" />
              </mesh>
              <mesh position={[0, 2.5, 0]} castShadow>
                <boxGeometry args={[0.34, 0.95, 0.3]} />
                <meshStandardMaterial color="#2c313b" />
              </mesh>
              <mesh position={[0, 2.8, 0.16]} material={bulbMats[a].r}>
                <sphereGeometry args={[0.1, 10, 10]} />
              </mesh>
              <mesh position={[0, 2.5, 0.16]} material={bulbMats[a].y}>
                <sphereGeometry args={[0.1, 10, 10]} />
              </mesh>
              <mesh position={[0, 2.2, 0.16]} material={bulbMats[a].g}>
                <sphereGeometry args={[0.1, 10, 10]} />
              </mesh>
            </group>
          </group>
        );
      })}
    </group>
  );
}

// ------------------------------------------------------------------ cars
const MAX_CARS = 20;
const CAR_COLORS = ["#e8554e", "#f2b632", "#3f8fd2", "#f5f1ea", "#4fb286", "#d98b5f", "#8a6fd1"];

interface CarState {
  arm: number;
  exit: number;
  path: Path;
  s: number;
  v: number;
  cur: { i: number };
  x: number;
  z: number;
  hx: number;
  hz: number;
  blocked: number;
  ghost: number;
  wait: number;
  kind: "car" | "taxi" | "van";
  color: string;
}
const tmp = { x: 0, z: 0, hx: 1, hz: 0 };

function CarMesh({ kind, color }: { kind: "car" | "taxi" | "van"; color: string }) {
  const long = kind === "van" ? 1.9 : 1.5;
  const body = kind === "taxi" ? "#f4c430" : color;
  return (
    <group>
      <RoundedBox args={[long, 0.42, 0.78]} radius={0.12} position={[0, 0.2, 0]} castShadow>
        <meshStandardMaterial color={body} roughness={0.5} />
      </RoundedBox>
      <RoundedBox args={[long * 0.5, 0.36, 0.68]} radius={0.12} position={[kind === "van" ? 0.1 : -0.1, 0.55, 0]} castShadow>
        <meshStandardMaterial color={kind === "van" ? body : "#cfe6f5"} roughness={0.3} />
      </RoundedBox>
      {[-1, 1].flatMap((sx) => [-1, 1].map((sz) => (
        <mesh key={`${sx}${sz}`} position={[sx * long * 0.32, 0, sz * 0.4]} rotation={[Math.PI / 2, 0, 0]}>
          <cylinderGeometry args={[0.17, 0.17, 0.12, 10]} />
          <meshStandardMaterial color="#2b2d35" />
        </mesh>
      )))}
      {[-1, 1].map((sz) => (
        <mesh key={sz} position={[long / 2, 0.22, sz * 0.26]} material={lampMat}>
          <boxGeometry args={[0.05, 0.1, 0.16]} />
        </mesh>
      ))}
      {kind === "taxi" && (
        <mesh position={[-0.1, 0.8, 0]}>
          <boxGeometry args={[0.3, 0.1, 0.18]} />
          <meshStandardMaterial color="#fff6c2" emissive="#ffe27a" emissiveIntensity={0.6} />
        </mesh>
      )}
    </group>
  );
}

export function Cars() {
  const deploys = useVillage((s) => s.apps.reduce((n, a) => n + a.deploys30d, 0));
  const count = Math.min(MAX_CARS, 6 + Math.floor(deploys / 5));
  const groups = useRef<(THREE.Group | null)[]>([]);
  const cars = useMemo<CarState[]>(() => {
    const r = mulberry32(4242);
    const list: CarState[] = [];
    for (let i = 0; i < MAX_CARS; i++) {
      const arm = Math.floor(r() * 4);
      const exit = (arm + 1 + Math.floor(r() * 3)) % 4;
      const k = r();
      const path = getPath(arm, exit);
      const c: CarState = {
        arm, exit, path, s: 0, v: 0, cur: { i: 0 }, x: 0, z: 0, hx: 1, hz: 0, blocked: 0, ghost: 0, wait: 0,
        kind: k > 0.88 ? "taxi" : k > 0.7 ? "van" : "car", color: CAR_COLORS[Math.floor(r() * CAR_COLORS.length)],
      };
      // spread the starting positions along the first 70% of the route, skipping spots that overlap
      for (let tries = 0; tries < 20; tries++) {
        c.s = r() * path.total * 0.7;
        sample(path, c.s, c.cur, tmp);
        c.x = tmp.x; c.z = tmp.z; c.hx = tmp.hx; c.hz = tmp.hz;
        if (list.every((o) => Math.hypot(o.x - c.x, o.z - c.z) > 2.4)) break;
      }
      c.v = 2;
      list.push(c);
    }
    return list;
  }, []);

  useFrame((_, dtRaw) => {
    const dt = Math.min(dtRaw, 0.05), T = sim.t;
    for (let i = 0; i < MAX_CARS; i++) {
      const g = groups.current[i], c = cars[i];
      if (!g) continue;
      if (i >= count) { g.visible = false; continue; }
      if (c.wait > 0) {                                           // waiting for a free spot to re-enter the map
        c.wait -= dt; g.visible = false;
        if (c.wait > 0) continue;
      }
      g.visible = true;
      const p = c.path;
      let vmax = c.s < p.ringStart - 2 || c.s > p.exitStart + 3 ? 4.5 : 3.0;
      // traffic light on the inbound arm (stops at the line, goes on green)
      const d = p.stopS - c.s;
      if (d > -0.4 && d < 16) {
        const L = lightFor(c.arm, T);
        if (L === "red" || sim.crossing[c.arm] > 0 || (L === "yellow" && d > (c.v * c.v) / 6.4)) vmax = Math.min(vmax, Math.sqrt(2 * 3.2 * Math.max(d, 0)));
      }
      // keep clear of walkers on the exit zebra
      const dx = p.total - (ARM_LEN - CROSS_T) - 1.6 - c.s;
      if (sim.crossing[c.exit] > 0 && dx > -0.5 && dx < 8) vmax = Math.min(vmax, Math.sqrt(2 * 3.2 * Math.max(dx, 0)));
      // follow the car ahead, give way to cars already on the roundabout
      if (c.ghost > 0) c.ghost -= dt;
      else {
        for (let j = 0; j < count; j++) {
          if (j === i) continue;
          const o = cars[j];
          if (o.wait > 0) continue;
          const ox = o.x - c.x, oz = o.z - c.z;
          const fwd = ox * c.hx + oz * c.hz;
          if (fwd <= 0 || fwd > 3.4) continue;
          if (Math.abs(-ox * c.hz + oz * c.hx) > 0.85) continue;
          if (c.hx * o.hx + c.hz * o.hz < -0.25) continue;
          vmax = Math.min(vmax, Math.max(0, (fwd - 1.8) * 2.2));
        }
      }
      c.v += THREE.MathUtils.clamp(vmax - c.v, -5.5 * dt, 2.4 * dt);
      if (vmax === 0 && c.v < 0.05) c.v = 0;
      c.blocked = c.v < 0.05 && vmax < 0.1 && !(d > -0.4 && d < 16 && lightFor(c.arm, T) !== "green") ? c.blocked + dt : 0;
      if (c.blocked > 4) { c.ghost = 2.5; c.blocked = 0; }
      c.s += c.v * dt;
      if (c.s >= p.total - 0.2) {                                  // left the map: come back from a random arm
        c.arm = Math.floor(Math.random() * 4);
        c.exit = (c.arm + 1 + Math.floor(Math.random() * 3)) % 4;
        c.path = getPath(c.arm, c.exit); c.s = 0; c.cur.i = 0; c.v = 3;
        sample(c.path, 0, c.cur, tmp);
        c.x = tmp.x; c.z = tmp.z; c.hx = tmp.hx; c.hz = tmp.hz;
        if (cars.some((o, j) => j !== i && j < count && o.wait <= 0 && Math.hypot(o.x - c.x, o.z - c.z) < 2.8)) c.wait = 0.6;
        g.position.set(c.x, 0.28, c.z);
        continue;
      }
      sample(p, c.s, c.cur, tmp);
      c.x = tmp.x; c.z = tmp.z; c.hx = tmp.hx; c.hz = tmp.hz;
      g.position.set(c.x, 0.28, c.z);
      g.rotation.y = Math.atan2(-c.hz, c.hx);
    }
  });

  return (
    <group>
      {cars.map((c, i) => (
        <group key={i} ref={(el) => { groups.current[i] = el; }}>
          <CarMesh kind={c.kind} color={c.color} />
        </group>
      ))}
    </group>
  );
}

// ------------------------------------------------------------------ pedestrians
const MAX_WALKERS = 40;
const SHIRTS = ["#e8554e", "#3f8fd2", "#f2b63d", "#4fb286", "#8a6fd1", "#f5f1ea", "#ee6c4d"];
const SKIN = ["#f1c9a5", "#d9a074", "#b9774a", "#8a5a3c"];

interface Walker {
  home: number;
  dest: number;
  wp: Waypoint[];
  wi: number;
  x: number;
  z: number;
  state: "inside" | "emerge" | "walk" | "enter";
  timer: number;
  scale: number;
  speed: number;
  crossing: number; // arm being crossed, -1 otherwise
  phase: number;
  shirt: string;
  skin: string;
}

export function Walkers() {
  const apps = useVillage((s) => s.apps);
  const commits = useVillage((s) => s.apps.reduce((n, a) => n + a.commits30d, 0));
  const count = Math.min(MAX_WALKERS, 10 + Math.floor(commits / 8));
  const groups = useRef<(THREE.Group | null)[]>([]);
  const placed = useMemo<Placed[]>(() => layout(apps), [apps]);
  const graph = useMemo(() => buildGraph(placed), [placed]);
  const walkers = useMemo<Walker[]>(() => {
    const r = mulberry32(777);
    return Array.from({ length: MAX_WALKERS }, () => ({
      home: Math.floor(r() * Math.max(placed.length, 1)), dest: 0, wp: [], wi: 0, x: 0, z: 0,
      state: "inside" as const, timer: r() * 6, scale: 0, speed: 0.95 + r() * 0.45, crossing: -1, phase: r() * 6,
      shirt: SHIRTS[Math.floor(r() * SHIRTS.length)], skin: SKIN[Math.floor(r() * SKIN.length)],
    }));
  }, [placed.length]);

  // release any zebra a hidden walker was holding when the village changes
  useEffect(() => () => { sim.crossing = [0, 0, 0, 0]; }, [graph]);

  useFrame((_, dtRaw) => {
    const dt = Math.min(dtRaw, 0.05), T = sim.t;
    if (placed.length < 2) { groups.current.forEach((g) => g && (g.visible = false)); return; }
    for (let i = 0; i < MAX_WALKERS; i++) {
      const w = walkers[i], g = groups.current[i];
      if (!g) continue;
      if (i >= count && w.state === "inside") { g.visible = false; continue; }
      if (w.home >= placed.length) w.home = 0;
      if (w.state === "inside") {
        g.visible = false;
        w.timer -= dt;
        if (w.timer > 0) continue;
        let d = Math.floor(Math.random() * placed.length), tries = 0;
        while (d === w.home && tries++ < 6) d = Math.floor(Math.random() * placed.length);
        const wp = route(graph, placed[w.home].node, placed[d].node);
        if (wp.length < 2 || d === w.home) { w.timer = 2; continue; }
        w.dest = d; w.wp = wp; w.wi = 1; w.x = wp[0].x; w.z = wp[0].z; w.state = "emerge"; w.timer = 0.45; w.scale = 0;
      }
      g.visible = true;
      if (w.state === "emerge") {
        w.timer -= dt; w.scale = Math.min(1, 1 - w.timer / 0.45);
        if (w.timer <= 0) { w.state = "walk"; w.scale = 1; }
      } else if (w.state === "walk") {
        const t = w.wp[w.wi];
        if (t.wait >= 0 && w.crossing < 0) {                       // at a zebra: go only when the light for that road allows it
          if (!canCross(t.wait, T)) { g.position.set(w.x, 0.12, w.z); continue; }
          w.crossing = t.wait; sim.crossing[t.wait]++;
        }
        const dx = t.x - w.x, dz = t.z - w.z, dist = Math.hypot(dx, dz), step = w.speed * (w.crossing >= 0 ? 1.45 : 1) * dt;
        if (dist <= step) {
          w.x = t.x; w.z = t.z; w.wi++;
          if (w.crossing >= 0) { sim.crossing[w.crossing] = Math.max(0, sim.crossing[w.crossing] - 1); w.crossing = -1; }
          if (w.wi >= w.wp.length) { w.state = "enter"; w.timer = 0.45; }
        } else {
          w.x += (dx / dist) * step; w.z += (dz / dist) * step;
          g.rotation.y = Math.atan2(dx, dz);
        }
      } else if (w.state === "enter") {
        w.timer -= dt; w.scale = Math.max(0, w.timer / 0.45);
        if (w.timer <= 0) { w.state = "inside"; w.home = w.dest; w.timer = 3 + Math.random() * 7; g.visible = false; continue; }
      }
      const bob = w.state === "walk" ? Math.abs(Math.sin(performance.now() / 1000 * 9 * w.speed + w.phase)) * 0.045 : 0;
      g.position.set(w.x, 0.12 + bob, w.z);
      g.scale.setScalar(0.55 * Math.max(w.scale, 0.001));
    }
  });

  return (
    <group>
      {walkers.map((w, i) => (
        <group key={i} ref={(el) => { groups.current[i] = el; }} visible={false}>
          <mesh position={[0, 0.55, 0]} castShadow>
            <capsuleGeometry args={[0.2, 0.45, 4, 8]} />
            <meshStandardMaterial color={w.shirt} />
          </mesh>
          <mesh position={[0, 1.12, 0]} castShadow>
            <sphereGeometry args={[0.2, 10, 10]} />
            <meshStandardMaterial color={w.skin} />
          </mesh>
        </group>
      ))}
    </group>
  );
}

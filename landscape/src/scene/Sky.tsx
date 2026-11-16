import { useMemo, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import * as THREE from "three";
import { mulberry32 } from "../data";

/** Drifting low-poly clouds. Brightness follows the day/night cycle through the shared material. */
const cloudMat = new THREE.MeshStandardMaterial({ color: "#ffffff", roughness: 1, flatShading: true, transparent: true, opacity: 0.6 });
export function Clouds({ count = 10, y = 18, spread = 150 }: { count?: number; y?: number; spread?: number }) {
  const refs = useRef<(THREE.Group | null)[]>([]);
  const items = useMemo(() => {
    const R = mulberry32(11);
    return Array.from({ length: count }, () => ({
      x: (R() - 0.5) * spread * 2, z: (R() - 0.5) * spread * 2, y: y + R() * 14, s: 0.55 + R() * 0.6, speed: 0.6 + R() * 0.8,
      puffs: Array.from({ length: 4 }, (_, i) => ({ x: (i - 1.5) * 2.3 + (R() - 0.5), y: R() * 0.8, z: (R() - 0.5) * 1.6, r: 1.6 + R() * 1.2 })),
    }));
  }, [count, y, spread]);
  useFrame(({ clock }) => {
    items.forEach((c, i) => {
      const g = refs.current[i]; if (!g) return;
      const x = ((c.x + clock.elapsedTime * c.speed + spread) % (spread * 2)) - spread;
      g.position.set(x, c.y, c.z);
    });
  });
  return (
    <group>
      {items.map((c, i) => (
        <group key={i} ref={(g) => { refs.current[i] = g; }} scale={c.s}>
          {c.puffs.map((p, k) => <mesh key={k} position={[p.x, p.y, p.z]} scale={[1.3, 0.8, 1]} material={cloudMat}><icosahedronGeometry args={[p.r, 1]} /></mesh>)}
        </group>
      ))}
    </group>
  );
}

/** Decorative far islets so the archipelago reads as part of a bigger sea. */
export function Islets() {
  const items = useMemo(() => {
    const R = mulberry32(23);
    return Array.from({ length: 12 }, (_, i) => {
      const a = (i / 12) * Math.PI * 2 + R() * 0.4, d = 95 + R() * 55;
      return { x: Math.cos(a) * d, z: Math.sin(a) * d, r: 3 + R() * 4, trees: 2 + Math.floor(R() * 4), seed: R() };
    });
  }, []);
  return (
    <group>
      {items.map((it, i) => (
        <group key={i} position={[it.x, 0, it.z]}>
          <mesh position={[0, -0.4, 0]}><cylinderGeometry args={[it.r, it.r * 1.3, 2.2, 8]} /><meshStandardMaterial color="#e6d09a" roughness={1} flatShading /></mesh>
          <mesh position={[0, 0.8, 0]}><cylinderGeometry args={[it.r * 0.75, it.r * 0.9, 0.5, 8]} /><meshStandardMaterial color="#66b052" roughness={1} flatShading /></mesh>
          {Array.from({ length: it.trees }, (_, k) => (
            <mesh key={k} position={[Math.cos(k * 2.1 + it.seed * 6) * it.r * 0.4, 1.9, Math.sin(k * 2.1 + it.seed * 6) * it.r * 0.4]}><coneGeometry args={[0.7, 2.2, 6]} /><meshStandardMaterial color="#2f8a4a" flatShading /></mesh>
          ))}
        </group>
      ))}
    </group>
  );
}

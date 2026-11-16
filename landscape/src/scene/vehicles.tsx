import { useMemo } from "react";
import * as THREE from "three";
import { lampMat } from "./shared";

/*
 * Shared vehicle models. All face +x with the origin on the ground at the vehicle's middle, so a heading of
 * -atan2(dz, dx) about y points the nose along the direction of travel. Parts sit next to each other, never inside
 * each other, and each model is a handful of meshes so a whole fleet stays cheap.
 */

const std = (color: string, extra: Partial<THREE.MeshStandardMaterialParameters> = {}) => ({ color, roughness: 0.65, flatShading: true, ...extra });

/** Hull outline seen from above (x forward), extruded up by `h`. A pointed bow and a slightly narrower stern. */
function hullGeometry(len: number, beam: number, h: number, bow = 0.28, sternNarrow = 0.82) {
  const hl = len / 2, hb = beam / 2;
  const s = new THREE.Shape();
  s.moveTo(-hl, -hb * sternNarrow);
  s.lineTo(hl - len * bow, -hb);
  s.quadraticCurveTo(hl - len * bow * 0.25, -hb * 0.85, hl, 0);
  s.quadraticCurveTo(hl - len * bow * 0.25, hb * 0.85, hl - len * bow, hb);
  s.lineTo(-hl, hb * sternNarrow);
  s.closePath();
  const g = new THREE.ExtrudeGeometry(s, { depth: h, bevelEnabled: false });
  g.rotateX(-Math.PI / 2); // shape y becomes -z, extrusion depth becomes +y
  return g;
}

function useHull(len: number, beam: number, h: number, bow?: number, stern?: number) {
  const g = useMemo(() => hullGeometry(len, beam, h, bow, stern), [len, beam, h, bow, stern]);
  return g;
}

const Wheel = ({ x, z, r = 0.34, w = 0.28 }: { x: number; z: number; r?: number; w?: number }) => (
  <mesh position={[x, r, z]} rotation={[Math.PI / 2, 0, 0]} castShadow>
    <cylinderGeometry args={[r, r, w, 10]} />
    <meshStandardMaterial color="#17191d" roughness={0.9} />
  </mesh>
);

/** Semi truck: tractor and trailer are separate bodies with a visible coupling gap; the container sits on the trailer deck. */
export function TruckModel({ cab, box, boxRef, brakeRef }: {
  cab: string; box?: string | null; boxRef?: (m: THREE.Mesh | null) => void; brakeRef?: (m: THREE.Mesh | null) => void;
}) {
  return (
    <group>
      {/* trailer deck and rear bogie */}
      <mesh castShadow position={[-2.2, 0.55, 0]}><boxGeometry args={[4.7, 0.16, 1.5]} /><meshStandardMaterial {...std("#2b333b")} /></mesh>
      <mesh position={[-3.2, 0.42, 0]}><boxGeometry args={[1.5, 0.14, 1.2]} /><meshStandardMaterial {...std("#20262c")} /></mesh>
      {[-3.5, -2.75].map((x) => [-0.8, 0.8].map((z) => <Wheel key={x + "," + z} x={x} z={z} />))}
      {/* container on the deck */}
      <mesh ref={boxRef} castShadow position={[-2.2, 1.26, 0]} visible={!!box}>
        <boxGeometry args={[4.5, 1.26, 1.4]} />
        <meshStandardMaterial {...std(box ?? "#e0653a", { metalness: 0.15 })} />
      </mesh>
      {/* tractor chassis, hood and cab */}
      <mesh castShadow position={[1.3, 0.5, 0]}><boxGeometry args={[3.3, 0.2, 1.15]} /><meshStandardMaterial {...std("#2b333b")} /></mesh>
      <mesh castShadow position={[2.45, 0.95, 0]}><boxGeometry args={[1.1, 0.7, 1.3]} /><meshStandardMaterial {...std(cab, { roughness: 0.45 })} /></mesh>
      <mesh position={[3.01, 0.95, 0]}><boxGeometry args={[0.04, 0.45, 0.95]} /><meshStandardMaterial color="#1b1e22" metalness={0.6} roughness={0.4} /></mesh>
      <mesh castShadow position={[1.4, 1.35, 0]}><boxGeometry args={[1.3, 1.1, 1.45]} /><meshStandardMaterial {...std(cab, { roughness: 0.45 })} /></mesh>
      <mesh position={[2.06, 1.55, 0]}><boxGeometry args={[0.04, 0.5, 1.25]} /><meshStandardMaterial color="#9fc7e0" roughness={0.15} metalness={0.4} /></mesh>
      <mesh position={[1.4, 1.93, 0]}><boxGeometry args={[1.0, 0.1, 1.5]} /><meshStandardMaterial {...std("#e8eef4")} /></mesh>
      <mesh castShadow position={[0.7, 1.45, 0.72]}><cylinderGeometry args={[0.06, 0.06, 1.6, 6]} /><meshStandardMaterial color="#8a949c" metalness={0.7} roughness={0.3} /></mesh>
      <mesh position={[3.04, 0.62, 0.45]} material={lampMat}><boxGeometry args={[0.05, 0.14, 0.22]} /></mesh>
      <mesh position={[3.04, 0.62, -0.45]} material={lampMat}><boxGeometry args={[0.05, 0.14, 0.22]} /></mesh>
      <mesh ref={brakeRef} position={[-4.57, 0.62, 0]}><boxGeometry args={[0.05, 0.16, 1.2]} /><meshStandardMaterial color="#ff4a3a" emissive="#ff2a1a" emissiveIntensity={0.2} /></mesh>
      {[0.55, 1.55].map((x) => [-0.78, 0.78].map((z) => <Wheel key={"d" + x + z} x={x} z={z} />))}
      {[-0.78, 0.78].map((z) => <Wheel key={"f" + z} x={2.65} z={z} />)}
    </group>
  );
}

const CAR_GLASS = "#8fb8d4";
export function CarModel({ color }: { color: string }) {
  return (
    <group>
      <mesh castShadow position={[0, 0.34, 0]}><boxGeometry args={[1.8, 0.4, 0.9]} /><meshStandardMaterial {...std(color, { roughness: 0.4 })} /></mesh>
      <mesh castShadow position={[-0.1, 0.7, 0]}><boxGeometry args={[0.95, 0.34, 0.78]} /><meshStandardMaterial color={CAR_GLASS} roughness={0.15} metalness={0.3} /></mesh>
      <mesh position={[-0.1, 0.89, 0]}><boxGeometry args={[0.8, 0.05, 0.74]} /><meshStandardMaterial {...std(color, { roughness: 0.4 })} /></mesh>
      <mesh position={[0.92, 0.38, 0.3]} material={lampMat}><boxGeometry args={[0.04, 0.1, 0.18]} /></mesh>
      <mesh position={[0.92, 0.38, -0.3]} material={lampMat}><boxGeometry args={[0.04, 0.1, 0.18]} /></mesh>
      <mesh position={[-0.92, 0.38, 0]}><boxGeometry args={[0.04, 0.1, 0.7]} /><meshStandardMaterial color="#ff4a3a" emissive="#ff2a1a" emissiveIntensity={0.6} /></mesh>
      {[0.55, -0.55].map((x) => [-0.42, 0.42].map((z) => <Wheel key={x + "," + z} x={x} z={z} r={0.2} w={0.16} />))}
    </group>
  );
}

/** Small sailboat: pointed hull, deck, cabin, mast, main and jib. */
export function SailboatModel({ sail = "#f4efe6", stripe = "#6ea8ff" }: { sail?: string; stripe?: string }) {
  const hull = useHull(2.2, 0.86, 0.34, 0.3, 0.8);
  const main = useMemo(() => { const s = new THREE.Shape(); s.moveTo(0, 0); s.lineTo(0, 1.9); s.lineTo(-0.95, 0.12); s.closePath(); return new THREE.ShapeGeometry(s); }, []);
  const jib = useMemo(() => { const s = new THREE.Shape(); s.moveTo(0, 0); s.lineTo(0, 1.55); s.lineTo(0.95, 0.05); s.closePath(); return new THREE.ShapeGeometry(s); }, []);
  return (
    <group>
      <mesh geometry={hull} castShadow position={[0, 0, 0]}><meshStandardMaterial {...std("#f4efe6")} /></mesh>
      <mesh position={[0, 0.17, 0]}><boxGeometry args={[1.9, 0.03, 0.72]} /><meshStandardMaterial {...std(stripe)} /></mesh>
      <mesh position={[0, 0.36, 0]}><boxGeometry args={[1.6, 0.04, 0.66]} /><meshStandardMaterial {...std("#c9a46a")} /></mesh>
      <mesh castShadow position={[-0.35, 0.5, 0]}><boxGeometry args={[0.55, 0.24, 0.4]} /><meshStandardMaterial {...std("#e8eef4")} /></mesh>
      <mesh position={[0.45, 1.25, 0]}><cylinderGeometry args={[0.025, 0.03, 1.8, 6]} /><meshStandardMaterial color="#8a6a45" /></mesh>
      <mesh position={[0.2, 0.52, 0]}><boxGeometry args={[0.04, 0.04, 0.04]} /><meshStandardMaterial color="#8a6a45" /></mesh>
      <mesh geometry={main} position={[0.42, 0.45, 0]} castShadow><meshStandardMaterial color={sail} side={THREE.DoubleSide} roughness={0.9} /></mesh>
      <mesh geometry={jib} position={[0.5, 0.42, 0]}><meshStandardMaterial color={stripe} side={THREE.DoubleSide} roughness={0.9} /></mesh>
    </group>
  );
}

export function RowboatModel() {
  const hull = useHull(1.6, 0.62, 0.26, 0.35, 0.7);
  return (
    <group>
      <mesh geometry={hull} castShadow><meshStandardMaterial {...std("#b8895a")} /></mesh>
      <mesh position={[0, 0.27, 0]}><boxGeometry args={[0.16, 0.04, 0.58]} /><meshStandardMaterial {...std("#8a6a45")} /></mesh>
      <mesh position={[0.3, 0.3, 0]}><boxGeometry args={[0.16, 0.04, 0.54]} /><meshStandardMaterial {...std("#8a6a45")} /></mesh>
      {[-0.32, 0.32].map((z) => <mesh key={z} position={[0.05, 0.4, z]} rotation={[0.5 * Math.sign(z), 0, 0.2]}><boxGeometry args={[0.05, 0.05, 1]} /><meshStandardMaterial color="#d9c18a" /></mesh>)}
    </group>
  );
}

/** Container ship: tapered hull, stacked containers with gaps, bridge with a window band, funnel and mast. */
export function CargoShipModel({ band = "#3a8fe0" }: { band?: string }) {
  const hull = useHull(30, 5.6, 2.4, 0.22, 0.85);
  const cols = ["#e0653a", "#3a8fe0", "#e0b83a", "#4aa86a", "#b7c2cc", "#9b4fd0"];
  const stacks = useMemo(() => {
    const out: { x: number; z: number; y: number; c: string }[] = [];
    for (let bay = 0; bay < 6; bay++) for (let col = 0; col < 2; col++) {
      const layers = bay === 0 || bay === 5 ? 2 : 3;
      for (let ly = 0; ly < layers; ly++) out.push({ x: -8 + bay * 3.1, z: (col - 0.5) * 2.3, y: 2.4 + 0.55 + ly * 1.1, c: cols[(bay * 2 + col + ly) % cols.length] });
    }
    return out;
  }, []);
  return (
    <group>
      <mesh geometry={hull} castShadow position={[0, -0.2, 0]}><meshStandardMaterial {...std("#243442", { roughness: 0.8 })} /></mesh>
      <mesh position={[0, 0.15, 0]}><boxGeometry args={[27.5, 0.5, 5.2]} /><meshStandardMaterial {...std(band)} /></mesh>
      <mesh position={[0, 2.22, 0]}><boxGeometry args={[27, 0.12, 5.1]} /><meshStandardMaterial {...std("#5a6670")} /></mesh>
      {stacks.map((s, i) => (
        <mesh key={i} castShadow position={[s.x, s.y, s.z]}><boxGeometry args={[2.9, 1.0, 2.1]} /><meshStandardMaterial {...std(s.c, { metalness: 0.15 })} /></mesh>
      ))}
      {/* bridge: deckhouse, window band, roof, funnel, mast */}
      <mesh castShadow position={[-12, 4.1, 0]}><boxGeometry args={[3.4, 3.6, 4.6]} /><meshStandardMaterial {...std("#f1ede4")} /></mesh>
      <mesh position={[-10.28, 4.9, 0]}><boxGeometry args={[0.05, 0.55, 4.0]} /><meshStandardMaterial color="#1c3a52" emissive="#7fd0ff" emissiveIntensity={0.55} /></mesh>
      <mesh position={[-12, 6.0, 0]}><boxGeometry args={[3.6, 0.18, 4.8]} /><meshStandardMaterial {...std("#c9503a")} /></mesh>
      <mesh castShadow position={[-13.2, 6.6, 0]}><cylinderGeometry args={[0.55, 0.65, 1.8, 10]} /><meshStandardMaterial {...std("#c9503a")} /></mesh>
      <mesh position={[-13.2, 7.05, 0]}><cylinderGeometry args={[0.57, 0.57, 0.3, 10]} /><meshStandardMaterial {...std("#1c242b")} /></mesh>
      <mesh position={[-11.2, 7.1, 0]}><cylinderGeometry args={[0.04, 0.05, 2, 6]} /><meshStandardMaterial color="#8a949c" /></mesh>
      <mesh position={[14.3, 3.1, 0]}><cylinderGeometry args={[0.03, 0.03, 1.8, 6]} /><meshStandardMaterial color="#8a949c" /></mesh>
      {/* wake behind the stern */}
      <mesh rotation={[-Math.PI / 2, 0, 0]} position={[-19, 0.05, 0]}><planeGeometry args={[9, 4.2]} /><meshBasicMaterial color="#ffffff" transparent opacity={0.26} depthWrite={false} /></mesh>
    </group>
  );
}

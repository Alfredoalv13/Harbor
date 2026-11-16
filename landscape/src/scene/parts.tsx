import { ReactNode, useEffect, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import * as THREE from "three";
import { Project } from "../data";
import { useStore } from "../store";
import { anchors } from "./anchors";

const one = new THREE.Vector3();

/** Click/hover wrapper + selection ring + badge anchor, shared by every non-island view. */
export function Interactive({ p, pos, ring, top, children }: { p: Project; pos: [number, number]; ring: number; top: number; children: ReactNode }) {
  const select = useStore((s) => s.select);
  const hover = useStore((s) => s.hover);
  const selected = useStore((s) => s.selectedId === p.id);
  const hovered = useStore((s) => s.hoveredId === p.id);
  const g = useRef<THREE.Group>(null);
  const r = useRef<THREE.Mesh>(null);
  const root = useRef<THREE.Group>(null);
  const initial = useRef<[number, number, number]>([pos[0], 0, pos[1]]).current;

  useEffect(() => { anchors[p.id] = new THREE.Vector3(initial[0], top + 0.6, initial[2]); }, [p.id, top, initial]);
  useFrame((_, dt) => {
    // glide to the lot this project has in the current layout
    const rg = root.current;
    if (rg) {
      const k = 1 - Math.exp(-dt * 3);
      rg.position.x += (pos[0] - rg.position.x) * k; rg.position.z += (pos[1] - rg.position.z) * k;
      const a = anchors[p.id]; if (a) { a.x = rg.position.x; a.z = rg.position.z; }
    }
    if (g.current) { const t = hovered || selected ? 1.03 : 1; g.current.scale.lerp(one.set(t, t, t), 1 - Math.exp(-dt * 8)); }
    if (r.current) r.current.rotation.z += dt * 0.4;
  });
  return (
    <group ref={root} position={initial}>
      <group
        ref={g}
        onClick={(e) => { e.stopPropagation(); select(p.id); }}
        onDoubleClick={(e) => { e.stopPropagation(); useStore.getState().openProject(p.id); }}
        onPointerOver={(e) => { e.stopPropagation(); hover(p.id); }}
        onPointerOut={() => hover(null)}
      >
        {children}
      </group>
      {(selected || hovered) && (
        <mesh ref={r} rotation={[-Math.PI / 2, 0, 0]} position={[0, 0.12, 0]}>
          <ringGeometry args={[ring, ring + 0.18, 64]} />
          <meshBasicMaterial color={selected ? "#ffffff" : "#ffe9b0"} transparent opacity={0.85} depthWrite={false} toneMapped={false} />
        </mesh>
      )}
    </group>
  );
}

export const mat = (color: string, extra: Partial<THREE.MeshStandardMaterialParameters> = {}) =>
  new THREE.MeshStandardMaterial({ color, roughness: 0.9, flatShading: true, ...extra });

/** Wraps a point along a straight path back and forth or looping; used for cars, trains, ships, flyers. */
export function useLoop(ref: React.RefObject<THREE.Object3D | null>, fn: (t: number, o: THREE.Object3D) => void) {
  useFrame(({ clock }) => { if (ref.current) fn(clock.elapsedTime, ref.current); });
}

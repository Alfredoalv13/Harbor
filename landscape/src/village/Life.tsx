
import { useEffect, useMemo, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import * as THREE from "three";
import { mulberry32 } from "./village";

// ---- Chimney smoke ---------------------------------------------------------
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

// ---- Deploy confetti -------------------------------------------------------
const N = 46;
const CONFETTI = ["#ff6b6b", "#ffd93d", "#6bcB77", "#4d96ff", "#c77dff", "#ff9f1c"];

export function DeployBurst({ trigger, height }: { trigger: number | undefined; height: number }) {
  const mesh = useRef<THREE.InstancedMesh>(null);
  const start = useRef(-1);
  const data = useMemo(() => {
    const r = mulberry32(7);
    return Array.from({ length: N }, () => ({
      v: new THREE.Vector3((r() - 0.5) * 5, 5 + r() * 5, (r() - 0.5) * 5),
      spin: r() * 8,
      c: CONFETTI[Math.floor(r() * CONFETTI.length)],
    }));
  }, []);
  const o = useMemo(() => new THREE.Object3D(), []);

  useEffect(() => {
    if (!trigger || !mesh.current) return;
    start.current = performance.now();
    const col = new THREE.Color();
    data.forEach((d, i) => mesh.current!.setColorAt(i, col.set(d.c)));
    if (mesh.current.instanceColor) mesh.current.instanceColor.needsUpdate = true;
  }, [trigger, data]);

  useFrame(() => {
    const m = mesh.current;
    if (!m) return;
    const t = (performance.now() - start.current) / 1000;
    if (start.current < 0 || t > 2.6) {
      m.visible = false;
      return;
    }
    m.visible = true;
    data.forEach((d, i) => {
      o.position.set(d.v.x * t * 0.6, height + d.v.y * t - 4.5 * t * t, d.v.z * t * 0.6);
      o.rotation.set(d.spin * t, d.spin * t * 0.7, 0);
      const s = Math.max(0, 1 - t / 2.6) * 0.22;
      o.scale.set(s, s * 0.5, s);
      o.updateMatrix();
      m.setMatrixAt(i, o.matrix);
    });
    m.instanceMatrix.needsUpdate = true;
  });

  return (
    <instancedMesh ref={mesh} args={[undefined, undefined, N]} visible={false} frustumCulled={false}>
      <boxGeometry />
      <meshBasicMaterial />
    </instancedMesh>
  );
}

import { useEffect } from "react";
import type * as THREE from "three";
import { useFrame } from "@react-three/fiber";
import { layoutState } from "../layout";
import { useStore } from "../store";
import { MAX_ISLANDS, waterMat } from "./shared";

import { SLAB } from "./portLayout";


export function Sea() {
  const view = useStore((s) => s.view);
  useEffect(() => {
    waterMat.uniforms.uShallow.value.set(view === "port" ? "#6fd0e0" : "#8fe6e6");
    waterMat.uniforms.uDeep.value.set(view === "port" ? "#1c58a0" : "#2a6fb8");
    const arr = waterMat.uniforms.uIslands.value as THREE.Vector3[];
    arr.forEach((a) => a.set(0, 0, 0));
    const rect = waterMat.uniforms.uRect.value as THREE.Vector4;
    rect.set(0, 0, 0, 0);
    const rc = waterMat.uniforms.uRectC.value as THREE.Vector2;
    rc.set(0, 0);
    if (view === "town") rect.set(36, 36, 0, 1);
  }, [view]);
  useFrame(({ clock }) => {
    waterMat.uniforms.uTime.value = clock.elapsedTime;
    const arr = waterMat.uniforms.uIslands.value as THREE.Vector3[];
    if (view === "archi") {
      let i = 0;
      layoutState.live.forEach((v) => { if (i < MAX_ISLANDS) arr[i++].set(v[0], v[1], v[2]); });
      for (; i < MAX_ISLANDS; i++) arr[i].set(0, 0, 0);
    }
    if (view === "port") {
      (waterMat.uniforms.uRect.value as THREE.Vector4).set(SLAB.w / 2, SLAB.d / 2, 0, 1);
      (waterMat.uniforms.uRectC.value as THREE.Vector2).set(SLAB.cx, SLAB.cz);
    }
  });
  return (
    <mesh rotation={[-Math.PI / 2, 0, 0]} position={[0, view === "town" ? -2.1 : -0.05, 0]} material={waterMat}>
      <planeGeometry args={[900, 900]} />
    </mesh>
  );
}

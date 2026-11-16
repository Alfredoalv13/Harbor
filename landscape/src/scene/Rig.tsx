import { ComponentRef, useEffect, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import { OrbitControls } from "@react-three/drei";
import * as THREE from "three";
import { PROJECTS } from "../data";
import { anchors } from "./anchors";
import { SLAB } from "./portLayout";
import { archiBounds, layoutState } from "../layout";
import { ViewId, useStore } from "../store";

/** Where the camera rests for a view, fitted to what is visible right now. */
export function homeOf(view: ViewId): [THREE.Vector3, THREE.Vector3] {
  if (view === "archi") {
    const { cx, cz, ext } = archiBounds(), r = Math.max(70, ext * 1.0);
    return [new THREE.Vector3(cx + r, r * 0.85, cz + r), new THREE.Vector3(cx, 0, cz)];
  }
  if (view === "town") return [new THREE.Vector3(76, 60, 76), new THREE.Vector3(0, 0, 0)];
  return [new THREE.Vector3(SLAB.cx + SLAB.w * 0.75, SLAB.w * 0.8, SLAB.cz + SLAB.d * 1.05), new THREE.Vector3(SLAB.cx, 0, SLAB.cz)];
}

interface Fly { t0: number; from: THREE.Vector3; fromT: THREE.Vector3; to: THREE.Vector3; toT: THREE.Vector3 }

export function Rig() {
  const controls = useRef<ComponentRef<typeof OrbitControls>>(null);
  const fly = useRef<Fly | null>(null);
  const orbit = useStore((s) => s.settings.orbit);
  const selectedId = useStore((s) => s.selectedId);
  const homeTick = useStore((s) => s.homeTick);
  const view = useStore((s) => s.view);
  const first = useRef(true);

  useEffect(() => {
    const c = controls.current;
    if (!c) return;
    const p = PROJECTS.find((x) => x.id === selectedId);
    const cam = c.object as THREE.PerspectiveCamera;
    if (first.current) { first.current = false; return; }
    if (!p) {
      fly.current = { t0: performance.now(), from: cam.position.clone(), fromT: c.target.clone(), to: homeOf(view)[0].clone(), toT: homeOf(view)[1].clone() };
      return;
    }
    const an = anchors[p.id];
    const lp = layoutState.archi.get(p.id);
    const target = new THREE.Vector3(an ? an.x : lp ? lp[0] : 0, 2, an ? an.z : lp ? lp[1] : 0);
    const dir = cam.position.clone().sub(c.target).setY(0);
    if (dir.lengthSq() < 1e-3) dir.set(1, 0, 1);
    dir.normalize();
    const to = target.clone().add(dir.multiplyScalar(30)).setY(20);
    fly.current = { t0: performance.now(), from: cam.position.clone(), fromT: c.target.clone(), to, toT: target };
  }, [selectedId, homeTick]);  // eslint-disable-line react-hooks/exhaustive-deps

  const placed = useRef(false);
  useFrame(() => {
    const c = controls.current;
    if (!c) return;
    if (!placed.current) { placed.current = true; c.object.position.copy(homeOf(view)[0]); c.target.copy(homeOf(view)[1]); }
    (window as unknown as { __cam?: unknown }).__cam = c.object; (window as unknown as { __ctl?: unknown }).__ctl = c;
    const f = fly.current;
    if (f) {
      const k = Math.min(1, (performance.now() - f.t0) / 1100);
      const s = k * k * (3 - 2 * k);
      c.object.position.lerpVectors(f.from, f.to, s);
      c.target.lerpVectors(f.fromT, f.toT, s);
      if (k >= 1) fly.current = null;
    }
    c.update();
  });

  return (
    <OrbitControls
      ref={controls}
      makeDefault
      enableDamping
      dampingFactor={0.08}
      minDistance={14}
      maxDistance={320}
      minPolarAngle={0.2}
      maxPolarAngle={1.4}
      autoRotate={orbit}
      autoRotateSpeed={0.4}
      target={homeOf("archi")[1].toArray()}
    />
  );
}

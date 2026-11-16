import { useEffect, useRef } from "react";
import { useFrame, useThree } from "@react-three/fiber";
import * as THREE from "three";
import { clock, useStore } from "../store";
import { archiBounds } from "../layout";
import { SLAB } from "./portLayout";
import { lampMat, waterMat, windowMat } from "./shared";

// Sun, sky, fog and day/night cycle, ported from the village prototype Scene.tsx (Atmosphere).
const DAY = new THREE.Color("#bfe7ff");
const NIGHT = new THREE.Color("#0d1433");
const DUSK = new THREE.Color("#ffb98a");
const SUN = new THREE.Color("#fff1d6");
const SUNSET = new THREE.Color("#ff9d5c");
const MOON = new THREE.Color("#8aa0ff");
const WHITE = new THREE.Color("#ffffff");
const tmp = new THREE.Color();

const smooth = (a: number, b: number, x: number) => {
  const t = THREE.MathUtils.clamp((x - a) / (b - a), 0, 1);
  return t * t * (3 - 2 * t);
};

export function Atmosphere() {
  const { scene } = useThree();
  const sun = useRef<THREE.DirectionalLight>(null);
  const hemi = useRef<THREE.HemisphereLight>(null);
  const auto = useRef(false);
  const view = useRef<string>("archi");
  useEffect(() => useStore.subscribe((s) => { auto.current = s.settings.auto; view.current = s.view; }), []);

  const extent = useStore((s) => s.view);
  const visKey = useStore((s) => s.hidden.length + ":" + s.removed.length);
  useEffect(() => {
    const l = sun.current; if (!l) return;
    const b = archiBounds(), arch = Math.max(Math.abs(b.cx) + b.ext, 40) + 24;
    const h = extent === "archi" ? arch : extent === "port" ? Math.max(SLAB.w, SLAB.d) / 2 + 10 : 52;
    const c = l.shadow.camera as THREE.OrthographicCamera;
    c.left = -h; c.right = h; c.top = h; c.bottom = -h; c.near = 1; c.far = h * 4;
    c.updateProjectionMatrix();
  }, [extent, visKey]);

  useEffect(() => {
    scene.background = new THREE.Color();
    scene.fog = new THREE.Fog("#bfe7ff", 160, 380);
  }, [scene]);

  useFrame((_, dt) => {
    if (auto.current) {
      clock.t = (clock.t + dt * 0.2) % 24; // a full day in two minutes
    }
    // City is always a neon night; Metro is a flat daylight diagram. Others follow the clock.
    const hour = clock.t;
    const a = ((hour - 6) / 12) * Math.PI;
    const el = Math.sin(a);
    const dayF = smooth(-0.12, 0.28, el);
    const night = 1 - dayF;
    const glow = Math.exp(-Math.pow((el - 0.08) / 0.2, 2));

    tmp.copy(NIGHT).lerp(DAY, dayF).lerp(DUSK, glow * 0.7);
    const fg = scene.fog as THREE.Fog;
    fg.near = 160;
    fg.far = 380;
    (scene.background as THREE.Color).copy(tmp);
    (scene.fog as THREE.Fog).color.copy(tmp);
    waterMat.uniforms.uFog.value.copy(tmp);
    waterMat.uniforms.uBright.value = 0.35 + dayF * 0.65;

    if (sun.current) {
      sun.current.position.set(Math.cos(a) * 70, 24 + Math.max(el, 0) * 46, 36);
      sun.current.intensity = THREE.MathUtils.lerp(0.55, 2.4, dayF);
      sun.current.color.copy(MOON).lerp(SUN, dayF).lerp(SUNSET, glow * 0.8);
    }
    if (hemi.current) {
      hemi.current.intensity = THREE.MathUtils.lerp(0.35, 1.0, dayF);
      hemi.current.color.copy(tmp).lerp(WHITE, 0.4 * dayF);
    }
    windowMat.emissiveIntensity = night * 1.5;
    lampMat.emissiveIntensity = 0.5 + night * 3.2;
  });

  return (
    <>
      <hemisphereLight ref={hemi} args={["#cfe9ff", "#a9c98f", 1]} />
      <directionalLight
        ref={sun}
        castShadow
        intensity={2.2}
        shadow-mapSize={[4096, 4096]}
        shadow-bias={-0.0006}
        shadow-normalBias={0.07}
        shadow-camera-left={-70}
        shadow-camera-right={70}
        shadow-camera-top={60}
        shadow-camera-bottom={-60}
        shadow-camera-near={1}
        shadow-camera-far={260}
      />
    </>
  );
}
